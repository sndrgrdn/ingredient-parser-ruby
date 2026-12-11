"""Generate test/fixtures/foundation_foods/match_foundation_foods.json.gz.

Collects every distinct (tokens, pos_tags) input that parse_ingredient passes to
match_foundation_foods for the training sentences and the corpus lines (with
foundation_foods=True, separate_names True and False), runs match_foundation_foods on
each under PYTHONHASHSEED=0, classifies the path each match takes, and writes a seeded
sample that covers every path, the inputs whose result depends on the hash seed, and
inputs with non-ASCII, hyphenated or numeric tokens.

Run from the root of the strangetom/ingredient-parser checkout:

    python <gem>/script/fixtures/foundation_foods_fixture.py <gem>/test/fixtures/foundation_foods/match_foundation_foods.json.gz

The script re-runs itself with PYTHONHASHSEED=0, and once with PYTHONHASHSEED=1 to find
the seed-dependent inputs. --names FILE reuses (or creates) a gzipped JSON Lines file of
the collected inputs, which saves the parsing pass.
"""

import argparse
import gzip
import json
import os
import random
import sqlite3
import subprocess
import sys

SEED = 20260101
PER_CATEGORY = 30
CORPUS = os.environ.get("INGREDIENT_PARSER_CORPUS")
# The sentences of tests/foundationfoods/test_foundation_foods.py. Their names are
# always included in the fixture.
TEST_SENTENCES = [
    "1 egg",
    "2 eggs",
    "1 tbsp salt",
    "4 cloves garlic, crushed",
    "½ yellow bell pepper, chopped",
    "8 large strawberries, hulled and halved",
    "1 cup white wine",
    "1 lg yellow onion, chopped",
    "3 red chili peppers, seeded and finely chopped",
    "1/2 teaspoon ground ginger",
    "2 large red onions, sliced",
    "3 skinless, boneless chicken breasts, chopped into 2 cm cubes",
    "200 g canned chopped tomatoes",
    "4 tbsp tomato ketchup",
    "small handful fresh parsley, leaves picked and chopped",
    "2 red or green peppers",
    "2 cooked red or green peppers",
    "salt and black pepper",
    "24 leaves fresh basil or dried basil",
    "250 ml hot beef or chicken stock",
    "twelve bonbons",
    "1 waxgourd",
    "200 g lionfish",
    "1 cup x",
    "2 cups olive or sunflower oil",
]


def collect_names(sentences):
    import ingredient_parser.en.postprocess as pp
    from ingredient_parser import parse_ingredient

    real = pp.match_foundation_foods
    seen = {}

    def spy(tokens, pos_tags, name_idx):
        seen.setdefault((tuple(tokens), tuple(pos_tags)), None)
        return real(tokens, pos_tags, name_idx)

    pp.match_foundation_foods = spy
    for sentence in sentences:
        parse_ingredient(sentence, foundation_foods=True)
        parse_ingredient(sentence, foundation_foods=True, separate_names=False)
    pp.match_foundation_foods = real
    return [{"tokens": list(t), "pos_tags": list(p)} for t, p in seen]


def corpus_sentences(corpus_path):
    with sqlite3.connect("train/data/training.sqlite3") as conn:
        sentences = [s for (s,) in conn.execute("SELECT sentence FROM en ORDER BY id")]
    with open(corpus_path, encoding="utf-8") as f:
        lines = {}
        for recipe in json.load(f):
            for line in recipe["ingredients"]:
                lines.setdefault(line, None)
    return sentences + list(lines)


def foundation_food_dict(ff):
    if ff is None:
        return None
    return {
        "text": ff.text,
        "confidence": ff.confidence,
        "fdc_id": ff.fdc_id,
        "category": ff.category,
        "data_type": ff.data_type,
        "url": ff.url,
        "name_index": ff.name_index,
    }


