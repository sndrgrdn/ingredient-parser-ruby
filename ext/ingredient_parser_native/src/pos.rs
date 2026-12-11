//! `Native::PerceptronModel`: the averaged perceptron of `AveragedPerceptron`
//! and the feature loop of `PerceptronTagger#tag`.

use magnus::{Error, RArray, RHash, RModule, Ruby, function, method, prelude::*, r_hash::ForEach};

use ingredient_parser_core::pos::{PerceptronModel, PerceptronWeights};

use crate::error::{OrRaise, arg_error};

#[magnus::wrap(
    class = "IngredientParser::Native::PerceptronModel",
    free_immediately,
    size
)]
struct RbPerceptronModel(PerceptronModel);

impl RbPerceptronModel {
    /// `weights` maps each feature to `[column, weight, column, weight, ...]`.
    fn new(ruby: &Ruby, tags: Vec<String>, weights: RHash) -> Result<Self, Error> {
        let mut rows: PerceptronWeights = Vec::with_capacity(weights.len());
        weights.foreach(|feature: String, row: RArray| {
            if !row.len().is_multiple_of(2) {
                return Err(arg_error(
                    ruby,
                    format!("weights of {feature:?} must alternate columns and weights"),
                ));
            }
            let sparse = (0..row.len() as isize)
                .step_by(2)
                .map(|k| Ok((row.entry::<usize>(k)?, row.entry::<f64>(k + 1)?)))
                .collect::<Result<Vec<_>, Error>>()?;
            rows.push((feature, sparse));
            Ok(ForEach::Continue)
        })?;
        PerceptronModel::new(tags, rows).or_raise(ruby).map(Self)
    }

    fn predict(&self, features: Vec<String>) -> usize {
        self.0.predict(&features)
    }

    /// For each token, the column of the predicted tag, or nil where
    /// `known_tags` holds a non-empty tag.
    fn tag(
        ruby: &Ruby,
        rb_self: &Self,
        tokens: Vec<String>,
        context: Vec<String>,
        known_tags: Vec<Option<String>>,
    ) -> Result<Vec<Option<usize>>, Error> {
        rb_self.0.tag(&tokens, &context, &known_tags).or_raise(ruby)
    }
}

pub(crate) fn init(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("PerceptronModel", ruby.class_object())?;
    class.define_singleton_method("new", function!(RbPerceptronModel::new, 2))?;
    class.define_method("predict", method!(RbPerceptronModel::predict, 1))?;
    class.define_method("tag", method!(RbPerceptronModel::tag, 3))?;
    Ok(())
}
