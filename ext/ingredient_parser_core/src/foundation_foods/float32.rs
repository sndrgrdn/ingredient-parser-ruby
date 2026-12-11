//! Float32 arithmetic of NumPy 2 on macOS arm64, as `FoundationFoods::Float32`
//! reproduces it in Ruby. Rust f32 `+ - * / sqrt` give the same results as Ruby's
//! double operation followed by a float32 rounding, because a double holds every
//! float32 sum, difference, product, quotient and square root closely enough for
//! the double rounding to be innocuous.

use std::sync::LazyLock;

use crate::EMBEDDING_DIM;

/// An embedding vector in float32, as NumPy holds it.
pub(crate) type Vector = [f32; EMBEDDING_DIM];

/// NumPy's pairwise summation of contiguous float32 values (`np.add.reduce`).
pub(crate) fn pairwise_sum(values: &[f32]) -> f32 {
    let n = values.len();
    if n < 8 {
        values.iter().fold(-0.0f32, |sum, &value| sum + value)
    } else if n <= 128 {
        let (blocks, tail) = values.as_chunks::<8>();
        let mut r = blocks[0];
        for block in &blocks[1..] {
            for (lane, &value) in r.iter_mut().zip(block) {
                *lane += value;
            }
        }
        let quads = [r[0] + r[1], r[2] + r[3], r[4] + r[5], r[6] + r[7]];
        let pairs = [quads[0] + quads[1], quads[2] + quads[3]];
        // NumPy adds the leftover values one by one, in order.
        tail.iter()
            .fold(pairs[0] + pairs[1], |sum, &value| sum + value)
    } else {
        let mut half = n / 2;
        half -= half % 8;
        pairwise_sum(&values[..half]) + pairwise_sum(&values[half..])
    }
}

enum SdotNode {
    Leaf(usize),
    Sum(Box<SdotNode>, Box<SdotNode>),
    Fused(usize, Box<SdotNode>),
}

fn leaves(node: &SdotNode, out: &mut Vec<usize>) {
    match node {
        SdotNode::Leaf(i) => out.push(*i),
        SdotNode::Sum(a, b) => {
            leaves(a, out);
            leaves(b, out);
        }
        SdotNode::Fused(i, other) => {
            out.push(*i);
            leaves(other, out);
        }
    }
}

fn fused_onto(leaf: usize) -> &'static [usize] {
    match leaf {
        12 => &[0],
        13 => &[1],
        14 => &[2],
        15 => &[3],
        17 => &[32],
        18 => &[33],
        19 => &[34],
        20 => &[0, 4, 12],
        21 => &[1, 5, 13],
        22 => &[2, 6, 14],
        23 => &[3, 7, 15],
        24 => &[8, 16],
        25 => &[9, 17, 32],
        26 => &[10, 18, 33],
        27 => &[11, 19, 34],
        28 => &[0, 4, 12, 20],
        29 => &[1, 5, 13, 21],
        30 => &[2, 6, 14, 22],
        31 => &[3, 7, 15, 23],
        _ => &[],
    }
}

fn l(i: usize) -> SdotNode {
    SdotNode::Leaf(i)
}

fn fusable(leaf: &SdotNode, other: &SdotNode) -> Option<usize> {
    let SdotNode::Leaf(i) = leaf else {
        return None;
    };
    let mut other_leaves = Vec::new();
    leaves(other, &mut other_leaves);
    other_leaves
        .iter()
        .all(|j| fused_onto(*i).contains(j))
        .then_some(*i)
}

/// A pair of the summation tree; becomes a fused multiply-add when one side is a
/// product that Accelerate fuses onto the partial sum of the other side.
fn p(left: SdotNode, right: SdotNode) -> SdotNode {
    if let Some(i) = fusable(&left, &right) {
        return SdotNode::Fused(i, Box::new(right));
    }
    if let Some(i) = fusable(&right, &left) {
        return SdotNode::Fused(i, Box::new(left));
    }
    SdotNode::Sum(Box::new(left), Box::new(right))
}

