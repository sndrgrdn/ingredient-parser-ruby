//! `FoundationFoods.best_match` in one call: the BM25, uSIF and fuzzy rankers and
//! their fusion, computed with the same operations, in the same order, as the
//! Ruby port.

mod float32;
mod numeric;
mod python_set;

use std::cmp::Ordering;

use rustc_hash::{FxHashMap, FxHashSet};
use thiserror::Error;

use crate::usif::{ScoredRows, UnitVector, UsifIndex};
use crate::{EMBEDDING_DIM, partial_order};
use float32::{Vector, expf, pairwise_sum, sdot};
use numeric::{fsum, libm_pow, py_round6, ruby_array_sum, ruby_max};
use python_set::{PythonSet, int_hash, str_hash};

/// The `p` of the rank-biased overlap between the BM25 and uSIF rankings.
const RBO_P: f64 = 0.95;
/// A fused score at or above which a close second match does not matter.
const CERTAIN_SCORE: f64 = 0.95;

/// The thresholds of `FoundationFoods` that decide which match to return.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MatchThresholds {
    /// `FoundationFoods::TOP_K`: how many matches each ranker keeps.
    pub top_k: usize,
    /// `FoundationFoods::BM25_USIF_AGREENMENT_THRESHOLD`: below this agreement
    /// the fuzzy ranker arbitrates.
    pub bm25_usif_agreement: f64,
    /// `FoundationFoods::TOP_PC_DIFF_THRESHOLD`: the largest relative gap
    /// between the two best fused scores that counts as a tie.
    pub top_pc_diff: f64,
    /// `FoundationFoods::SEMANTIC_SCORE_THRESHOLD`: the largest semantic
    /// distance of an accepted match.
    pub semantic_score: f64,
    /// `FoundationFoods::DATASET_PREFERENCE.size`: the most matches that may
    /// share the top fused score.
    pub dataset_preference_size: usize,
    /// `USIF::SCORE_ERROR_BOUND`: the error of an approximate uSIF score.
    pub score_error_bound: f64,
    /// `FuzzyEmbeddingMatcher::FLOOR_DISTANCE`: the smallest token distance.
    pub floor_distance: f32,
}

/// The BM25 contributions of one token to the FDC ingredients that contain it.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Bm25Posting {
    /// FDC rows that contain the token.
    pub rows: Vec<usize>,
    /// The token's BM25 contribution to the score of each row in `rows`.
    pub contributions: Vec<f64>,
}

/// Everything [`FoundationFoodMatcher::new`] needs: the embeddings, the FDC
/// ingredients in row order, the BM25 postings and the thresholds.
#[derive(Debug, Clone)]
pub struct MatcherParts {
    /// Each embedding token and its row in `vectors`.
    pub vocab: Vec<(String, usize)>,
    /// The 35-dimensional embedding vectors.
    pub vectors: Vec<Vec<f64>>,
    /// The FDC id of each FDC row.
    pub fdc_ids: Vec<i64>,
    /// The dataset preference of each FDC row; higher wins ties.
    pub fdc_ranks: Vec<i64>,
    /// The embedding tokens of each FDC row's description.
    pub fdc_embedding_tokens: Vec<Vec<String>>,
    /// The part of speech tag of each embedding token.
    pub fdc_embedding_pos_tags: Vec<Vec<String>>,
    /// The phrase weight of each embedding token.
    pub fdc_embedding_weights: Vec<Vec<f64>>,
    /// The BM25 posting of each token.
    pub bm25_postings: Vec<(String, Bm25Posting)>,
    /// The thresholds of the match decision.
    pub thresholds: MatchThresholds,
}

/// The prepared tokens of an ingredient name to match.
#[derive(Debug, Clone, Copy)]
pub struct MatchQuery<'a> {
    /// The prepared tokens, for BM25.
    pub tokens: &'a [String],
    /// The part of speech tag of each token.
    pub pos_tags: &'a [String],
    /// The normalised tokens found in the embeddings, for uSIF and fuzzy.
    pub embedding_tokens: &'a [String],
    /// The part of speech tag of each embedding token.
    pub embedding_pos_tags: &'a [String],
    /// Whether any token is in the embeddings.
    pub has_token_in_embeddings: bool,
}

/// The FDC row that best matches a query, and the confidence of the match.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BestMatch {
    /// The FDC row.
    pub row: usize,
    /// The fused score, or 1.0 when the rankers agree.
    pub confidence: f64,
}

