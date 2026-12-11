# Evaluation on outside data

> **Scope.** This page scores ingredient-parser 2.10.0's names on TASTEset 2.0 only. The numbers were produced with the Python library (commit `fdc314e`, Python 3.14.11, default options) and hold for the gem unchanged: the gem's predictions on the same 4,298 distinct sentences are identical to Python's, row for row (checked with `eval/predict_ruby.rb` at commit `78b3279`), which follows from the parity check in [parity.md](parity.md). RecipeNLG and FoodBase were considered and left out (see [Datasets](#datasets)). Measuring quality further was dropped from scope: once the gem is proven equal to Python, quality is a property of the upstream model, not of the port.

The parity check proves the gem returns what Python returns. This page asks a different question: how good are those names on sentences the model never saw?

## Datasets

| dataset | what it is | gold for names | licence | status |
| --- | --- | --- | --- | --- |
| [TASTEset 2.0](https://github.com/taisti/TASTEset-2.0) (commit `adf9da5`) | 1,000 recipes, 5,374 non-empty ingredient lines from allrecipes.com, food.com, tasty.co and yummly.com, hand-annotated with 15 entity types as character spans | `FOOD` entities per line | MIT, copyright 2022 taisti. The recipe text itself was scraped from the four sites. | used |
| [RecipeNLG](https://recipenlg.cs.put.poznan.pl/) | 2,231,142 recipes; `ner` is a per-recipe list of food names | `ner` per recipe, machine-generated, not aligned to lines | non-commercial terms that bind the user's employer | not used |
| [FoodBase](http://cs.ijs.si/repository/FoodBase/foodbase.zip) | 1,000 curated recipes (instructions only) | food entities in instructions, token offsets | none stated | not used |
| Recipe corpus lines (not included) | 33,230 distinct ingredient lines from 10,013 allrecipes recipes | none | not stated | overlap check only |

None of the datasets is committed. They live in `tmp/eval/` of the main checkout, which is gitignored.

### Why RecipeNLG and FoodBase are left out

RecipeNLG was built for recipe text generation (Bień et al., INLG 2020). Its `ner` field is machine-generated: the paper (section 5.1) says the authors annotated 500 recipes by hand, trained a NER model on them, and ran it over the other two million, so a score against it measures agreement with another model. `ner` is also a per-recipe list that cannot be aligned to lines, and the download requires accepting non-commercial terms that bind the user's employer. It was not downloaded.

FoodBase (Popovski et al., 2019; `http://cs.ijs.si/repository/FoodBase/foodbase.zip`) annotates food entities in recipe *instructions* only; the ingredient lines were not released, so per-line scoring is impossible. Its annotations are token offsets from the authors' own tokenizer (60% land on the right token under a standard one), modifiers are included inconsistently, and the zip states no licence.

## Training overlap

The parser's model was trained on `train/data/training.sqlite3` (88,160 sentences). A test sentence that also occurs there was seen in training, so it is left out of the headline score.

A sentence overlaps when it equals a training sentence:

- **exactly**, as stored; or
- **after normalisation** (`eval/normalise.py`, `sentence_key`): each Unicode vulgar fraction becomes its ASCII form surrounded by spaces (`3 ½` and `3½` both become `3 1/2`), then NFKC, then the fraction slash `⁄` becomes `/`, then case folding, then runs of whitespace collapse to one space and the ends are stripped.

| dataset | lines | exact | normalised only | overlapping | scored |
| --- | ---: | ---: | ---: | ---: | ---: |
| TASTEset (line instances) | 5,374 | 1,427 | 461 | 1,888 (35.1%) | 3,486 |
| Recipe corpus (distinct lines) | 33,230 | 4,330 | 1,602 | 5,932 (17.9%) | n/a |

Overlapping TASTEset lines by the training source they match: nyt 1,495, cookstr 172, allrecipes 92, bbc 86, tc 43. Overlapping recipe corpus lines: nyt 2,702, allrecipes 2,016, cookstr 1,000, bbc 123, tc 91. When a sentence occurs in several training sources, the first stored row's source is counted. Most overlaps are short, generic lines (`1 cup milk`, `1/4 teaspoon salt`, `1⁄2 cup butter`), so excluding them makes the scored set somewhat harder than the full set. Both are reported.

## Scoring

Each implementation writes a JSONL file of `{"sentence": ..., "names": [...]}` rows, `names` being the `text` of every `ParsedIngredient.name` with default options. One scorer (`eval/score.py`) reads that file, so the Python and Ruby runs are scored by the same code.

Names are compared after `name_key`: NFKC, case folding, curly quotes made straight, brackets replaced by spaces, whitespace collapsed, and `.,;:!?"'*-–—` and spaces stripped from both ends. Duplicates within a unit are dropped. A unit is one ingredient line.

Four measures, each micro-averaged over all units (precision = matched / predicted, recall = matched / gold):

- **exact**: a predicted name matches a gold name with the same key.
- **plural-insensitive**: keys match after each word is crudely singularised (`ies`→`y`, `oes`→`o`, `ches`/`shes`/`xes`/`ses` lose `es`, a final `s` is dropped from words longer than three letters unless it ends in `ss`) and inner punctuation is dropped.
- **contains gold**: a predicted name matches a gold name when it contains all of the gold name's (singularised) words. This forgives a name for carrying extra modifiers.
- **token**: the bag of words of all predicted names against the bag of words of all gold names in the unit.

Pairing is one-to-one within a unit: each gold name, in order, takes the first unpaired predicted name that matches.

Why these: TASTEset gives exact gold spans per line, so exact match per line is the honest strict score. But TASTEset's `FOOD` is deliberately narrow: modifiers such as *fresh*, *boneless*, *low-fat* and brand names are separate entity types (`PHYSICAL_QUALITY`, `PROCESS`, `DIET`, `TRADE_NAME`, ...), while ingredient-parser's name keeps them (`fresh basil`, `low-fat milk`). The strict score therefore mostly measures a difference in labelling scheme. "Contains gold" and "token" show whether the parser finds the food at all. The secondary gold set `FOOD + TRADE_NAME` counts brand products (`Cool Whip`, `Grand Marnier`) as names, since a catalogue would.

Misses are categorised in order: punctuation or spacing only; plural/singular; boundary errors, pairing the remaining predicted and gold names by most shared words (name longer than gold, name shorter than gold, spans cross); then unpaired predicted names are false positives (labelled with the TASTEset entity type that holds one of their words, if any) and unpaired gold names are false negatives (no name predicted for the line, gold inside brackets, gold after an `or`, or other). The categories are heuristics for reading the errors; they do not change the scores.

## Results: TASTEset

4,298 distinct sentences parsed in 1.7 s.

### FOOD, excluding training overlap (3,486 lines): the headline

| measure | predicted | gold | matched | precision | recall | F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| exact | 3592 | 3686 | 2327 | 0.648 | 0.631 | 0.639 |
| plural-insensitive | 3592 | 3686 | 2327 | 0.648 | 0.631 | 0.639 |
| contains gold | 3592 | 3686 | 3416 | 0.951 | 0.927 | 0.939 |
| token | 7350 | 6033 | 5591 | 0.761 | 0.927 | 0.836 |

### FOOD + TRADE_NAME, excluding training overlap (3,486 lines)

| measure | predicted | gold | matched | precision | recall | F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| exact | 3592 | 3914 | 2377 | 0.662 | 0.607 | 0.633 |
| plural-insensitive | 3592 | 3914 | 2377 | 0.662 | 0.607 | 0.633 |
| contains gold | 3592 | 3914 | 3473 | 0.967 | 0.887 | 0.925 |
| token | 7350 | 6520 | 5887 | 0.801 | 0.903 | 0.849 |

Recall drops here because TASTEset often labels a brand and the product separately (`Crystal Farms®` + `shredded cheddar cheese`) where the parser returns one name.

### FOOD, all lines including training overlap (5,374 lines)

| measure | predicted | gold | matched | precision | recall | F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| exact | 5508 | 5585 | 3893 | 0.707 | 0.697 | 0.702 |
| plural-insensitive | 5508 | 5585 | 3893 | 0.707 | 0.697 | 0.702 |
| contains gold | 5508 | 5585 | 5312 | 0.964 | 0.951 | 0.958 |
| token | 10287 | 8572 | 8128 | 0.790 | 0.948 | 0.862 |

### What the misses are (FOOD, excluding overlap)

| category | count |
| --- | ---: |
| boundary: name longer than gold | 1087 |
| false negative: inside brackets | 90 |
| false negative: alternative after 'or' | 68 |
| false positive: gold labels it TRADE_NAME | 54 |
| false negative: other names predicted | 50 |
| boundary: name shorter than gold | 48 |
| false positive: no gold entity | 34 |
| boundary: spans cross | 16 |
| false positive: gold labels it PHYSICAL_QUALITY | 15 |
| false positive: gold labels it COLOR | 3 |
| false positive: gold labels it DIET | 2 |
| false positive: gold labels it POSSIBLE_SUBSTITUTE | 2 |
| false positive: gold labels it PROCESS | 2 |
| false positive: gold labels it EXCLUSIVE | 1 |
| false positive: gold labels it QUANTITY | 1 |

No miss is a pure plural/singular or punctuation difference.

**Name longer than gold (1,087)** is the labelling-scheme difference. Of the 1,514 extra words in those names, TASTEset labels 1,445 as another entity type: `PHYSICAL_QUALITY` 589, `COLOR` 205, `TRADE_NAME` 155, `TASTE` 149, `DIET` 121, `PROCESS` 111, `PART` 68, `UNIT` 40, others 7. Only 69 are unlabelled. Most common extra words: fresh, green, white, frozen, red, ground, sweet, dried.

- `1⁄8 teaspoon powdered saffron`: name `powdered saffron`, gold `saffron`
- `1 tablespoon fresh parsley (chopped)`: name `fresh parsley`, gold `parsley`
- `10.75 ounces condensed cream of mushroom soup`: name `condensed cream of mushroom soup`, gold `cream of mushroom soup`
- A few are real errors where a bracketed comment joins the name: `4 ounces espresso (prepared cold)` gives `espresso prepared cold`; `sprinkles (Blue Sugar)` gives `sprinkles blue sugar`.

**False negatives (208)** are mostly real limits of the parser: it returns one ingredient per line, so foods offered as alternatives or mentioned in brackets are missed.

- Inside brackets: `1 cup shredded cheddar cheese (you could sub other cheeses like mozzarella, fresh Parm, swiss, or pepper jack)` gives only `cheddar cheese`.
- Alternative after `or` with its own amount: `1⁄4 - 1⁄2 cup butter or 1/4-1/2 cup margarine` gives only `butter`; `4 cups skim milk or 4 cups almond milk` gives only `skim milk`.
- Other: `1 teaspoon garlic granules or 1 teaspoon garlic powder` gives only `garlic granules`; some are gold oddities (`coarsley` labelled `FOOD` in `gruyere cheese, coarsley grated`).

**False positives (114)** are mostly names TASTEset labels as something else or does not label at all.

- TASTEset calls it a brand (`TRADE_NAME`, 54): `2 cups Grand Marnier`, `12 ounces Cool Whip`, `6 ounces Stove Top Chicken Stuffing Mix`. These are arguably correct names.
- No gold entity (34): mostly annotation gaps (`12 ice cubes`, `2 lbs pork roast`, `½ cup raspberry`), plus real errors such as `jalapeno juice, small amount` giving the extra name `amount`.
- Modifier split off as a name (`PHYSICAL_QUALITY`, `COLOR`, `DIET`, `PROCESS`): `3 cups bananas, frozen, diced` gives `bananas` and `frozen`; `1⁄4 cup mayonnaise, lite` gives `lite`; `red apple, wash and core (do NOT peel!)` gives `wash` and `core`. These are real parser errors.

**Name shorter than gold (48)** and **spans cross (16)** are mixed: some are parser errors (`1 1⁄4 cups finely diced cooked ham` gives `ham`), many are odd gold spans (`1 lime, juice of` labelled `lime, juice of`; discontinuous gold such as `simple syrup one part sugar, one part water`).

Reading: on unseen TASTEset lines the parser finds the food in about 93% of gold entities ("contains gold" recall 0.927) and 95% of its names contain a gold food. Exact agreement is about 64% because its names keep the modifiers TASTEset splits off. Its real weaknesses are second foods in brackets or after `or`, and the occasional modifier or comment fragment returned as a name.

## Reproduce

Run from the main checkout. `P` is the venv Python; predictions are made from the ingredient-parser checkout so Python imports it.

```sh
P=python
CHECKOUT=path/to/strangetom/ingredient-parser
D=tmp/eval

git clone https://github.com/taisti/TASTEset-2.0 $D/TASTEset-2.0

(cd eval && $P prepare.py)                                       # gold files, sentences, overlap.json
(cd $CHECKOUT && $P $OLDPWD/eval/predict_python.py $OLDPWD/$D/tasteset/sentences.jsonl $OLDPWD/$D/tasteset/predictions.python.jsonl)
bundle exec ruby -Ilib eval/predict_ruby.rb $D/tasteset/sentences.jsonl $D/tasteset/predictions.ruby.jsonl
(cd eval && $P score.py tasteset ../$D/tasteset/lines.jsonl ../$D/tasteset/predictions.python.jsonl --json ../$D/tasteset/score.python.json)
(cd eval && $P score.py tasteset ../$D/tasteset/lines.jsonl ../$D/tasteset/predictions.ruby.jsonl --json ../$D/tasteset/score.ruby.json)
```

The two `predictions.*.jsonl` files differ only in JSON spacing; parsed row by row they are equal, so the Ruby scores equal the Python scores above.
