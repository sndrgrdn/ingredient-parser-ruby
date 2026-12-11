#!/usr/bin/env python3
"""Write golden parse results of the Python ingredient-parser for the parity check.

Run with the venv Python from the root of the ingredient-parser checkout so that it
imports the checkout. See docs/parity.md for the canonical form and the file layout.
"""

import argparse
import functools
import gzip
import hashlib
import json
import multiprocessing
import os
import platform
import sqlite3
import sys
import time
from fractions import Fraction

import pint

import ingredient_parser
from ingredient_parser import inspect_parser, parse_ingredient
from ingredient_parser.dataclasses import (
    CompositeIngredientAmount,
    FoundationFood,
    IngredientAmount,
    IngredientText,
    ParsedIngredient,
)

DEFAULT_OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tmp", "golden")
TRAINING_DB = "train/data/training.sqlite3"
FORMAT_VERSION = 1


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
    if type(obj) is not IngredientText:
        raise TypeError(f"Unexpected text type {type(obj).__name__}")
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
    if type(obj) is CompositeIngredientAmount:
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
    raise TypeError(f"Unexpected amount type {type(obj).__name__}")


def canonical_foundation_food(obj):
    if type(obj) is not FoundationFood:
        raise TypeError(f"Unexpected foundation food type {type(obj).__name__}")
    return {
        "text": obj.text,
        "confidence": obj.confidence,
        "fdc_id": obj.fdc_id,
        "category": obj.category,
        "data_type": obj.data_type,
        "url": obj.url,
        "name_index": obj.name_index,
    }


def canonical_parsed(obj):
    if type(obj) is not ParsedIngredient:
        raise TypeError(f"Unexpected parse result type {type(obj).__name__}")
    return {
        "name": [canonical_text(n) for n in obj.name],
        "size": canonical_text(obj.size),
        "amount": [canonical_amount(a) for a in obj.amount],
        "preparation": canonical_text(obj.preparation),
        "comment": canonical_text(obj.comment),
        "purpose": canonical_text(obj.purpose),
        "foundation_foods": [canonical_foundation_food(f) for f in obj.foundation_foods],
        "sentence": obj.sentence,
    }


def canonical_error(exc):
    return {"error": {"class": type(exc).__name__, "message": str(exc)}}


def default_outcomes(item):
    source, id_, sentence = item
    key = {"source": source, "id": id_, "sentence": sentence}

    try:
        debug = inspect_parser(sentence)
        pre = debug.PreProcessor
        # PostProcessor.parsed mutates token scores, so read the tokens before it
        # is ever accessed. inspect_parser does not access it.
        post_tokens = debug.PostProcessor.tokens
        inspect = {
            "tokens": [t.text for t in pre.tokenized_sentence],
            "pos": [t.pos_tag for t in pre.tokenized_sentence],
            "labels": [t.label for t in post_tokens],
            "scores": [float(t.score) for t in post_tokens],
        }
    except Exception as exc:
        pre = None
        inspect = canonical_error(exc)

    if pre is None:
        features = inspect
    else:
        try:
            features = pre.sentence_features()
        except Exception as exc:
            features = canonical_error(exc)

    try:
        parsed = canonical_parsed(parse_ingredient(sentence))
    except Exception as exc:
        parsed = canonical_error(exc)

    return (
        {**key, "inspect": inspect, "parsed": parsed},
        {**key, "features": features},
    )


def parsed_outcome(item, foundation_foods):
    _, _, sentence = item
    try:
        parsed = canonical_parsed(
            parse_ingredient(sentence, foundation_foods=foundation_foods)
        )
    except Exception as exc:
        parsed = canonical_error(exc)
    return dumps(parsed)


def dumps(record):
    return json.dumps(record, ensure_ascii=False, allow_nan=True, separators=(",", ":"))


def load_sentences(corpus_path):
    with sqlite3.connect(TRAINING_DB) as db:
        rows = db.execute("SELECT source, id, sentence FROM en ORDER BY id").fetchall()
    sentences = [(source, id_, sentence) for source, id_, sentence in rows]

    with open(corpus_path, "rb") as f:
        raw = f.read()
    seen = {}
    for recipe in json.loads(raw):
        for line in recipe["ingredients"]:
            if line not in seen:
                seen[line] = len(seen) + 1
    sentences += [("corpus", id_, line) for line, id_ in seen.items()]

    with open(TRAINING_DB, "rb") as f:
        db_sha = hashlib.sha256(f.read()).hexdigest()
    inputs = {
        "training_sqlite3_sha256": db_sha,
        "corpus_path": corpus_path,
        "corpus_sha256": hashlib.sha256(raw).hexdigest(),
    }
    return sentences, inputs


def spawn_pool(workers, hash_seed):
    """Start workers whose str hashes, and so set iteration order, use hash_seed."""
    os.environ["PYTHONHASHSEED"] = str(hash_seed)
    return multiprocessing.get_context("spawn").Pool(workers)


def progress(count, total):
    if count % 10000 == 0:
        print(f"  {count}/{total}", file=sys.stderr, flush=True)