/// Invalid matcher data or an invalid query.
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum MatcherError {
    /// An embedding vector does not have 35 elements.
    #[error("embeddings must be 35-dimensional")]
    EmbeddingDimension,
    /// A vocabulary token points at a vector that does not exist.
    #[error("vocabulary refers to a missing vector")]
    MissingVector,
    /// The per-row FDC arrays have different lengths.
    #[error("FDC arrays differ in length")]
    FdcLengthMismatch,
    /// An FDC embedding token is not in the vocabulary.
    #[error("FDC token {0:?} is not in the embeddings")]
    UnknownFdcToken(String),
    /// An FDC ingredient has no embedding tokens, or ragged token data.
    #[error("every FDC ingredient needs embedding tokens")]
    MissingEmbeddingTokens,
    /// A BM25 posting is ragged or refers to a row past the last FDC row.
    #[error("BM25 postings refer to missing FDC ingredients")]
    InvalidPostings,
    /// The query's tokens and tags have different lengths.
    #[error("tokens and POS tags differ in length")]
    QueryLengthMismatch,
    /// A query embedding token is not in the vocabulary.
    #[error("key not found: {0:?}")]
    UnknownToken(String),
    /// A ranked FDC id has no FDC row.
    #[error("key not found: {0}")]
    UnknownFdcId(i64),
    /// Fusion produced fewer than two matches to compare.
    #[error("fewer than two fused matches")]
    TooFewFusedMatches,
}

/// A row of the embedding vectors.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct EmbeddingRow(usize);

/// A row of the FDC ingredient table.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct FdcRow(usize);

/// An FDC id, the key the Ruby and Python code use for FDC ingredients.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct FdcId(i64);

#[derive(Debug, Clone, Copy)]
struct Match {
    row: FdcRow,
    score: f64,
}

/// An embedding token with its part of speech tag and phrase weight.
type WeightedToken<'a> = (EmbeddingRow, &'a str, f64);

/// The rankers of `FoundationFoods` over one embedding model and FDC table.
#[derive(Debug)]
pub struct FoundationFoodMatcher {
    vocab: FxHashMap<String, EmbeddingRow>,
    vectors: Vec<Vector>,
    vocab_hashes: Vec<i64>,
    usif_token_weights: Vec<f64>,
    usif_a: f64,
    usif: UsifIndex,
    fdc_ids: Vec<FdcId>,
    fdc_ranks: Vec<i64>,
    fdc_embedding_tokens: Vec<Vec<EmbeddingRow>>,
    row_by_fdc_id: FxHashMap<FdcId, FdcRow>,
    bm25_postings: FxHashMap<String, Bm25Posting>,
    thresholds: MatchThresholds,
}

impl FoundationFoodMatcher {
    /// Builds the matcher and the uSIF vector index of the FDC ingredients.
    ///
    /// # Errors
    ///
    /// Returns an error when the parts are inconsistent: a vector is not
    /// 35-dimensional, an index points past the end of what it indexes, the
    /// per-row arrays differ in length, or an FDC token is not in `vocab`.
    pub fn new(parts: MatcherParts) -> Result<Self, MatcherError> {
        let MatcherParts {
            vocab,
            vectors,
            fdc_ids,
            fdc_ranks,
            fdc_embedding_tokens,
            fdc_embedding_pos_tags,
            fdc_embedding_weights,
            bm25_postings,
            thresholds,
        } = parts;

        let vectors = vectors
            .iter()
            .map(|vector| {
                <&[f64; EMBEDDING_DIM]>::try_from(vector.as_slice())
                    .map(|vector| vector.map(|v| v as f32))
                    .map_err(|_| MatcherError::EmbeddingDimension)
            })
            .collect::<Result<Vec<Vector>, _>>()?;
        let vocab: FxHashMap<String, EmbeddingRow> = vocab
            .into_iter()
            .map(|(token, row)| (token, EmbeddingRow(row)))
            .collect();
        if vocab.values().any(|row| row.0 >= vectors.len()) {
            return Err(MatcherError::MissingVector);
        }

        let rows = fdc_ids.len();
        if fdc_ranks.len() != rows
            || fdc_embedding_tokens.len() != rows
            || fdc_embedding_pos_tags.len() != rows
            || fdc_embedding_weights.len() != rows
        {
            return Err(MatcherError::FdcLengthMismatch);
        }

        let mut vocab_hashes = vec![0; vectors.len()];
        for (token, row) in &vocab {
            vocab_hashes[row.0] = str_hash(token);
        }

        let fdc_embedding_tokens = fdc_embedding_tokens
            .iter()
            .map(|tokens| {
                tokens
                    .iter()
                    .map(|token| {
                        vocab
                            .get(token)
                            .copied()
                            .ok_or_else(|| MatcherError::UnknownFdcToken(token.clone()))
                    })
                    .collect::<Result<Vec<_>, _>>()
            })
            .collect::<Result<Vec<_>, _>>()?;
        let ragged = fdc_embedding_tokens
            .iter()
            .zip(&fdc_embedding_pos_tags)
            .zip(&fdc_embedding_weights)
            .any(|((tokens, pos_tags), weights)| {
                tokens.is_empty() || tokens.len() != pos_tags.len() || tokens.len() != weights.len()
            });
        if ragged {
            return Err(MatcherError::MissingEmbeddingTokens);
        }

        let invalid_posting = bm25_postings.iter().any(|(_, posting)| {
            posting.rows.len() != posting.contributions.len()
                || posting.rows.iter().any(|&row| row >= rows)
        });
        if invalid_posting {
            return Err(MatcherError::InvalidPostings);
        }

        let fdc_ids: Vec<FdcId> = fdc_ids.into_iter().map(FdcId).collect();
        let row_by_fdc_id = fdc_ids
            .iter()
            .enumerate()
            .map(|(row, &id)| (id, FdcRow(row)))
            .collect();

        let (usif_a, usif_token_weights) = usif_token_weights(&fdc_embedding_tokens, vectors.len());
        let mut matcher = Self {
            vocab,
            vectors,
            vocab_hashes,
            usif_token_weights,
            usif_a,
            usif: UsifIndex::default(),
            fdc_ids,
            fdc_ranks,
            fdc_embedding_tokens,
            row_by_fdc_id,
            bm25_postings: bm25_postings.into_iter().collect(),
            thresholds,
        };
        matcher.usif = matcher.usif_index(&fdc_embedding_pos_tags, &fdc_embedding_weights);
        Ok(matcher)
    }

