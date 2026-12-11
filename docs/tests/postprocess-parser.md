# Ported tests: `tests/postprocess` and `tests/parser`

All 214 pytest cases in these two directories (`pytest --collect-only`: 132 in `tests/postprocess`, 82 in `tests/parser`) are ported to Minitest, one test method per case, with the same inputs and expected values. None are left unported.

## Files and counts

Every Ruby test class lives in `module IngredientParser`, so library constants (`LabelledToken`, `En::PostProcessor`, `Units`) resolve without a prefix.

| Python file | Ruby file | Ruby classes | pytest | Minitest |
| --- | --- | --- | --- | --- |
| `postprocess/test_composite_amounts_pattern.py` | `test/postprocess/test_composite_amounts_pattern.rb` | `TestPostProcessorCompositeAmountsPattern` | 15 | 15 |
| `postprocess/test_CompositeIngredientAmount.py` | `test/postprocess/test_composite_ingredient_amount.rb` | `TestPostProcessorCompositeIngredientAmount`, `...ConvertTo` | 3 | 3 |
| `postprocess/test_container_unit_pattern.py` | `test/postprocess/test_container_unit_pattern.rb` | `TestPostProcessorContainerUnitPattern` | 14 | 14 |
| `postprocess/test_distribute_related_flags.py` | `test/postprocess/test_distribute_related_flags.rb` | `TestPostProcessorDistributeRelatedFlags` | 6 | 6 |
| `postprocess/test_fallback_pattern.py` | `test/postprocess/test_fallback_pattern.rb` | `TestPostProcessorFallbackPattern` | 14 | 14 |
| `postprocess/test_fix_punctuation.py` | `test/postprocess/test_fix_punctuation.rb` | `TestPostProcessorFixPunctuation` | 7 | 7 |
| `postprocess/test_IngredientAmount.py` | `test/postprocess/test_ingredient_amount.rb` | `TestPostProcessorIngredientAmount`, `TestIngredientAmountVolumetricUnitSystem`, `TestIngredientAmountConvertTo` | 16 | 16 |
| `postprocess/test_is_approximate.py` | `test/postprocess/test_is_approximate.rb` | `TestPostProcessorIsApproximate` | 9 | 9 |
| `postprocess/test_is_prepared.py` | `test/postprocess/test_is_prepared.rb` | `TestPostProcessorIsPrepared` | 3 | 3 |
| `postprocess/test_is_singular.py` | `test/postprocess/test_is_singular.rb` | `TestPostProcessorIsSingular` | 3 | 3 |
| `postprocess/test_is_singular_and_approximate.py` | `test/postprocess/test_is_singular_and_approximate.rb` | `TestPostProcessorIsSingularAndApproximate` | 3 | 3 |
| `postprocess/test_match_pattern.py` | `test/postprocess/test_match_pattern.rb` | `TestPostProcessorMatchPattern` | 8 | 8 |
| `postprocess/test_postprocess.py` | `test/postprocess/test_postprocess.rb` | `TestPostProcessorBuiltins`, `TestPostProcessorParsed` | 14 | 14 |
| `postprocess/test_process_names.py` | `test/postprocess/test_process_names.rb` | `TestPostProcessorPostprocessNames` | 7 | 7 |
| `postprocess/test_remove_adjacent_duplicates.py` | `test/postprocess/test_remove_adjacent_duplicates.rb` | `TestPostProcessorRemoveAdjacentDuplicates` | 2 | 2 |
| `postprocess/test_remove_boundary_duplicates.py` | `test/postprocess/test_remove_boundary_duplicates.rb` | `TestPostProcessorRemoveBoundaryDuplicates` | 3 | 3 |
| `postprocess/test_remove_invalid_indices.py` | `test/postprocess/test_remove_invalid_indices.rb` | `TestPostProcessorRemoveInvalidIndices` | 5 | 5 |
| `parser/test_cloves.py` | `test/parser/test_cloves.rb` | `TestParserCloves` | 6 | 6 |
| `parser/test_compound_units.py` | `test/parser/test_compound_units.rb` | `TestParserCompoundUnitsNoCount`, `TestParserCompoundUnitsRegression` | 19 | 19 |
| `parser/test_custom_units.py` | `test/parser/test_custom_units.rb` | `TestParserCustomUnits` | 5 | 5 |
| `parser/test_duplicate_name_tokens.py` | `test/parser/test_duplicate_name_tokens.rb` | `TestParserNamesWithDuplicateWords` | 4 | 4 |
| `parser/test_expect_name_in_output.py` | `test/parser/test_expect_name_in_output.rb` | `TestExpectNameInOutput`, `TestGuessIngredientName` | 7 | 7 |
| `parser/test_inference.py` | `test/parser/test_inference.rb` | `TestNumpyCRFInference` | 4 | 4 |
| `parser/test_parser_arg_validation.py` | `test/parser/test_parser_arg_validation.rb` | `TestParserArgumentValidation` | 3 | 3 |
| `parser/test_prepared_ingredient.py` | `test/parser/test_prepared_ingredient.rb` | `TestPreparedIngredient` | 5 | 5 |
| `parser/test_separate_names.py` | `test/parser/test_separate_names.rb` | `TestSeparateNames` | 2 | 2 |
| `parser/test_shredded_chicken.py` | `test/parser/test_shredded_chicken.rb` | `TestShreddedChicken` | 27 | 27 |
| **Total** | | | **214** | **214** |

