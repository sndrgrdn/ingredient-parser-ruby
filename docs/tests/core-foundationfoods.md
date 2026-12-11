# Ported tests: core and foundation foods

Python tests from strangetom/ingredient-parser 2.10.0 (commit `fdc314e`) and their Minitest ports. Counts come from `pytest --collect-only -q` per file and from running each Ruby file with `bundle exec ruby -Ilib -Itest <file>`.

| Python file | Ruby file | pytest cases | Minitest methods |
| --- | --- | --- | --- |
| `tests/test_common.py` | `test/test_common.rb` | 30 | 30 |
| `tests/test_utils.py` | `test/test_utils.rb` | 50 | 50 |
| `tests/test_tokenize.py` | `test/test_tokenize.rb` | 19 | 19 |
| `tests/test_perceptron.py` | `test/test_perceptron.rb` | 1 | 1 |
| `tests/foundationfoods/test_foundation_foods.py` | `test/foundationfoods/test_foundation_foods.rb` | 36 | 36 |
| `tests/foundationfoods/test_foundation_foods_ordering.py` | `test/foundationfoods/test_foundation_foods_ordering.rb` | 1 | 1 |
| `tests/foundationfoods/test_normalise_spelling.py` | `test/foundationfoods/test_normalise_spelling.rb` | 6 | 6 |
| `tests/foundationfoods/test_strip_ambiguous_leading_adjectives.py` | `test/foundationfoods/test_strip_ambiguous_leading_adjectives.rb` | 3 | 3 |
| `tests/foundationfoods/test_tokenize_fdc_description.py` | `test/foundationfoods/test_tokenize_fdc_description.rb` | 5 | 5 |
| Total | | 151 | 151 |

No case is unported.

## Naming

Each Ruby file wraps its classes in a module named after the file (`TestCommon`, `TestUtils`, ...), so classes with the same name in different files do not merge in one test process. Python class names are converted to CamelCase because Standard enforces it: `Test_is_float` becomes `TestIsFloat`, `TestPostProcessor_match_foundation_foods` becomes `TestPostProcessorMatchFoundationFoods`. Method names are unchanged, typos included (`test_conume`).

Parametrized cases become one method each:

- `Test_convert_to_pint_unit::test_missing_operand_returns_literal_unit[/ g/ + *]` become `test_missing_operand_returns_literal_unit_slash`, `_g_slash`, `_plus` and `_asterisk`.
- In `test_foundation_foods.rb`, methods are generated with `define_method` from the same example tables as Python, named `<pytest name>_<sentence slug>`, for example `test_match_foundation_foods_simple_1_cup_white_wine`.

## Model-dependent cases

All 36 cases in `test/foundationfoods/test_foundation_foods.rb` carry `pytest.mark.model_dependent` in Python: they depend on the trained tagging model and the foundation-food matcher. No other case in these files is marked. Minitest has no markers, so the mark is recorded here and in a comment above the class.

## Deviations from the Python tests

- **`test_perceptron.py::test_nltk_equivalence`.** Python tags 500 random training sentences with `nltk.pos_tag` at test time. Ruby has neither NLTK nor sqlite, so the oracle is a fixture: `test/fixtures/perceptron/nltk_pos_tags.json.gz`, 500 sentences sampled with a fixed seed (`20260101`) from `train/data/training.sqlite3` table `en`, each with its id, tokens and `nltk.pos_tag` output (3,679 tokens). The sample is fixed rather than random per run. Regenerate it from the checkout root with:

  ```sh
  python <gem>/script/fixtures/perceptron_fixture.py <gem>/test/fixtures/perceptron/nltk_pos_tags.json.gz
  ```

  The output is byte-for-byte reproducible (gzip header has no name or mtime). The Python `PerceptronTagger().tag` agrees with the fixture on all 500 sentences.