    /// `FoundationFoods.best_match`: the best FDC row and its confidence, or
    /// `None` when no match is good enough.
    ///
    /// # Errors
    ///
    /// Returns an error when the query's tokens and tags differ in length, or
    /// when an embedding token of the query is not in the vocabulary.
    pub fn best_match(&self, query: &MatchQuery<'_>) -> Result<Option<BestMatch>, MatcherError> {
        if query.tokens.len() != query.pos_tags.len()
            || query.embedding_tokens.len() != query.embedding_pos_tags.len()
        {
            return Err(MatcherError::QueryLengthMismatch);
        }
        let thresholds = &self.thresholds;
        let bm25_matches = self.bm25_rank(query.tokens, query.pos_tags);

        if !query.has_token_in_embeddings {
            return Ok(bm25_matches.first().map(|m| BestMatch {
                row: m.row.0,
                confidence: 1.0,
            }));
        }

        let usif_matches = self.usif_rank(query.embedding_tokens, query.embedding_pos_tags);

        if let Some(row) = consistent_top_result(&bm25_matches, &usif_matches) {
            return Ok(Some(BestMatch {
                row: row.0,
                confidence: 1.0,
            }));
        }

        let mut fuzzy_matches = Vec::new();
        let agreement = self.estimate_bm25_usif_agreement(&bm25_matches, &usif_matches);
        if agreement < thresholds.bm25_usif_agreement {
            let ids = |matches: &[Match]| {
                PythonSet::from_entries(matches.iter().map(|m| {
                    let id = self.fdc_ids[m.row.0];
                    (id, int_hash(id.0))
                }))
            };
            let candidate_fdc_ids = PythonSet::union(&ids(&usif_matches), &ids(&bm25_matches));
            fuzzy_matches = self.fuzzy_rank(query.embedding_tokens, &candidate_fdc_ids)?;
        }

        let fused = self.fuse_results(&bm25_matches, &fuzzy_matches, &usif_matches);
        let (Some(&best), Some(second)) = (fused.first(), fused.get(1)) else {
            return Err(MatcherError::TooFewFusedMatches);
        };

        let top_pc_diff = percent_difference(best.score, second.score);
        if best.score < CERTAIN_SCORE && top_pc_diff > 0.0 && top_pc_diff <= thresholds.top_pc_diff
        {
            return Ok(None);
        }

        if top_pc_diff == 0.0 {
            let with_top_score = fused.iter().filter(|m| m.score == best.score).count();
            if with_top_score > thresholds.dataset_preference_size {
                return Ok(None);
            }
        }

        let best_id = self.fdc_ids[best.row.0];
        let semantic_score = |matches: &[Match]| {
            matches
                .iter()
                .find(|m| self.fdc_ids[m.row.0] == best_id)
                .map_or(1.0, |m| m.score)
        };
        let usif_score = semantic_score(&usif_matches);
        let fuzzy_score = semantic_score(&fuzzy_matches);
        let best_semantic_score = if fuzzy_score < usif_score {
            fuzzy_score
        } else {
            usif_score
        };
        if best_semantic_score > thresholds.semantic_score {
            return Ok(None);
        }

        Ok(Some(BestMatch {
            row: best.row.0,
            confidence: best.score,
        }))
    }

    /// Python uSIF's unique unit vectors of the FDC ingredients, as
    /// `USIF#build_vector_index` builds them.
    fn usif_index(&self, pos_tags: &[Vec<String>], weights: &[Vec<f64>]) -> UsifIndex {
        let mut unique_index: FxHashMap<[u32; EMBEDDING_DIM], usize> = FxHashMap::default();
        let mut unique_vectors: Vec<UnitVector> = Vec::new();
        let mut row_to_unique = Vec::with_capacity(self.fdc_embedding_tokens.len());
        for ((tokens, pos_tags), weights) in
            self.fdc_embedding_tokens.iter().zip(pos_tags).zip(weights)
        {
            let embedding_tokens: Vec<WeightedToken<'_>> = tokens
                .iter()
                .zip(pos_tags)
                .zip(weights)
                .map(|((&row, pos_tag), &weight)| (row, pos_tag.as_str(), weight))
                .collect();
            let vector = self.usif_embed(&embedding_tokens);
            let norm = pairwise_sum(&vector.map(|v| v * v)).sqrt();
            let divisor = if norm > 0.0 { norm } else { 1.0 };
            let unit = vector.map(|v| v / divisor);
            let next = unique_vectors.len();
            let unique = if unit.iter().any(|v| v.is_nan()) {
                unique_vectors.push(unit);
                next
            } else {
                *unique_index
                    .entry(unit.map(|v| (v + 0.0).to_bits()))
                    .or_insert_with(|| {
                        unique_vectors.push(unit);
                        next
                    })
            };
            row_to_unique.push(unique);
        }
        UsifIndex::from_unique(unique_vectors, row_to_unique)
    }

