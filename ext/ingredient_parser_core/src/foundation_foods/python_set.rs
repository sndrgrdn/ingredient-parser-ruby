//! Iteration order of CPython 3.14 sets of `str` or `int` under
//! `PYTHONHASHSEED=0`, as `FoundationFoods::PythonSet` reproduces it in Ruby.

const MINSIZE: usize = 8;
const LINEAR_PROBES: usize = 9;
const PERTURB_SHIFT: u32 = 5;
const SIPHASH_KEY_ZERO: [u64; 4] = [
    0x736f_6d65_7073_6575,
    0x646f_7261_6e64_6f6d,
    0x6c79_6765_6e65_7261,
    0x7465_6462_7974_6573,
];

/// CPython's `hash(int)`: the value modulo the Mersenne prime 2**61 - 1, with
/// the sign of the value, where -1 becomes -2.
pub(crate) fn int_hash(value: i64) -> i64 {
    const MODULUS: i128 = (1 << 61) - 1;
    let hash = (i128::from(value).abs() % MODULUS) as i64;
    match if value < 0 { -hash } else { hash } {
        -1 => -2,
        hash => hash,
    }
}

/// CPython's `hash(str)` under `PYTHONHASHSEED=0`: SipHash-1-3 with a zero key
/// over the string's code points in its narrowest PEP 393 storage.
pub(crate) fn str_hash(text: &str) -> i64 {
    if text.is_empty() {
        return 0;
    }
    let widest = text.chars().map(u32::from).max().unwrap_or(0);
    let data: Vec<u8> = if widest < 0x100 {
        text.chars().map(|c| u32::from(c) as u8).collect()
    } else if widest < 0x1_0000 {
        text.chars()
            .flat_map(|c| (u32::from(c) as u16).to_le_bytes())
            .collect()
    } else {
        text.chars()
            .flat_map(|c| u32::from(c).to_le_bytes())
            .collect()
    };
    match siphash13(&data) as i64 {
        -1 => -2,
        hash => hash,
    }
}

fn sip_round(v: &mut [u64; 4]) {
    v[0] = v[0].wrapping_add(v[1]);
    v[2] = v[2].wrapping_add(v[3]);
    v[1] = v[1].rotate_left(13) ^ v[0];
    v[3] = v[3].rotate_left(16) ^ v[2];
    v[0] = v[0].rotate_left(32);
    v[2] = v[2].wrapping_add(v[1]);
    v[0] = v[0].wrapping_add(v[3]);
    v[1] = v[1].rotate_left(17) ^ v[2];
    v[3] = v[3].rotate_left(21) ^ v[0];
    v[2] = v[2].rotate_left(32);
}

fn siphash13(data: &[u8]) -> u64 {
    let mut v = SIPHASH_KEY_ZERO;
    let (chunks, remainder) = data.as_chunks::<8>();
    for &chunk in chunks {
        let m = u64::from_le_bytes(chunk);
        v[3] ^= m;
        sip_round(&mut v);
        v[0] ^= m;
    }
    let tail = remainder
        .iter()
        .enumerate()
        .fold(0u64, |acc, (i, &byte)| acc | (u64::from(byte) << (8 * i)));
    let b = ((data.len() as u64) << 56) | tail;
    v[3] ^= b;
    sip_round(&mut v);
    v[0] ^= b;
    v[2] ^= 0xff;
    for _ in 0..3 {
        sip_round(&mut v);
    }
    (v[0] ^ v[1]) ^ (v[2] ^ v[3])
}

/// A CPython set table of keys with precomputed Python hashes.
pub(crate) struct PythonSet<K> {
    mask: usize,
    table: Vec<Option<(K, i64)>>,
    fill: usize,
    used: usize,
}

impl<K: Copy + PartialEq> PythonSet<K> {
    fn new() -> Self {
        Self {
            mask: MINSIZE - 1,
            table: vec![None; MINSIZE],
            fill: 0,
            used: 0,
        }
    }

    /// Python's `set(keys)` for keys given with their Python hashes.
    pub(crate) fn from_entries(entries: impl IntoIterator<Item = (K, i64)>) -> Self {
        let mut set = Self::new();
        for (key, hash) in entries {
            set.add(key, hash);
        }
        set
    }

    /// Python's `a | b`, in iteration order.
    pub(crate) fn union(a: &Self, b: &Self) -> Vec<K> {
        let mut result = Self::new();
        result.merge(a);
        result.merge(b);
        result.keys()
    }

    fn keys(&self) -> Vec<K> {
        self.table.iter().flatten().map(|&(key, _)| key).collect()
    }

    fn probe(&self, hash: i64, mut stop: impl FnMut(usize) -> bool) {
        let mut i = hash as usize & self.mask;
        let mut perturb = hash as u64;
        loop {
            let last = if i + LINEAR_PROBES <= self.mask {
                i + LINEAR_PROBES
            } else {
                i
            };
            for slot in i..=last {
                if stop(slot) {
                    return;
                }
            }
            perturb >>= PERTURB_SHIFT;
            i = (i as u64)
                .wrapping_mul(5)
                .wrapping_add(1)
                .wrapping_add(perturb) as usize
                & self.mask;
        }
    }