- **`Test_show_model_card::test_model_card_found`.** Python patches `os.startfile` and `subprocess.call`. The Ruby test replaces `Kernel#system` on `Common` for the duration of the call, then asserts it was called once with an existing file as the last argument. This is stricter than Python, which only checks that no `FileNotFoundError` is raised.
- **`Test_convert_to_pint_unit::test_unrelated_registry_errors_are_not_suppressed`.** Python clears the `lru_cache` and patches the `UREG` name in `en._utils` so that calling it raises `RuntimeError`. The Ruby test calls `Utils.convert_to_pint_unit_cache_clear`, replaces `Units.registry` with an object that raises `RuntimeError("Registry failure")` on any method, and restores both afterwards.
- **`test_upper_case_units`, `test_mixed_case_units`.** Python compares the returned `pint.Unit` with `UREG("cup")`, a `pint.Quantity` of magnitude 1. pint treats `Unit == Quantity(1, unit)` as true and the reverse as false. The Ruby test keeps that order: `Utils.convert_to_pint_unit("CUP") == Units::Quantity.new(1, Units.registry.unit("cup"))`.
- **`test_foundation_foods_ordering.py`.** The pytest fixture `p_mulitple_names` becomes a private method of the same name.

## API contracts these tests assume

Derived from `docs/porting.md`; the implementing lanes must match them.

- `Common`: `consume(iterator, n)` on a Ruby `Enumerator` (advance with `next`; `nil` consumes everything so the next `next` raises `StopIteration`), `float?`, `range?`, `group_consecutive_idx` returning an enumerable of groups that respond to `to_a`, `incremental_sublists`, `intermediate_fraction_to_unicode`, `fraction_obj_to_str(Rational)`, `show_model_card(lang: "en")` opening the card through `system(...)` called on `Common`.
- `En::Utils`: `pluralise_units(sentence, custom_units)`, `convert_to_pint_unit(unit, volumetric_units_system: "us_customary")` returning a `Units::Unit` or the input `String`, `convert_to_pint_unit_cache_clear`, `combine_quantities_split_by_and`, `replace_string_range`, `unit_synonym?(unit1, unit2)`, `numeric?`, `get_pos_tagger`. `convert_to_pint_unit` must look up `Units.registry` on each uncached call rather than holding it in a constant.
- `Units`: `Units.registry.unit(name)` returns a `Units::Unit`; `Units::Quantity.new(magnitude, unit)`; `Units::Unit#==` returns true for a `Units::Quantity` of magnitude 1 in the same unit, as pint does.
- `En::Tokenize.tokenize(sentence)`.
- `PerceptronTagger.new.tag(tokens)` returns `[[token, tag], ...]`.
- `PerceptronTagger#cache_context` takes a block, yields the tagger and clears the cache afterwards (Python's context manager); `tag_with_cache` is passed as a `Method` and called with the token list.
- `En::FoundationFoods::IngredientToken.new(token:, pos_tag:)`, with readers `token` and `pos_tag` and value equality. Python defines it as a `NamedTuple`; these tests treat it like a dataclass under rule 4.
- `En::FoundationFoods::TokenizedFDCDescription.new(tokens:, pos_tags:, embedding_tokens:, embedding_pos_tags:, embedding_weights:)` with value equality. Python defines it in `_ff_utils.py`; the module map places it under `FoundationFoods`.
- `En::FoundationFoods::Utils.normalise_spelling(tokens)`, `.strip_ambiguous_leading_adjectives(tokens)`, `.tokenize_fdc_description(description, tagger)`.
- `En::PostProcessor.new(sentence, labelled_tokens, custom_units, discard_isolated_stop_words: false, foundation_foods: true)`, with `parsed.name[i].text`, `parsed.foundation_foods[i].fdc_id` and `.name_index`.
- `IngredientParser.parse_ingredient(sentence, separate_names:, foundation_foods:)` returning an object with `foundation_foods`, each having `fdc_id` and `confidence`.
