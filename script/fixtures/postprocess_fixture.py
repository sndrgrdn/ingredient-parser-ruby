"""Record the Python PostProcessor's input and output for the Ruby parity test.

For every sentence, run the Python PreProcessor and tagger exactly as
en/parser.py:parse_ingredient_en does, record the LabelledTokens fed to
PostProcessor, then run PostProcessor on a fresh copy of those tokens for each
option set in CONFIGS and record the canonical ParsedIngredient (the form in
docs/parity.md), plus the tokens and consumed indices PostProcessor leaves
behind.

Run from the root of the strangetom/ingredient-parser checkout:

    python <gem>/script/fixtures/postprocess_fixture.py all OUT.jsonl.gz
        every training sentence and corpus line (scratch differential)
    python <gem>/script/fixtures/postprocess_fixture.py fixture <gem>/test/fixtures/postprocess/sentences.jsonl.gz
        the committed sample: SAMPLE_SIZE seeded random sentences, plus enough
        sentences that every line of en/postprocess.py and dataclasses.py any
        sentence executes, and every BEHAVIOURS flag any sentence shows, is hit by
        at least COVERAGE_DEPTH of them, plus the SYNTHETIC token sequences
"""

import copy
import gzip
import json
import multiprocessing
import os
import random
import sqlite3
import sys
from fractions import Fraction

import pint

from ingredient_parser.dataclasses import (
    CompositeIngredientAmount,
    IngredientAmount,
    IngredientText,
    LabelledToken,
    ParsedIngredient,
)
from ingredient_parser.en._loaders import load_parser_model
from ingredient_parser.en.postprocess import PostProcessor
from ingredient_parser.en.preprocess import PreProcessor

# A JSON array of recipes, each with an "ingredients" array of strings.
CORPUS = os.environ.get("INGREDIENT_PARSER_CORPUS")
SEED = 20261210
SAMPLE_SIZE = 1000
COVERAGE_DEPTH = 3
TRACED_FILES = ("ingredient_parser/en/postprocess.py", "ingredient_parser/dataclasses.py")

CONFIGS = {
    "default": {},
    "string_units": {"string_units": True},
    "no_separate_names": {"separate_names": False},
    "keep_stop_words": {"discard_isolated_stop_words": False},
    "imperial": {"volumetric_units_system": "imperial"},
    "metric": {"volumetric_units_system": "metric"},
    "australian": {"volumetric_units_system": "australian"},
    "japanese": {"volumetric_units_system": "japanese"},
}

# Branches no training sentence or corpus line reaches: custom units (1-3),
# singular and approximate composite and fallback amounts (4, 5), and a name
# group that is only a stop word (6).
SYNTHETIC = [
    {
        "id": 1,
        "sentence": "2 Zehen Knoblauch",
        "custom_units": {"Zehen": "Zehe"},
        "tokens": [
            ("2", "CD", "QTY", 0.99, False),
            ("Zehe", "NN", "UNIT", 0.98, True),
            ("Knoblauch", "NN", "B_NAME_TOK", 0.97, False),
        ],
    },
    {
        "id": 2,
        "sentence": "Zehen Knoblauch",
        "custom_units": {"Zehen": "Zehe"},
        "tokens": [
            ("Zehe", "NN", "UNIT", 0.98, True),
            ("Knoblauch", "NN", "B_NAME_TOK", 0.97, False),
        ],
    },
    {
        "id": 3,
        "sentence": "1 Zehe Knoblauch, Zehen entfernt",
        "custom_units": {"Zehen": "Zehe"},
        "tokens": [
            ("1", "CD", "QTY", 0.99, False),
            ("Zehe", "NN", "UNIT", 0.98, False),
            ("Knoblauch", "NN", "B_NAME_TOK", 0.97, False),
            (",", ",", "PUNC", 0.99, False),
            ("Zehe", "NN", "COMMENT", 0.6, True),
            ("entfernt", "VBN", "COMMENT", 0.7, False),
        ],
    },
    {
        "id": 4,
        "sentence": "each about 1 lb 2 oz potatoes",
        "tokens": [
            ("each", "DT", "COMMENT", 0.8, False),
            ("about", "IN", "COMMENT", 0.9, False),
            ("1", "CD", "QTY", 0.99, False),
            ("lb", "NN", "UNIT", 0.98, False),
            ("2", "CD", "QTY", 0.97, False),
            ("oz", "NN", "UNIT", 0.96, False),
            ("potatoes", "NNS", "B_NAME_TOK", 0.95, False),
        ],
    },
    {
        "id": 5,
        "sentence": "2 pounds or so each potatoes",
        "tokens": [
            ("2", "CD", "QTY", 0.99, False),
            ("pound", "NNS", "UNIT", 0.98, True),
            ("or", "CC", "COMMENT", 0.7, False),
            ("so", "RB", "COMMENT", 0.75, False),
            ("each", "DT", "COMMENT", 0.8, False),
            ("potatoes", "NNS", "B_NAME_TOK", 0.95, False),
        ],
    },
    {
        "id": 6,
        "sentence": "1 cup the milk",
        "tokens": [
            ("1", "CD", "QTY", 0.99, False),
            ("cup", "NN", "UNIT", 0.98, False),
            ("the", "NN", "B_NAME_TOK", 0.6, False),
            ("milk", "NN", "B_NAME_TOK", 0.95, False),
        ],
    },
]