def run_matches(names, classify):
    """Match every name, returning (result, categories) per name."""
    import ingredient_parser.en.foundationfoods._foundationfoods as ffm
    from ingredient_parser.en.foundationfoods._bm25 import get_bm25_ranker
    from ingredient_parser.en.foundationfoods._fuzzy import get_fuzzy_ranker
    from ingredient_parser.en.foundationfoods._usif import get_usif_ranker

    # Load the rankers before the first match, so the first match does not depend on
    # which name it is (prepare_tokens' cached list is mutated by its caller).
    get_bm25_ranker()
    get_usif_ranker()
    fuzzy = get_fuzzy_ranker()

    trace = {}
    if classify:
        real = {
            name: getattr(ffm, name)
            for name in [
                "prepare_tokens",
                "consistent_top_result",
                "fuse_results",
                "determine_match_quality",
            ]
        }
        real_get_bm25 = ffm.get_bm25_ranker
        real_get_usif = ffm.get_usif_ranker
        real_fuzzy_rank = fuzzy.rank_matches

        def prepare_tokens(tokens):
            prepared = real["prepare_tokens"](tokens)
            trace["prepared"] = [t.token for t in prepared]
            return prepared

        class BM25Spy:
            def rank_matches(self, tokens, top_k):
                matches = real_get_bm25().rank_matches(tokens, top_k)
                trace["bm25"] = matches
                return matches

        class USIFSpy:
            def rank_matches(self, tokens, top_k):
                matches = real_get_usif().rank_matches(tokens, top_k)
                trace["usif"] = matches
                return matches

        def fuzzy_rank(tokens, fdc_ids=None):
            matches = real_fuzzy_rank(tokens, fdc_ids)
            trace["fuzzy"] = matches
            return matches

        def consistent_top_result(bm25, usif):
            result = real["consistent_top_result"](bm25, usif)
            trace["consistent"] = result is not None
            return result

        def fuse_results(*args, **kwargs):
            fused = real["fuse_results"](*args, **kwargs)
            trace["fused"] = fused
            return fused

        def determine_match_quality(*args):
            quality = real["determine_match_quality"](*args)
            trace["quality"] = quality.quality
            return quality

        ffm.prepare_tokens = prepare_tokens
        ffm.get_bm25_ranker = lambda: BM25Spy()
        ffm.get_usif_ranker = lambda: USIFSpy()
        ffm.consistent_top_result = consistent_top_result
        ffm.fuse_results = fuse_results
        ffm.determine_match_quality = determine_match_quality
        fuzzy.rank_matches = fuzzy_rank

    results = []
    for name in names:
        trace.clear()
        ff = ffm.match_foundation_foods(name["tokens"], name["pos_tags"], 0)
        result = foundation_food_dict(ff)
        results.append((result, categories(name, result, trace) if classify else []))
    return results


def categories(name, result, trace):
    cats = []
    tokens = name["tokens"]
    if any(not t.isascii() for t in tokens):
        cats.append("non_ascii_token")
    if any("-" in t for t in tokens):
        cats.append("hyphenated_token")
    if any(any(c.isnumeric() for c in t) for t in tokens):
        cats.append("numeric_token")
    if len(tokens) > 4:
        cats.append("long_name")

    if not trace.get("prepared"):
        return cats + ["no_prepared_tokens"]
    if "bm25" not in trace:
        return cats + ["override"]
    bm25 = trace["bm25"]
    if len(bm25) == 50 and len(set(round(m.score, 12) for m in bm25[-2:])) == 1:
        cats.append("bm25_tie_at_top_k")
    if "usif" not in trace:
        return cats + ["no_embedding_tokens" if bm25 else "no_embedding_tokens_no_bm25"]
    if not bm25:
        cats.append("bm25_empty")
    if len(trace["usif"]) > 50:
        cats.append("usif_tie_at_top_k")
    if trace.get("consistent"):
        return cats + ["consistent_top_result"]
    if "fuzzy" in trace:
        cats.append("fuzzy")
        fuzzy = trace["fuzzy"]
        if len(fuzzy) > 50 and fuzzy[49].score == fuzzy[50].score:
            cats.append("fuzzy_tie_at_top_n")
    else:
        cats.append("no_fuzzy")
    fused = trace["fused"]
    if fused[0].score == fused[1].score:
        cats.append("fused_tie")
    if "quality" not in trace:
        if result is None:
            cats.append(
                "rejected_tied_top_score"
                if fused[0].score == fused[1].score
                else "rejected_close_scores"
            )
        return cats
    cats.append("matched" if trace["quality"] == "good" else "rejected_poor_quality")
    return cats


