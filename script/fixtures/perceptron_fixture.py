"""Generate test/fixtures/perceptron/nltk_pos_tags.json.gz.

Samples 500 sentences from the upstream training database with a fixed seed and
records NLTK's pos_tag output for each, as the oracle for test/test_perceptron.rb.

Run from the root of the strangetom/ingredient-parser checkout:

    python <gem>/script/fixtures/perceptron_fixture.py <gem>/test/fixtures/perceptron/nltk_pos_tags.json.gz
"""

import gzip
import json
import random
import sqlite3
import sys

from nltk import pos_tag

SEED = 20260101
SAMPLE_SIZE = 500


def main(output_path: str) -> None:
    with sqlite3.connect("train/data/training.sqlite3") as conn:
        rows = conn.execute("SELECT id, tokens FROM en ORDER BY id").fetchall()
    conn.close()

    sample = random.Random(SEED).sample(rows, SAMPLE_SIZE)
    sentences = []
    for row_id, tokens_json in sample:
        tokens = json.loads(tokens_json)
        sentences.append(
            {
                "id": row_id,
                "tokens": tokens,
                "tags": [list(pair) for pair in pos_tag(tokens)],
            }
        )

    payload = json.dumps(sentences, ensure_ascii=False).encode("utf-8")
    with open(output_path, "wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as f:
        f.write(payload)


if __name__ == "__main__":
    main(sys.argv[1])
