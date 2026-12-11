//! `Native::CRFModel` and `Native::CRFMarginals`: the decoder of
//! `ViterbiInference`.

use magnus::{
    Error, Integer, RArray, RHash, RModule, RString, Ruby, Value, function, method,
    prelude::*,
    r_hash::ForEach,
    value::{Qfalse, Qtrue},
};

use ingredient_parser_core::crf::{CrfModel, CrfModelParts, Feature, Marginals, Prediction};

use crate::error::{OrRaise, arg_error, type_error};
use crate::ffi::extend_from_rstring;

#[magnus::wrap(class = "IngredientParser::Native::CRFModel", free_immediately, size)]
struct RbCrfModel(CrfModel);

#[magnus::wrap(
    class = "IngredientParser::Native::CRFMarginals",
    free_immediately,
    size
)]
struct RbCrfMarginals(Marginals);

impl RbCrfMarginals {
    fn to_a(&self) -> Vec<Vec<f64>> {
        self.0.rows().map(<[f64]>::to_vec).collect()
    }
}

/// The pairs of a Hash of String keys, with each value converted by `convert`.
fn string_pairs(
    hash: RHash,
    mut convert: impl FnMut(Value) -> Result<i64, Error>,
) -> Result<Vec<(String, i64)>, Error> {
    let mut pairs = Vec::with_capacity(hash.len());
    hash.foreach(|key: String, value: Value| {
        pairs.push((key, convert(value)?));
        Ok(ForEach::Continue)
    })?;
    Ok(pairs)
}

fn integer(value: Value, error: impl FnOnce() -> Error) -> Result<i64, Error> {
    Integer::from_value(value).ok_or_else(error)?.to_i64()
}

impl RbCrfModel {
    #[expect(
        clippy::too_many_arguments,
        reason = "mirrors CRFModel.new, which ViterbiInference calls positionally"
    )]
    fn new(
        ruby: &Ruby,
        attributes: RHash,
        labels: RHash,
        state_features: RHash,
        transitions: RHash,
        scale_factor: f64,
        zero_offset: f64,
        allowed_prev: Option<Vec<Vec<usize>>>,
    ) -> Result<Self, Error> {
        let index = |kind: &'static str| {
            move |value| {
                integer(value, || {
                    type_error(ruby, format!("{kind} index must be an Integer"))
                })
            }
        };
        let parts = CrfModelParts {
            labels: string_pairs(labels, index("label"))?,
            attributes: string_pairs(attributes, index("feature"))?,
            state_features: string_pairs(state_features, |value| {
                integer(value, || {
                    arg_error(
                        ruby,
                        "Only models with quantised integer weights are supported.",
                    )
                })
            })?,
            transitions: string_pairs(transitions, |value| {
                integer(value, || {
                    type_error(ruby, "transition weights must be Integers")
                })
            })?,
            scale_factor,
            zero_offset,
            allowed_prev,
        };
        CrfModel::new(parts).or_raise(ruby).map(Self)
    }

    /// Appends a token's state scores from its feature Hash: each key with a
    /// `true` value is a feature, `false` values are skipped, and any other
    /// value makes the feature `key:value.to_s`.
    fn push_state_scores(
        &self,
        ruby: &Ruby,
        token_features: Value,
        name: &mut Vec<u8>,
        matched: &mut Vec<Feature>,
        state_scores: &mut Vec<f64>,
    ) -> Result<(), Error> {
        let hash = RHash::from_value(token_features)
            .ok_or_else(|| type_error(ruby, "token features must be a Hash"))?;
        matched.clear();
        hash.foreach(|key: Value, value: Value| {
            if Qfalse::from_value(value).is_some() {
                return Ok(ForEach::Continue);
            }
            let key = RString::from_value(key)
                .ok_or_else(|| type_error(ruby, "feature names must be Strings"))?;
            name.clear();
            extend_from_rstring(name, key);
            if Qtrue::from_value(value).is_none() {
                let value = match RString::from_value(value) {
                    Some(value) => value,
                    None => value.funcall::<_, _, RString>("to_s", ())?,
                };
                name.push(b':');
                extend_from_rstring(name, value);
            }
            if let Some(feature) = self.0.feature(name) {
                matched.push(feature);
            }
            Ok(ForEach::Continue)
        })?;
        self.0.push_state_scores(matched, state_scores);
        Ok(())
    }

    /// Tags one sentence from its per-token feature Hashes and returns the label
    /// indices, their marginal probabilities, and the full marginals.
    fn predict(
        ruby: &Ruby,
        rb_self: &Self,
        features_seq: RArray,
        constrained: bool,
    ) -> Result<(Vec<usize>, Vec<f64>, RbCrfMarginals), Error> {
        let mut state_scores = Vec::with_capacity(features_seq.len() * rb_self.0.label_count());
        let mut name = Vec::with_capacity(64);
        let mut matched = Vec::with_capacity(64);
        for token_features in features_seq {
            rb_self.push_state_scores(
                ruby,
                token_features,
                &mut name,
                &mut matched,
                &mut state_scores,
            )?;
        }
        let Prediction {
            labels,
            confidences,
            marginals,
        } = rb_self
            .0
            .predict(&state_scores, constrained)
            .or_raise(ruby)?;
        Ok((labels, confidences, RbCrfMarginals(marginals)))
    }
}

pub(crate) fn init(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let model = native.define_class("CRFModel", ruby.class_object())?;
    model.undef_default_alloc_func();
    model.define_singleton_method("new", function!(RbCrfModel::new, 7))?;
    model.define_method("predict", method!(RbCrfModel::predict, 2))?;

    let marginals = native.define_class("CRFMarginals", ruby.class_object())?;
    marginals.undef_default_alloc_func();
    marginals.define_method("to_a", method!(RbCrfMarginals::to_a, 0))?;
    Ok(())
}
