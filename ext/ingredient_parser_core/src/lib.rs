//! The hot paths of the ingredient-parser gem in plain Rust, without Ruby types.
//!
//! Every function returns the same bits as the gem's Ruby implementation, which
//! in turn matches the Python library ingredient-parser 2.10.0. The crate
//! `ingredient_parser_native` exposes these kernels to Ruby.

use std::cmp::Ordering;

pub mod crf;
pub mod features;
pub mod foundation_foods;
pub mod pos;
pub mod usif;

/// Number of dimensions of the GloVe ingredient embeddings.
pub const EMBEDDING_DIM: usize = 35;

/// Orders floats as Ruby's `<=>` and Python's `<` do for sorting: incomparable
/// values count as equal, and `-0.0` equals `0.0`. Unlike `f64::total_cmp`, this
/// keeps the stable sorts of the Ruby port bit-identical.
pub(crate) fn partial_order(a: f64, b: f64) -> Ordering {
    a.partial_cmp(&b).unwrap_or(Ordering::Equal)
}
