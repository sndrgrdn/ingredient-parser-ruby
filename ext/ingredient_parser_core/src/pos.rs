//! NLTK's averaged perceptron part of speech tagger: `AveragedPerceptron#predict`
//! and the feature loop of `PerceptronTagger#tag`.

use std::fmt::Write;

use rustc_hash::FxHashMap;
use thiserror::Error;

const START: [&str; 2] = ["-START-", "-START2-"];

/// Invalid perceptron weights or tagger input.
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum PerceptronError {
    /// The model has no tags to predict.
    #[error("tags is empty")]
    NoTags,
    /// A weight refers to a tag column past the last tag.
    #[error("column {column} of {feature:?} is out of range")]
    ColumnOutOfRange {
        /// The feature whose weights hold the column.
        feature: String,
        /// The column.
        column: usize,
    },
    /// The context or the known tags do not line up with the tokens.
    #[error("context must have 4 more entries than tokens, and known_tags as many")]
    ContextLength,
}

/// The sparse weights of each feature: `(tag column, weight)` pairs.
pub type PerceptronWeights = Vec<(String, Vec<(usize, f64)>)>;

/// An averaged perceptron with sparse weight rows.
///
/// Scores are summed feature by feature in the order the features are built,
/// and ties go to the lowest column, exactly as the Ruby implementation does.
#[derive(Debug, Clone)]
pub struct PerceptronModel {
    tags: Vec<String>,
    weights: FxHashMap<String, Vec<(usize, f64)>>,
}

impl PerceptronModel {
    /// Builds a model from its tags, in column order, and its sparse weights.
    ///
    /// # Errors
    ///
    /// Returns an error when a weight's column is not a tag's column, or when
    /// there are no tags.
    pub fn new(tags: Vec<String>, weights: PerceptronWeights) -> Result<Self, PerceptronError> {
        if let Some((feature, column)) = weights.iter().find_map(|(feature, row)| {
            row.iter()
                .find(|&&(column, _)| column >= tags.len())
                .map(|&(column, _)| (feature, column))
        }) {
            return Err(PerceptronError::ColumnOutOfRange {
                feature: feature.clone(),
                column,
            });
        }
        if tags.is_empty() {
            return Err(PerceptronError::NoTags);
        }
        Ok(Self {
            tags,
            weights: weights.into_iter().collect(),
        })
    }

    /// The column of the best scoring tag for a token's features.
    #[must_use]
    pub fn predict<S: AsRef<str>>(&self, features: &[S]) -> usize {
        let mut scores = vec![0.0; self.tags.len()];
        for feature in features {
            self.add_scores(&mut scores, feature.as_ref());
        }
        argmax(&scores)
    }

    /// Tags a sentence: for each token, the column of the predicted tag, or
    /// `None` where `known_tags` holds a non-empty tag.
    ///
    /// `context` is the normalised tokens with two start and two end markers.
    ///
    /// # Errors
    ///
    /// Returns an error unless `context` has four more entries than `tokens`
    /// and `known_tags` has as many as `tokens`.
    pub fn tag<S: AsRef<str>>(
        &self,
        tokens: &[S],
        context: &[S],
        known_tags: &[Option<S>],
    ) -> Result<Vec<Option<usize>>, PerceptronError> {
        if context.len() != tokens.len() + 4 || known_tags.len() != tokens.len() {
            return Err(PerceptronError::ContextLength);
        }
        let context = |i: usize| context[i].as_ref();
        let mut columns = Vec::with_capacity(tokens.len());
        let mut scores = vec![0.0; self.tags.len()];
        let mut feature = String::with_capacity(64);
        let mut prev: &str = START[0];
        let mut prev2: &str = START[1];

        for (idx, (token, known)) in tokens.iter().zip(known_tags).enumerate() {
            let token = token.as_ref();
            let tag: &str = match known.as_ref().map(AsRef::as_ref) {
                Some(known) if !known.is_empty() => {
                    columns.push(None);
                    known
                }
                _ => {
                    scores.fill(0.0);
                    let i = idx + START.len();
                    let mut add = |args: std::fmt::Arguments| {
                        feature.clear();
                        // Writing to a String cannot fail.
                        let _ = feature.write_fmt(args);
                        self.add_scores(&mut scores, &feature);
                    };
                    add(format_args!("bias"));
                    add(format_args!("i suffix {}", last3(token)));
                    match token.chars().next() {
                        Some(first) => add(format_args!("i pref1 {first}")),
                        None => add(format_args!("")),
                    }
                    add(format_args!("i-1 tag {prev}"));
                    add(format_args!("i-2 tag {prev2}"));
                    add(format_args!("i tag+i-2 tag {prev} {prev2}"));
                    add(format_args!("i word {}", context(i)));
                    add(format_args!("i-1 tag+i word {prev} {}", context(i)));
                    add(format_args!("i-1 word {}", context(i - 1)));
                    add(format_args!("i-1 suffix {}", last3(context(i - 1))));
                    add(format_args!("i-2 word {}", context(i - 2)));
                    add(format_args!("i+1 word {}", context(i + 1)));
                    add(format_args!("i+1 suffix {}", last3(context(i + 1))));
                    add(format_args!("i+2 word {}", context(i + 2)));
                    let column = argmax(&scores);
                    columns.push(Some(column));
                    &self.tags[column]
                }
            };
            prev2 = prev;
            prev = tag;
        }
        Ok(columns)
    }

