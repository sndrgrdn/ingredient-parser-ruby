# Porting conventions

This gem ports [strangetom/ingredient-parser](https://github.com/strangetom/ingredient-parser) 2.10.0 (commit `fdc314e`) to Ruby. Work against a checkout of that commit and a Python environment with the library, NLTK, pint and pytest (run pytest from the checkout root: `python -m pytest -q -p no:cacheprovider`).

The goal is output identical to Python's for every input. When Python behaviour looks wrong, port it anyway and note it in `docs/parity.md`.

## Gem

- Gem `ingredient-parser`, `require "ingredient_parser"`, namespace `IngredientParser`.
- Ruby >= 3.3. Every file starts with `# frozen_string_literal: true`. Style is Standard (`bundle exec standardrb`).
- No runtime dependencies. Replace NumPy with plain Ruby arrays, pint with `IngredientParser::Units`, NLTK with the classes below.
- Constants are wired with `autoload` in `lib/ingredient_parser.rb` and `lib/ingredient_parser/en.rb`. Add new files there rather than with `require_relative` chains.
- Model files load once, lazily and thread-safely: memoise behind a `Mutex` (see `En::Loaders`). Never retrain or rewrite the model files.
- Tests use Minitest under `test/`, mirroring the Python `tests/` tree.

## Module map

| Python | Ruby file (under `lib/ingredient_parser/`) | Ruby constant |
| --- | --- | --- |
| `parsers.py` | `../parser.rb` | `IngredientParser.parse_ingredient`, `.parse_multiple_ingredients`, `.inspect_parser` |
| `_common.py` | `common.rb` | `Common` (module functions) |
| `dataclasses.py` | one file per class | `TokenFeatures`, `Token`, `LabelledToken`, `IngredientAmount`, `CompositeIngredientAmount`, `IngredientText`, `FoundationFood`, `ParsedIngredient`, `ParserDebugInfo`, `UnitSystem` |
| `pint` + `pint_extensions.txt` | `units.rb`, `units/*.rb` | `Units` (`Units::Unit`, `Units::Quantity`, `Units.registry`) |
| `perceptron.py` | `averaged_perceptron.rb`, `perceptron_tagger.rb` | `AveragedPerceptron` (Python `NumpyAveragedPerceptron`), `PerceptronTagger` |
| `inference.py` | `crf_inference.rb`, `viterbi_inference.rb`, `alternative_sequence.rb` | `CRFInference` (Python `NumpyCRFInference`), `ViterbiInference` (Python `NumpyViterbiInference`), `AlternativeSequence`. Converting feature dicts to feature strings lives in `ViterbiInference#predict_sequence`, not in `CRFInference` as in Python, so the native `CRFModel#predict` can take the dicts in one call. |
| NLTK `SnowballStemmer("english")` | `en/stemmer.rb` | `En::Stemmer` |
| NLTK `RegexpParser` and `Tree` | `en/chunk_parser.rb` | `En::ChunkParser` |
| `en/parser.py` | `en.rb` | `En.parse_ingredient_en`, `En.inspect_parser_en` |
| `en/_constants.py` | `en/constants.rb` | `En::Constants` |
| `en/_regex.py` | `en/regex.rb` | `En::Regex` |
| `en/_tokenize.py` | `en/tokenize.rb` | `En::Tokenize` (module functions) |
| `en/_utils.py` | `en/utils.rb` | `En::Utils` (module functions) |
| `en/_loaders.py` | `en/loaders.rb` | `En::Loaders` |
| `en/_embeddings.py` | `en/glove_model.rb` | `En::GloVeModel` |
| `en/_ambiguity.py` | `en/disambiguator.rb` | `En::Disambiguator`, `En::Disambiguator::FeatureDisambiguator` |
| `en/_structure_features.py` | `en/sentence_structure_features.rb` | `En::SentenceStructureFeatures` |
| `en/preprocess.py` | `en/pre_processor.rb` | `En::PreProcessor` |
| `en/postprocess.py` | `en/post_processor.rb` | `En::PostProcessor` |
| `en/foundationfoods/*.py` | `en/foundation_foods.rb`, `en/foundation_foods/*.rb` | `En::FoundationFoods` (`.match_foundation_foods`), `FoundationFoods::BM25`, `::USIF`, `::FuzzyEmbeddingMatcher`, `::FDCIngredient`, `::FDCIngredientMatch`, `::IngredientToken`, `::TokenizedFDCDescription`, `::Utils`, `::Constants`, `::MatchQuality`, `::Float32` (NumPy/Accelerate float32 arithmetic), `::PythonSet` (CPython set iteration order under `PYTHONHASHSEED=0`) |
| Python `html.unescape` | `html.rb`, `html/html5_entities.json` | `HTML.unescape` |

## Naming

Tests are ported before the code, so both sides must derive Ruby names from Python names with these rules and no others:

1. Drop the leading underscore. A Python `_name` becomes a private Ruby method `name`; tests call it with `send(:name, ...)`.
2. A predicate whose Python name starts with `is_` or `_is_` becomes `name?` without the prefix: `_is_unit` → `unit?`, `is_float` → `float?`, `_is_singular_and_approximate` → `singular_and_approximate?`.
3. Everything else keeps its Python snake_case name, typos included (`_noramlize_quote_marks` → `noramlize_quote_marks`).
4. Signatures follow the Python definition, not its call sites. Dataclass constructors take every field as a keyword (`LabelledToken.new(index:, text:, pos_tag:, label:, score:, plural:)`). For functions and methods, Python parameters without a default are positional and parameters with a default are keywords (`ingredient_amount_factory(quantity, unit, text, confidence, starting_index, approximate: false, ...)`, `CRFInference.new(model_file, combined_name_labels: false)`, `parse_ingredient(sentence, lang: "en", ..., custom_units: nil)`). Upper-case Python keywords become lower-case Ruby keywords (`APPROXIMATE=` → `approximate:`).
5. Python dataclass fields become Ruby readers of the same name. Boolean dataclass fields (`APPROXIMATE`, `SINGULAR`, `RANGE`, `MULTIPLIER`, `PREPARED_INGREDIENT`, `RANGE`) become lower-case readers with `?`: `approximate?`, `singular?`, `range?`, `multiplier?`, `prepared_ingredient?`.
6. Python module-level constants keep their names (`UNITS`, `STOP_WORDS`).
7. Capitalised Python attribute names become snake_case readers: `ParserDebugInfo.PreProcessor` → `pre_processor`, `ParserDebugInfo.PostProcessor` → `post_processor`.
8. Python dunder methods map to Ruby protocol methods: `__eq__` → `==` (plus `eql?`/`hash` when Python defines `__hash__`), `__str__` → `to_s`, `__repr__` → `inspect`, `__len__` → `size`, `__contains__` → `include?`, `__getitem__` → `[]`.
9. Module-level private helpers that tests use become public constants nested in their owner: `en/postprocess._PartialIngredientAmount` → `En::PostProcessor::PartialIngredientAmount`.
10. Python `logging` becomes `IngredientParser.logger` (default `nil`; any object that responds to `#debug`). The library calls `IngredientParser.logger&.debug { message }` and never requires `logger`, which is a bundled gem, not a default one, on Ruby 4.0.
11. Python `ValueError` → `ArgumentError`, `TypeError` → `TypeError`, `DeprecationWarning` → `Kernel#warn(message, category: :deprecated)`.
12. A pint unit is `Units.registry.unit("cup")`, which returns a `Units::Unit` compared with `==`. A quantity is `Units::Quantity.new(magnitude, unit)`.

## Values

| Python | Ruby |
| --- | --- |
| `fractions.Fraction` | `Rational` |
| `float` | `Float` |
| `None` | `nil` |
| `list` / `tuple` | `Array` (frozen where Python uses a tuple constant) |
| `dict` | `Hash` with String keys for feature dicts and data loaded from JSON |
| `set` | `Set` |
| `pint.Unit` | `Units::Unit` (its `to_s` matches `str(pint_unit)`) |
| `pint.Quantity` | `Units::Quantity` |
| `re` patterns | `Regexp`. Python `\b`, `\w`, `\d` and `\s` are Unicode-aware on `str`; in Ruby use `\p{Word}`/`[[:alnum:]_]`, `\p{Nd}`, `[[:space:]]` or `(?u)` where the input can be non-ASCII. Check every translated pattern against Python on non-ASCII input. |
| `round(x, 6)` | a helper that rounds half to even like Python (`Float#round(6, half: :even)` differs from Python on binary-inexact values: match Python's correctly-rounded decimal behaviour) |

Python `str.capitalize`, `str.title`, `str.lower`, `str.isdigit`, `str.isnumeric`, `str.isalpha`, `str.isupper`, sorting with ties, `dict` ordering and floating-point summation order all have Ruby counterparts that differ at the edges. Port each to match Python exactly and add a test when the edge matters.

## Parity

`docs/parity.md` defines the canonical JSON form of a parse result and how the golden files are made and compared. The gem's output, converted to that form, must equal Python's for every golden sentence.
