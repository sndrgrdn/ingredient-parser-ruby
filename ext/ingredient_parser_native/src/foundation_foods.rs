//! `Native::FoundationFoodMatcher`: `FoundationFoods.best_match` in one call.

use magnus::{Error, RHash, RModule, Ruby, TryConvert, function, method, prelude::*};

use ingredient_parser_core::foundation_foods::{
    BestMatch, Bm25Posting, FoundationFoodMatcher, MatchQuery, MatchThresholds, MatcherParts,
};

use crate::error::OrRaise;

#[magnus::wrap(
    class = "IngredientParser::Native::FoundationFoodMatcher",
    free_immediately,
    size
)]
struct RbFoundationFoodMatcher(FoundationFoodMatcher);

/// The value of the Symbol key `key`; raises `KeyError` when it is missing.
fn fetch<T: TryConvert>(ruby: &Ruby, hash: RHash, key: &str) -> Result<T, Error> {
    hash.fetch(ruby.to_symbol(key))
}

fn thresholds(ruby: &Ruby, hash: RHash) -> Result<MatchThresholds, Error> {
    Ok(MatchThresholds {
        top_k: fetch(ruby, hash, "top_k")?,
        bm25_usif_agreement: fetch(ruby, hash, "bm25_usif_agreement")?,
        top_pc_diff: fetch(ruby, hash, "top_pc_diff")?,
        semantic_score: fetch(ruby, hash, "semantic_score")?,
        dataset_preference_size: fetch(ruby, hash, "dataset_preference_size")?,
        score_error_bound: fetch(ruby, hash, "score_error_bound")?,
        floor_distance: fetch::<f64>(ruby, hash, "floor_distance")? as f32,
    })
}

impl RbFoundationFoodMatcher {
    #[expect(
        clippy::too_many_arguments,
        reason = "mirrors FoundationFoodMatcher.new, which FoundationFoods calls positionally"
    )]
    fn new(
        ruby: &Ruby,
        vocab: RHash,
        vectors: Vec<Vec<f64>>,
        fdc_ids: Vec<i64>,
        fdc_ranks: Vec<i64>,
        fdc_embedding_tokens: Vec<Vec<String>>,
        fdc_embedding_pos_tags: Vec<Vec<String>>,
        fdc_embedding_weights: Vec<Vec<f64>>,
        bm25_postings: RHash,
        thresholds_hash: RHash,
    ) -> Result<Self, Error> {
        let parts = MatcherParts {
            vocab: vocab.to_vec()?,
            vectors,
            fdc_ids,
            fdc_ranks,
            fdc_embedding_tokens,
            fdc_embedding_pos_tags,
            fdc_embedding_weights,
            bm25_postings: bm25_postings
                .to_vec::<String, (Vec<usize>, Vec<f64>)>()?
                .into_iter()
                .map(|(token, (rows, contributions))| {
                    (
                        token,
                        Bm25Posting {
                            rows,
                            contributions,
                        },
                    )
                })
                .collect(),
            thresholds: thresholds(ruby, thresholds_hash)?,
        };
        FoundationFoodMatcher::new(parts).or_raise(ruby).map(Self)
    }

    /// The FDC row and confidence of the best match, or nil.
    fn best_match(
        ruby: &Ruby,
        rb_self: &Self,
        tokens: Vec<String>,
        pos_tags: Vec<String>,
        embedding_tokens: Vec<String>,
        embedding_pos_tags: Vec<String>,
        has_token_in_embeddings: bool,
    ) -> Result<Option<(usize, f64)>, Error> {
        let query = MatchQuery {
            tokens: &tokens,
            pos_tags: &pos_tags,
            embedding_tokens: &embedding_tokens,
            embedding_pos_tags: &embedding_pos_tags,
            has_token_in_embeddings,
        };
        let best = rb_self.0.best_match(&query).or_raise(ruby)?;
        Ok(best.map(|BestMatch { row, confidence }| (row, confidence)))
    }
}

pub(crate) fn init(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("FoundationFoodMatcher", ruby.class_object())?;
    class.define_singleton_method("new", function!(RbFoundationFoodMatcher::new, 9))?;
    class.define_method(
        "best_match",
        method!(RbFoundationFoodMatcher::best_match, 5),
    )?;
    Ok(())
}
