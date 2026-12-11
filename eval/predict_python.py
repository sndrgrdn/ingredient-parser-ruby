"""Parse each {"sentence": ...} row of a JSONL file with the Python ingredient-parser.

Writes one {"sentence": ..., "names": [...]} row per input row, using default options.
Run with the ingredient-parser checkout on the Python path.
"""

import argparse
import json
import sys
import time

from ingredient_parser import parse_ingredient


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sentences")
    parser.add_argument("predictions")
    args = parser.parse_args()

    started = time.perf_counter()
    count = 0
    with open(args.sentences, encoding="utf-8") as source, open(args.predictions, "w", encoding="utf-8") as target:
        for line in source:
            sentence = json.loads(line)["sentence"]
            names = [name.text for name in parse_ingredient(sentence).name]
            target.write(json.dumps({"sentence": sentence, "names": names}, ensure_ascii=False) + "\n")
            count += 1
    print(f"parsed {count} sentences in {time.perf_counter() - started:.1f}s", file=sys.stderr)


if __name__ == "__main__":
    main()