    fn bm25_rank(&self, tokens: &[String], pos_tags: &[String]) -> Vec<Match> {
        let rows = self.fdc_ids.len();
        let mut scores = vec![0.0f64; rows];
        let mut shares_noun = vec![false; rows];
        for (token, pos_tag) in tokens.iter().zip(pos_tags) {
            let Some(posting) = self.bm25_postings.get(token) else {
                continue;
            };
            // Each row's score adds the tokens' contributions in token order.
            for (&row, &contribution) in posting.rows.iter().zip(&posting.contributions) {
                scores[row] += contribution;
            }
            if pos_tag.starts_with('N') {
                for &row in &posting.rows {
                    shares_noun[row] = true;
                }
            }
        }

        let candidates: Vec<usize> = (0..rows).filter(|&row| shares_noun[row]).collect();
        let candidate_scores: Vec<f64> = candidates.iter().map(|&row| scores[row]).collect();
        let top_k = self.thresholds.top_k;
        let mut order = top_k_indices(&candidate_scores, top_k, true);
        order.truncate(top_k);
        order
            .into_iter()
            .map(|i| Match {
                row: FdcRow(candidates[i]),
                score: candidate_scores[i],
            })
            .collect()
    }

    fn usif_weight(&self, row: EmbeddingRow, pos_tag: &str) -> f64 {
        let weight = self.usif_token_weights[row.0];
        if pos_tag.starts_with("NN") {
            1.2 * weight
        } else if pos_tag.starts_with("JJ") {
            1.05 * weight
        } else if pos_tag.starts_with("VB") {
            0.7 * weight
        } else {
            weight
        }
    }

    fn usif_rank(&self, tokens: &[String], pos_tags: &[String]) -> Vec<Match> {
        let in_vocab: Vec<WeightedToken<'_>> = tokens
            .iter()
            .zip(pos_tags)
            .filter_map(|(token, pos_tag)| {
                self.vocab
                    .get(token)
                    .map(|&row| (row, pos_tag.as_str(), 1.0))
            })
            .collect();

        let MatchThresholds {
            top_k,
            score_error_bound,
            ..
        } = self.thresholds;
        let scored = if in_vocab.is_empty() {
            let squares = [self.usif_a * self.usif_a; EMBEDDING_DIM];
            let norm = ruby_array_sum(&squares).sqrt();
            if norm > 0.0 {
                let unit = [self.usif_a / norm; EMBEDDING_DIM];
                self.usif
                    .scores_near_top_k_of(&unit, top_k, score_error_bound)
            } else {
                self.all_rows_unscored()
            }
        } else {
            let vector = self.usif_embed(&in_vocab);
            let norm = sdot(&vector, &vector).sqrt();
            if norm > 0.0 {
                let unit = vector.map(|v| f64::from(v / norm));
                self.usif
                    .scores_near_top_k_of(&unit, top_k, score_error_bound)
            } else {
                self.all_rows_unscored()
            }
        };

        top_k_indices(&scored.scores, top_k, false)
            .into_iter()
            .map(|i| Match {
                row: FdcRow(scored.rows[i]),
                score: scored.scores[i],
            })
            .collect()
    }

    fn all_rows_unscored(&self) -> ScoredRows {
        let rows = self.fdc_ids.len();
        ScoredRows {
            rows: (0..rows).collect(),
            scores: vec![1.0; rows],
        }
    }

