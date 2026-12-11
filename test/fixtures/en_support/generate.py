#!/usr/bin/env python3
"""Generate the En support parity fixture from the Python ingredient-parser.

Run from the ingredient-parser checkout root with its venv:

    python <gem>/test/fixtures/en_support/generate.py <gem>/test/fixtures/en_support/parity.json.gz

The sentence pool holds every training sentence, every intermediate string the
Python pipeline passes to a ported regex or function while parsing them, and
adversarial mutations with non-ASCII digits, white space and case variants.
"""

import gzip
import hashlib
import json
import random
import sqlite3
import struct
import sys
from fractions import Fraction

import ingredient_parser.en._constants as constants
import ingredient_parser.en._regex as rx
import ingredient_parser.en._tokenize as tok
import ingredient_parser.en._utils as utils
import ingredient_parser.en.postprocess as postprocess
import ingredient_parser.en.preprocess as preprocess
from ingredient_parser import parse_ingredient
from ingredient_parser.en._loaders import load_embeddings_model

CHUNK = 512
ORIGINAL_TO_FRAC = utils.to_frac
ORIGINAL_PLURALISE_UNITS = utils.pluralise_units

REGEX_NAMES = [
    "FRACTION_PARTS_PATTERN",
    "QUANTITY_UNITS_PATTERN",
    "UNITS_QUANTITY_PATTERN",
    "UNITS_HYPHEN_QUANTITY_PATTERN",
    "STRING_QUANTITY_HYPHEN_PATTERN",
    "STRING_RANGE_PATTERN",
    "FRACTION_SPLIT_AND_PATTERN",
    "DUPE_UNIT_RANGES_PATTERN",
    "QUANTITY_X_PATTERN",
    "EXPANDED_RANGE",
    "CURRENCY_PATTERN",
    "HYPHEN_SPLIT_NAME_PATTERN",
    "INCH_SIZE_PATTERN",
    "UNITS_WITH_TRAILING_PERIOD",
    "PLURAL_UNIT_PATTERN",
    "WORD_SHAPE_RUN_PATTERN",
]
TOKENIZE_REGEX_NAMES = [
    "WHITESPACE_TOKENISER",
    "PUNCTUATION_TOKENISER",
    "FULL_STOP_TOKENISER",
    "TRAILING_FULL_STOP",
]


def regexes():
    out = {f"Regex::{n}": getattr(rx, n) for n in REGEX_NAMES}
    out |= {f"Tokenize::{n}": getattr(tok, n) for n in TOKENIZE_REGEX_NAMES}
    for word, (pattern, _) in constants.STRING_NUMBERS_REGEXES.items():
        out[f"Constants::STRING_NUMBERS_REGEXES[{word}]"] = pattern
    for i, (pattern, _) in enumerate(utils.UNIT_REPLACEMENTS):
        out[f"Utils::UNIT_REPLACEMENTS[{i}]"] = pattern
    return out


def enc(value) -> str:
    if value is None:
        return "n"
    if value is True:
        return "t"
    if value is False:
        return "f"
    if isinstance(value, str):
        return f"s{len(value)}:{value}"
    if isinstance(value, int):
        return f"i{value};"
    if isinstance(value, Fraction):
        return f"r{value.numerator}/{value.denominator};"
    if isinstance(value, float):
        return "d" + struct.pack(">d", value).hex() + ";"
    if isinstance(value, (list, tuple)):
        return "[" + "".join(enc(v) for v in value) + "]"
    if isinstance(value, BaseException):
        return "e" + type(value).__name__ + ";"
    raise TypeError(type(value))


def digests(fn, inputs):
    out = []
    for start in range(0, len(inputs), CHUNK):
        h = hashlib.sha256()
        for item in inputs[start : start + CHUNK]:
            try:
                result = fn(item)
            except (ValueError, ZeroDivisionError) as e:
                result = e
            h.update(enc(result).encode("utf-8", "surrogatepass"))
        out.append(h.hexdigest())
    return out


def finditer(pattern):
    return lambda s: [
        [m.start(), m.end(), *m.groups()] for m in pattern.finditer(s)
    ]


