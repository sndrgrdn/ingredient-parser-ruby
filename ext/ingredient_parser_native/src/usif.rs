//! `Native::USIFIndex`: the vector index of `FoundationFoods::USIF`.

use magnus::{Error, RModule, Ruby, function, method, prelude::*};

use ingredient_parser_core::usif::{ScoredRows, UsifIndex};

use crate::error::OrRaise;

#[magnus::wrap(class = "IngredientParser::Native::USIFIndex", free_immediately, size)]
struct RbUsifIndex(UsifIndex);

impl RbUsifIndex {
    fn new(ruby: &Ruby, vectors: Vec<f64>, row_to_unique: Vec<usize>) -> Result<Self, Error> {
        UsifIndex::new(&vectors, row_to_unique)
            .or_raise(ruby)
            .map(Self)
    }

    fn approximate_scores(ruby: &Ruby, rb_self: &Self, unit: Vec<f64>) -> Result<Vec<f64>, Error> {
        rb_self.0.approximate_scores(&unit).or_raise(ruby)
    }

    /// The rows that can reach the top k and their exact scores, as two Arrays.
    fn scores_near_top_k(
        ruby: &Ruby,
        rb_self: &Self,
        unit: Vec<f64>,
        top_k: usize,
        error_bound: f64,
    ) -> Result<(Vec<usize>, Vec<f64>), Error> {
        let ScoredRows { rows, scores } = rb_self
            .0
            .scores_near_top_k(&unit, top_k, error_bound)
            .or_raise(ruby)?;
        Ok((rows, scores))
    }
}

pub(crate) fn init(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("USIFIndex", ruby.class_object())?;
    class.define_singleton_method("new", function!(RbUsifIndex::new, 2))?;
    class.define_method(
        "approximate_scores",
        method!(RbUsifIndex::approximate_scores, 1),
    )?;
    class.define_method(
        "scores_near_top_k",
        method!(RbUsifIndex::scores_near_top_k, 3),
    )?;
    Ok(())
}