    fn usif_embed(&self, tokens: &[WeightedToken<'_>]) -> Vector {
        // NumPy sums the token rows one after another, starting from the first.
        let mut norms = [0f32; EMBEDDING_DIM];
        for (t, &(row, _, _)) in tokens.iter().enumerate() {
            let vector = &self.vectors[row.0];
            for (norm, &v) in norms.iter_mut().zip(vector) {
                let square = v * v;
                *norm = if t == 0 { square } else { *norm + square };
            }
        }
        let inverse_norms = norms.map(|norm| 1.0 / norm.sqrt());

        let mut sums = [0f32; EMBEDDING_DIM];
        for (t, &(row, pos_tag, phrase_weight)) in tokens.iter().enumerate() {
            let scalar = (phrase_weight * self.usif_weight(row, pos_tag)) as f32;
            let vector = &self.vectors[row.0];
            for ((sum, &v), &inverse) in sums.iter_mut().zip(vector).zip(&inverse_norms) {
                let weighted = scalar * (v * inverse);
                *sum = if t == 0 { weighted } else { *sum + weighted };
            }
        }
        let count = tokens.len() as f64;
        sums.map(|sum| (f64::from(sum) / count) as f32)
    }

    fn fuzzy_rank(&self, tokens: &[String], fdc_ids: &[FdcId]) -> Result<Vec<Match>, MatcherError> {
        let ingredient = tokens
            .iter()
            .map(|token| {
                self.vocab
                    .get(token)
                    .copied()
                    .ok_or_else(|| MatcherError::UnknownToken(token.clone()))
            })
            .collect::<Result<Vec<_>, _>>()?;
        let mut scored = fdc_ids
            .iter()
            .map(|id| {
                let row = *self
                    .row_by_fdc_id
                    .get(id)
                    .ok_or(MatcherError::UnknownFdcId(id.0))?;
                Ok(Match {
                    row,
                    score: self
                        .fuzzy_document_distance(&ingredient, &self.fdc_embedding_tokens[row.0]),
                })
            })
            .collect::<Result<Vec<_>, MatcherError>>()?;
        scored.sort_by(|a, b| partial_order(a.score, b.score));
        Ok(scored)
    }

    fn fuzzy_document_distance(&self, ingredient: &[EmbeddingRow], fdc: &[EmbeddingRow]) -> f64 {
        let floor_distance = self.thresholds.floor_distance;
        let similarities: Vec<Vec<f32>> = ingredient
            .iter()
            .map(|&i| {
                fdc.iter()
                    .map(|&j| similarity(&self.vectors[i.0], &self.vectors[j.0], floor_distance))
                    .collect()
            })
            .collect();
        let best_fdc_for_ingred: Vec<f32> = similarities
            .iter()
            .map(|row| ruby_max(row.iter().copied()))
            .collect();
        let best_ingred_for_fdc: Vec<f32> = (0..fdc.len())
            .map(|j| ruby_max(similarities.iter().map(|row| row[j])))
            .collect();

        let one = Membership::python(1.0);
        let zero = Membership::python(0.0);
        let (mut union_membership, mut ingred_membership, mut fdc_membership) = (zero, zero, zero);

        let set = |rows: &[EmbeddingRow]| {
            PythonSet::from_entries(rows.iter().map(|&row| (row, self.vocab_hashes[row.0])))
        };
        for token in PythonSet::union(&set(ingredient), &set(fdc)) {
            let in_ingredient = ingredient.iter().position(|&t| t == token);
            let in_fdc = fdc.iter().position(|&t| t == token);
            let (token_ingred_score, token_fdc_score) = match (in_ingredient, in_fdc) {
                (Some(_), Some(_)) => (one, one),
                (Some(i), None) => (one, Membership::float32(best_fdc_for_ingred[i])),
                (None, Some(j)) => (Membership::float32(best_ingred_for_fdc[j]), one),
                (None, None) => (zero, zero),
            };
            union_membership = union_membership.add(token_ingred_score.mul(token_fdc_score));
            ingred_membership = ingred_membership.add(token_ingred_score);
            fdc_membership = fdc_membership.add(token_fdc_score);
        }

        let denominator = ingred_membership.add(fdc_membership).sub(union_membership);
        if denominator.value > 0.0 {
            one.sub(union_membership.div(denominator)).value
        } else {
            1.0
        }
    }

    fn estimate_bm25_usif_agreement(&self, bm25_matches: &[Match], usif_matches: &[Match]) -> f64 {
        let top_k = self.thresholds.top_k;
        let ids = |matches: &[Match]| -> Vec<FdcId> {
            matches
                .iter()
                .take(top_k)
                .map(|m| self.fdc_ids[m.row.0])
                .collect()
        };
        let bm25_ids = ids(bm25_matches);
        let usif_ids = ids(usif_matches);

        let mut bm25_set = FxHashSet::default();
        let mut usif_set = FxHashSet::default();
        let mut rbo_sum = 0.0;
        for (depth, &bm25_id) in (1..).zip(&bm25_ids) {
            bm25_set.insert(bm25_id);
            if let Some(&id) = usif_ids.get(depth - 1) {
                usif_set.insert(id);
            }
            let overlap = bm25_set.intersection(&usif_set).count();
            let agreement = overlap as f64 / depth as f64;
            rbo_sum += agreement * libm_pow(RBO_P, depth as f64);
        }
        (1.0 - RBO_P) * rbo_sum
    }

    fn fuse_results(
        &self,
        bm25_matches: &[Match],
        fuzzy_matches: &[Match],
        usif_matches: &[Match],
    ) -> Vec<Match> {
        let top_k = self.thresholds.top_k;
        let bm25_matches = &bm25_matches[..bm25_matches.len().min(top_k)];
        let usif_matches = &usif_matches[..usif_matches.len().min(top_k)];
        let fuzzy_matches = &fuzzy_matches[..fuzzy_matches.len().min(top_k)];

        let normalized = |matches: &[Match]| {
            normalize_scores(&matches.iter().map(|m| m.score).collect::<Vec<_>>())
        };
        let bm25_normalized = normalized(bm25_matches);
        let usif_normalized = normalized(usif_matches);
        let fuzzy_normalized = normalized(fuzzy_matches);

        let mut bm25_conf = estimate_ranker_confidence(&bm25_normalized);
        let mut fuzzy_conf = estimate_ranker_confidence(&fuzzy_normalized);
        let mut usif_conf = estimate_ranker_confidence(&usif_normalized);
        let total_conf = bm25_conf + usif_conf + fuzzy_conf;
        bm25_conf = bm25_conf / total_conf * 3.0;
        fuzzy_conf = fuzzy_conf / total_conf * 3.0;
        usif_conf = usif_conf / total_conf * 3.0;

        let by_id = |matches: &[Match], normalized: &[f64]| -> FxHashMap<FdcId, f64> {
            matches
                .iter()
                .zip(normalized)
                .map(|(m, &score)| (self.fdc_ids[m.row.0], score))
                .collect()
        };
        let usif_by_id = by_id(usif_matches, &usif_normalized);
        let bm25_by_id = by_id(bm25_matches, &bm25_normalized);
        let fuzzy_by_id = by_id(fuzzy_matches, &fuzzy_normalized);

        let mut seen = FxHashSet::default();
        let entries: Vec<FdcRow> = bm25_matches
            .iter()
            .chain(usif_matches)
            .filter(|m| seen.insert(self.fdc_ids[m.row.0]))
            .map(|m| m.row)
            .collect();

        let mut scored: Vec<(f64, i64, usize, FdcRow)> = entries
            .iter()
            .enumerate()
            .map(|(idx, &row)| {
                let id = self.fdc_ids[row.0];
                let mut fused_score = bm25_conf * bm25_by_id.get(&id).copied().unwrap_or(0.0)
                    + usif_conf * (1.0 - usif_by_id.get(&id).copied().unwrap_or(1.0));
                if fuzzy_conf > 0.0 {
                    fused_score +=
                        fuzzy_conf * (1.0 - fuzzy_by_id.get(&id).copied().unwrap_or(1.0));
                }
                (
                    py_round6(fused_score / 3.0),
                    self.fdc_ranks[row.0],
                    idx,
                    row,
                )
            })
            .collect();

        scored.sort_by(|a, b| {
            partial_order(b.0, a.0)
                .then(b.1.cmp(&a.1))
                .then(a.2.cmp(&b.2))
        });
        scored
            .into_iter()
            .map(|(score, _, _, row)| Match { row, score })
            .collect()
    }
}

/// Python uSIF's `a` factor and each vocabulary row's `a / (0.5 * a + p(token))`,
/// from the token frequencies of the FDC embedding tokens.
fn usif_token_weights(
    fdc_embedding_tokens: &[Vec<EmbeddingRow>],
    vocab_rows: usize,
) -> (f64, Vec<f64>) {
    let mut token_counts = vec![0usize; vocab_rows];
    for row in fdc_embedding_tokens.iter().flatten() {
        token_counts[row.0] += 1;
    }
    let total: usize = token_counts.iter().sum();
    let token_prob: Vec<Option<f64>> = token_counts
        .iter()
        .map(|&count| (count > 0).then(|| count as f64 / total as f64))
        .collect();
    let min_prob = token_prob
        .iter()
        .flatten()
        .copied()
        .reduce(|min, p| if p < min { p } else { min })
        .unwrap_or(f64::NAN);

    let average_sentence_length = (total as f64 / fdc_embedding_tokens.len() as f64) as i64;
    let vocab_size = token_prob.iter().flatten().count() as f64;
    let threshold = 1.0 - libm_pow(1.0 - 1.0 / vocab_size, average_sentence_length as f64);
    let alpha = token_prob
        .iter()
        .flatten()
        .filter(|&&p| p > threshold)
        .count() as f64
        / vocab_size;
    let z = 0.5 * vocab_size;
    let a = (1.0 - alpha) / (alpha * z);

    let weights = token_prob
        .iter()
        .map(|p| a / (0.5 * a + p.unwrap_or(min_prob)))
        .collect();
    (a, weights)
}

/// A NumPy value in the fuzzy membership sums: a Python float, or a float32 once
/// a float32 similarity has entered the sum.
#[derive(Debug, Clone, Copy)]
struct Membership {
    value: f64,
    float32: bool,
}

impl Membership {
    fn python(value: f64) -> Self {
        Self {
            value,
            float32: false,
        }
    }