/// `Float32::SDOT_TREE`: Accelerate `cblas_sdot(35)` on 16-byte aligned vectors.
static SDOT_TREE: LazyLock<SdotNode> = LazyLock::new(|| {
    p(
        p(
            p(
                p(l(26), p(p(l(18), l(33)), l(10))),
                p(p(l(22), p(p(l(14), l(2)), l(6))), l(30)),
            ),
            p(
                p(l(24), p(l(8), l(16))),
                p(l(28), p(p(p(l(12), l(0)), l(4)), l(20))),
            ),
        ),
        p(
            p(
                p(l(27), p(l(11), p(l(34), l(19)))),
                p(p(l(23), p(p(l(15), l(3)), l(7))), l(31)),
            ),
            p(
                p(p(l(21), p(l(5), p(l(1), l(13)))), l(29)),
                p(p(l(9), p(l(32), l(17))), l(25)),
            ),
        ),
    )
});

fn sdot_node(node: &SdotNode, x: &Vector, y: &Vector) -> f32 {
    match node {
        SdotNode::Leaf(i) => x[*i] * y[*i],
        SdotNode::Sum(a, b) => sdot_node(a, x, y) + sdot_node(b, x, y),
        SdotNode::Fused(i, other) => x[*i].mul_add(y[*i], sdot_node(other, x, y)),
    }
}

/// Accelerate `cblas_sdot(35, x, 1, y, 1)`.
pub(crate) fn sdot(x: &Vector, y: &Vector) -> f32 {
    sdot_node(&SDOT_TREE, x, y)
}

const EXPF_INV_LN2_128: f64 = f64::from_bits(0x4067_1547_652b_82fe);
const EXPF_SHIFT_BITS: u64 = 0x4338_0000_0000_0000;
const EXPF_SHIFT: f64 = f64::from_bits(EXPF_SHIFT_BITS);
const EXPF_C2: f64 = f64::from_bits(0x3eee_bfbd_ff30_d656);
const EXPF_C1: f64 = f64::from_bits(0x3f76_2e44_53e1_0dae);
#[expect(
    clippy::unreadable_literal,
    reason = "the bit patterns of 2**(i/128), as Apple libm tabulates them"
)]
const EXPF_TABLE: [u64; 128] = [
    0x3ff0000000000000,
    0x3feff63da9fb3335,
    0x3fefec9a3e778061,
    0x3fefe315e86e7f85,
    0x3fefd9b0d3158574,
    0x3fefd06b29ddf6de,
    0x3fefc74518759bc8,
    0x3fefbe3ecac6f383,
    0x3fefb5586cf9890f,
    0x3fefac922b7247f7,
    0x3fefa3ec32d3d1a2,
    0x3fef9b66affed31b,
    0x3fef9301d0125b51,
    0x3fef8abdc06c31cc,
    0x3fef829aaea92de0,
    0x3fef7a98c8a58e51,
    0x3fef72b83c7d517b,
    0x3fef6af9388c8dea,
    0x3fef635beb6fcb75,
    0x3fef5be084045cd4,
    0x3fef54873168b9aa,
    0x3fef4d5022fcd91d,
    0x3fef463b88628cd6,
    0x3fef3f49917ddc96,
    0x3fef387a6e756238,
    0x3fef31ce4fb2a63f,
    0x3fef2b4565e27cdd,
    0x3fef24dfe1f56381,
    0x3fef1e9df51fdee1,
    0x3fef187fd0dad990,
    0x3fef1285a6e4030b,
    0x3fef0cafa93e2f56,
    0x3fef06fe0a31b715,
    0x3fef0170fc4cd831,
    0x3feefc08b26416ff,
    0x3feef6c55f929ff1,
    0x3feef1a7373aa9cb,
    0x3feeecae6d05d866,
    0x3feee7db34e59ff7,
    0x3feee32dc313a8e5,
    0x3feedea64c123422,
    0x3feeda4504ac801c,
    0x3feed60a21f72e2a,
    0x3feed1f5d950a897,
    0x3feece086061892d,
    0x3feeca41ed1d0057,
    0x3feec6a2b5c13cd0,
    0x3feec32af0d7d3de,
    0x3feebfdad5362a27,
    0x3feebcb299fddd0d,
    0x3feeb9b2769d2ca7,
    0x3feeb6daa2cf6642,
    0x3feeb42b569d4f82,
    0x3feeb1a4ca5d920f,
    0x3feeaf4736b527da,
    0x3feead12d497c7fd,
    0x3feeab07dd485429,
    0x3feea9268a5946b7,
    0x3feea76f15ad2148,
    0x3feea5e1b976dc09,
    0x3feea47eb03a5585,
    0x3feea34634ccc320,
    0x3feea23882552225,
    0x3feea155d44ca973,
    0x3feea09e667f3bcd,
    0x3feea012750bdabf,
    0x3fee9fb23c651a2f,
    0x3fee9f7df9519484,
    0x3fee9f75e8ec5f74,
    0x3fee9f9a48a58174,
    0x3fee9feb564267c9,
    0x3feea0694fde5d3f,
    0x3feea11473eb0187,
    0x3feea1ed0130c132,
    0x3feea2f336cf4e62,
    0x3feea427543e1a12,
    0x3feea589994cce13,
    0x3feea71a4623c7ad,
    0x3feea8d99b4492ed,
    0x3feeaac7d98a6699,
    0x3feeace5422aa0db,
    0x3feeaf3216b5448c,
    0x3feeb1ae99157736,
    0x3feeb45b0b91ffc6,
    0x3feeb737b0cdc5e5,
    0x3feeba44cbc8520f,
    0x3feebd829fde4e50,
    0x3feec0f170ca07ba,
    0x3feec49182a3f090,
    0x3feec86319e32323,
    0x3feecc667b5de565,
    0x3feed09bec4a2d33,
    0x3feed503b23e255d,
    0x3feed99e1330b358,
    0x3feede6b5579fdbf,
    0x3feee36bbfd3f37a,
    0x3feee89f995ad3ad,
    0x3feeee07298db666,
    0x3feef3a2b84f15fb,
    0x3feef9728de5593a,
    0x3feeff76f2fb5e47,
    0x3fef05b030a1064a,
    0x3fef0c1e904bc1d2,
    0x3fef12c25bd71e09,
    0x3fef199bdd85529c,
    0x3fef20ab5fffd07a,
    0x3fef27f12e57d14b,
    0x3fef2f6d9406e7b5,
    0x3fef3720dcef9069,
    0x3fef3f0b555dc3fa,
    0x3fef472d4a07897c,
    0x3fef4f87080d89f2,
    0x3fef5818dcfba487,
    0x3fef60e316c98398,
    0x3fef69e603db3285,
    0x3fef7321f301b460,
    0x3fef7c97337b9b5f,
    0x3fef864614f5a129,
    0x3fef902ee78b3ff6,
    0x3fef9a51fbc74c83,
    0x3fefa4afa2a490da,
    0x3fefaf482d8e67f1,
    0x3fefba1bee615a27,
    0x3fefc52b376bba97,
    0x3fefd0765b6e4540,
    0x3fefdbfdad9cbe14,
    0x3fefe7c1819e90d8,
    0x3feff3c22b8f71f1,
];