def load_sentences():
    with sqlite3.connect("train/data/training.sqlite3") as db:
        rows = db.execute("SELECT source, id, sentence FROM en ORDER BY id").fetchall()
    sentences = [(source, id_, sentence) for source, id_, sentence in rows]
    if not CORPUS:
        sys.exit("Set INGREDIENT_PARSER_CORPUS to the recipe corpus JSON file.")
    with open(CORPUS, "rb") as f:
        recipes = json.load(f)
    seen = {}
    for recipe in recipes:
        for line in recipe["ingredients"]:
            if line not in seen:
                seen[line] = len(seen) + 1
    sentences += [("corpus", id_, line) for line, id_ in seen.items()]
    return sentences


def canonical_value(value):
    if isinstance(value, Fraction):
        return f"{value.numerator}/{value.denominator}"
    if isinstance(value, str):
        return value
    raise TypeError(f"Unexpected quantity type {type(value).__name__}")


def value_type(value):
    if isinstance(value, Fraction):
        return "Fraction"
    if isinstance(value, pint.Unit):
        return "Unit"
    if isinstance(value, str):
        return "str"
    raise TypeError(f"Unexpected value type {type(value).__name__}")


def canonical_text(obj):
    if obj is None:
        return None
    assert type(obj) is IngredientText
    return {
        "text": obj.text,
        "confidence": obj.confidence,
        "starting_index": obj.starting_index,
    }


def canonical_amount(obj):
    if type(obj) is IngredientAmount:
        return {
            "type": "IngredientAmount",
            "quantity": canonical_value(obj.quantity),
            "quantity_type": value_type(obj.quantity),
            "quantity_max": canonical_value(obj.quantity_max),
            "quantity_max_type": value_type(obj.quantity_max),
            "unit": str(obj.unit),
            "unit_type": value_type(obj.unit),
            "text": obj.text,
            "confidence": obj.confidence,
            "starting_index": obj.starting_index,
            "unit_system": obj.unit_system.value,
            "APPROXIMATE": obj.APPROXIMATE,
            "SINGULAR": obj.SINGULAR,
            "RANGE": obj.RANGE,
            "MULTIPLIER": obj.MULTIPLIER,
            "PREPARED_INGREDIENT": obj.PREPARED_INGREDIENT,
        }
    assert type(obj) is CompositeIngredientAmount
    return {
        "type": "CompositeIngredientAmount",
        "amounts": [canonical_amount(a) for a in obj.amounts],
        "join": obj.join,
        "subtractive": obj.subtractive,
        "text": obj.text,
        "confidence": obj.confidence,
        "starting_index": obj.starting_index,
        "unit_system": obj.unit_system.value,
    }


def canonical_parsed(obj):
    assert type(obj) is ParsedIngredient
    return {
        "name": [canonical_text(n) for n in obj.name],
        "size": canonical_text(obj.size),
        "amount": [canonical_amount(a) for a in obj.amount],
        "preparation": canonical_text(obj.preparation),
        "comment": canonical_text(obj.comment),
        "purpose": canonical_text(obj.purpose),
        "foundation_foods": [],
        "sentence": obj.sentence,
    }


def token_row(t):
    return [t.index, t.text, t.pos_tag, t.label, t.score, t.plural]


