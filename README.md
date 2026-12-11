# ingredient-parser

Parse recipe ingredient sentences into structured data: names, amounts, units, size, preparation, comment and purpose.

```ruby
require "ingredient_parser"

result = IngredientParser.parse_ingredient("1 red or yellow bell pepper, chopped")
result.name.map(&:text)    # => ["red bell pepper", "yellow bell pepper"]
result.amount.first.quantity # => (1/1)
result.preparation.text    # => "chopped"
```

This gem is a Ruby port of [ingredient-parser](https://github.com/strangetom/ingredient-parser) 2.10.0 by Tom Strange. It ships the original trained model and returns the same result as the Python library, field by field, for every one of 121,390 test sentences (see [Parity](#parity)).

## Installation

The gem is not published to RubyGems.org yet. Use it from a path or a Git checkout:

```ruby
# Gemfile
gem "ingredient-parser", path: "../ingredient-parser-ruby"
```

It needs Ruby 3.3 or later. The packaged gem is about 6 MB, most of it model data.

### Native code

The gem's hot paths (CRF tagging, feature assembly, the POS tagger and foundation-food matching) have a Rust implementation in a native extension. The extension returns bit-identical results to the pure Ruby code and makes parsing faster, most of all with `foundation_foods: true`.

- Precompiled platform gems for `arm64-darwin`, `x86_64-darwin`, `aarch64-linux`, `x86_64-linux`, `aarch64-linux-musl` and `x86_64-linux-musl` include the extension for Ruby 3.3, 3.4 and 4.0. They have no dependencies and need no compiler.
- On other platforms, the source gem compiles the extension if `cargo` (Rust 1.88 or later) and libclang are installed. Without `cargo`, the gem installs and runs in pure Ruby. The source gem depends on `rb_sys` to build.
- Set `INGREDIENT_PARSER_PURE_RUBY=1` to run in pure Ruby. During a source gem install, the variable skips the compile.

[docs/native.md](docs/native.md) describes how the extension is built, tested and released.

## Usage

### Parse a sentence

```ruby
result = IngredientParser.parse_ingredient("2 cups (500 ml) whole milk, warmed")

result.sentence               # => "2 cups (500 ml) whole milk, warmed"
result.name                   # => [IngredientText(text='whole milk', confidence=0.999655, starting_index=6)]
result.amount.map { |a| [a.quantity, a.unit.to_s, a.text] }
# => [[(2/1), "cup", "2 cups"], [(500/1), "milliliter", "500 ml"]]
result.preparation&.text      # => "warmed"
result.size, result.comment, result.purpose
result.foundation_foods       # => [] unless foundation_foods: true
```

`name` is an array because one sentence can name alternatives ("red or yellow bell pepper"). `size`, `preparation`, `comment` and `purpose` are `IngredientText` objects or `nil`. Each `IngredientText` has `text`, `confidence` (0 to 1) and `starting_index` (the token where it starts).

Each amount is an `IngredientAmount` with `quantity` and `quantity_max` (`Rational`, or a `String` such as `"dozen"`), `unit`, `text`, `confidence`, `starting_index` and the flags `approximate?`, `singular?`, `range?`, `multiplier?` and `prepared_ingredient?`. Amounts that belong together, such as "1 lb 2 oz", come as a `CompositeIngredientAmount`.

### Options

`parse_ingredient` takes the same options as the Python function, as keywords:

| Option | Default | Effect |
| --- | --- | --- |
| `separate_names:` | `true` | Return one name per alternative ingredient; `false` returns them as one name. |
| `discard_isolated_stop_words:` | `true` | Drop stop words left on their own in name, preparation and comment. |
| `expect_name_in_output:` | `true` | If the model labels no word as the name, pick the most likely name anyway. |
| `string_units:` | `false` | Return units as strings instead of `IngredientParser::Units::Unit` objects. |
| `volumetric_units_system:` | `"us_customary"` | Which cup, tablespoon, pint and so on: `"us_customary"`, `"imperial"`, `"metric"`, `"australian"` or `"japanese"`. |
| `foundation_foods:` | `false` | Match each name to a USDA FoodData Central entry (`result.foundation_foods`). About 1.4 times slower with the native extension, 4.4 times in pure Ruby. |
| `custom_units:` | `nil` | Extra units, as a Hash of plural to singular, e.g. `{"handfuls" => "handful"}`. |

`imperial_units: true` is accepted for compatibility and emits a deprecation warning (shown when `Warning[:deprecated]` is on). Use `volumetric_units_system: "imperial"` instead.

### Several sentences, and inspection

```ruby
IngredientParser.parse_multiple_ingredients(["1 cup flour", "2 eggs"])
debug = IngredientParser.inspect_parser("1 cup flour")
debug.pre_processor.tokenized_sentence  # tokens, part-of-speech tags and features
debug.post_processor                     # labelled tokens and how they were grouped
```

### Units

Units are `IngredientParser::Units::Unit` objects that print like the Python library's pint units (`"cup"`, `"fluid_ounce"`, `"milliliter"`). An amount can be converted, as in Python:

```ruby
amount = IngredientParser.parse_ingredient("2 cups flour").amount.first
amount.convert_to("ml").quantity  # => (11829411824999997/25000000000000), about 473.2
```

`IngredientParser::Units` is a small unit system built for this gem, not a general replacement for pint.

### Performance

On an Apple M4 Pro with the native extension, Ruby 4.0 with YJIT parses about 5,100 lines a second with default options, against 2,600 for the Python library, and about 3,600 a second with `foundation_foods: true` (Python: 1,300). In pure Ruby the gem parses about 2,000 and 450 lines a second. Enable YJIT when parsing in bulk (`RUBY_YJIT_ENABLE=1` or `ruby --yjit`). The model files load once, lazily, on the first parse (about 0.2 s; foundation-food data loads on the first match). See [docs/benchmark.md](docs/benchmark.md).

Parsing is thread-safe: the model files load once behind a mutex, and parallel threads return the same results as serial parsing.

### Logging

Set `IngredientParser.logger` to any object that responds to `debug` (a `Logger`, for instance) to see debug messages. It is `nil` by default.

## Parity

The gem is a line-by-line port, checked against the Python library as the oracle:

- All 585 test cases of the Python test suite are ported to Minitest and pass, with the same inputs and expected values.
- The Python library's output was recorded for all 88,160 sentences of its training database and 33,230 distinct ingredient lines from a separate allrecipes corpus. The gem matches it on 121,390 of 121,390 sentences, at every stage (tokens, part-of-speech tags, features, labels with scores, final result), with default options and with foundation foods.
- On Ruby 3.3 and 3.4, which lack `Math.log1p`, 76 sentences differ in the last bits of raw token scores (at most 5.7e-14). Labels and the final result still match every sentence.

[docs/parity.md](docs/parity.md) has the method, the canonical output format and the numbers. [docs/evaluation.md](docs/evaluation.md) scores the names against the hand-labelled TASTEset dataset.

## Differences from the Python library

- Python `ValueError` is `ArgumentError`; `TypeError` stays `TypeError`.
- Quantities are `Rational`, not `Fraction`. Units are `IngredientParser::Units`, not pint.
- Booleans end in `?` (`approximate?`); keyword arguments are lower case.
- Python's foundation-food confidences depend on the process's hash seed (they vary by about 1e-6 in 4.5% of sentences). The gem reproduces Python's results under `PYTHONHASHSEED=0`.

## Development

```sh
bin/setup
bundle exec rake compile    # build the native extension (needs Rust)
bundle exec rake            # tests and Standard
INGREDIENT_PARSER_PURE_RUBY=1 bundle exec rake test   # tests in pure Ruby
```

Checking parity needs the Python library and its training data. `script/golden.py` records Python's output into `tmp/golden/`, and `script/parity` compares the gem with it; see [docs/parity.md](docs/parity.md). [docs/porting.md](docs/porting.md) describes how Python names and values map to Ruby.

## Credits and licence

The parser design, the trained model and the data files are the work of Tom Strange, from [ingredient-parser](https://github.com/strangetom/ingredient-parser) (MIT). The part-of-speech tagger weights are NLTK's `averaged_perceptron_tagger_eng`, from textblob-aptagger by Matthew Honnibal (MIT). The unit definitions derive from [pint](https://github.com/hgrecco/pint) (BSD-3-Clause). The foundation-food data comes from USDA FoodData Central.

This gem is released under the MIT licence. See [LICENSE](LICENSE) for all notices.
