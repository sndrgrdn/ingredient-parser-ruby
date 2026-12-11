//! The quantised linear-chain CRF of `ViterbiInference`: emission scores,
//! constrained Viterbi decoding and forward-backward marginals.

use std::f64::consts::LN_2;

use rustc_hash::FxHashMap;
use thiserror::Error;

/// Separates the feature or previous label from the label in a weight key.
const LABEL_SEPARATOR: char = '\u{1f}';

/// The labels that the name constraints of the decoder refer to.
const NAME_LABELS: [&str; 5] = [
    "B_NAME_TOK",
    "I_NAME_TOK",
    "NAME_SEP",
    "NAME_MOD",
    "NAME_VAR",
];

/// Invalid CRF weights or input to a prediction.
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum CrfError {
    /// A label or feature index is negative or not below the number of labels
    /// or features.
    #[error("{kind} index {index} is out of range")]
    IndexOutOfRange {
        /// `"label"` or `"feature"`.
        kind: &'static str,
        /// The index.
        index: i64,
    },
    /// A weight key has no label after its separator.
    #[error("weight key {0:?} has no label")]
    MissingLabel(String),
    /// A weight key names a label the model does not have.
    #[error("unknown label {0:?}")]
    UnknownLabel(String),
    /// A state weight names a feature the model does not have.
    #[error("unknown feature {0:?}")]
    UnknownFeature(String),
    /// The allowed previous labels are not one list of label indices per label.
    #[error("allowed_prev must hold label indices per label")]
    InvalidAllowedPrev,
    /// The model has no labels to predict.
    #[error("model has no labels")]
    NoLabels,
    /// The sentence has no tokens.
    #[error("cannot predict an empty sequence")]
    EmptySequence,
    /// The state scores are not a whole number of rows of one score per label.
    #[error("state scores must hold one score per label for each token")]
    RaggedStateScores,
    /// A constrained prediction on a model without transition constraints.
    #[error("model was built without transition constraints")]
    Unconstrained,
}

/// Everything [`CrfModel::new`] needs, as the model file stores it.
#[derive(Debug, Clone, Default)]
pub struct CrfModelParts {
    /// Each label and its index.
    pub labels: Vec<(String, i64)>,
    /// Each feature string and its index, in the model's attribute order.
    pub attributes: Vec<(String, i64)>,
    /// `"feature\u{1f}label"` and its quantised emission weight.
    pub state_features: Vec<(String, i64)>,
    /// `"previous\u{1f}label"` and its quantised transition weight.
    pub transitions: Vec<(String, i64)>,
    /// The scale of the affine quantisation.
    pub scale_factor: f64,
    /// The zero point of the affine quantisation.
    pub zero_offset: f64,
    /// For each label, the labels allowed before it; `None` builds a model
    /// without transition constraints.
    pub allowed_prev: Option<Vec<Vec<usize>>>,
}

/// A feature of the model with at least one non-zero emission weight.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Feature {
    ordinal: u32,
    start: u32,
    end: u32,
}

struct Constraints {
    allowed_prev: Vec<Vec<usize>>,
    b_name: usize,
    i_name: usize,
    name_sep: usize,
    name_mod: usize,
    name_var: usize,
}

/// The labels of a sentence, their probabilities and the full marginals.
#[derive(Debug, Clone, PartialEq)]
pub struct Prediction {
    /// The index of the best label of each token.
    pub labels: Vec<usize>,
    /// The marginal probability of each token's label.
    pub confidences: Vec<f64>,
    /// The marginal probability of every label of every token.
    pub marginals: Marginals,
}

/// The marginal probabilities of a sentence: one row per token, one column per
/// label.
#[derive(Debug, Clone, PartialEq)]
pub struct Marginals {
    labels: usize,
    values: Vec<f64>,
}

impl Marginals {
    /// The rows of marginal probabilities, one per token.
    pub fn rows(&self) -> impl Iterator<Item = &[f64]> {
        self.values.chunks_exact(self.labels)
    }
}