    fn float32(value: f32) -> Self {
        Self {
            value: f64::from(value),
            float32: true,
        }
    }

    fn combine(self, other: Self, result: f64) -> Self {
        let float32 = self.float32 || other.float32;
        Self {
            value: if float32 {
                f64::from(result as f32)
            } else {
                result
            },
            float32,
        }
    }

    fn add(self, other: Self) -> Self {
        self.combine(other, self.value + other.value)
    }

    fn sub(self, other: Self) -> Self {
        self.combine(other, self.value - other.value)
    }

    fn mul(self, other: Self) -> Self {
        self.combine(other, self.value * other.value)
    }

    fn div(self, other: Self) -> Self {
        self.combine(other, self.value / other.value)
    }
}

fn similarity(a: &Vector, b: &Vector, floor_distance: f32) -> f32 {
    let mut squares = [0f32; EMBEDDING_DIM];
    for (square, (&x, &y)) in squares.iter_mut().zip(a.iter().zip(b)) {
        let diff = x - y;
        *square = diff * diff;
    }
    let mut distance = pairwise_sum(&squares).sqrt();
    if distance < floor_distance {
        distance = floor_distance;
    }
    let exponential = expf(-1.0 / distance);
    1.0 / (1.0 + exponential)
}

/// Indices of the `top_k` best values, best first, ties in index order; every
/// value equal to the `top_k`th is kept.
fn top_k_indices(values: &[f64], top_k: usize, bigger_is_better: bool) -> Vec<usize> {
    let k = top_k.min(values.len());
    if k == 0 {
        return Vec::new();
    }
    let keyed: Vec<f64> = if bigger_is_better {
        values.iter().map(|v| -v).collect()
    } else {
        values.to_vec()
    };
    let mut sorted = keyed.clone();
    sorted.select_nth_unstable_by(k - 1, |a, b| partial_order(*a, *b));
    let cutoff = sorted[k - 1];
    let mut indices: Vec<usize> = (0..keyed.len()).filter(|&i| keyed[i] <= cutoff).collect();
    indices.sort_by(|&i, &j| partial_order(keyed[i], keyed[j]).then(i.cmp(&j)));
    indices
}

fn consistent_top_result(bm25_matches: &[Match], usif_matches: &[Match]) -> Option<FdcRow> {
    let (Some(bm25_best), Some(usif_best)) = (bm25_matches.first(), usif_matches.first()) else {
        return None;
    };
    let mut best = FxHashSet::default();
    for (matches, top) in [(bm25_matches, bm25_best), (usif_matches, usif_best)] {
        best.insert(top.row);
        for m in &matches[1..] {
            if !matches!(
                (m.score - top.score).abs().partial_cmp(&1e-12),
                Some(Ordering::Less | Ordering::Equal)
            ) {
                break;
            }
            best.insert(m.row);
        }
    }
    if best.len() == 1 {
        best.into_iter().next()
    } else {
        None
    }
}

fn percent_difference(score1: f64, score2: f64) -> f64 {
    if score1 == score2 {
        return 0.0;
    }
    let (max, min) = if score2 > score1 {
        (score2, score1)
    } else {
        (score1, score2)
    };
    (max - min) / max
}

fn normalize_scores(scores: &[f64]) -> Vec<f64> {
    let Some(&first) = scores.first() else {
        return Vec::new();
    };
    let min = scores
        .iter()
        .copied()
        .fold(first, |m, s| if s < m { s } else { m });
    let max = scores
        .iter()
        .copied()
        .fold(first, |m, s| if s > m { s } else { m });
    if min == max {
        return vec![0.5; scores.len()];
    }
    let range = max - min;
    if range >= 1e-9 {
        return scores.iter().map(|s| (s - min) / range).collect();
    }
    scores
        .iter()
        .map(|s| {
            let clipped = if (s - min) / range > 0.0 {
                (s - min) / range
            } else {
                0.0
            };
            if clipped < 1.0 { clipped } else { 1.0 }
        })
        .collect()
}

fn estimate_ranker_confidence(scores: &[f64]) -> f64 {
    let n = scores.len();
    if n < 2 {
        return 0.0;
    }
    let mut sorted = scores.to_vec();
    sorted.sort_by(|a, b| partial_order(*b, *a));
    let max_score = sorted[0];
    let second_max = sorted
        .iter()
        .copied()
        .find(|&s| s != max_score)
        .unwrap_or(0.0);
    let relative_gap = (max_score - second_max) / max_score;

    let mut distribution_factor = 1.0;
    if n > 2 {
        let remaining = &sorted[1..];
        let count = (n - 1) as f64;
        let remaining_mean = fsum(remaining) / count;
        if remaining_mean > 0.0 {
            let deviations: Vec<f64> = remaining
                .iter()
                .map(|x| libm_pow(x - remaining_mean, 2.0))
                .collect();
            let remaining_std = (fsum(&deviations) / count).sqrt();
            let cv = remaining_std / remaining_mean;
            distribution_factor = 1.0 / (1.0 + cv);
        }
    }
    0.7 * relative_gap + 0.3 * distribution_factor
}

#[cfg(test)]
mod tests {
    use super::*;

