"""Build gold files and training-overlap reports for the outside-data evaluation.

Writes, under DATA_DIR:
  tasteset/lines.jsonl       one row per TASTEset ingredient line with gold FOOD entities
  <dataset>/sentences.jsonl  the distinct sentences to feed to a parser
  overlap.json               training-overlap counts per dataset
"""

import argparse
import ast
import csv
import json
import sqlite3
import sys
from collections import Counter
from pathlib import Path

from normalise import sentence_key

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DATA_DIR = ROOT / "tmp" / "eval"


class TrainingIndex:
    def __init__(self, path: Path):
        with sqlite3.connect(path) as connection:
            rows = connection.execute("SELECT source, sentence FROM en").fetchall()
        self.exact = {}
        self.normalised = {}
        for source, sentence in rows:
            self.exact.setdefault(sentence, source)
            self.normalised.setdefault(sentence_key(sentence), source)
        self.size = len(rows)

    def overlap(self, sentence: str) -> dict | None:
        if sentence in self.exact:
            return {"kind": "exact", "training_source": self.exact[sentence]}
        source = self.normalised.get(sentence_key(sentence))
        if source is not None:
            return {"kind": "normalised", "training_source": source}
        return None


def overlap_summary(overlaps: list[dict | None]) -> dict:
    kinds = Counter(o["kind"] if o else "none" for o in overlaps)
    sources = Counter(o["training_source"] for o in overlaps if o)
    return {
        "total": len(overlaps),
        "exact": kinds["exact"],
        "normalised_only": kinds["normalised"],
        "overlapping": kinds["exact"] + kinds["normalised"],
        "by_training_source": dict(sorted(sources.items())),
    }


def write_jsonl(path: Path, rows) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as file:
        for row in rows:
            file.write(json.dumps(row, ensure_ascii=False) + "\n")


def write_sentences(path: Path, sentences) -> None:
    write_jsonl(path, ({"sentence": s} for s in dict.fromkeys(sentences)))


def tasteset_lines(csv_path: Path, index: TrainingIndex) -> list[dict]:
    lines = []
    with csv_path.open(encoding="utf-8", newline="") as file:
        for recipe, row in enumerate(csv.DictReader(file)):
            text = row["ingredients"]
            entities = []
            for entity in json.loads(row["ingredients_entities"]):
                spans = ast.literal_eval(entity["span"].replace(", ]", "]"))
                entities.append(
                    {
                        "type": entity["type"],
                        "text": " ".join(text[start:end] for start, end in spans),
                        "start": spans[0][0],
                    }
                )
            offset = 0
            for number, raw_line in enumerate(text.split("\n")):
                line_end = offset + len(raw_line)
                sentence = raw_line.strip()
                if sentence:
                    in_line = [e for e in entities if offset <= e["start"] < line_end]
                    lines.append(
                        {
                            "id": f"tasteset:{recipe}:{number}",
                            "sentence": sentence,
                            "food": [e["text"] for e in in_line if e["type"] == "FOOD"],
                            "entities": [{"type": e["type"], "text": e["text"]} for e in in_line],
                            "training_overlap": index.overlap(sentence),
                        }
                    )
                offset = line_end + 1
    return lines


def corpus_lines(json_path: Path) -> list[str]:
    recipes = json.loads(json_path.read_text(encoding="utf-8"))
    return list(dict.fromkeys(line for recipe in recipes for line in recipe["ingredients"]))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--data-dir", type=Path, default=DEFAULT_DATA_DIR)
    parser.add_argument("--training", type=Path, required=True, help="train/data/training.sqlite3 of an ingredient-parser checkout.")
    parser.add_argument("--corpus", type=Path, help="JSON array of recipes, each with an \"ingredients\" array.")
    args = parser.parse_args()

    data = args.data_dir
    index = TrainingIndex(args.training)
    report = {"training_sentences": index.size}

    tasteset_csv = data / "TASTEset-2.0" / "data" / "TASTEset.csv"
    if tasteset_csv.exists():
        lines = tasteset_lines(tasteset_csv, index)
        write_jsonl(data / "tasteset" / "lines.jsonl", lines)
        write_sentences(data / "tasteset" / "sentences.jsonl", (line["sentence"] for line in lines))
        report["tasteset"] = overlap_summary([line["training_overlap"] for line in lines])
        report["tasteset"]["recipes"] = len({line["id"].rsplit(":", 1)[0] for line in lines})
    else:
        print(f"tasteset: {tasteset_csv} missing, skipped", file=sys.stderr)

    if args.corpus and args.corpus.exists():
        lines = corpus_lines(args.corpus)
        report["corpus"] = overlap_summary([index.overlap(line) for line in lines])
    else:
        print(f"corpus: {args.corpus} missing, skipped", file=sys.stderr)

    (data / "overlap.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