/// A CRF with quantised integer weights, in the layout the decoder reads.
pub struct CrfModel {
    labels: usize,
    features: FxHashMap<Box<[u8]>, Feature>,
    emissions: Vec<(u32, i64)>,
    transition: Vec<f64>,
    dq_transition: Vec<f32>,
    zero_offset: f32,
    scale: f32,
    constraints: Option<Constraints>,
}

impl std::fmt::Debug for CrfModel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("CrfModel")
            .field("labels", &self.labels)
            .field("features", &self.features.len())
            .finish_non_exhaustive()
    }
}

impl CrfModel {
    /// Builds a model from the weights of its model file.
    ///
    /// # Errors
    ///
    /// Returns an error when an index is out of range, a weight key is
    /// malformed or names an unknown label or feature, or `allowed_prev` does
    /// not hold one list of label indices per label.
    pub fn new(parts: CrfModelParts) -> Result<Self, CrfError> {
        let CrfModelParts {
            labels,
            attributes,
            state_features,
            transitions,
            scale_factor,
            zero_offset,
            allowed_prev,
        } = parts;
        let n = labels.len();
        let label_to_idx: FxHashMap<String, usize> = labels
            .into_iter()
            .map(|(label, index)| Ok((label, index_in(index, n, "label")?)))
            .collect::<Result<_, CrfError>>()?;
        let label_idx = |label: &str| {
            label_to_idx
                .get(label)
                .copied()
                .ok_or_else(|| CrfError::UnknownLabel(label.to_owned()))
        };

        let n_features = attributes.len();
        let attributes: Vec<(String, usize)> = attributes
            .into_iter()
            .map(|(feature, index)| Ok((feature, index_in(index, n_features, "feature")?)))
            .collect::<Result<_, CrfError>>()?;
        let feature_to_idx: FxHashMap<&str, usize> = attributes
            .iter()
            .map(|(feature, index)| (feature.as_str(), *index))
            .collect();

        let mut dense = vec![0i64; n_features * n];
        for (key, weight) in &state_features {
            let (feature, label) = split_key(key)?;
            let feature = feature_to_idx
                .get(feature)
                .copied()
                .ok_or_else(|| CrfError::UnknownFeature(feature.to_owned()))?;
            dense[feature * n + label_idx(label)?] = *weight;
        }

        let (emissions, row_ranges) = sparse_rows(&dense, n);
        let features = (0u32..)
            .zip(attributes)
            .filter_map(|(ordinal, (name, index))| {
                let (start, end) = row_ranges.get(index).copied()?;
                (start != end).then(|| {
                    let feature = Feature {
                        ordinal,
                        start,
                        end,
                    };
                    (name.into_bytes().into_boxed_slice(), feature)
                })
            })
            .collect();

        let mut transition_quantized = vec![0i64; n * n];
        for (key, weight) in &transitions {
            let (prev, current) = split_key(key)?;
            transition_quantized[label_idx(prev)? * n + label_idx(current)?] = *weight;
        }
        let zero_offset = zero_offset as f32;
        let scale = scale_factor as f32;
        let transition = transition_quantized.iter().map(|&w| w as f64).collect();
        let dq_transition = transition_quantized
            .iter()
            .map(|&w| ((w as f64) as f32 - zero_offset) / scale)
            .collect();

        let constraints = allowed_prev
            .map(|allowed_prev| {
                if allowed_prev.len() != n || allowed_prev.iter().flatten().any(|&i| i >= n) {
                    return Err(CrfError::InvalidAllowedPrev);
                }
                let [b_name, i_name, name_sep, name_mod, name_var] = NAME_LABELS.map(label_idx);
                Ok(Constraints {
                    allowed_prev,
                    b_name: b_name?,
                    i_name: i_name?,
                    name_sep: name_sep?,
                    name_mod: name_mod?,
                    name_var: name_var?,
                })
            })
            .transpose()?;

        Ok(Self {
            labels: n,
            features,
            emissions,
            transition,
            dq_transition,
            zero_offset,
            scale,
            constraints,
        })
    }

