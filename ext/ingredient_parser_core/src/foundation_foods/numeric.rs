//! Python and Ruby float operations whose rounding the matcher reproduces.

use std::hint::black_box;

/// libm `pow`, as Ruby's `Float#**` and Python's `float ** int` call it, kept
/// opaque so that the compiler does not rewrite it as a multiplication.
pub(crate) fn libm_pow(x: f64, y: f64) -> f64 {
    black_box(x).powf(black_box(y))
}

/// Ruby `Array#max` of floats: the first of the largest values, or NaN for none.
pub(crate) fn ruby_max(values: impl Iterator<Item = f32>) -> f32 {
    values
        .reduce(|max, v| if v > max { v } else { max })
        .unwrap_or(f32::NAN)
}

/// Ruby `Array#sum` of floats: Kahan-Babuska summation.
pub(crate) fn ruby_array_sum(values: &[f64]) -> f64 {
    let mut f = 0.0f64;
    let mut c = 0.0f64;
    for &x in values {
        let t = f + x;
        if f.abs() >= x.abs() {
            c += (f - t) + x;
        } else {
            c += (x - t) + f;
        }
        f = t;
    }
    f + c
}

/// Python `math.fsum` (CPython's correctly rounded algorithm) for finite values.
pub(crate) fn fsum(values: &[f64]) -> f64 {
    let mut partials: Vec<f64> = Vec::new();
    for &value in values {
        let mut x = value;
        let mut i = 0;
        for j in 0..partials.len() {
            let mut y = partials[j];
            if x.abs() < y.abs() {
                std::mem::swap(&mut x, &mut y);
            }
            let hi = x + y;
            let lo = y - (hi - x);
            if lo != 0.0 {
                partials[i] = lo;
                i += 1;
            }
            x = hi;
        }
        partials.truncate(i);
        if x != 0.0 {
            partials.push(x);
        }
    }

    let mut hi = 0.0;
    let mut n = partials.len();
    if n > 0 {
        n -= 1;
        hi = partials[n];
        let mut lo = 0.0;
        while n > 0 {
            let x = hi;
            n -= 1;
            let y = partials[n];
            hi = x + y;
            let yr = hi - x;
            lo = y - yr;
            if lo != 0.0 {
                break;
            }
        }
        if n > 0 && ((lo < 0.0 && partials[n - 1] < 0.0) || (lo > 0.0 && partials[n - 1] > 0.0)) {
            let y = lo * 2.0;
            let x = hi + y;
            let yr = x - hi;
            if y == yr {
                hi = x;
            }
        }
    }
    hi
}

/// Python `round(value, 6)`: the correctly rounded decimal, ties to even.
pub(crate) fn py_round6(value: f64) -> f64 {
    if !value.is_finite() {
        return value;
    }
    // Rust formats the exact binary value correctly rounded to six decimals, as
    // CPython's `round` does, so parsing the result cannot fail.
    let rounded: f64 = format!("{value:.6}").parse().unwrap_or(value);
    if rounded == 0.0 && value.is_sign_negative() {
        -0.0
    } else {
        rounded
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fsum_rounds_correctly() {
        assert_eq!(fsum(&[]), 0.0);
        assert_eq!(fsum(&[0.1; 10]), 1.0);
        assert_eq!(fsum(&[1e100, 1.0, -1e100, 1e-100]), 1.0);
        assert_eq!(fsum(&[0.1, 0.2, 0.3]), 0.6);
        assert_ne!(0.1 + 0.2 + 0.3, 0.6);
    }

    #[test]
    fn ruby_array_sum_compensates() {
        assert_eq!(ruby_array_sum(&[0.1; 10]), 1.0);
        assert_eq!(ruby_array_sum(&[3.0, 1e100, -1e100]), 3.0);
        assert_eq!(ruby_array_sum(&[]), 0.0);
    }

    #[test]
    fn ruby_max_keeps_the_first_largest() {
        assert_eq!(ruby_max([1.0, 3.0, 2.0].into_iter()), 3.0);
        assert!(ruby_max(std::iter::empty()).is_nan());
        assert_eq!(ruby_max([0.0, -0.0].into_iter()).to_bits(), 0);
    }

    #[test]
    fn py_round6_matches_python() {
        // Python: round(0.0000005, 6) == 0.0, round(2.6750005, 6) == 2.675,
        // round(-0.0000001, 6) == -0.0.
        assert_eq!(py_round6(0.000_000_5), 0.0);
        assert_eq!(py_round6(2.675_000_5), 2.675);
        assert_eq!(py_round6(-0.000_000_1).to_bits(), (-0.0f64).to_bits());
        assert_eq!(py_round6(0.123_456_789), 0.123_457);
        assert!(py_round6(f64::NAN).is_nan());
    }
}
