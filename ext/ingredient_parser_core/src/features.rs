//! The plan of `PreProcessor#sentence_features` for combining per-token
//! features: which context features each token copies from its neighbours,
//! and the part of speech n-grams around it.

use std::ops::Range;

/// The part of speech tag that pads a sentence before its first token.
pub const BOS: &[u8] = b"<BOS>";
/// The part of speech tag that pads a sentence after its last token.
pub const EOS: &[u8] = b"<EOS>";
/// The stem of a number token.
pub const NUM: &[u8] = b"!num";

const PADDING: usize = 3;

/// A context feature: its position among the names given to
/// [`ContextLayout::new`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ContextFeature(usize);

impl ContextFeature {
    /// The feature's position among the context feature names.
    #[must_use]
    pub fn index(self) -> usize {
        self.0
    }
}

/// The context features, which of them distant tokens share, and the offsets
/// of the neighbouring tokens to copy them from.
#[derive(Debug, Clone)]
pub struct ContextLayout {
    by_length: Vec<Vec<(Box<[u8]>, ContextFeature)>>,
    copied_from_far: Vec<bool>,
    offsets: Vec<i64>,
}

impl ContextLayout {
    /// Builds the layout from the context feature names, the names that only
    /// adjacent tokens copy (`LIMITED_CONTEXT_FEATURES`), and the offsets.
    #[must_use]
    pub fn new<S: AsRef<[u8]>>(
        context_features: &[S],
        limited_context_features: &[S],
        offsets: Vec<i64>,
    ) -> Self {
        let copied_from_far = context_features
            .iter()
            .map(|name| {
                !limited_context_features
                    .iter()
                    .any(|limited| limited.as_ref() == name.as_ref())
            })
            .collect();
        let max_length = context_features
            .iter()
            .map(|name| name.as_ref().len())
            .max()
            .unwrap_or(0);
        let mut by_length = vec![Vec::new(); max_length + 1];
        for (index, name) in context_features.iter().enumerate() {
            let name = name.as_ref();
            by_length[name.len()].push((Box::from(name), ContextFeature(index)));
        }
        Self {
            by_length,
            copied_from_far,
            offsets,
        }
    }

    /// The offsets of the neighbouring tokens, in the order given.
    #[must_use]
    pub fn offsets(&self) -> &[i64] {
        &self.offsets
    }

    /// The context feature named `name`, if it is one.
    #[must_use]
    pub fn context_feature(&self, name: &[u8]) -> Option<ContextFeature> {
        self.by_length
            .get(name.len())?
            .iter()
            .find(|(candidate, _)| **candidate == *name)
            .map(|&(_, feature)| feature)
    }

    /// The values that token `token` copies from its neighbour at `offset`:
    /// each value's position in `values` and its context feature. Adjacent
    /// neighbours share every context feature, distant ones only those not in
    /// `LIMITED_CONTEXT_FEATURES`.
    pub fn copies<'a>(
        &'a self,
        values: &'a ContextValues,
        token: usize,
        offset: i64,
    ) -> impl Iterator<Item = (usize, ContextFeature)> + 'a {
        let adjacent = offset.unsigned_abs() <= 1;
        let range = neighbour(token, offset, values.tokens())
            .map_or(0..0, |neighbour| values.token_range(neighbour));
        range
            .clone()
            .zip(&values.features[range])
            .filter(move |&(_, &feature)| adjacent || self.copied_from_far[feature.0])
            .map(|(position, &feature)| (position, feature))
    }
}

/// The context feature of each context value of a sentence, token by token.
#[derive(Debug, Clone, Default)]
pub struct ContextValues {
    features: Vec<ContextFeature>,
    ends: Vec<usize>,
}

impl ContextValues {
    /// Records the next value of the current token.
    pub fn push(&mut self, feature: ContextFeature) {
        self.features.push(feature);
    }

    /// Ends the current token's values.
    pub fn end_token(&mut self) {
        self.ends.push(self.features.len());
    }

    fn tokens(&self) -> usize {
        self.ends.len()
    }

    fn token_range(&self, token: usize) -> Range<usize> {
        let start = token.checked_sub(1).map_or(0, |prev| self.ends[prev]);
        start..self.ends[token]
    }
}

/// The index of the token `offset` positions from `token`, if the sentence of
/// `tokens` tokens has one.
fn neighbour(token: usize, offset: i64, tokens: usize) -> Option<usize> {
    let neighbour = i64::try_from(token).ok()?.checked_add(offset)?;
    usize::try_from(neighbour).ok().filter(|&n| n < tokens)
}

/// A sentence's part of speech tags, padded with three [`BOS`] before and
/// three [`EOS`] after.
#[derive(Debug, Clone)]
pub struct PosTags {
    padded: Vec<Vec<u8>>,
}

impl PosTags {
    /// Pads the tags of a sentence.
    pub fn new(tags: impl ExactSizeIterator<Item = Vec<u8>>) -> Self {
        let mut padded = Vec::with_capacity(tags.len() + 2 * PADDING);
        padded.extend(std::iter::repeat_n(BOS.to_vec(), PADDING));
        padded.extend(tags);
        padded.extend(std::iter::repeat_n(EOS.to_vec(), PADDING));
        Self { padded }
    }

