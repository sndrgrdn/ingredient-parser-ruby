# Ported tests: `tests/preprocess`

Every pytest case in `tests/preprocess/` (220) is ported to Minitest, one test method per pytest case. Python files map one-to-one to Ruby files under `test/preprocess/`.

| Python file | Ruby file | pytest cases | Minitest methods |
| --- | --- | ---: | ---: |
| `test_collapse_ranges.py` | `test_collapse_ranges.rb` | 5 | 5 |
| `test_expand_hyphen_split_names.py` | `test_expand_hyphen_split_names.rb` | 4 | 4 |
| `test_features.py` | `test_features.rb` | 34 | 34 |
| `test_identify_fractions.py` | `test_identify_fractions.rb` | 16 | 16 |
| `test_merge_quantity_x.py` | `test_merge_quantity_x.rb` | 3 | 3 |
| `test_normalize_quote_marks.py` | `test_normalize_quote_marks.rb` | 2 | 2 |
| `test_preprocess.py` | `test_preprocess.rb` | 32 | 32 |
| `test_remove_price_annotations.py` | `test_remove_price_annotations.rb` | 24 | 24 |
| `test_remove_unit_trailing_period.py` | `test_remove_unit_trailing_period.rb` | 5 | 5 |
| `test_replace_dupe_units_ranges.py` | `test_replace_dupe_units_ranges.rb` | 5 | 5 |
| `test_replace_en_em_dash.py` | `test_replace_en_em_dash.rb` | 2 | 2 |
| `test_replace_html_fractions.py` | `test_replace_html_fractions.rb` | 17 | 17 |
| `test_replace_unicode_fractions.py` | `test_replace_unicode_fractions.rb` | 16 | 16 |
| `test_sentence_structure_features.py` | `test_sentence_structure_features.rb` | 41 | 41 |
| `test_singlarise_units.py` | `test_singlarise_units.rb` | 6 | 6 |
| `test_split_quantity_and_units.py` | `test_split_quantity_and_units.rb` | 8 | 8 |
| **Total** | | **220** | **220** |

Counts come from `python -m pytest --collect-only -q tests/preprocess` and from the `N runs` line of each Ruby file run on its own.

## Cases not ported

None. No case in this directory is marked `model_dependent`, but every case that builds a full `PreProcessor` depends on the POS tagger, and `test_preprocess.rb#test_sentence_features` and the structure-feature tests depend on its exact tags.

## Naming differences

- Python class names become CamelCase: `TestPreProcessor_collapse_ranges` becomes `TestPreProcessorCollapseRanges`, `TestPreProcessor__builtins__` becomes `TestPreProcessorBuiltins`, `Test_multi_ingredient_phrase_features` becomes `TestMultiIngredientPhraseFeatures`. Upstream typos are kept (`TestPreProcess_follows_plus` → `TestPreProcessFollowsPlus`, `TestPreProccessor_is_dimension` → `TestPreProccessorIsDimension`).
- `test_merge_quantity_x.py` reuses the class name `TestPreProcessor_replace_dupe_units_ranges`. Ruby would merge the two classes and two methods would collide, so the Ruby class is `TestPreProcessorMergeQuantityX`.
- `test_replace_html_fractions.py` tests `_unescape_html`; its class `TestPreProcessor_unescape_html` becomes `TestPreProcessorUnescapeHtml`.
- `TestPreProcessor_sentence_features.test` becomes `test_sentence_features`: Minitest only runs methods matching `/^test_/`.
- The parametrized `TestPreProcessor_normalise::test_normalise[testcaseN]` becomes `test_normalise_testcaseN` (N = 0..28), defined from the `NORMALISE_TEST_CASES` table.

## Python quirks kept

- `Test_multi_ingredient_phrase_features::test_within_mip_clause_feature_mip` compares the string feature `mip_clause` against the integer `-1`, so its else branch can never fail. The Ruby port keeps the comparison with `-1`.