    fn add_scores(&self, scores: &mut [f64], feature: &str) {
        if let Some(row) = self.weights.get(feature) {
            for &(column, weight) in row {
                scores[column] += weight;
            }
        }
    }
}

/// The first index of the largest score, as `numpy.argmax`.
fn argmax(scores: &[f64]) -> usize {
    let mut best = 0;
    for (column, &score) in scores.iter().enumerate() {
        if score > scores[best] {
            best = column;
        }
    }
    best
}

/// The last three characters of `text`, or all of it.
fn last3(text: &str) -> &str {
    match text.char_indices().rev().nth(2) {
        Some((start, _)) => &text[start..],
        None => text,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn model() -> PerceptronModel {
        let tags = vec!["NN".to_owned(), "DT".to_owned(), "JJ".to_owned()];
        let weights = vec![
            ("bias".to_owned(), vec![(0, 0.5)]),
            ("i word the".to_owned(), vec![(1, 2.0)]),
            ("i word red".to_owned(), vec![(2, 1.0)]),
            ("i-1 tag DT".to_owned(), vec![(2, 0.25)]),
            ("even".to_owned(), vec![(0, 1.0), (2, 1.0)]),
        ];
        PerceptronModel::new(tags, weights).unwrap()
    }

    #[test]
    fn rejects_bad_weights() {
        assert_eq!(
            PerceptronModel::new(
                vec!["NN".to_owned()],
                vec![("b".to_owned(), vec![(1, 0.5)])]
            )
            .err(),
            Some(PerceptronError::ColumnOutOfRange {
                feature: "b".to_owned(),
                column: 1
            })
        );
        assert_eq!(
            PerceptronModel::new(vec![], vec![]).err(),
            Some(PerceptronError::NoTags)
        );
    }

    #[test]
    fn predicts_the_first_best_column() {
        let model = model();
        assert_eq!(model.predict::<&str>(&[]), 0);
        assert_eq!(model.predict(&["bias", "i word the"]), 1);
        assert_eq!(model.predict(&["unknown"]), 0);
        assert_eq!(model.predict(&["even"]), 0);
        assert_eq!(model.predict(&["even", "i word red"]), 2);
    }

    #[test]
    fn tags_with_the_previous_prediction_and_known_tags() {
        let model = model();
        let tokens = ["the", "red", "x"];
        let context = ["-START-", "-START2-", "the", "red", "x", "-END-", "-END2-"];
        assert_eq!(
            model.tag(&tokens, &context, &[None, None, Some("NN")]),
            Ok(vec![Some(1), Some(2), None])
        );
        assert_eq!(
            model.tag(&tokens, &context, &[Some(""), Some("DT"), None]),
            Ok(vec![Some(1), None, Some(0)])
        );
        assert_eq!(
            model.tag(&tokens, &context[1..], &[None, None, None]),
            Err(PerceptronError::ContextLength)
        );
    }

    #[test]
    fn last3_counts_characters() {
        assert_eq!(last3("tomatoes"), "oes");
        assert_eq!(last3("½ü€x"), "ü€x");
        assert_eq!(last3("ab"), "ab");
    }
}