    fn add(&mut self, key: K, hash: i64) {
        let mut empty = None;
        let table = &self.table;
        self.probe(hash, |slot| match table[slot] {
            None => {
                empty = Some(slot);
                true
            }
            Some((k, h)) => h == hash && k == key,
        });
        let Some(slot) = empty else {
            return;
        };
        self.table[slot] = Some((key, hash));
        self.fill += 1;
        self.used += 1;
        if self.fill * 5 >= self.mask * 3 {
            let minused = if self.used > 50_000 {
                self.used * 2
            } else {
                self.used * 4
            };
            self.resize(minused);
        }
    }

    fn merge(&mut self, other: &Self) {
        if other.used == 0 {
            return;
        }
        if (self.fill + other.used) * 5 >= self.mask * 3 {
            self.resize((self.used + other.used) * 2);
        }
        if self.fill == 0 {
            if self.mask == other.mask {
                self.table.clone_from(&other.table);
            } else {
                for &(key, hash) in other.table.iter().flatten() {
                    self.insert_clean(key, hash);
                }
            }
            self.fill = other.used;
            self.used = other.used;
        } else {
            for &(key, hash) in other.table.iter().flatten() {
                self.add(key, hash);
            }
        }
    }

    fn resize(&mut self, minused: usize) {
        let mut size = MINSIZE;
        while size <= minused {
            size <<= 1;
        }
        if size == MINSIZE && self.mask == MINSIZE - 1 {
            return;
        }
        let old = std::mem::replace(&mut self.table, vec![None; size]);
        self.mask = size - 1;
        for (key, hash) in old.into_iter().flatten() {
            self.insert_clean(key, hash);
        }
    }

    fn insert_clean(&mut self, key: K, hash: i64) {
        let mut empty = 0;
        let table = &self.table;
        self.probe(hash, |slot| {
            empty = slot;
            table[slot].is_none()
        });
        self.table[empty] = Some((key, hash));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn str_set<'a>(keys: &[&'a str]) -> PythonSet<&'a str> {
        PythonSet::from_entries(keys.iter().map(|&key| (key, str_hash(key))))
    }

    fn int_set(keys: &[i64]) -> PythonSet<i64> {
        PythonSet::from_entries(keys.iter().map(|&key| (key, int_hash(key))))
    }

    // Expected values from CPython 3.14.11 with PYTHONHASHSEED=0.

    #[test]
    fn hashes_str_like_cpython() {
        for (text, hash) in [
            ("", 0),
            ("a", 4_644_417_185_603_328_019),
            ("salt", 6_928_186_764_915_103_216),
            ("abcdefgh", 4_574_395_652_268_504_554),
            ("abcdefghi", -532_774_252_720_507_163),
            ("crème", -8_584_630_854_512_286_089),
            ("€uro", 7_542_247_858_446_192_590),
            ("🍅", -2_902_555_173_977_193_674),
        ] {
            assert_eq!(str_hash(text), hash, "{text:?}");
        }
    }

    #[test]
    fn hashes_int_like_cpython() {
        for (value, hash) in [
            (0, 0),
            (1, 1),
            (-1, -2),
            (-2, -2),
            (171_705, 171_705),
            ((1 << 61) - 1, 0),
            (1 << 61, 1),
            (-(1 << 61), -2),
            (i64::MAX, 3),
            (i64::MIN, -4),
        ] {
            assert_eq!(int_hash(value), hash, "{value}");
        }
    }

    #[test]
    fn iterates_str_sets_like_cpython() {
        let set = str_set(&[
            "salt", "pepper", "black", "ground", "tomato", "red", "onion",
        ]);
        assert_eq!(
            set.keys(),
            [
                "pepper", "salt", "red", "onion", "ground", "tomato", "black"
            ]
        );
        let union = PythonSet::union(
            &str_set(&["salt", "pepper"]),
            &str_set(&["pepper", "black", "ground"]),
        );
        assert_eq!(union, ["salt", "pepper", "ground", "black"]);
    }

    #[test]
    fn iterates_int_sets_like_cpython() {
        let union = PythonSet::union(
            &int_set(&[171_705, 168_456, 2_346_389, 1, 9]),
            &int_set(&[9, 2_709_215, 5]),
        );
        assert_eq!(union, [1, 171_705, 2_346_389, 5, 168_456, 9, 2_709_215]);
        let descending: Vec<i64> = (1..=20).rev().collect();
        assert_eq!(int_set(&descending).keys(), (1..=20).collect::<Vec<i64>>());
    }

    #[test]
    fn unions_with_an_empty_set() {
        let empty = int_set(&[]);
        assert_eq!(PythonSet::union(&empty, &empty), []);
        assert_eq!(PythonSet::union(&empty, &int_set(&[3, 1])), [1, 3]);
    }
}