## Naming

- Ruby class names are the pytest class names in CamelCase, because Standard enforces `Naming/ClassAndModuleCamelCase`. `tests/parser/test_shredded_chicken.py` has module-level tests; they live in `TestShreddedChicken`.
- Test method names equal the pytest names. Parametrized cases are defined with `define_method` and named with the exact pytest id, for example `test_no_count_compound_unit[15 oz can chickpeas-can-15-chickpeas]`. Run one with `-n "/chickpeas/"`.
- `TestPostProcessor_parsed::test` becomes `test_`, since Minitest only runs methods matching `/^test_/`.
- Two Python files reuse another file's class name, a copy-paste slip upstream. They are renamed so the Ruby classes do not merge: `test_remove_boundary_duplicates.py::TestPostProcessor_remove_adjacent_duplicates` becomes `TestPostProcessorRemoveBoundaryDuplicates`, and `test_remove_invalid_indices.py::TestPostProcessor_fix_punctuation` becomes `TestPostProcessorRemoveInvalidIndices`.
- pytest fixtures become private methods named `fixture_<name>` in the class that uses them. `p` would shadow `Kernel#p`. `test_postprocess.py`'s `p` fixture is used by both of its classes, so it is defined in each.

## Model-dependent cases

pytest marks 33 cases `model_dependent`: their result depends on the trained model's labels rather than on post-processing logic. Minitest has no markers, so they are listed here.

- `test/parser/test_expect_name_in_output.rb`: `test_enabled_but_no_name`.
- `test/parser/test_prepared_ingredient.rb`: all 5 cases.
- `test/parser/test_shredded_chicken.rb`: all 27 cases.

All other `tests/parser` cases also run the real model end to end, so in practice they depend on it too. The `TestParser_compound_units_no_count` docstring says so, without the marker.

## How Python constructs map

These follow `docs/porting.md` plus the decisions settled while writing these tests (see "API the tests assume").

| Python | Ruby |
| --- | --- |
| `LabelledToken(index=i, ...)` | `LabelledToken.new(index: i, ...)` (dataclass constructors are all keyword) |
| `_PartialIngredientAmount("", [""], [0], 0, related_to_previous=True)` | `En::PostProcessor::PartialIngredientAmount.new(quantity: "", unit: [""], confidence: [0], starting_index: 0, related_to_previous: true)` |
| `ingredient_amount_factory(quantity="2", unit="cup", text="2 cup", confidence=0, starting_index=1, APPROXIMATE=True)` | `En::Utils.ingredient_amount_factory("2", "cup", "2 cup", 0, 1, approximate: true)` |
| `PostProcessor(sentence, tokens, custom_units={}, string_units=True)` | `En::PostProcessor.new(sentence, tokens, {}, string_units: true)` |
| `p._fallback_pattern(tokens)`, `p._is_approximate(1, tokens)` | `p.send(:fallback_pattern, tokens)`, `p.send(:approximate?, 1, tokens)` |
| `amount.APPROXIMATE`, `.SINGULAR`, `.RANGE`, `.MULTIPLIER`, `.PREPARED_INGREDIENT` | `approximate?`, `singular?`, `range?`, `multiplier?`, `prepared_ingredient?` |
| `UREG("cup").units`, `UREG("jp_cup")` | `Units.registry.unit("cup")`, `Units.registry.unit("jp_cup")`, compared with `==` |
| `UnitSystem.METRIC` | `UnitSystem::METRIC` |
| `Fraction(5, 2)` | `Rational(5, 2)` |
| `str(x)`, `repr(x)` | `x.to_s`, `x.inspect` |
| `parse_ingredient(s, separate_names=False)` | `Parser.parse_ingredient(s, separate_names: false)` |
| `inspect_parser(s).PostProcessor.tokens` | `Parser.inspect_parser(s).post_processor.tokens` |
| `NumpyCRFInference(path)` | `CRFInference.new(path)` |
| `pytest.raises(ValueError, match=m)` | `assert_raises(ArgumentError)`, then `assert_match(/m/, error.message)` |
| `pytest.warns(DeprecationWarning, match=m)` | `assert_output(nil, /m/)` with `Warning[:deprecated] = true`, restored in `ensure`. The library is expected to call `warn(message, category: :deprecated)`, which Ruby silences unless deprecation warnings are on. |
| `caplog` records from logger `ingredient_parser.inference` at DEBUG | a recording object assigned to `IngredientParser.logger`; the test asserts the last `debug` message. The logger name is not checked. |
| `patch.object(tagger.model, "predict_sequence", side_effect=...)` | `define_singleton_method(:predict_sequence)` on the memoised model, removed in `ensure` |
| `@patch("...NumpyCRFInference.load")` and `inference.marginal = MagicMock(...)` | `CRFInference.allocate` (skips loading) and `define_singleton_method(:marginal)`. Minitest 6 ships no `stub`/`Mock`; those moved to the `minitest-mock` gem. |