class Recorder:
    """Wrap a compiled pattern and record every string passed to it."""

    def __init__(self, pattern, sink):
        self._pattern = pattern
        self._sink = sink

    def __getattr__(self, name):
        attr = getattr(self._pattern, name)
        if not callable(attr):
            return attr

        def wrapper(*args, **kwargs):
            for a in args:
                if isinstance(a, str):
                    self._sink.add(a)
            return attr(*args, **kwargs)

        return wrapper


def record_function(module, name, sink):
    original = getattr(module, name)

    def wrapper(*args, **kwargs):
        if args and isinstance(args[0], str):
            sink.add(args[0])
        return original(*args, **kwargs)

    setattr(module, name, wrapper)


def mutate(sentence: str, rng: random.Random) -> str:
    digit_bases = [0x0660, 0x06F0, 0x0966, 0xFF10, 0x1D7CE, 0x1D7EC]
    spaces = ["\xa0", "\u2009", "\u3000", "\x1c", "\x1f", "\x85", "\t", "\n", "\u2028", "\u200b"]
    letters = {"k": "\u212a", "s": "\u017f", "i": "\u0131", "I": "\u0130", "K": "\u212a"}
    base = rng.choice(digit_bases)
    out = []
    for ch in sentence:
        r = rng.random()
        if ch.isdigit() and r < 0.3:
            out.append(chr(base + int(ch)))
        elif ch == " " and r < 0.15:
            out.append(rng.choice(spaces))
        elif ch in letters and r < 0.3:
            out.append(letters[ch])
        elif ch.isalpha() and r < 0.03:
            out.append(ch + "\u0301")
        elif ch.isalpha() and r < 0.05:
            out.append(rng.choice("éßσςΣ²½ⅫΩ"))
        else:
            out.append(ch)
    if rng.random() < 0.2:
        out.append("\n")
    return "".join(out)


HANDWRITTEN = [
    "2\u212ag flour",
    "1 \u212ag sugar",
    "\u017fix-cups milk",
    "two-gla\u017f\u017fes wine",
    "two-glaßes wine",
    "one-\u0130nch piece",
    "1ml\n",
    '12"\n',
    "garnish.\n",
    "No. 1\n",
    "U.S.",
    "a.b.",
    "e.g.\n",
    "1 tbsp.\n",
    "1\u00a0to\u00a02 cups",
    "1\u2009or\u20092 tbsp",
    "١ and ١/٢ cups",
    "٣ to ٤ cups",
    "１ and １/２ cups",
    "2 cups and/or 3 tbsp",
    "2 AND / OR 3",
    "ONE-CUP",
    "TWO-\u212aG",
    "(\u00a0$1.99**\u3000)",
    "(€ 1,99)",
    "red- or white-wine",
    "red-\u00a0or\u00a0white-wine",
    "100 g - 200 g",
    "100 g\u00a0-\u00a0200 g",
    "0.5 x\n",
    "2 \u212a\n",
    "3cmx2cm",
    "3 ½ cups",
    "",
    " ",
    "\n",
    "x",
    "-",
    "00",
    "1-",
    "-1",
    "1--2",
    "1e3",
    "1_000",
    "1__000",
    ".5",
    "5.",
    "nan",
    "-nan",
    "inf",
    "-inf",
    "infinity",
    "#1$0",
    "1/0",
    "1 / 2",
    " 3 ",
    "\u00a03\u00a0",
    "١.٥",
    "𝟏𝟐",
    "²",
    "Ⅻ",
]


