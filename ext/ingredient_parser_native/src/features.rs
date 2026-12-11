//! `Native::SentenceFeatureAssembler`: the part of
//! `PreProcessor#sentence_features` that combines each token's common features
//! with pair features, whole-sentence features, context features copied from
//! neighbouring tokens and part of speech n-grams. Hash insertion order follows
//! the Ruby implementation exactly.
//!
//! Ruby objects are held only in Ruby Arrays on the stack or in marked fields,
//! never in Rust heap memory, so the garbage collector sees every reference.

use magnus::{
    DataTypeFunctions, Error, RArray, RHash, RModule, RString, Ruby, TypedData, Value, function,
    gc, method,
    prelude::*,
    r_hash::ForEach,
    value::{Opaque, ReprValue},
};

use ingredient_parser_core::features::{
    BOS, ContextLayout, ContextValues, NUM, PosTags, push_py_bool,
};

use crate::error::arg_error;
use crate::ffi::{ScratchArray, extend_from_rstring, rstring_bytes, rstring_eq};

/// The names of the features this class reads and writes, as interned Strings.
struct Keys {
    stem: Opaque<RString>,
    pos: Opaque<RString>,
    segment: Opaque<RString>,
    is_unit: Opaque<RString>,
    number_type: Opaque<RString>,
    prev_stem_stem: Opaque<RString>,
    is_unit_prev_num: Opaque<RString>,
    pos_segment: Opaque<RString>,
    number_type_next_is_unit: Opaque<RString>,
    pos_ngram_centered: Opaque<RString>,
}

impl Keys {
    fn new(ruby: &Ruby) -> Self {
        Self {
            stem: interned(ruby, b"stem"),
            pos: interned(ruby, b"pos"),
            segment: interned(ruby, b"segment"),
            is_unit: interned(ruby, b"is_unit"),
            number_type: interned(ruby, b"number_type"),
            prev_stem_stem: interned(ruby, b"prev_stem+stem"),
            is_unit_prev_num: interned(ruby, b"is_unit+prev_num"),
            pos_segment: interned(ruby, b"pos+segment"),
            number_type_next_is_unit: interned(ruby, b"number_type+next_is_unit"),
            pos_ngram_centered: interned(ruby, b"pos_ngram_centered"),
        }
    }

    fn all(&self) -> [Opaque<RString>; 10] {
        [
            self.stem,
            self.pos,
            self.segment,
            self.is_unit,
            self.number_type,
            self.prev_stem_stem,
            self.is_unit_prev_num,
            self.pos_segment,
            self.number_type_next_is_unit,
            self.pos_ngram_centered,
        ]
    }
}

/// The feature names a token gets from its neighbour at one offset.
struct OffsetKeys {
    /// The prefixed name of each context feature.
    context: Vec<Opaque<RString>>,
    /// The prefixed `pos_ngram`.
    pos_ngram: Opaque<RString>,
}

#[derive(TypedData)]
#[magnus(
    class = "IngredientParser::Native::SentenceFeatureAssembler",
    free_immediately,
    size,
    mark
)]
struct RbSentenceFeatureAssembler {
    layout: ContextLayout,
    offset_keys: Vec<OffsetKeys>,
    keys: Keys,
}

impl DataTypeFunctions for RbSentenceFeatureAssembler {
    fn mark(&self, marker: &gc::Marker) {
        marker.mark_slice(&self.keys.all());
        for keys in &self.offset_keys {
            marker.mark_slice(&keys.context);
            marker.mark(keys.pos_ngram);
        }
    }
}

fn interned(ruby: &Ruby, text: &[u8]) -> Opaque<RString> {
    Opaque::from(
        ruby.enc_str_new(text, ruby.utf8_encoding())
            .to_interned_str(),
    )
}

/// Appends `value.to_s`, or nothing for a missing value.
fn append_to_s(buf: &mut Vec<u8>, value: Option<Value>) -> Result<(), Error> {
    let Some(value) = value else { return Ok(()) };
    let text = match RString::from_value(value) {
        Some(text) => text,
        None => value.funcall("to_s", ())?,
    };
    extend_from_rstring(buf, text);
    Ok(())
}

