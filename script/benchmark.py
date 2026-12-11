"""Time the Python library on the distinct ingredient lines of a recipe corpus.

Run from the ingredient-parser checkout root with the venv Python:
  python /path/to/script/benchmark.py LINES.json [--foundation-foods]

Prints one JSON object: load seconds (first parse, which loads the models),
parse seconds for the remaining lines, and lines per second.
"""

import argparse
import json
import resource
import time

from ingredient_parser import parse_ingredient


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("recipes")
    parser.add_argument("--foundation-foods", action="store_true")
    args = parser.parse_args()

    with open(args.recipes, encoding="utf-8") as file:
        recipes = json.load(file)
    lines = list(dict.fromkeys(line for recipe in recipes for line in recipe["ingredients"]))

    start = time.perf_counter()
    parse_ingredient(lines[0], foundation_foods=args.foundation_foods)
    load = time.perf_counter() - start

    start = time.perf_counter()
    for line in lines[1:]:
        parse_ingredient(line, foundation_foods=args.foundation_foods)
    parse = time.perf_counter() - start

    print(
        json.dumps(
            {
                "implementation": "python",
                "foundation_foods": args.foundation_foods,
                "lines": len(lines),
                "load_seconds": round(load, 3),
                "parse_seconds": round(parse, 3),
                "lines_per_second": round((len(lines) - 1) / parse, 1),
                "max_rss_mb": round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 2**20, 1),
            }
        )
    )


if __name__ == "__main__":
    main()