def main():
    out_path = sys.argv[1]

    con = sqlite3.connect("train/data/training.sqlite3")
    raw = sorted({r[0] for r in con.execute("SELECT sentence FROM en")})

    captured = {name: set() for name in regexes()}
    for name in REGEX_NAMES:
        if hasattr(preprocess, name):
            setattr(preprocess, name, Recorder(getattr(rx, name), captured[f"Regex::{name}"]))
    for word, (pattern, sub) in list(postprocess.STRING_NUMBERS_REGEXES.items()):
        postprocess.STRING_NUMBERS_REGEXES[word] = (
            Recorder(pattern, captured[f"Constants::STRING_NUMBERS_REGEXES[{word}]"]),
            sub,
        )
    funcs = {
        "tokenize": set(),
        "combine_quantities_split_by_and": set(),
        "replace_string_range": set(),
        "numeric?": set(),
        "pluralise_units": set(),
        "to_frac": set(),
        "convert_to_pint_unit": set(),
    }
    record_function(preprocess, "tokenize", funcs["tokenize"])
    record_function(preprocess, "is_numeric", funcs["numeric?"])
    for module in (preprocess, postprocess):
        record_function(module, "combine_quantities_split_by_and", funcs["combine_quantities_split_by_and"])
        record_function(module, "replace_string_range", funcs["replace_string_range"])
    record_function(postprocess, "pluralise_units", funcs["pluralise_units"])
    record_function(utils, "pluralise_units", funcs["pluralise_units"])
    record_function(utils, "to_frac", funcs["to_frac"])
    original_convert = utils.convert_to_pint_unit

    def convert_wrapper(unit, volumetric_units_system="us_customary"):
        funcs["convert_to_pint_unit"].add(unit)
        return original_convert(unit, volumetric_units_system)

    utils.convert_to_pint_unit = convert_wrapper
    factory_calls = {}
    original_factory = utils.ingredient_amount_factory

    def factory_wrapper(*args, **kwargs):
        key = json.dumps([args, sorted(kwargs.items())], default=str)
        factory_calls.setdefault(key, (args, kwargs))
        return original_factory(*args, **kwargs)

    postprocess.ingredient_amount_factory = factory_wrapper

    for sentence in raw:
        parse_ingredient(sentence)

    rng = random.Random(20261210)
    adversarial = sorted(set(HANDWRITTEN) | {mutate(s, rng) for s in rng.sample(raw, 4000)})
    for sentence in adversarial:
        try:
            parse_ingredient(sentence)
        except Exception:  # noqa: BLE001 - adversarial input may crash Python
            pass

    sentences = set(raw) | set(adversarial) | funcs["tokenize"]
    for strings in captured.values():
        sentences |= strings
    sentences |= funcs["combine_quantities_split_by_and"] | funcs["replace_string_range"]
    sentences = sorted(sentences)

    tokens = set(HANDWRITTEN)
    for sentence in sentences:
        tokens.update(tok.tokenize(sentence))
    tokens |= funcs["numeric?"] | funcs["pluralise_units"] | funcs["to_frac"]
    tokens |= funcs["convert_to_pint_unit"]
    shapes = set()
    for token in tokens:
        shapes.add(token.translate(constants.ASCII_SHAPE_TABLE))
    tokens = sorted(tokens | shapes)

    cases = {}

    def add(name, pool, fn):
        inputs = sentences if pool == "sentences" else tokens
        cases[name] = {"pool": pool, "digests": digests(fn, inputs)}

    for name, pattern in regexes().items():
        add(name, "sentences", finditer(pattern))
        add(name + "@tokens", "tokens", finditer(pattern))
    add("Tokenize.tokenize", "sentences", tok.tokenize)
    add("Tokenize.split_full_stops", "tokens", lambda t: tok.split_full_stops([t]))
    add("Utils.combine_quantities_split_by_and", "sentences", utils.combine_quantities_split_by_and)
    add("Utils.replace_string_range", "sentences", utils.replace_string_range)
    add("Utils.pluralise_units", "sentences", lambda s: ORIGINAL_PLURALISE_UNITS(s, {}))
    add("Utils.pluralise_units@tokens", "tokens", lambda s: ORIGINAL_PLURALISE_UNITS(s, {}))
    custom = {"blarg": "blargs", "Pinch": "Pinches", "cup": "CUPS"}
    add("Utils.pluralise_units[custom]@tokens", "tokens", lambda s: ORIGINAL_PLURALISE_UNITS(s, custom))
    add("Utils.numeric?@tokens", "tokens", utils.is_numeric.__wrapped__)
    add("Utils.to_frac@tokens", "tokens", ORIGINAL_TO_FRAC.__wrapped__)
    add("Utils.python_strip@tokens", "tokens", str.strip)

    units = sorted(constants.FLATTENED_UNITS_LIST | {"cup", "foo", "c", "tablespoon", "pints"})
    synonym_pairs = [[a, b] for a in units for b in units if utils.is_unit_synonym(a, b)]

    pint_units = sorted(funcs["convert_to_pint_unit"] | set(HANDWRITTEN) | set(units))
    convert = {}
    for system in ["us_customary", "imperial", "metric", "australian", "japanese"]:
        rows = []
        for unit in pint_units:
            try:
                result = original_convert.__wrapped__(unit, system)
                rows.append(["unit", str(result)] if not isinstance(result, str) else ["str", result])
            except Exception as e:  # noqa: BLE001
                rows.append(["error", type(e).__name__])
        convert[system] = rows

    factory = []
    calls = list(factory_calls.values())
    by_quantity = {}
    for args, kwargs in calls:
        by_quantity.setdefault(kwargs.get("quantity"), (args, kwargs))
    sample = list(by_quantity.values()) + random.Random(7).sample(calls, 1500)
    for args, kwargs in sample:
        kwargs = dict(kwargs, string_units=True)
        try:
            amount = original_factory(*args, **kwargs)
        except (ValueError, ZeroDivisionError) as e:
            factory.append(
                {
                    "args": [args, {k: v for k, v in kwargs.items() if k != "custom_units"}],
                    "custom_units": kwargs.get("custom_units"),
                    "expected": enc(e),
                }
            )
            continue
        factory.append(
            {
                "args": [args, {k: v for k, v in kwargs.items() if k != "custom_units"}],
                "custom_units": kwargs.get("custom_units"),
                "expected": enc(
                    [
                        amount.quantity,
                        amount.quantity_max,
                        amount.unit,
                        amount.text,
                        amount.confidence,
                        amount.starting_index,
                        amount.APPROXIMATE,
                        amount.SINGULAR,
                        amount.RANGE,
                        amount.MULTIPLIER,
                        amount.PREPARED_INGREDIENT,
                    ]
                ),
            }
        )

    rounding_rng = random.Random(6)
    rounding_inputs = [rounding_rng.random() for _ in range(2000)]
    rounding_inputs += [i / 2e6 for i in range(0, 2_000_001, 997)]
    rounding = [[x.hex(), round(x, 6).hex()] for x in rounding_inputs]

    model = load_embeddings_model()
    model._binarize_vectors()
    words = list(model.index)
    vectors = hashlib.sha256()
    binarized = hashlib.sha256()
    for word in words:
        vectors.update(enc([word, [float(v) for v in model[word]]]).encode())
        binarized.update(enc([word, model.binarized_vectors[word]]).encode())

    def as_json(value):
        if isinstance(value, (set, frozenset)):
            return sorted(as_json(v) for v in value)
        if isinstance(value, dict):
            return [[as_json(k), as_json(v)] for k, v in value.items()]
        if isinstance(value, (list, tuple)):
            return [as_json(v) for v in value]
        return value

    constant_names = [
        "UNITS", "FLATTENED_UNITS_LIST", "UNITS_RINDEX", "SIZES", "STRING_NUMBERS",
        "UNICODE_FRACTIONS_TO_TEXT", "STOP_WORDS", "APPROXIMATE_PREFIXES",
        "APPROXIMATE_SUFFIXES", "SINGULAR_TOKENS", "PREPARED_INGREDIENT_TOKENS",
        "UNIT_SYNONYMS", "LENGTH_UNITS", "DIMENSIONS", "INDEFINITE_QUANTIFIERS",
        "OPEN_BRACKET", "CLOSE_BRACKET", "BREAKS", "OR_TOKENS",
    ]
    constant_values = {n: as_json(getattr(constants, n)) for n in constant_names}
    constant_values["ASCII_SHAPE_TABLE"] = [
        [chr(k), v] for k, v in constants.ASCII_SHAPE_TABLE.items()
    ]

    fixture = {
        "chunk": CHUNK,
        "sentences": sentences,
        "tokens": tokens,
        "cases": cases,
        "synonym_units": units,
        "synonym_pairs": synonym_pairs,
        "convert_to_pint_unit": {"units": pint_units, "results": convert},
        "ingredient_amount_factory": factory,
        "round6": rounding,
        "glove": {
            "vocab_size": model.vocab_size,
            "dimension": model.dimension,
            "vectors_sha256": vectors.hexdigest(),
            "binarized_sha256": binarized.hexdigest(),
        },
        "constants": constant_values,
    }
    with gzip.open(out_path, "wt", encoding="utf-8", compresslevel=9) as f:
        json.dump(fixture, f, ensure_ascii=False, separators=(",", ":"))


if __name__ == "__main__":
    main()
