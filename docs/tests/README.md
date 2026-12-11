# Ported tests

The 585 pytest cases of ingredient-parser 2.10.0 (`tests/`, commit `fdc314e`) are ported to Minitest, one test method per pytest case, with the same inputs and expected values. Every case is ported; none is skipped.

| Python tests | Cases | Ruby tests | Details |
| --- | ---: | --- | --- |
| `tests/preprocess/` | 220 | `test/preprocess/` | [preprocess.md](preprocess.md) |
| `tests/postprocess/` | 132 | `test/postprocess/` | [postprocess-parser.md](postprocess-parser.md) |
| `tests/parser/` | 82 | `test/parser/` | [postprocess-parser.md](postprocess-parser.md) |
| `tests/test_common.py`, `test_utils.py`, `test_tokenize.py`, `test_perceptron.py` | 100 | `test/test_common.rb`, `test_utils.rb`, `test_tokenize.rb`, `test_perceptron.rb` | [core-foundationfoods.md](core-foundationfoods.md) |
| `tests/foundationfoods/` | 51 | `test/foundationfoods/` | [core-foundationfoods.md](core-foundationfoods.md) |
| **Total** | **585** | | |

Deviations are naming only (CamelCase class names, `test_` prefixes, two upstream classes that reused another file's name) plus one change in sampling: `test_perceptron.py` tags 500 random training sentences per run, and the port uses a fixed, seeded sample of 500 recorded with NLTK (`script/fixtures/perceptron_fixture.py`), because Ruby cannot read the training database without a SQLite gem.

The rest of `test/` holds the port's own parity tests: differential fixtures recorded from Python for each module (`test/fixtures/`, generators in `script/fixtures/` and `test/units/support/`).