    /// Appends `pos_ngram_centered` of token `token`: its tag between the tags
    /// of its neighbours, joined by `+`.
    pub fn write_centered_ngram(&self, token: usize, buf: &mut Vec<u8>) {
        join_tags(buf, &self.padded[token + PADDING - 1..token + PADDING + 2]);
    }

    /// Appends the `pos_ngram` of token `token` towards its neighbour at
    /// `offset`, the tags from the token to the neighbour joined by `+`, and
    /// returns `true`; or returns `false` and appends nothing when the n-gram
    /// reaches two padding tags past either end of the sentence.
    pub fn write_context_ngram(&self, token: usize, offset: i64, buf: &mut Vec<u8>) -> bool {
        let at = i64::try_from(token + PADDING).unwrap_or(i64::MAX);
        let other = at.saturating_add(offset);
        let (start, end) = if offset < 0 { (other, at) } else { (at, other) };
        let last = self.padded.len() - 1;
        let start = usize::try_from(start).unwrap_or(0);
        let end = usize::try_from(end).unwrap_or(0).min(last);
        let ngram = &self.padded[start..=end];
        let count = |padding: &[u8]| ngram.iter().filter(|tag| tag.as_slice() == padding).count();
        if count(BOS) < 2 && count(EOS) < 2 {
            join_tags(buf, ngram);
            true
        } else {
            false
        }
    }
}

/// Appends Python's `str(truthy)`.
pub fn push_py_bool(buf: &mut Vec<u8>, truthy: bool) {
    buf.extend_from_slice(if truthy { b"True" } else { b"False" });
}

fn join_tags(buf: &mut Vec<u8>, tags: &[Vec<u8>]) {
    for (j, tag) in tags.iter().enumerate() {
        if j > 0 {
            buf.push(b'+');
        }
        buf.extend_from_slice(tag);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn layout() -> ContextLayout {
        ContextLayout::new(
            &["stem", "pos", "word_shape"],
            &["word_shape"],
            vec![-2, -1, 1, 3],
        )
    }

    fn tags(tags: &[&str]) -> PosTags {
        PosTags::new(
            tags.iter()
                .map(|tag| tag.as_bytes().to_vec())
                .collect::<Vec<_>>()
                .into_iter(),
        )
    }

    fn ngram(tags: &PosTags, token: usize, offset: i64) -> Option<String> {
        let mut buf = Vec::new();
        tags.write_context_ngram(token, offset, &mut buf)
            .then(|| String::from_utf8(buf).unwrap())
    }

    #[test]
    fn finds_context_features_by_name() {
        let layout = layout();
        assert_eq!(
            layout.context_feature(b"pos").map(ContextFeature::index),
            Some(1)
        );
        assert_eq!(
            layout
                .context_feature(b"word_shape")
                .map(ContextFeature::index),
            Some(2)
        );
        assert_eq!(layout.context_feature(b"pod"), None);
        assert_eq!(layout.context_feature(b"a_very_long_feature_name"), None);
        assert_eq!(layout.offsets(), [-2, -1, 1, 3]);
    }

    #[test]
    fn copies_limited_features_from_adjacent_tokens_only() {
        let layout = layout();
        let mut values = ContextValues::default();
        for token in [
            &["stem", "word_shape"][..],
            &["pos", "word_shape", "stem"],
            &[],
        ] {
            for name in token {
                values.push(layout.context_feature(name.as_bytes()).unwrap());
            }
            values.end_token();
        }
        let copies = |token, offset| -> Vec<(usize, usize)> {
            layout
                .copies(&values, token, offset)
                .map(|(position, feature)| (position, feature.index()))
                .collect()
        };
        assert_eq!(copies(1, -1), [(0, 0), (1, 2)]);
        assert_eq!(copies(2, -2), [(0, 0)]);
        assert_eq!(copies(0, 1), [(2, 1), (3, 2), (4, 0)]);
        assert_eq!(copies(1, 1), []);
        assert_eq!(copies(0, -1), []);
        assert_eq!(copies(0, 3), []);
        assert_eq!(copies(0, i64::MAX), []);
        assert_eq!(copies(2, i64::MIN), []);
    }

    #[test]
    fn builds_pos_ngrams_within_one_padding_tag() {
        let tags = tags(&["CD", "NN", "IN", "DT"]);
        let mut centered = Vec::new();
        tags.write_centered_ngram(0, &mut centered);
        assert_eq!(centered, b"<BOS>+CD+NN");
        assert_eq!(ngram(&tags, 0, -1).as_deref(), Some("<BOS>+CD"));
        assert_eq!(ngram(&tags, 0, -2), None);
        assert_eq!(ngram(&tags, 1, -2).as_deref(), Some("<BOS>+CD+NN"));
        assert_eq!(ngram(&tags, 1, 2).as_deref(), Some("NN+IN+DT"));
        assert_eq!(ngram(&tags, 2, 2).as_deref(), Some("IN+DT+<EOS>"));
        assert_eq!(ngram(&tags, 3, 2), None);
        assert_eq!(ngram(&tags, 3, i64::MAX), None);
        assert_eq!(ngram(&tags, 0, i64::MIN), None);
    }

    #[test]
    fn writes_python_bools() {
        let mut buf = Vec::new();
        push_py_bool(&mut buf, true);
        push_py_bool(&mut buf, false);
        assert_eq!(buf, b"TrueFalse");
    }
}