def kernel_cases():
    """float32 kernels whose NumPy results depend on Apple libm and Accelerate."""
    import numpy as np

    rng = np.random.default_rng(SEED)
    x = (-rng.uniform(0, 130, 1_000_000)).astype(np.float32)
    exact = np.exp(x.astype(np.float64)).astype(np.float32)
    hard = x[np.exp(x) != exact]
    exp_inputs = np.concatenate([hard[:150], x[:50], np.array([-128, -103.97, -87.34, -1e-30], dtype=np.float32)])
    vectors = (rng.standard_normal((50, 35)) * rng.uniform(0.001, 3, (50, 1))).astype(np.float32)
    return {
        "expf": [[float(v), float(np.exp(v))] for v in exp_inputs],
        "sdot": [
            [v.tolist(), float(v.dot(v))] for v in (np.array(row, dtype=np.float32) for row in vectors)
        ],
    }


def write_gzip_json(path, payload):
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    with open(path, "wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as f:
        f.write(data)


def child(names_path, classify):
    with gzip.open(names_path, "rt", encoding="utf-8") as f:
        names = [json.loads(line) for line in f]
    results = run_matches(names, classify)
    json.dump(results, sys.stdout, ensure_ascii=False)


def run_child(names_path, seed, classify):
    env = dict(os.environ, PYTHONHASHSEED=str(seed))
    args = [sys.executable, __file__, "--child", names_path]
    if classify:
        args.append("--classify")
    out = subprocess.run(args, env=env, check=True, capture_output=True, text=True)
    return json.loads(out.stdout)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", nargs="?")
    parser.add_argument("--names", default=None)
    parser.add_argument("--corpus", default=CORPUS)
    parser.add_argument("--child", default=None)
    parser.add_argument("--classify", action="store_true")
    args = parser.parse_args()

    if args.child:
        child(args.child, args.classify)
        return

    names_path = args.names or "/tmp/foundation_foods_fixture_names.jsonl.gz"
    if not (args.names and os.path.exists(names_path)):
        with gzip.open(names_path, "wt", encoding="utf-8") as f:
            if not args.corpus:
                sys.exit("Pass --corpus or set INGREDIENT_PARSER_CORPUS.")
            for name in collect_names(corpus_sentences(args.corpus)):
                f.write(json.dumps(name, ensure_ascii=False) + "\n")
    with gzip.open(names_path, "rt", encoding="utf-8") as f:
        names = [json.loads(line) for line in f]
    test_names = collect_names(TEST_SENTENCES)
    test_keys = {(tuple(n["tokens"]), tuple(n["pos_tags"])) for n in test_names}
    known = {(tuple(n["tokens"]), tuple(n["pos_tags"])) for n in names}
    names += [n for n in test_names if (tuple(n["tokens"]), tuple(n["pos_tags"])) not in known]
    names_path = names_path + ".with-tests.jsonl.gz"
    with gzip.open(names_path, "wt", encoding="utf-8") as f:
        for name in names:
            f.write(json.dumps(name, ensure_ascii=False) + "\n")

    seed0 = run_child(names_path, 0, classify=True)
    seed1 = run_child(names_path, 1, classify=False)

    by_category = {}
    for i, ((result, cats), (other, _)) in enumerate(zip(seed0, seed1)):
        if result != other:
            cats = cats + ["hash_seed_dependent"]
        if (tuple(names[i]["tokens"]), tuple(names[i]["pos_tags"])) in test_keys:
            cats = cats + ["test_sentence"]
        for cat in cats:
            by_category.setdefault(cat, []).append(i)

    rng = random.Random(SEED)
    chosen = set()
    for cat in sorted(by_category):
        indices = by_category[cat]
        if cat == "test_sentence":
            chosen.update(indices)
        else:
            chosen.update(rng.sample(indices, min(PER_CATEGORY, len(indices))))

    cases = []
    for i in sorted(chosen):
        result, cats = seed0[i]
        if seed0[i][0] != seed1[i][0]:
            cats = cats + ["hash_seed_dependent"]
        if (tuple(names[i]["tokens"]), tuple(names[i]["pos_tags"])) in test_keys:
            cats = cats + ["test_sentence"]
        cases.append(
            {
                "tokens": names[i]["tokens"],
                "pos_tags": names[i]["pos_tags"],
                "categories": cats,
                "expected": result,
            }
        )
    write_gzip_json(
        args.output,
        {"hash_seed": 0, "inputs": len(names), "cases": cases, "kernels": kernel_cases()},
    )
    counts = {cat: len(indices) for cat, indices in sorted(by_category.items())}
    print(json.dumps({"inputs": len(names), "cases": len(cases), "categories": counts}, indent=1))


if __name__ == "__main__":
    main()