    fn strings(values: &[&str]) -> Vec<String> {
        values.iter().map(|&value| value.to_owned()).collect()
    }

    fn parts() -> MatcherParts {
        let salt = vec![1.0; EMBEDDING_DIM];
        let pepper = (0..EMBEDDING_DIM)
            .map(|j| if j % 2 == 0 { 1.0 } else { -1.0 })
            .collect();
        let black = (0..EMBEDDING_DIM)
            .map(|j| if j % 2 == 0 { 0.5 } else { 2.0 })
            .collect();
        let rows = [&["salt"][..], &["black", "pepper"], &["salt", "pepper"]];
        MatcherParts {
            vocab: vec![
                ("salt".to_owned(), 0),
                ("pepper".to_owned(), 1),
                ("black".to_owned(), 2),
            ],
            vectors: vec![salt, pepper, black],
            fdc_ids: vec![100, 200, 300],
            fdc_ranks: vec![0, 1, 2],
            fdc_embedding_tokens: rows.iter().map(|row| strings(row)).collect(),
            fdc_embedding_pos_tags: rows
                .iter()
                .map(|row| vec!["NN".to_owned(); row.len()])
                .collect(),
            fdc_embedding_weights: rows.iter().map(|row| vec![1.0; row.len()]).collect(),
            bm25_postings: vec![
                ("salt".to_owned(), posting(&[0, 2], &[1.0, 0.5])),
                ("pepper".to_owned(), posting(&[1, 2], &[1.0, 0.5])),
                ("black".to_owned(), posting(&[1], &[1.0])),
            ],
            thresholds: MatchThresholds {
                top_k: 50,
                bm25_usif_agreement: 0.25,
                top_pc_diff: 0.01,
                semantic_score: 0.275,
                dataset_preference_size: 3,
                score_error_bound: 1e-5,
                floor_distance: 1e-30,
            },
        }
    }