fn string_equals(value: Option<Value>, expected: &[u8]) -> bool {
    value
        .and_then(RString::from_value)
        .is_some_and(|text| rstring_eq(text, expected))
}

fn truthy(value: Option<Value>) -> bool {
    value.is_some_and(ReprValue::to_bool)
}

impl RbSentenceFeatureAssembler {
    fn new(
        ruby: &Ruby,
        context_features: Vec<String>,
        limited_context_features: Vec<String>,
        prefixes: Vec<(i64, String)>,
    ) -> Self {
        let offset_keys = prefixes
            .iter()
            .map(|(_, prefix)| {
                let key = |name: &str| interned(ruby, format!("{prefix}{name}").as_bytes());
                OffsetKeys {
                    context: context_features
                        .iter()
                        .map(String::as_str)
                        .map(key)
                        .collect(),
                    pos_ngram: key("pos_ngram"),
                }
            })
            .collect();
        let offsets = prefixes.into_iter().map(|(offset, _)| offset).collect();
        Self {
            layout: ContextLayout::new(&context_features, &limited_context_features, offsets),
            offset_keys,
            keys: Keys::new(ruby),
        }
    }

    fn assemble(
        ruby: &Ruby,
        rb_self: &Self,
        features: RArray,
        pos_tags: RArray,
        whole_sentence_features: RHash,
    ) -> Result<RArray, Error> {
        let n = features.len();
        if pos_tags.len() != n {
            return Err(arg_error(ruby, "features and pos_tags differ in length"));
        }
        for i in 0..n {
            let hash: RHash = features.entry(i as isize)?;
            if hash.is_frozen() {
                return Err(Error::new(
                    ruby.exception_frozen_error(),
                    format!("can't modify frozen Hash: {}", hash.inspect()),
                ));
            }
        }
        let tags = (0..n)
            .map(|i| pos_tags.entry::<RString>(i as isize).map(rstring_bytes))
            .collect::<Result<Vec<_>, Error>>()?;
        let tags = PosTags::new(tags.into_iter());

        let pairs = ScratchArray::with_capacity(ruby, n * 24);
        let ends = rb_self.pair_features(ruby, features, &tags, whole_sentence_features, &pairs)?;
        insert_each(features, &pairs, &ends)?;

        let pairs = ScratchArray::with_capacity(ruby, n * 200);
        let ends = rb_self.context_features(ruby, features, &tags, &pairs)?;
        insert_each(features, &pairs, &ends)?;
        Ok(features)
    }

    /// Pushes each token's pair and whole-sentence features to `pairs` and
    /// returns the end offset of each token's pairs.
    fn pair_features(
        &self,
        ruby: &Ruby,
        features: RArray,
        tags: &PosTags,
        whole_sentence_features: RHash,
        pairs: &ScratchArray,
    ) -> Result<Vec<usize>, Error> {
        let k = &self.keys;
        let stem_key = ruby.get_inner(k.stem);
        let is_unit_key = ruby.get_inner(k.is_unit);
        let whole = ScratchArray::with_capacity(ruby, 2 * whole_sentence_features.len());
        whole_sentence_features.foreach(|key: Value, value: Value| {
            whole.push_pair(key, value);
            Ok(ForEach::Continue)
        })?;
        let mut buf: Vec<u8> = Vec::with_capacity(64);
        let push = |key: Opaque<RString>, buf: &mut Vec<u8>| {
            pairs.push_pair(
                ruby.get_inner(key),
                ruby.enc_str_new(&buf[..], ruby.utf8_encoding()),
            );
            buf.clear();
        };
        let n = features.len();
        let mut ends = Vec::with_capacity(n);

        for i in 0..n {
            let token: RHash = features.entry(i as isize)?;
            let prev: Option<RHash> = match i {
                0 => None,
                _ => Some(features.entry(i as isize - 1)?),
            };
            let stem = token.get(stem_key);

            match prev {
                Some(prev) => append_to_s(&mut buf, prev.get(stem_key))?,
                None => buf.extend_from_slice(BOS),
            }
            buf.push(b'+');
            append_to_s(&mut buf, stem)?;
            push(k.prev_stem_stem, &mut buf);

            push_py_bool(&mut buf, truthy(token.get(is_unit_key)));
            buf.push(b'+');
            push_py_bool(
                &mut buf,
                prev.is_some_and(|prev| string_equals(prev.get(stem_key), NUM)),
            );
            push(k.is_unit_prev_num, &mut buf);

            append_to_s(&mut buf, token.get(ruby.get_inner(k.pos)))?;
            buf.push(b'+');
            append_to_s(&mut buf, token.get(ruby.get_inner(k.segment)))?;
            push(k.pos_segment, &mut buf);

            if i + 1 < n && string_equals(stem, NUM) {
                let next: RHash = features.entry(i as isize + 1)?;
                let Some(number_type) = token.get(ruby.get_inner(k.number_type)) else {
                    return Err(Error::new(
                        ruby.exception_key_error(),
                        "key not found: \"number_type\"",
                    ));
                };
                append_to_s(&mut buf, Some(number_type))?;
                buf.push(b'+');
                push_py_bool(&mut buf, truthy(next.get(is_unit_key)));
                push(k.number_type_next_is_unit, &mut buf);
            }

            tags.write_centered_ngram(i, &mut buf);
            push(k.pos_ngram_centered, &mut buf);

            pairs.concat(&whole)?;
            ends.push(pairs.len());
        }
        Ok(ends)
    }