    /// Number of labels, and so of state scores per token.
    #[must_use]
    pub fn label_count(&self) -> usize {
        self.labels
    }

    /// The model feature named by `name`, if it has a non-zero emission weight.
    #[must_use]
    pub fn feature(&self, name: &[u8]) -> Option<Feature> {
        self.features.get(name).copied()
    }

    /// Appends a token's state scores, one per label, to `state_scores`: the sum
    /// of the emission weights of its distinct `features`.
    ///
    /// Sorts and deduplicates `features` in place, so that a feature string
    /// counts once even when two feature keys produce it.
    pub fn push_state_scores(&self, features: &mut Vec<Feature>, state_scores: &mut Vec<f64>) {
        features.sort_unstable_by_key(|feature| feature.ordinal);
        features.dedup_by_key(|feature| feature.ordinal);
        let mut sums = vec![0i64; self.labels];
        for feature in features.iter() {
            for &(label, weight) in &self.emissions[feature.start as usize..feature.end as usize] {
                sums[label as usize] += weight;
            }
        }
        state_scores.extend(sums.iter().map(|&sum| sum as f64));
    }

    /// Tags a sentence from its state scores, one row of
    /// [`push_state_scores`](Self::push_state_scores) per token.
    ///
    /// # Errors
    ///
    /// Returns an error when the model has no labels, the sentence has no
    /// tokens, the scores are not whole rows, or `constrained` is set on a
    /// model built without transition constraints.
    pub fn predict(&self, state_scores: &[f64], constrained: bool) -> Result<Prediction, CrfError> {
        let n = self.labels;
        if n == 0 {
            return Err(CrfError::NoLabels);
        }
        if state_scores.is_empty() {
            return Err(CrfError::EmptySequence);
        }
        if !state_scores.len().is_multiple_of(n) {
            return Err(CrfError::RaggedStateScores);
        }
        let constraints = if constrained {
            Some(self.constraints.as_ref().ok_or(CrfError::Unconstrained)?)
        } else {
            None
        };

        let labels = self.viterbi(state_scores, constraints);
        let marginals = self.marginals(state_scores);
        let confidences = labels
            .iter()
            .zip(marginals.chunks_exact(n))
            .map(|(&label, row)| row[label])
            .collect();
        Ok(Prediction {
            labels,
            confidences,
            marginals: Marginals {
                labels: n,
                values: marginals,
            },
        })
    }

    fn viterbi(&self, state_scores: &[f64], constraints: Option<&Constraints>) -> Vec<usize> {
        let n = self.labels;
        let seq_len = state_scores.len() / n;
        let mut prev = state_scores[..n].to_vec();
        let mut has_b_name = vec![false; n];
        let mut has_name_start = vec![false; n];
        if let Some(c) = constraints {
            prev[c.i_name] = f64::NEG_INFINITY;
            prev[c.name_sep] = f64::NEG_INFINITY;
            has_b_name[c.b_name] = true;
            has_name_start[c.b_name] = true;
            has_name_start[c.name_mod] = true;
            has_name_start[c.name_var] = true;
        }
        let all_prev: Vec<usize> = (0..n).collect();
        let mut backpointers: Vec<Vec<usize>> = Vec::with_capacity(seq_len);
        backpointers.push(Vec::new());
        let mut scores = vec![0.0; n];
        for state in state_scores.chunks_exact(n).skip(1) {
            let mut pointers = vec![0usize; n];
            for (j, ((&state_j, score), pointer)) in
                state.iter().zip(&mut scores).zip(&mut pointers).enumerate()
            {
                let mut best = f64::NEG_INFINITY;
                let mut best_i = 0;
                let check_b_name = constraints.is_some_and(|c| j == c.i_name);
                let check_name_start = constraints.is_some_and(|c| j == c.name_sep);
                let prev_idx = constraints.map_or(&all_prev, |c| &c.allowed_prev[j]);
                for &i in prev_idx {
                    if check_b_name && !has_b_name[i] {
                        continue;
                    }
                    if check_name_start && !has_name_start[i] {
                        continue;
                    }
                    let candidate = prev[i] + self.transition[i * n + j] + state_j;
                    if candidate > best {
                        best = candidate;
                        best_i = i;
                    }
                }
                *score = best;
                *pointer = best_i;
            }
            std::mem::swap(&mut prev, &mut scores);
            if let Some(c) = constraints {
                let mut next_b_name: Vec<bool> = pointers.iter().map(|&i| has_b_name[i]).collect();
                next_b_name[c.b_name] = true;
                next_b_name[c.name_sep] = false;
                let mut next_name_start: Vec<bool> =
                    pointers.iter().map(|&i| has_name_start[i]).collect();
                next_name_start[c.b_name] = true;
                next_name_start[c.name_mod] = true;
                next_name_start[c.name_var] = true;
                has_b_name = next_b_name;
                has_name_start = next_name_start;
            }
            backpointers.push(pointers);
        }

        let mut best_idx = 0;
        for (idx, &value) in prev.iter().enumerate() {
            if value > prev[best_idx] {
                best_idx = idx;
            }
        }
        let mut labels = vec![0usize; seq_len];
        labels[seq_len - 1] = best_idx;
        for t in (0..seq_len - 1).rev() {
            labels[t] = backpointers[t + 1][labels[t + 1]];
        }
        labels
    }