Python `assert a == b` becomes `assert_equal b, a`, and `assert x is None` becomes `assert_nil x`, since Minitest 6 rejects `assert_equal nil, x`.

## API the tests assume

The tests were written before the code. The code must provide:

- `IngredientParser.parse_ingredient(sentence, lang: "en", separate_names: true, discard_isolated_stop_words: true, expect_name_in_output: true, string_units: false, imperial_units: false, volumetric_units_system: "us_customary", foundation_foods: false, custom_units: nil)` and `.inspect_parser(sentence, ...)`. It raises `ArgumentError` with "Unsupported language" and "Unsupported volumetric_units_system", and warns "imperial_units=True argument is deprecated." with `category: :deprecated`.
- `IngredientParser.logger` and `.logger=`, default `nil`. The library calls `logger&.debug { message }`.
- `En::PostProcessor.new(sentence, labelled_tokens, custom_units, separate_names: true, discard_isolated_stop_words: true, string_units: false, volumetric_units_system: "us_customary", foundation_foods: false)`, a public `consumed` reader, `parsed`, `to_s`, `inspect`, and private methods `composite_amounts_pattern`, `container_unit_pattern`, `fallback_pattern`, `match_pattern(tokens, pattern, ignore_other_labels:)`, `distribute_related_flags`, `postprocess_names` (returns `[names, foundation_foods]`), `fix_punctuation`, `remove_adjacent_duplicates`, `remove_boundary_duplicates`, `remove_invalid_indices`, `approximate?`, `singular?`, `singular_and_approximate?`, `prepared?`.
- `PostProcessor#to_s` reproduces Python's list-of-tuples repr: `[('2', 'QTY'), ('14', 'QTY'), ...]`.
- `En::PostProcessor::PartialIngredientAmount` is a public constant with keyword constructor and `approximate?`/`singular?` readers.
- `En::Utils.ingredient_amount_factory(quantity, unit, text, confidence, starting_index, approximate: false, singular: false, prepared_ingredient: false, string_units: false, volumetric_units_system: "us_customary", custom_units: nil)`.
- Value equality on `IngredientAmount`, `CompositeIngredientAmount`, `IngredientText` and `ParsedIngredient`, comparing fields with `==` (not `eql?`): the tests build expected values with integer `0` confidences where the code produces `0.0`, which Python's `==` accepts.
- `CompositeIngredientAmount#combined`, `#convert_to(unit)` returning a `Units::Quantity` with `magnitude` and `units`; `IngredientAmount#convert_to(unit)` raising `TypeError` for a string unit or string quantity; `unit_system` returning a `UnitSystem::*` constant.
- `Units.registry.unit(name)` returning a `Units::Unit`; `Units::Unit#to_s` matches `str(pint_unit)` ("ounce", "g", "cups").
- `CRFInference.new(model_file, combined_name_labels: false)` raising `ArgumentError` "Model must be a .json.gz file." for other paths; `#marginal(label, position)` raising `ArgumentError` "Cannot return marginals ..." before tagging; private `guess_ingredient_name(labels, scores)` that calls only `marginal` and returns `[labels, scores]`; private `detect_invalid_label_sequence(labels, scores)`.
- `En::Loaders.load_parser_model` returning the memoised `CRFInference`, whose `model` (a `ViterbiInference`) has `n_labels`, `label_to_idx`, a `marginals=` writer accepting an `Array` of `Array`s, and `predict_sequence(features_seq, constrain_transitions: true)` returning `[labels, scores]`.

## Known differences from pytest

- Ruby `Float#==` with a `Rational` is looser than Python's: `0.1 == Rational(1, 10)` is true in Ruby and `0.1 == Fraction(1, 10)` is false in Python. The ported expectations (0.25, 0.5) are exactly representable, so no case changes outcome.
- The inference logging tests check the message and that it was logged at debug level, not the logger name.