    fn posting(rows: &[usize], contributions: &[f64]) -> Bm25Posting {
        Bm25Posting {
            rows: rows.to_vec(),
            contributions: contributions.to_vec(),
        }
    }

    fn best_match(
        matcher: &FoundationFoodMatcher,
        tokens: &[&str],
        pos_tags: &[&str],
        has_token_in_embeddings: bool,
    ) -> Result<Option<BestMatch>, MatcherError> {
        let (tokens, pos_tags) = (strings(tokens), strings(pos_tags));
        matcher.best_match(&MatchQuery {
            tokens: &tokens,
            pos_tags: &pos_tags,
            embedding_tokens: &tokens,
            embedding_pos_tags: &pos_tags,
            has_token_in_embeddings,
        })
    }

    #[test]
    fn rejects_inconsistent_parts() {
        let error = |edit: fn(&mut MatcherParts)| {
            let mut parts = parts();
            edit(&mut parts);
            FoundationFoodMatcher::new(parts).err()
        };
        assert_eq!(
            error(|p| {
                p.vectors[1].pop();
            }),
            Some(MatcherError::EmbeddingDimension)
        );
        assert_eq!(
            error(|p| p.vocab[0].1 = 3),
            Some(MatcherError::MissingVector)
        );
        assert_eq!(
            error(|p| p.fdc_ranks.truncate(2)),
            Some(MatcherError::FdcLengthMismatch)
        );
        assert_eq!(
            error(|p| p.fdc_embedding_tokens[0][0] = "garlic".to_owned()),
            Some(MatcherError::UnknownFdcToken("garlic".to_owned()))
        );
        assert_eq!(
            error(|p| p.fdc_embedding_weights[1].clear()),
            Some(MatcherError::MissingEmbeddingTokens)
        );
        assert_eq!(
            error(|p| p.bm25_postings[2].1.rows[0] = 3),
            Some(MatcherError::InvalidPostings)
        );
    }

    #[test]
    fn returns_the_row_both_rankers_put_first() {
        let matcher = FoundationFoodMatcher::new(parts()).unwrap();
        let salt = Some(BestMatch {
            row: 0,
            confidence: 1.0,
        });
        assert_eq!(best_match(&matcher, &["salt"], &["NN"], true), Ok(salt));
        assert_eq!(best_match(&matcher, &["salt"], &["NN"], false), Ok(salt));
        assert_eq!(best_match(&matcher, &["salt"], &["JJ"], false), Ok(None));
        assert_eq!(
            best_match(&matcher, &["salt"], &[], true),
            Err(MatcherError::QueryLengthMismatch)
        );
    }

    #[test]
    fn keeps_ties_with_the_top_kth() {
        let values = [0.5, 0.1, 0.5, 0.2, 0.9];
        assert_eq!(top_k_indices(&values, 3, false), [1, 3, 0, 2]);
        assert_eq!(top_k_indices(&values, 2, true), [4, 0, 2]);
        assert_eq!(top_k_indices(&values, 0, true), []);
    }

    #[test]
    fn normalises_scores_like_the_ruby_port() {
        assert_eq!(normalize_scores(&[]), []);
        assert_eq!(normalize_scores(&[2.0, 2.0]), [0.5, 0.5]);
        assert_eq!(normalize_scores(&[1.0, 3.0, 2.0]), [0.0, 1.0, 0.5]);
        assert_eq!(percent_difference(0.5, 1.0), 0.5);
        assert_eq!(percent_difference(1.0, 1.0), 0.0);
        assert_eq!(estimate_ranker_confidence(&[1.0]), 0.0);
        assert_eq!(estimate_ranker_confidence(&[1.0, 0.0]), 1.0);
    }
}
