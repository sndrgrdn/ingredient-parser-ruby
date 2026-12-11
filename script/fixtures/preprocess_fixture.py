"""Dump PreProcessor output from the Python library, for the Ruby port's parity checks.

For each sentence, records the input, the normalised sentence, the tokens, POS tags,
singularised indices and the full per-token feature dicts (as [key, value] pairs, so
key order is kept), or the error the constructor or sentence_features() raised.

Sentences: every row of train/data/training.sqlite3 table en, in id order, then the
distinct `ingredients` lines of the corpus recipes, in order of first occurrence.

Run from the root of the strangetom/ingredient-parser checkout:

    # Everything, for the differential (script/preprocess_parity.rb reads it):
    python <gem>/script/fixtures/preprocess_fixture.py all /tmp/ip-preprocess/python.jsonl.gz

    # The committed fixture: a fixed-seed sample plus the edge cases listed below:
    python <gem>/script/fixtures/preprocess_fixture.py fixture \
        <gem>/test/fixtures/preprocess/preprocess.jsonl.gz
"""

import gzip
import json
import multiprocessing
import os
import random
import sqlite3
import sys

from ingredient_parser.en.preprocess import PreProcessor

# A JSON array of recipes, each with an "ingredients" array of strings.
CORPUS = os.environ.get("INGREDIENT_PARSER_CORPUS")
SEED = 20260611
SAMPLE_SIZE = 800

# Inputs whose handling mattered while porting, by text: Python-specific string
# semantics, html entities, quirks of the structure features.
EDGE_CASES = [
    "1/2 cup chicken broth",
    "&frac12; cup warm water (105&deg;F) &amp; &#189; tsp &#x2153; &notit; &#0; &#128;",
    "1 &AMP cup &lt&gt; &copy2 &#1114112; &#xD800; &#65535;",
    "2 ΟΔΟΣ cups ΣΑΣ",
    "1 lb 80/20 ground beef",
    "1\t1/2 cups flour",
    "1 ½ cups milk, plus 1⁄2 cup cream",
    "2 garlic cloves or 1 tsp garlic powder",
    "1 large sweet or Yukon Gold potato",
    "2 tbsp olive, vegetable, or sunflower oil",
    "1kg floury potatoes, such as King Edward or Maris Piper, peeled",
    "1 2 inch (5 cm) long piece of ginger, ¼ in / 5 mm thick",
    "1 tablespoon red- or white-wine vinegar",
    "227 g - 283.5 g/8-10 oz duck breast",
    "8 x 450 g/1 lb live lobsters",
    "1 medium ripe banana (about 4 oz), mashed; or half the amount",
    "2 slabs of bacon, 1 slab bacon, 100 gram flour, gram flour",
    "béchamel sauce, crème fraîche, Ångström",
    "or 2 cups",
    ", , ;",
    "(",
    "   ",
    "one dozen eggs",
    "2 x 400g cans chopped tomatoes",
    "1-2 tsp.  chilli flakes (optional)",
    "3 ½-4 lb chicken",
]


def load_sentences():
    with sqlite3.connect("train/data/training.sqlite3") as db:
        rows = db.execute("SELECT source, id, sentence FROM en ORDER BY id").fetchall()
    sentences = [(source, id_, sentence) for source, id_, sentence in rows]
    seen = {}
    if not CORPUS:
        sys.exit("Set INGREDIENT_PARSER_CORPUS to the recipe corpus JSON file.")
    with open(CORPUS, "rb") as f:
        for recipe in json.load(f):
            for line in recipe["ingredients"]:
                if line not in seen:
                    seen[line] = len(seen) + 1
    sentences += [("corpus", id_, line) for line, id_ in seen.items()]
    return sentences


def error(exc):
    return {"class": type(exc).__name__, "message": str(exc)}


def record(item):
    source, id_, sentence = item
    out = {"source": source, "id": id_, "sentence": sentence}
    try:
        p = PreProcessor(sentence)
    except Exception as exc:
        out["error"] = error(exc)
        return out
    out["normalised"] = p.sentence
    out["tokens"] = [t.text for t in p.tokenized_sentence]
    out["pos"] = [t.pos_tag for t in p.tokenized_sentence]
    out["singularised_indices"] = p.singularised_indices
    try:
        out["features"] = [list(map(list, f.items())) for f in p.sentence_features()]
    except Exception as exc:
        out["features_error"] = error(exc)
    return out


def write(path, records):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as f:
        for rec in records:
            line = json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n"
            f.write(line.encode("utf-8"))


def main(mode, path):
    sentences = load_sentences()
    if mode == "all":
        with multiprocessing.get_context("spawn").Pool() as pool:
            records = pool.imap(record, sentences, chunksize=256)
            write(path, records)
    elif mode == "fixture":
        sample = random.Random(SEED).sample(sentences, SAMPLE_SIZE)
        sample.sort(key=lambda item: sentences.index(item))
        edge = [("edge", i + 1, s) for i, s in enumerate(EDGE_CASES)]
        write(path, [record(item) for item in sample + edge])
    else:
        raise SystemExit(f"unknown mode {mode!r}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