    /// Forward-backward over the dequantised scores, reproducing NumPy's
    /// float32 dequantisation and float64 `logaddexp` reductions. The loops add
    /// in NumPy's order; reordering them changes the last bit.
    fn marginals(&self, state_scores: &[f64]) -> Vec<f64> {
        let n = self.labels;
        let dq = &self.dq_transition;
        let seq_len = state_scores.len() / n;
        let states: Vec<f32> = state_scores
            .iter()
            .map(|&w| ((w as f32) - self.zero_offset) / self.scale)
            .collect();

        let mut log_alpha = vec![0f64; seq_len * n];
        for (alpha, &state) in log_alpha.iter_mut().zip(&states[..n]) {
            *alpha = f64::from(state);
        }
        for t in 1..seq_len {
            let (done, rest) = log_alpha.split_at_mut(t * n);
            let prev = &done[(t - 1) * n..];
            let state = &states[t * n..(t + 1) * n];
            for (j, (out, &state_j)) in rest.iter_mut().zip(state).enumerate() {
                let mut acc = prev[0] + f64::from(dq[j]);
                for i in 1..n {
                    acc = logaddexp(acc, prev[i] + f64::from(dq[i * n + j]));
                }
                *out = acc + f64::from(state_j);
            }
        }

        let mut log_beta = vec![0f64; seq_len * n];
        let mut transition_state = vec![0f32; n * n];
        for t in (0..seq_len - 1).rev() {
            let state = &states[(t + 1) * n..(t + 2) * n];
            for (k, ts) in transition_state.iter_mut().enumerate() {
                *ts = dq[k] + state[k % n];
            }
            let (head, tail) = log_beta.split_at_mut((t + 1) * n);
            let next_beta = &tail[..n];
            let row = &mut head[t * n..];
            for (out, transitions) in row.iter_mut().zip(transition_state.chunks_exact(n)) {
                let mut acc = f64::from(transitions[0]) + next_beta[0];
                for (&transition, &beta) in transitions.iter().zip(next_beta).skip(1) {
                    acc = logaddexp(acc, f64::from(transition) + beta);
                }
                *out = acc;
            }
        }

        let last_alpha = &log_alpha[(seq_len - 1) * n..];
        let log_z = last_alpha[1..]
            .iter()
            .fold(last_alpha[0], |acc, &value| logaddexp(acc, value));

        log_alpha
            .iter()
            .zip(&log_beta)
            .map(|(alpha, beta)| ((alpha + beta) - log_z).exp())
            .collect()
    }
}

