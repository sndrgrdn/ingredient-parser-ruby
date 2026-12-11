"""Score parser names against TASTEset FOOD entities.

Predictions are a JSONL file of {"sentence": ..., "names": [...]} rows, produced by
predict_python.py or predict_ruby.rb. Prints a Markdown report and optionally writes
the metrics and every categorised miss as JSON.
"""

import argparse
import json
import random
import re
import sys
from collections import Counter, defaultdict

from normalise import name_key, name_tokens, singular_key

EXAMPLE_SEED = 0
LONGER = "boundary: name longer than gold"


def read_jsonl(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as file:
        return [json.loads(line) for line in file]


def keys(texts) -> list[str]:
    return list(dict.fromkeys(k for k in (name_key(t) for t in texts) if k))


def singular_tokens(key: str) -> set[str]:
    return set(singular_key(key).split())


def same_tokens(p: str, g: str) -> bool:
    return name_tokens(p) == name_tokens(g)


def same_singular(p: str, g: str) -> bool:
    return singular_key(p) == singular_key(g)


def contains_gold(p: str, g: str) -> bool:
    return singular_tokens(g) <= singular_tokens(p)


def pair_off(predicted: list[str], gold: list[str], match) -> tuple[list[tuple[str, str]], list[str], list[str]]:
    """Pair predicted and gold names one-to-one, first match wins, in gold order."""
    predicted_left = list(predicted)
    pairs, gold_left = [], []
    for g in gold:
        p = next((p for p in predicted_left if match(p, g)), None)
        if p is None:
            gold_left.append(g)
        else:
            predicted_left.remove(p)
            pairs.append((p, g))
    return pairs, predicted_left, gold_left


def token_counts(predicted: list[str], gold: list[str]) -> tuple[int, int, int]:
    p = Counter(t for name in predicted for t in name_tokens(name))
    g = Counter(t for name in gold for t in name_tokens(name))
    return sum(p.values()), sum(g.values()), sum((p & g).values())


class Tally:
    def __init__(self):
        self.counts = defaultdict(Counter)

    def add(self, measure: str, predicted: int, gold: int, matched: int) -> None:
        self.counts[measure].update(predicted=predicted, gold=gold, matched=matched)

    def metrics(self) -> dict:
        result = {}
        for measure, c in self.counts.items():
            precision = c["matched"] / c["predicted"] if c["predicted"] else 0.0
            recall = c["matched"] / c["gold"] if c["gold"] else 0.0
            f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
            result[measure] = {
                "predicted": c["predicted"],
                "gold": c["gold"],
                "matched": c["matched"],
                "precision": round(precision, 4),
                "recall": round(recall, 4),
                "f1": round(f1, 4),
            }
        return result


def boundary_kind(p: str, g: str) -> str:
    predicted, gold = singular_tokens(p), singular_tokens(g)
    if gold < predicted:
        return LONGER
    if predicted < gold:
        return "boundary: name shorter than gold"
    return "boundary: spans cross"


def false_negative_kind(text: str, g: str, predicted: list[str]) -> str:
    if not predicted:
        return "false negative: no name predicted"
    lowered = text.casefold()
    first = name_tokens(g)[0] if name_tokens(g) else g
    found = re.search(rf"\b{re.escape(first)}", lowered)
    if found:
        bracket = lowered.rfind("(", 0, found.start())
        if bracket != -1 and ")" not in lowered[bracket : found.start()]:
            return "false negative: inside brackets"
        alternative = re.search(r"\bor\b", lowered)
        if alternative and alternative.start() < found.start():
            return "false negative: alternative after 'or'"
    return "false negative: other names predicted"


def categorise(
    text: str, predicted: list[str], gold: list[str], other_entities: list[dict]
) -> list[tuple[str, str | None, str | None]]:
    """Return (category, predicted, gold) for every predicted or gold name without an exact match."""
    _, predicted_left, gold_left = pair_off(predicted, gold, str.__eq__)
    misses = []
    for category, match in (("punctuation/spacing only", same_tokens), ("plural/singular", same_singular)):
        pairs, predicted_left, gold_left = pair_off(predicted_left, gold_left, match)
        misses += [(category, p, g) for p, g in pairs]

    candidates = sorted(
        (
            (-len(singular_tokens(p) & singular_tokens(g)), i, j)
            for i, p in enumerate(predicted_left)
            for j, g in enumerate(gold_left)
        ),
    )
    paired_p, paired_g = set(), set()
    for negative_overlap, i, j in candidates:
        if negative_overlap == 0 or i in paired_p or j in paired_g:
            continue
        paired_p.add(i)
        paired_g.add(j)
        misses.append((boundary_kind(predicted_left[i], gold_left[j]), predicted_left[i], gold_left[j]))

    for i, p in enumerate(predicted_left):
        if i in paired_p:
            continue
        entity = next((e for e in other_entities if singular_tokens(p) & singular_tokens(name_key(e["text"]))), None)
        category = f"false positive: gold labels it {entity['type']}" if entity else "false positive: no gold entity"
        misses.append((category, p, None))

    for j, g in enumerate(gold_left):
        if j in paired_g:
            continue
        misses.append((false_negative_kind(text, g, predicted), None, g))
    return misses


def score_units(units: list[dict]) -> dict:
    tally = Tally()
    misses = defaultdict(list)
    extra_words = Counter()
    for unit in units:
        predicted, gold = unit["predicted"], unit["gold"]
        for measure, match in (("exact", str.__eq__), ("plural-insensitive", same_singular), ("contains gold", contains_gold)):
            tally.add(measure, len(predicted), len(gold), len(pair_off(predicted, gold, match)[0]))
        tally.add("token", *token_counts(predicted, gold))
        other_entities = unit.get("other_entities", [])
        for category, p, g in categorise(unit["text"], predicted, gold, other_entities):
            if category == LONGER:
                extra_words.update(extra_word_labels(p, g, other_entities))
            misses[category].append(
                {
                    "unit": unit["id"],
                    "text": unit["text"],
                    "predicted": p,
                    "gold": g,
                    "names": predicted,
                    "gold_names": gold,
                }
            )
    ordered = dict(sorted(misses.items(), key=lambda item: (-len(item[1]), item[0])))
    return {
        "units": len(units),
        "metrics": tally.metrics(),
        "longer_name_extra_words": dict(extra_words.most_common()),
        "misses": ordered,
    }


def extra_word_labels(p: str, g: str, other_entities: list[dict]) -> list[str]:
    """Label each word a too-long name adds to its gold name with the gold entity type that holds it."""
    if not other_entities:
        return []
    return [
        next((e["type"] for e in other_entities if token in name_tokens(name_key(e["text"]))), "no gold entity")
        for token in name_tokens(p)
        if token not in name_tokens(g)
    ]


def tasteset_units(gold_rows: list[dict], names: dict, include_overlap: bool, gold_types: set[str]) -> list[dict]:
    return [
        {
            "id": row["id"],
            "text": row["sentence"],
            "predicted": keys(names[row["sentence"]]),
            "gold": keys(e["text"] for e in row["entities"] if e["type"] in gold_types),
            "other_entities": [e for e in row["entities"] if e["type"] not in gold_types],
        }
        for row in gold_rows
        if include_overlap or not row["training_overlap"]
    ]


def report(dataset: str, scored: dict, examples: int) -> str:
    lines = [f"## {dataset}", ""]
    for label, result in scored.items():
        lines += [f"### {label} ({result['units']} units)", ""]
        lines += [
            "| measure | predicted | gold | matched | precision | recall | F1 |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
        for measure, m in result["metrics"].items():
            lines.append(
                f"| {measure} | {m['predicted']} | {m['gold']} | {m['matched']} "
                f"| {m['precision']:.3f} | {m['recall']:.3f} | {m['f1']:.3f} |"
            )
        lines.append("")
    label, primary = next(iter(scored.items()))
    lines += [f"### Misses: {label}", "", "| category | count |", "| --- | ---: |"]
    lines += [f"| {category} | {len(items)} |" for category, items in primary["misses"].items()]
    lines.append("")
    if primary["longer_name_extra_words"]:
        lines += [
            "### Extra words in names longer than gold, by gold entity type",
            "",
            "| gold entity type | words |",
            "| --- | ---: |",
        ]
        lines += [f"| {kind} | {count} |" for kind, count in primary["longer_name_extra_words"].items()]
        lines.append("")
    rng = random.Random(EXAMPLE_SEED)
    for category, items in primary["misses"].items():
        lines += [f"#### {category}", ""]
        distinct = list({(item["text"], item["predicted"], item["gold"]): item for item in items}.values())
        for item in rng.sample(distinct, min(examples, len(distinct))):
            pair = f"name {json.dumps(item['predicted'], ensure_ascii=False)}, gold {json.dumps(item['gold'], ensure_ascii=False)}"
            if dataset == "tasteset":
                pair += (
                    f" (all names {json.dumps(item['names'], ensure_ascii=False)},"
                    f" all gold {json.dumps(item['gold_names'], ensure_ascii=False)})"
                )
            lines.append(f"- `{item['text']}`: {pair}")
        lines.append("")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("dataset", choices=["tasteset"])
    parser.add_argument("gold")
    parser.add_argument("predictions")
    parser.add_argument("--examples", type=int, default=5)
    parser.add_argument("--json", help="write metrics and all misses to this path")
    args = parser.parse_args()

    names = {row["sentence"]: row["names"] for row in read_jsonl(args.predictions)}
    rows = read_jsonl(args.gold)
    try:
        scored = {
            "FOOD, excluding training overlap": score_units(tasteset_units(rows, names, False, {"FOOD"})),
            "FOOD + TRADE_NAME, excluding training overlap": score_units(
                tasteset_units(rows, names, False, {"FOOD", "TRADE_NAME"})
            ),
            "FOOD, all lines": score_units(tasteset_units(rows, names, True, {"FOOD"})),
        }
    except KeyError as error:
        sys.exit(f"no prediction for sentence {error}")

    print(report(args.dataset, scored, args.examples))
    if args.json:
        with open(args.json, "w", encoding="utf-8") as file:
            json.dump(scored, file, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
