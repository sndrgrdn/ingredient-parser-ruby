# Parity with the Python library

The gem must return what Python ingredient-parser 2.10.0 (commit `fdc314e`) returns for every sentence. Python is the judge: `script/golden.py` runs the Python library and writes its results as golden files, and `script/parity` runs the gem on the same sentences, converts each result to the canonical JSON form below and compares it field by field.

The parity score is the number of sentences whose gem result equals the golden result, out of the total, per source and overall. Every remaining difference is listed in `tmp/parity/` and must be explained in this document.

## Sentences

| Source | Sentences | Origin |
| --- | ---: | --- |
| `nyt` | 32,001 | `train/data/training.sqlite3`, table `en` |
| `allrecipes` | 16,980 | same |
| `cookstr` | 16,525 | same |
| `bbc` | 15,902 | same |
| `tc` | 6,317 | same |
| `ba` | 277 | same |
| `manual` | 158 | same |
| `corpus` | 33,230 | a JSON array of recipes, each with an `ingredients` array of strings, passed with `--corpus` (not included) |
| total | 121,390 | |

Training sentences keep their table `id`, in `id` order. Corpus sentences are the distinct strings (exact string equality, no normalisation) of every recipe's `ingredients` array, in order of first occurrence, numbered from 1. A sentence is identified by `source` and `id`; the same text can occur under several sources.

## Golden files

`script/golden.py` writes gzipped JSON Lines to `tmp/golden/` of the main checkout. The directory is gitignored and shared by all worktrees. Each file has one line per sentence, in the order above.

| File | Content | Options |
| --- | --- | --- |
| `default.jsonl.gz` | `inspect` stages and `parsed` result | defaults |
| `features.jsonl.gz` | per-token feature dicts | defaults |
| `ff.jsonl.gz` | `parsed` result | `foundation_foods=True` |
| `manifest.json` | format version, library, Python and pint versions, input SHA-256s, hash seeds, counts, runtimes | |

Every line starts with `"source"`, then has `"id"` and `"sentence"` (the input passed to the parser). `script/parity` relies on `"source"` being the first key to filter lines without parsing them.