/// NumPy's `logaddexp`, with the platform's `exp` and `log1p` as NumPy calls them.
fn logaddexp(x: f64, y: f64) -> f64 {
    if x == y {
        return x + LN_2;
    }
    let tmp = x - y;
    if tmp > 0.0 {
        x + (-tmp).exp().ln_1p()
    } else if tmp <= 0.0 {
        y + tmp.exp().ln_1p()
    } else {
        tmp
    }
}

/// The non-zero weights of a dense weight matrix, as `(label, weight)`, and
/// the range of each row's weights.
type SparseRows = (Vec<(u32, i64)>, Vec<(u32, u32)>);

/// The [`SparseRows`] of `dense`, which is `labels` wide.
fn sparse_rows(dense: &[i64], labels: usize) -> SparseRows {
    let mut weights = Vec::new();
    let mut ranges = Vec::with_capacity(dense.len() / labels.max(1));
    // `max(1)`: a model without labels has no weights, and no rows to split.
    for row in dense.chunks_exact(labels.max(1)) {
        let start = weights.len() as u32;
        weights.extend(
            (0u32..)
                .zip(row)
                .filter(|&(_, &weight)| weight != 0)
                .map(|(label, &weight)| (label, weight)),
        );
        ranges.push((start, weights.len() as u32));
    }
    (weights, ranges)
}

fn index_in(index: i64, len: usize, kind: &'static str) -> Result<usize, CrfError> {
    usize::try_from(index)
        .ok()
        .filter(|&index| index < len)
        .ok_or(CrfError::IndexOutOfRange { kind, index })
}