/// Apple libm expf on arm64, which is not correctly rounded.
pub(crate) fn expf(x: f32) -> f32 {
    if ((x.to_bits() >> 23) & 0xff) >= 0x86 {
        if x < 0.0 {
            return 0.0;
        }
        return x * f32::MAX;
    }
    let x = f64::from(x);
    let shifted = EXPF_INV_LN2_128.mul_add(x, EXPF_SHIFT);
    let n = shifted - EXPF_SHIFT;
    let r = EXPF_INV_LN2_128.mul_add(x, -n);
    let index_bits = EXPF_SHIFT_BITS.wrapping_add(n as i64 as u64);
    let scale_bits = EXPF_TABLE[(index_bits & 0x7f) as usize].wrapping_add(index_bits << 45);
    let scale = f64::from_bits(scale_bits);
    let q = EXPF_C2.mul_add(r, EXPF_C1) * r;
    q.mul_add(scale, scale) as f32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sums_pairwise_like_numpy() {
        // Expected values from NumPy 2 `np.add.reduce` on float32 arrays.
        for (n, ones, tenths) in [
            (3, 1.0e8, 0x3f19_999a),
            (9, 1.0e8, 0x4090_0000),
            (17, 100_000_008.0, 0x4174_cccd),
            (200, 100_000_192.0, 0x44fb_3fff),
        ] {
            let mut big_then_ones = vec![1.0f32; n];
            big_then_ones[0] = 1.0e8;
            let tenths_values: Vec<f32> = (1..=n).map(|i| (0.1 * i as f64) as f32).collect();
            assert_eq!(pairwise_sum(&big_then_ones), ones, "{n}");
            assert_eq!(pairwise_sum(&tenths_values).to_bits(), tenths, "{n}");
        }
        assert_eq!(pairwise_sum(&[]).to_bits(), (-0.0f32).to_bits());
    }

    #[test]
    fn computes_expf_like_apple_libm() {
        // Inputs and outputs recorded from Apple libm (test/fixtures/foundation_foods).
        for (x, expected) in [
            (0xc297_3745, 0x08f2_52b4),
            (0xc284_6ea0, 0x0fb1_583d),
            (0xc234_ec2a, 0x1ed6_ac3f),
            (0xc226_5116, 0x2181_3d96),
            (0xc1ca_415b, 0x2d38_4cc4),
            (0xc20d_07ac, 0x260c_7a23),
            (0xc1f1_9792, 0x29ac_b09b),
            (0xc1af_51fd, 0x2fa6_f3ba),
            (0xc300_0000, 0x0000_0000),
        ] {
            assert_eq!(expf(f32::from_bits(x)).to_bits(), expected, "{x:#x}");
        }
        assert_eq!(expf(200.0), f32::INFINITY);
        assert_eq!(expf(0.0), 1.0);
    }

    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    #[test]
    fn agrees_with_the_platform_expf() {
        let mut x = -104.0f32;
        while x < 89.0 {
            assert_eq!(expf(x).to_bits(), x.exp().to_bits(), "{x}");
            x += 0.003_141_59;
        }
    }

    fn vector(bits: [u32; EMBEDDING_DIM]) -> Vector {
        bits.map(f32::from_bits)
    }

    #[test]
    fn computes_sdot_like_accelerate() {
        // Vectors and results recorded from Accelerate `cblas_sdot`.
        let x = vector([
            0xbf12_1839,
            0xc07b_56d1,
            0xbef0_0063,
            0x3f91_fded,
            0xbfc4_c627,
            0xc08a_74bf,
            0xbc85_da76,
            0xc01e_0425,
            0xbf26_7f10,
            0x3c67_7ce1,
            0xbf53_7933,
            0xc05d_fc26,
            0xc029_d31c,
            0xc026_7868,
            0xbf54_228b,
            0x3f57_a405,
            0x403f_c7cf,
            0xc087_07c0,
            0x4012_bb03,
            0x3d0c_c06e,
            0xc012_9a7e,
            0xbfde_d736,
            0x4043_43b7,
            0xbf9a_f8db,
            0x40bb_d6a0,
            0x4080_f070,
            0xbf43_3c22,
            0xbe9a_fd29,
            0xbfcb_560e,
            0x40d0_91e6,
            0x400e_1cd1,
            0xbf16_4311,
            0x408e_9f94,
            0xbf99_1bd1,
            0x3f4c_2334,
        ]);
        assert_eq!(sdot(&x, &x).to_bits(), 0x4377_7601);
        let y = vector([
            0x3fa4_b58f,
            0xbfe0_3cd5,
            0xbf01_d820,
            0xbfeb_ea41,
            0x3efa_c766,
            0x4073_537e,
            0xbfe0_1ccb,
            0xc020_a4e5,
            0xbea8_f8ee,
            0x3e59_6666,
            0x3efb_f556,
            0x401d_5442,
            0x3e28_be4c,
            0x401b_c0cc,
            0x3fb8_bfe4,
            0x3fae_e40f,
            0x3fdc_7042,
            0x4018_9516,
            0x403e_0d64,
            0xbf9b_5aba,
            0x4086_d81f,
            0xbfa2_3026,
            0x3fe7_2d6b,
            0xc035_947d,
            0xbfb7_b5e0,
            0x4038_f61d,
            0xc02c_fb4d,
            0x3fe1_d8b1,
            0xbfce_c250,
            0x3f80_5d63,
            0x3f08_0c9a,
            0x3fef_8dca,
            0xc05b_a05e,
            0xbfe4_97a3,
            0xc041_8660,
        ]);
        assert_eq!(sdot(&y, &y).to_bits(), 0x4316_bbe6);
    }
}