def labelled_tokens(sentence):
    tagger = load_parser_model()
    processed = PreProcessor(sentence, custom_units={})
    features = processed.sentence_features()
    labels, scores = zip(*tagger.tag_from_features(features, True))
    return [
        LabelledToken(
            index=token.index,
            text=token.text,
            pos_tag=token.pos_tag,
            label=label,
            score=score,
            plural=token.index in processed.singularised_indices,
        )
        for token, label, score in zip(processed.tokenized_sentence, labels, scores)
    ]


def postprocess(sentence, tokens, custom_units=None, lines=None):
    results = {}
    for name, options in CONFIGS.items():
        p = PostProcessor(sentence, copy.deepcopy(tokens), custom_units or {}, **options)
        if lines is not None:
            sys.settrace(tracer(lines))
        try:
            parsed = canonical_parsed(p.parsed)
        except Exception as e:
            parsed = {"error": {"class": type(e).__name__, "message": str(e)}}
        finally:
            sys.settrace(None)
        results[name] = {
            "parsed": parsed,
            "tokens_after": [token_row(t) for t in p.tokens],
            "consumed": p.consumed,
        }
    return results


def tracer(lines):
    def local(frame, event, arg):
        if event == "line":
            lines.add(f"{frame.f_code.co_filename.rsplit('/', 1)[-1]}:{frame.f_lineno}")
        return local

    def global_(frame, event, arg):
        if frame.f_code.co_filename.endswith(TRACED_FILES):
            return local
        return None

    return global_


def behaviours(rec):
    results = rec["results"]
    default = results["default"]
    flags = set()
    if len(default["tokens_after"]) < len(rec["tokens"]):
        flags.add("string_number_tokens_removed")
    if any(row[5] for row in rec["tokens"]):
        flags.add("plural_token")
    for name, result in results.items():
        if name != "default" and result["parsed"] != default["parsed"]:
            flags.add(f"differs_from_default:{name}")
    if len(set(default["consumed"])) < len(default["consumed"]):
        flags.add("consumed_duplicates")
    return flags


def record(item, trace=False):
    source, id_, sentence = item
    tokens = labelled_tokens(sentence)
    lines = set() if trace else None
    rec = {
        "source": source,
        "id": id_,
        "sentence": sentence,
        "tokens": [token_row(t) for t in tokens],
        "results": postprocess(sentence, tokens, lines=lines),
    }
    if trace:
        return rec, lines | behaviours(rec)
    return rec


def traced_record(item):
    return record(item, trace=True)


def select(traced):
    rng = random.Random(SEED)
    order = list(range(len(traced)))
    rng.shuffle(order)
    chosen = set(order[:SAMPLE_SIZE])
    hits = {}
    for i in chosen:
        for feature in traced[i][1]:
            hits[feature] = hits.get(feature, 0) + 1
    for i in order[SAMPLE_SIZE:]:
        if any(hits.get(f, 0) < COVERAGE_DEPTH for f in traced[i][1]):
            chosen.add(i)
            for feature in traced[i][1]:
                hits[feature] = hits.get(feature, 0) + 1
    return sorted(chosen)


def synthetic_record(case):
    tokens = [
        LabelledToken(index=i, text=t, pos_tag=p, label=l, score=s, plural=pl)
        for i, (t, p, l, s, pl) in enumerate(case["tokens"])
    ]
    return {
        "source": "synthetic",
        "id": case["id"],
        "sentence": case["sentence"],
        "custom_units": case.get("custom_units", {}),
        "tokens": [token_row(t) for t in tokens],
        "results": postprocess(case["sentence"], tokens, case.get("custom_units")),
    }


def write(path, records):
    with open(path, "wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as f:
        for r in records:
            f.write(json.dumps(r, ensure_ascii=False).encode("utf-8") + b"\n")


def main(mode, output_path):
    sentences = load_sentences()
    with multiprocessing.get_context("spawn").Pool() as pool:
        if mode == "all":
            records = pool.map(record, sentences, chunksize=200)
        elif mode == "fixture":
            traced = pool.map(traced_record, sentences, chunksize=200)
            records = [traced[i][0] for i in select(traced)]
            records += [synthetic_record(case) for case in SYNTHETIC]
        else:
            raise SystemExit(f"unknown mode {mode}")
    write(output_path, records)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