/// Splits a weight key into its first two fields; the second must not be empty.
fn split_key(key: &str) -> Result<(&str, &str), CrfError> {
    let mut parts = key.split(LABEL_SEPARATOR);
    match (parts.next(), parts.next()) {
        (Some(first), Some(second)) if !second.is_empty() => Ok((first, second)),
        _ => Err(CrfError::MissingLabel(key.to_owned())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(first: &str, second: &str) -> String {
        format!("{first}{LABEL_SEPARATOR}{second}")
    }

    fn parts(allowed_prev: Option<Vec<Vec<usize>>>) -> CrfModelParts {
        let labels = [
            "B_NAME_TOK",
            "I_NAME_TOK",
            "NAME_SEP",
            "NAME_MOD",
            "NAME_VAR",
            "QTY",
        ];
        CrfModelParts {
            labels: (0..).zip(labels).map(|(i, l)| (l.to_owned(), i)).collect(),
            attributes: vec![
                ("salt".to_owned(), 0),
                ("1".to_owned(), 1),
                ("unused".to_owned(), 2),
            ],
            state_features: vec![
                (key("salt", "B_NAME_TOK"), 4),
                (key("salt", "I_NAME_TOK"), 6),
                (key("1", "QTY"), 8),
            ],
            transitions: vec![
                (key("QTY", "I_NAME_TOK"), 2),
                (key("B_NAME_TOK", "I_NAME_TOK"), 1),
            ],
            scale_factor: 2.0,
            zero_offset: 0.0,
            allowed_prev,
        }
    }

    fn scores(model: &CrfModel, tokens: &[&[&str]]) -> Vec<f64> {
        let mut state_scores = Vec::new();
        for names in tokens {
            let mut features: Vec<Feature> = names
                .iter()
                .filter_map(|name| model.feature(name.as_bytes()))
                .collect();
            model.push_state_scores(&mut features, &mut state_scores);
        }
        state_scores
    }

    #[test]
    fn logaddexp_matches_numpy() {
        // Expected values from NumPy 2.3 on macOS arm64.
        assert_eq!(logaddexp(1.0, 1.0), 1.693_147_180_559_945_4);
        assert_eq!(logaddexp(0.5, -3.25), 0.523_245_464_372_425);
        assert_eq!(logaddexp(-1000.0, -1000.5), -999.525_923_015_819_9);
        assert_eq!(logaddexp(1e-20, 2e-20), LN_2);
        assert_eq!(logaddexp(700.0, 1.0), 700.0);
        assert_eq!(logaddexp(f64::NEG_INFINITY, 0.0), 0.0);
        assert_eq!(
            logaddexp(f64::NEG_INFINITY, f64::NEG_INFINITY),
            f64::NEG_INFINITY
        );
        assert_eq!(logaddexp(f64::INFINITY, 1.0), f64::INFINITY);
        assert!(logaddexp(f64::NAN, 1.0).is_nan());
    }

    #[test]
    fn rejects_malformed_weights() {
        let mut bad = parts(None);
        bad.labels[0].1 = 6;
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::IndexOutOfRange {
                kind: "label",
                index: 6
            })
        );
        let mut bad = parts(None);
        bad.attributes[0].1 = -1;
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::IndexOutOfRange {
                kind: "feature",
                index: -1
            })
        );
        let mut bad = parts(None);
        bad.state_features.push(("salt".to_owned(), 1));
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::MissingLabel("salt".to_owned()))
        );
        let mut bad = parts(None);
        bad.state_features.push((key("pepper", "QTY"), 1));
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::UnknownFeature("pepper".to_owned()))
        );
        let mut bad = parts(None);
        bad.transitions.push((key("QTY", "UNIT"), 1));
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::UnknownLabel("UNIT".to_owned()))
        );
        assert_eq!(
            CrfModel::new(parts(Some(vec![vec![0]]))).err(),
            Some(CrfError::InvalidAllowedPrev)
        );
        let mut bad = parts(Some(vec![vec![]; 6]));
        bad.labels[4].0 = "OTHER".to_owned();
        assert_eq!(
            CrfModel::new(bad).err(),
            Some(CrfError::UnknownLabel("NAME_VAR".to_owned()))
        );
    }

    #[test]
    fn rejects_unpredictable_input() {
        let model = CrfModel::new(parts(None)).unwrap();
        assert_eq!(model.predict(&[], false), Err(CrfError::EmptySequence));
        assert_eq!(
            model.predict(&[0.0; 7], false),
            Err(CrfError::RaggedStateScores)
        );
        assert_eq!(model.predict(&[0.0; 6], true), Err(CrfError::Unconstrained));
        let empty = CrfModel::new(CrfModelParts::default()).unwrap();
        assert_eq!(empty.predict(&[], false), Err(CrfError::NoLabels));
    }

    #[test]
    fn sums_each_feature_string_once() {
        let model = CrfModel::new(parts(None)).unwrap();
        assert_eq!(model.feature(b"unused"), None);
        assert_eq!(model.feature(b"missing"), None);
        assert_eq!(
            scores(&model, &[&["salt", "salt", "missing"], &["1"]]),
            [4.0, 6.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8.0]
        );
    }

    #[test]
    fn decodes_the_best_path() {
        let model = CrfModel::new(parts(None)).unwrap();
        let state_scores = scores(&model, &[&["1"], &["salt"]]);
        let prediction = model.predict(&state_scores, false).unwrap();
        assert_eq!(prediction.labels, [5, 1]);
        for (row, &confidence) in prediction.marginals.rows().zip(&prediction.confidences) {
            let total: f64 = row.iter().sum();
            assert!((total - 1.0).abs() < 1e-12, "{row:?}");
            assert!(row.iter().all(|&p| p <= confidence));
        }
        assert_eq!(prediction.marginals.rows().count(), 2);
    }

    #[test]
    fn constraints_forbid_a_name_without_a_beginning() {
        let all: Vec<usize> = (0..6).collect();
        let model = CrfModel::new(parts(Some(vec![all; 6]))).unwrap();
        let state_scores = scores(&model, &[&["1"], &["salt"]]);
        // Unconstrained, I_NAME_TOK follows QTY; constrained, it needs a B_NAME_TOK.
        assert_eq!(model.predict(&state_scores, false).unwrap().labels, [5, 1]);
        assert_eq!(model.predict(&state_scores, true).unwrap().labels, [5, 0]);
        let first = scores(&model, &[&["salt"]]);
        assert_eq!(model.predict(&first, false).unwrap().labels, [1]);
        assert_eq!(model.predict(&first, true).unwrap().labels, [0]);
    }
}