- `default.jsonl.gz`: `{"source", "id", "sentence", "inspect", "parsed"}`, plus `"parsed_variants"` when present (see [Hash-seed variants](#hash-seed-variants)).
- `features.jsonl.gz`: `{"source", "id", "sentence", "features"}`.
- `ff.jsonl.gz`: `{"source", "id", "sentence", "parsed"}`, plus `"parsed_variants"` when present.

### Regenerating

```sh
cd path/to/strangetom/ingredient-parser
python \
  <gem>/script/golden.py
```

Options: `--out-dir DIR`, `--corpus PATH`, `--workers N` (default: CPU count), `--limit N` (first N sentences, for trying it out), `--skip-ff`, `--hash-seed N` (default 0), `--variant-seeds 1,2,...` (default 1 to 12).

It must run from the checkout root, which makes Python import the checkout and find `train/data/training.sqlite3`. Workers are spawned processes with `PYTHONHASHSEED` set, so a run is reproducible: two full runs with the same seeds produced byte-identical files, and a 3,000-sentence run gave the same files with 5 and 14 workers. The script checks this itself: the `parsed` result of the stage pass must equal the separate parse pass with the same seed, or it exits.

Runtime on this machine (14 workers, Python 3.14.11, pint 0.26.2), as recorded in `manifest.json`: 6.4 s per default parse pass, 32 s for the stage pass (`inspect_parser`, `sentence_features()` and `parse_ingredient`), 14 to 15 s per `foundation_foods=True` pass, 2 min 20 s in total with 4 variant seeds and 5 min with the default 12. In one process, the 33,230 corpus lines take 13.9 s without and 26.3 s with `foundation_foods=True`. No sentence raised an exception in either mode.

## Canonical form

The canonical form is plain JSON: objects with string keys, arrays, strings, numbers, booleans and `null`. Python writes it with `json.dumps(ensure_ascii=False, allow_nan=True)`; Ruby reads it with `JSON.parse(line, allow_nan: true)`.

### Values

| Python value | Canonical JSON |
| --- | --- |
| `str` | string, unchanged |
| `int` | integer |
| `float` | number written with Python's `repr`, which round-trips exactly to the same IEEE 754 double; Ruby parses it to the same `Float` |
| `bool` | `true` / `false` |
| `None` | `null` |
| `Fraction` | string `"numerator/denominator"` in lowest terms, always with the denominator: `Fraction(2)` is `"2/1"`, `Fraction(3, 2)` is `"3/2"`. This equals Ruby `"#{r.numerator}/#{r.denominator}"` for the equal `Rational` |
| `pint.Unit` | `str(unit)`, for example `"cup"`, `"fluid_ounce"`, `"imperial_pint"` |
| `UnitSystem` | its value, for example `"us_customary"`, `"none"` |

A quantity or unit that can be either type carries a type field: `"Fraction"` or `"str"` for quantities, `"Unit"` or `"str"` for units (Python type names). The Ruby converter writes `"ruby:<Class>"` for any other Ruby type, for example `"ruby:Integer"` when the gem returns `2` instead of `Rational(2, 1)`, so a type mismatch shows up as a difference instead of a crash.

### ParsedIngredient

All keys are always present.

```json
{
  "name": [IngredientText, ...],
  "size": IngredientText | null,
  "amount": [IngredientAmount | CompositeIngredientAmount, ...],
  "preparation": IngredientText | null,
  "comment": IngredientText | null,
  "purpose": IngredientText | null,
  "foundation_foods": [FoundationFood, ...],
  "sentence": "..."
}
```

`sentence` is `ParsedIngredient.sentence`, which Python sets to the input sentence, not the normalised one.

### IngredientText

```json
{"text": "red onion", "confidence": 0.997345, "starting_index": 7}
```

### IngredientAmount

```json
{
  "type": "IngredientAmount",
  "quantity": "3/2", "quantity_type": "Fraction",
  "quantity_max": "3/2", "quantity_max_type": "Fraction",
  "unit": "cup", "unit_type": "Unit",
  "text": "1½ cups",
  "confidence": 0.999984,
  "starting_index": 0,
  "unit_system": "us_customary",
  "APPROXIMATE": false, "SINGULAR": false, "RANGE": false,
  "MULTIPLIER": false, "PREPARED_INGREDIENT": true
}
```

A `str` quantity is written raw (`"quantity": "dozen", "quantity_type": "str"`). A string unit is written raw, including the empty string (`"unit": "", "unit_type": "str"`). The flag keys keep the Python field names.

### CompositeIngredientAmount

```json
{
  "type": "CompositeIngredientAmount",
  "amounts": [IngredientAmount, ...],
  "join": "",
  "subtractive": false,
  "text": "1 lb 2 oz",
  "confidence": 0.99,
  "starting_index": 0,
  "unit_system": "us_customary"
}
```

### FoundationFood

```json
{
  "text": "Onions, red, raw",
  "confidence": 1.0,
  "fdc_id": 790577,
  "category": "Vegetables and Vegetable Products",
  "data_type": "foundation_food",
  "url": "https://fdc.nal.usda.gov/food-details/790577/nutrients",
  "name_index": 0
}
```

Python's `FoundationFood.__eq__` compares only `fdc_id`; the canonical form compares every field.

### Stages

`inspect` holds what `inspect_parser(sentence)` exposes before the parse result is built:

```json
{"tokens": ["1#1$2", "cup", ...], "pos": ["CD", "NNS", ...],
 "labels": ["QTY", "UNIT", ...], "scores": [0.9999964231719807, ...]}
```

- `tokens`: `Token.text` of `PreProcessor.tokenized_sentence`.
- `pos`: `Token.pos_tag` of the same tokens.
- `labels`, `scores`: `LabelledToken.label` and `.score` of `PostProcessor.tokens`, read before `PostProcessor.parsed` is accessed, because `parsed` overwrites some scores (see [Python quirks](#python-quirks)).

`features` is `PreProcessor.sentence_features()` as a list with one object per token, values strings or booleans. Calling it after `inspect_parser` returns the same features the tagger used; this was checked on 4,390 training sentences by recording the first call.

### Errors

When a call raises, the outcome is `{"error": {"class": "ValueError", "message": "..."}}` in place of the stage or result: in `inspect` when `inspect_parser` raises (then `features` holds the same error), in `features` when `sentence_features()` raises, in `parsed` when `parse_ingredient` raises. The Ruby side maps `ArgumentError` to `"ValueError"` and keeps `TypeError` and other class names (porting rule 11). The current golden files contain no errors.

## Comparison

A sentence matches at a stage when the gem's canonical outcome equals the golden one by these rules:

- Objects match when they have the same keys and every value matches. Key order is ignored (it does not affect the model). A missing key differs from `null`.
- Arrays match when they have the same length and every element matches. A length difference is one difference at the array's path.
- Floats match only when bit-identical: `0.0` differs from `-0.0`, and NaN matches NaN. An integer never matches a float, so `1` differs from `1.0`.
- Strings, booleans and `null` match only the same type and value.
- An error outcome against a non-error outcome is one difference at `$`.

Paths look like `$.amount[0].unit` and `$[3].next_stem`.

### Stages compared

| `--stage` | Golden | Gem call |
| --- | --- | --- |
| `tokens` | `inspect.tokens` | `IngredientParser.inspect_parser(sentence).pre_processor.tokenized_sentence.map(&:text)` |
| `pos` | `inspect.pos` | `...pre_processor.tokenized_sentence.map(&:pos_tag)` |
| `labels` | `inspect.labels` and `inspect.scores` | `...post_processor.tokens.map(&:label)` and `.map(&:score)` |
| `features` | `features` | `...pre_processor.sentence_features` |
| `parsed` | `parsed` | `IngredientParser.parse_ingredient(sentence)` (`foundation_foods: true` with `--golden ff`) |

Each stage compares only its own field, so a token difference also shows up in the later stages of the same sentence. The `ff` golden has only the `parsed` stage.

The converter calls these gem readers (porting rules 5, 7 and 8): `ParsedIngredient#name`, `#size`, `#amount`, `#preparation`, `#comment`, `#purpose`, `#foundation_foods`, `#sentence`; `IngredientText#text`, `#confidence`, `#starting_index`; `IngredientAmount#quantity`, `#quantity_max`, `#unit`, `#text`, `#confidence`, `#starting_index`, `#unit_system`, `#approximate?`, `#singular?`, `#range?`, `#multiplier?`, `#prepared_ingredient?`; `CompositeIngredientAmount#amounts`, `#join`, `#subtractive`, `#text`, `#confidence`, `#starting_index`, `#unit_system`; `FoundationFood#text`, `#confidence`, `#fdc_id`, `#category`, `#data_type`, `#url`, `#name_index`. An amount that responds to `amounts` is a composite. A unit is `"Unit"` when it is an `IngredientParser::Units::Unit`, and its text is `unit.to_s`. `unit_system.to_s` must return the Python value (`"us_customary"`). Feature dicts must have String keys.

`post_processor.tokens` is read before anything calls `post_processor.parsed`, so the gem's `PostProcessor#parsed` must be lazy, as in Python, for the `labels` stage to see unmodified scores.

### Verdicts

| Verdict | Meaning | Counts as a match |
| --- | --- | --- |
| `matched` | equals the golden outcome | yes |
| `matched_variant` | equals one of the record's `parsed_variants` | yes |
| `ff_confidence_only` | differs only in `foundation_foods[i].confidence`, each by at most 1e-6 | no; listed, explained by the hash-seed quirk |
| `differs` | anything else | no |

## Hash-seed variants

Python's `foundation_foods=True` result is not a function of the sentence alone. `FuzzyEmbeddingMatcher._fuzzy_document_distance` (`en/foundationfoods/_fuzzy.py`) sums float memberships while iterating `set(ingredient_tokens) | set(fdc_tokens)`, and the iteration order of a set of strings depends on `PYTHONHASHSEED`, which is random per process by default. A different summation order changes the last bits of the fuzzy score and so, after rounding to 6 decimals, sometimes the `confidence` of the chosen foundation food.

`script/golden.py` therefore runs the parse under `PYTHONHASHSEED=0` for the golden result, and again under each variant seed. Every distinct result that differs from the seed 0 result is stored in the record's `parsed_variants`. A gem result equal to any of them is a result Python itself produces, and counts as `matched_variant`.

Measured on all 121,390 sentences with seeds 0 to 12:

- `foundation_foods=False`: no sentence varies.
- `foundation_foods=True`: 5,445 sentences (4.5%) have at least one variant (4,228 with seeds 0 to 4, so more seeds keep finding more). In every variant only `confidence` changes, never the chosen `fdc_id` or any other field. The variants against seed 0: 5,923 differ by 1e-6, 242 by 2e-6, 51 by 3e-6 to 7e-6, and 5 by more, up to 0.020681 (cookstr 85938, `½ pound fresh Oaxacan cheese or soft mozzarella cheese, ...`).

The Ruby port reproduces the seed 0 order: `En::FoundationFoods::PythonSet` emulates CPython 3.14's string hash under `PYTHONHASHSEED=0` and its set table, for the sets whose iteration order reaches a float sum. The gem therefore matches the seed 0 golden exactly, and `matched_variant` and `ff_confidence_only` stay at 0 (see [Results](#results)). A Python process started without `PYTHONHASHSEED=0` can still differ from the gem in these confidences, by the amounts above.

## Results

Measured on main at commit `78b3279`, Ruby 4.0.10 with YJIT, against golden files made by Python 3.14.11 on the same machine (macOS, arm64):

| Golden | Stage | allrecipes | bbc | cookstr | nyt | tc | ba | manual | corpus | Overall |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| default | tokens, pos, features, labels, parsed | 16,980 | 15,902 | 16,525 | 32,001 | 6,317 | 277 | 158 | 33,230 | **121,390 / 121,390** |
| ff | parsed | 16,980 | 15,902 | 16,525 | 32,001 | 6,317 | 277 | 158 | 33,230 | **121,390 / 121,390** |

Every stage of every sentence matches, with no `matched_variant` and no `ff_confidence_only` verdicts. There are no differences left to explain.

Re-measured after the native extension, at commit `1ecedd5`: the same table holds with the extension and with `INGREDIENT_PARSER_PURE_RUBY=1`.

The golden files come from Python on macOS. On other platforms the gem's raw CRF scores differ in the last bits from these files, and Python's do too; see [Platform maths](#platform-maths).

## Platform maths

These steps depend on floating-point library code:

- CRF scores use `exp` and `log1p`. The gem calls the platform's C library for both, as Python does: Ruby's `Math.exp` and `Math.log1p` in pure Ruby, Rust's `f64::exp` and `f64::ln_1p` in the native extension. Ruby 3.3 and 3.4 lack `Math.log1p`, and the pure-Ruby fallback moves the last bits of some raw scores. Measured on macOS with Ruby 3.3.14 and 3.4.13: the `labels` stage matches 121,314 of 121,390 sentences; the 76 others differ only in 237 token scores, by at most 5.7e-14, with identical labels. The `parsed` stage matches 121,390 of 121,390 for both the `default` and the `ff` golden.
- uSIF scores in foundation-food matching use NumPy float32 dot products, which NumPy hands to Apple's Accelerate on macOS and to OpenBLAS on Linux. `En::FoundationFoods::Float32` reproduces Accelerate's summation order for 35-element vectors on every platform.
- The fuzzy matcher uses float32 `exp`. Apple's `expf` is not correctly rounded, and the port reproduces it on every platform.
- Foundation-food ranking also calls the C library's `pow`, in both Python and the gem. No difference from it was seen on Linux.

So default-option output follows the platform, like Python's, and `foundation_foods: true` output is the same on every platform: Python's on macOS.

### Measured on Linux

Ruby 4.0.10 on Debian 13 (glibc 2.41) in Docker on this machine, `aarch64-linux` natively and `x86_64-linux` under emulation (Rosetta via OrbStack). Native and pure Ruby gave identical diffs. Matches out of 121,390:

| Stage | Against | aarch64-linux | x86_64-linux (emulated) |
| --- | --- | ---: | ---: |
| tokens, pos, features | macOS golden | 121,390 | not run |
| labels | macOS golden | 118,314 | 118,260 |
| parsed | macOS golden | 121,390 | 121,390 |
| parsed, `ff` | macOS golden | 121,390 | 121,390 |
| labels, parsed | Python on Linux, same arch | 121,390 | 121,390 |
| parsed, `ff` | Python on Linux, same arch | 118,250 | 118,241 |

"Python on Linux" is `script/golden.py` (hash seed 0, no variant seeds) run with Python 3.14.11 and the packages of `manifest.json` (NumPy 2.5.5 with OpenBLAS 0.3.34) in a `python:3.14` container of the same architecture.

- `labels` against the macOS golden: the 3,076 differing sentences on aarch64 (3,130 on x86_64) differ only in raw token scores, at most 5.7e-14 apart. No label differs, and no score rounds to a different 6-decimal value. The `parsed` stage, which rounds confidences to 6 decimals, matches every sentence. Python on Linux has exactly the same raw scores as the gem on Linux.
- `ff` against Python on Linux: the gem returns the macOS result. On aarch64, 3,140 sentences differ, all in `foundation_foods[i].confidence` only: 3,107 by 1e-6 and 33 by more, up to 0.004667 (`6 tablespoons grape jelly`: Python 0.738948, gem 0.743615). On x86_64 (emulated), 3,149 differ: 3,036 by 1e-6, 98 by more, up to 0.002057, and 15 choose a different food: `sweetened condensed milk` (10 sentences, Python FDC 2705402, gem 2758990) and `mizuna leaves` (5, Python 2346391, gem 169249). Which of OpenBLAS and glibc `expf` causes each difference is not isolated.
- The corpus alone (33,230 lines) against Python on Linux: `parsed` matches all; `ff` matches 32,432 on aarch64 (788 differ by 1e-6, 10 by more) and 32,482 on x86_64 (emulated).

`test/test_crf_inference_parity.rb` compares raw scores exactly only on `arm64-darwin` with `Math.log1p`, where its fixture was made, and elsewhere within 1e-12, with labels always exact. Measured over the fixture's 1,137 sentence-mode cases: 63 scores differ, by at most 2.8e-14, on aarch64-linux and x86_64-linux (emulated); 51, by at most 7.1e-15, in pure Ruby 3.4.13 on aarch64-linux.

## Python quirks

The port reproduces these; the golden files contain them.

- Feature values built with f-strings from booleans contain Python's spelling: `"is_unit+prev_num": "False+True"`, `"number_type+next_is_unit": "fraction+True"`.
- `PostProcessor.parsed` overwrites `LabelledToken.score` of some tokens with the mean score of a group (`en/postprocess.py`, around line 1088). The `labels` stage therefore records scores before `parsed` runs.
- Foundation-food confidence depends on `PYTHONHASHSEED`; see above.

## Running the parity check

```sh
bundle exec script/parity                         # parsed stage, default golden, all sentences
bundle exec script/parity --stage tokens          # tokens|pos|features|labels|parsed
bundle exec script/parity --golden ff             # foundation_foods: true
bundle exec script/parity --source corpus,bbc --limit 1000
bundle exec script/parity --sample 5000 --seed 1  # seeded random sample, kept in file order
```

`--golden-dir DIR` overrides the golden location (default: `tmp/golden` of the main checkout, found with `git rev-parse --git-common-dir`, or `$INGREDIENT_PARSER_GOLDEN`). `--out-dir DIR` overrides the output location (default `tmp/parity` of the current checkout).

The script prints matched / total per source and overall, the exceptions the gem raised, and the run time, and exits 0 only when every sentence matched or matched a variant. It writes:

- `tmp/parity/<golden>-<stage>.diffs.jsonl`: one line per differing field: `source`, `id`, `sentence`, `path`, `expected`, `actual` (a key absent on one side is left out of that entry) and `verdict`.
- `tmp/parity/<golden>-<stage>.summary.json`: the counts per source and overall, the exception classes, the run time and the diffs path.

The golden files are streamed, so memory stays small (about 60 MB for a full features pass). Reading and comparing all 121,390 records against copies of themselves takes 3.4 s for `default` and 48 s for `features`, so the gem's own speed sets the run time.

### Checking the comparator

```sh
bundle exec script/parity --self-check            # 2,000 sampled sentences per golden file
bundle exec script/parity --self-check --sample 200000
bundle exec ruby -Ilib -Itest test/parity/comparator_test.rb
```

`--self-check` needs no gem code. For every sampled record and stage it checks that:

1. the golden outcome matches a deep copy of itself;
2. converting fake gem objects built from the golden outcome (with `Rational` quantities, unit objects and the Ruby reader names above) gives back the golden outcome;
3. a mutated copy differs at exactly the mutated path. Mutations: a float moved by one ulp, an integer plus one or turned into a float, a string changed, a boolean flipped, `null` replaced, an array lengthened, a key removed or added;
4. each stored variant differs from the primary outcome and is accepted as `matched_variant`.

On all 121,390 records of all three files (728,340 checks of each kind) the self-check passed.
