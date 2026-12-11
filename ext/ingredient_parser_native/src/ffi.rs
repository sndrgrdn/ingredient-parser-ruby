//! The extension's only unsafe code: borrowing the bytes of Ruby strings, and
//! filling Ruby hashes from scratch arrays without a `rb_protect` per element.
//!
//! Each function is safe to call: none of them runs Ruby code while it holds a
//! borrow of Ruby memory.
#![allow(unsafe_code)]

use std::ops::Range;

use magnus::{
    Error, RArray, RHash, RString, Ruby,
    rb_sys::{AsRawValue, protect},
    value::ReprValue,
};

/// Appends the bytes of `string` to `buf`.
pub(crate) fn extend_from_rstring(buf: &mut Vec<u8>, string: RString) {
    // SAFETY: the bytes are copied before any Ruby code can run and move or
    // free them.
    buf.extend_from_slice(unsafe { string.as_slice() });
}

/// Whether the bytes of `string` equal `expected`.
pub(crate) fn rstring_eq(string: RString, expected: &[u8]) -> bool {
    // SAFETY: the bytes are compared before any Ruby code can run.
    unsafe { string.as_slice() == expected }
}

/// A copy of the bytes of `string`.
pub(crate) fn rstring_bytes(string: RString) -> Vec<u8> {
    // SAFETY: the bytes are copied before any Ruby code can run.
    unsafe { string.as_slice() }.to_vec()
}

/// A Ruby Array that only this extension can see, so it is never frozen and
/// `rb_ary_push` on it cannot raise, except on memory exhaustion, which every
/// Ruby allocation of the extension shares.
///
/// Keep it on the stack: the garbage collector finds the Array, and through it
/// its elements, only there.
pub(crate) struct ScratchArray(RArray);

impl ScratchArray {
    /// A new empty Array with room for `capacity` elements.
    pub(crate) fn with_capacity(ruby: &Ruby, capacity: usize) -> Self {
        Self(ruby.ary_new_capa(capacity))
    }

    /// Number of elements.
    pub(crate) fn len(&self) -> usize {
        self.0.len()
    }

    /// Appends `value`.
    pub(crate) fn push(&self, value: impl ReprValue) {
        // SAFETY: the Array is not frozen (see the type's documentation).
        unsafe { rb_sys::rb_ary_push(self.0.as_raw(), value.as_raw()) };
    }

    /// Appends `key` and `value`.
    pub(crate) fn push_pair(&self, key: impl ReprValue, value: impl ReprValue) {
        self.push(key);
        self.push(value);
    }

    /// Appends the elements of `other`.
    pub(crate) fn concat(&self, other: &Self) -> Result<(), Error> {
        self.0.concat(other.0)
    }

    /// The element at `index`.
    pub(crate) fn entry<T: magnus::TryConvert>(&self, index: usize) -> Result<T, Error> {
        self.0.entry(index as isize)
    }

    /// Inserts the key-value pairs at `range` into `hash`, as repeated `Hash#[]=`
    /// would when every key is new to `hash`.
    ///
    /// # Errors
    ///
    /// Returns an `IndexError` when `range` is not within the Array, and the
    /// exception of `rb_hash_bulk_insert` when it raises.
    pub(crate) fn insert_pairs_into(&self, hash: RHash, range: Range<usize>) -> Result<(), Error> {
        if range.is_empty() {
            return Ok(());
        }
        // SAFETY: the Array is pinned while its VALUE is on the stack, and
        // rb_hash_bulk_insert reads the pairs in place without changing the Array.
        let Some(pairs) = (unsafe { self.0.as_slice() }).get(range) else {
            let ruby = Ruby::get_with(self.0);
            return Err(Error::new(
                ruby.exception_index_error(),
                "pair range is outside the scratch array",
            ));
        };
        protect(|| {
            // SAFETY: `pairs` is a live slice of VALUEs (see above).
            unsafe {
                rb_sys::rb_hash_bulk_insert(
                    pairs.len() as _,
                    pairs.as_ptr().cast::<rb_sys::VALUE>(),
                    hash.as_raw(),
                );
            }
            rb_sys::Qnil as rb_sys::VALUE
        })?;
        Ok(())
    }
}