def parsed_pass(sentences, foundation_foods, workers, hash_seed):
    fn = functools.partial(parsed_outcome, foundation_foods=foundation_foods)
    started = time.perf_counter()
    results = []
    with spawn_pool(workers, hash_seed) as pool:
        for result in pool.imap(fn, sentences, chunksize=64):
            results.append(result)
            progress(len(results), len(sentences))
    return results, time.perf_counter() - started


def collect_variants(sentences, foundation_foods, args, manifest):
    mode = "ff" if foundation_foods else "default"
    primary = None
    variants = {}
    for seed in [args.hash_seed, *args.variant_seeds]:
        print(f"{mode} parse, PYTHONHASHSEED={seed}", file=sys.stderr)
        results, seconds = parsed_pass(sentences, foundation_foods, args.workers, seed)
        manifest["seconds"][f"{mode}_parse_seed_{seed}"] = seconds
        if primary is None:
            primary = results
            continue
        for i, result in enumerate(results):
            if result != primary[i] and result not in variants.setdefault(i, []):
                variants[i].append(result)
    variants = {i: v for i, v in variants.items() if v}
    manifest["sentences_with_variants"][mode] = len(variants)
    return primary, variants


def with_variants(record, variants):
    if variants:
        record["parsed_variants"] = [json.loads(v) for v in variants]
    return record


def open_gz(path):
    return gzip.open(path, "wt", encoding="utf-8", compresslevel=6)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", default=DEFAULT_OUT_DIR)
    parser.add_argument("--corpus", required=True, help="JSON array of recipes, each with an \"ingredients\" array.")
    parser.add_argument("--workers", type=int, default=os.cpu_count())
    parser.add_argument("--limit", type=int, help="Only the first N sentences.")
    parser.add_argument("--skip-ff", action="store_true", help="Skip ff.jsonl.gz.")
    parser.add_argument(
        "--hash-seed", type=int, default=0, help="PYTHONHASHSEED of the golden run."
    )
    parser.add_argument(
        "--variant-seeds",
        type=lambda v: [int(x) for x in v.split(",") if x],
        default=list(range(1, 13)),
        help="Extra PYTHONHASHSEEDs whose differing parse results are kept as variants.",
    )
    args = parser.parse_args()

    if not os.path.exists(TRAINING_DB):
        sys.exit(f"Run from the ingredient-parser checkout root ({TRAINING_DB} missing).")

    sentences, inputs = load_sentences(args.corpus)
    if args.limit:
        sentences = sentences[: args.limit]
    os.makedirs(args.out_dir, exist_ok=True)

    counts = {}
    for source, _, _ in sentences:
        counts[source] = counts.get(source, 0) + 1
    manifest = {
        "format_version": FORMAT_VERSION,
        "ingredient_parser_version": ingredient_parser.__version__,
        "ingredient_parser_path": os.path.dirname(ingredient_parser.__file__),
        "python": platform.python_version(),
        "pint": pint.__version__,
        "workers": args.workers,
        "hash_seed": args.hash_seed,
        "variant_seeds": args.variant_seeds,
        "sentences_with_variants": {},
        "sentences": len(sentences),
        "sources": counts,
        "inputs": inputs,
        "files": {},
        "seconds": {},
    }

    default_parsed, default_variants = collect_variants(
        sentences, False, args, manifest
    )

    print("default stages", file=sys.stderr)
    started = time.perf_counter()
    default_path = os.path.join(args.out_dir, "default.jsonl.gz")
    features_path = os.path.join(args.out_dir, "features.jsonl.gz")
    with (
        open_gz(default_path) as default_file,
        open_gz(features_path) as features_file,
        spawn_pool(args.workers, args.hash_seed) as pool,
    ):
        results = pool.imap(default_outcomes, sentences, chunksize=64)
        for i, (record, features) in enumerate(results):
            if dumps(record["parsed"]) != default_parsed[i]:
                sys.exit(f"Sentence {record['source']}/{record['id']} parsed "
                         "differently in two runs with the same hash seed.")
            record = with_variants(record, default_variants.get(i))
            default_file.write(dumps(record) + "\n")
            features_file.write(dumps(features) + "\n")
            progress(i + 1, len(sentences))
    manifest["seconds"]["default_stages"] = time.perf_counter() - started
    manifest["files"]["default"] = "default.jsonl.gz"
    manifest["files"]["features"] = "features.jsonl.gz"

    if not args.skip_ff:
        ff_parsed, ff_variants = collect_variants(sentences, True, args, manifest)
        with open_gz(os.path.join(args.out_dir, "ff.jsonl.gz")) as ff_file:
            for i, (source, id_, sentence) in enumerate(sentences):
                record = {"source": source, "id": id_, "sentence": sentence}
                record["parsed"] = json.loads(ff_parsed[i])
                ff_file.write(dumps(with_variants(record, ff_variants.get(i))) + "\n")
        manifest["files"]["ff"] = "ff.jsonl.gz"

    with open(os.path.join(args.out_dir, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(json.dumps(manifest["seconds"]), file=sys.stderr)


if __name__ == "__main__":
    main()