    /// Pushes each context feature value of every token to `values`, in token
    /// order, and returns their context features.
    fn context_values(
        &self,
        features: RArray,
        values: &ScratchArray,
    ) -> Result<ContextValues, Error> {
        let mut context_values = ContextValues::default();
        let mut name = Vec::with_capacity(32);
        for i in 0..features.len() {
            let token: RHash = features.entry(i as isize)?;
            token.foreach(|key: Value, value: Value| {
                if let Some(key) = RString::from_value(key) {
                    name.clear();
                    extend_from_rstring(&mut name, key);
                    if let Some(feature) = self.layout.context_feature(&name) {
                        context_values.push(feature);
                        values.push(value);
                    }
                }
                Ok(ForEach::Continue)
            })?;
            context_values.end_token();
        }
        Ok(context_values)
    }

    /// Pushes each token's context features and part of speech n-grams to
    /// `pairs` and returns the end offset of each token's pairs.
    fn context_features(
        &self,
        ruby: &Ruby,
        features: RArray,
        tags: &PosTags,
        pairs: &ScratchArray,
    ) -> Result<Vec<usize>, Error> {
        let values = ScratchArray::with_capacity(ruby, features.len() * 24);
        let context_values = self.context_values(features, &values)?;
        let mut buf: Vec<u8> = Vec::with_capacity(64);
        let mut ends = Vec::with_capacity(features.len());

        for i in 0..features.len() {
            for (&offset, keys) in self.layout.offsets().iter().zip(&self.offset_keys) {
                for (position, feature) in self.layout.copies(&context_values, i, offset) {
                    let value: Value = values.entry(position)?;
                    pairs.push_pair(ruby.get_inner(keys.context[feature.index()]), value);
                }
                if tags.write_context_ngram(i, offset, &mut buf) {
                    pairs.push_pair(
                        ruby.get_inner(keys.pos_ngram),
                        ruby.enc_str_new(&buf[..], ruby.utf8_encoding()),
                    );
                    buf.clear();
                }
            }
            ends.push(pairs.len());
        }
        Ok(ends)
    }
}

/// Inserts each token's slice of `pairs` into its Hash. The assembled keys never
/// occur among the common features, so every key is new to the Hash.
fn insert_each(features: RArray, pairs: &ScratchArray, ends: &[usize]) -> Result<(), Error> {
    let mut start = 0;
    for (i, &end) in ends.iter().enumerate() {
        let hash: RHash = features.entry(i as isize)?;
        pairs.insert_pairs_into(hash, start..end)?;
        start = end;
    }
    Ok(())
}

pub(crate) fn init(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("SentenceFeatureAssembler", ruby.class_object())?;
    class.define_singleton_method("new", function!(RbSentenceFeatureAssembler::new, 3))?;
    class.define_method("assemble", method!(RbSentenceFeatureAssembler::assemble, 3))?;
    Ok(())
}
