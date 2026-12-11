# frozen_string_literal: true

module IngredientParser
  module En
    module Constants
      units = {
        "balls" => "ball",
        "bags" => "bag",
        "bars" => "bar",
        "baskets" => "basket",
        "batches" => "batch",
        "blocks" => "block",
        "bottles" => "bottle",
        "boxes" => "box",
        "branches" => "branch",
        "buckets" => "bucket",
        "bulbs" => "bulb",
        "bunches" => "bunch",
        "bundles" => "bundle",
        "c" => "c",
        "cans" => "can",
        "canisters" => "canister",
        "chunks" => "chunk",
        "cloves" => "clove",
        "clusters" => "cluster",
        "counts" => "count",
        "cl" => "cl",
        "cL" => "cL",
        "cubes" => "cube",
        "cups" => "cup",
        "cutlets" => "cutlet",
        "dashes" => "dash",
        "dessertspoons" => "dessertspoon",
        "dollops" => "dollop",
        "drops" => "drop",
        "ears" => "ear",
        "envelopes" => "envelope",
        "feet" => "foot",
        "fl" => "fl",
        "floz" => "floz",
        "g" => "g",
        "gm" => "gm",
        "gal" => "gal",
        "gallons" => "gallon",
        "glasses" => "glass",
        "grams" => "gram",
        "grinds" => "grind",
        "handfuls" => "handful",
        "heads" => "head",
        "jars" => "jar",
        "jiggers" => "jigger",
        "kg" => "kg",
        "kilos" => "kilo",
        "kilograms" => "kilogram",
        "knobs" => "knob",
        "ladles" => "ladle",
        "lbs" => "lb",
        "leaves" => "leaf",
        "lengths" => "length",
        "links" => "link",
        "l" => "l",
        "liters" => "liter",
        "litres" => "litre",
        "loaves" => "loaf",
        "milliliters" => "milliliter",
        "millilitres" => "millilitre",
        "ml" => "ml",
        "mL" => "mL",
        "mugs" => "mug",
        "ounces" => "ounce",
        "oz" => "oz",
        "packs" => "pack",
        "packages" => "package",
        "packets" => "packet",
        "pairs" => "pair",
        "pieces" => "piece",
        "pinches" => "pinch",
        "pints" => "pint",
        "pods" => "pod",
        "pots" => "pot",
        "pounds" => "pound",
        "pts" => "pt",
        "punnets" => "punnet",
        "rashers" => "rasher",
        "recipes" => "recipe",
        "rectangles" => "rectangle",
        "ribs" => "rib",
        "quarts" => "quart",
        "qt" => "qt",
        "sachets" => "sachet",
        "scoops" => "scoop",
        "sections" => "section",
        "segments" => "segment",
        "shakes" => "shake",
        "sheets" => "sheet",
        "shots" => "shot",
        "shoots" => "shoot",
        "slabs" => "slab",
        "slices" => "slice",
        "sprigs" => "sprig",
        "squares" => "square",
        "stalks" => "stalk",
        "stems" => "stem",
        "sticks" => "stick",
        "strips" => "strip",
        "ts" => "t",
        "tablespoons" => "tablespoon",
        "tbsps" => "tbsp",
        "tbs" => "tb",
        "teaspoons" => "teaspoon",
        "tins" => "tin",
        "tsps" => "tsp",
        "tubs" => "tub",
        "tubes" => "tube",
        "twists" => "twist",
        "units" => "unit",
        "wedges" => "wedge",
        "vials" => "vial",
        "wheels" => "wheel"
      }.freeze

      capitalized_units = {}
      units.each do |plural, singular|
        capitalized_units[plural.capitalize] = singular.capitalize
        capitalized_units[plural.upcase] = singular.upcase
      end
      UNITS = units.merge(capitalized_units).freeze

      FLATTENED_UNITS_LIST = UNITS.flat_map { |plural, singular| [plural, singular] }.to_set.freeze

      UNITS_RINDEX = UNITS.to_h { |plural, singular| [singular, plural] }.freeze

      SIZES = %w[big bite-size bite-sized extra-large jumbo large lg little md medium medium-large medium-size medium-sized medium-small medium-to-large miniature regular slim sm small small-to-medium smaller smallest thick thin tiny].freeze

      STRING_NUMBERS = {
        "one-quarter" => "1/4",
        "one-half" => "1/2",
        "three-quarter" => "3/4",
        "three-quarters" => "3/4",
        "one" => "1",
        "two" => "2",
        "three" => "3",
        "four" => "4",
        "five" => "5",
        "six" => "6",
        "seven" => "7",
        "eight" => "8",
        "nine" => "9",
        "ten" => "10",
        "eleven" => "11",
        "twelve" => "12",
        "thirteen" => "13",
        "fourteen" => "14",
        "fifteen" => "15",
        "sixteen" => "16",
        "seventeen" => "17",
        "eighteen" => "18",
        "nineteen" => "19"
      }.freeze

      UNICODE_FRACTIONS_TO_TEXT = {
        "-\u215B" => "-1/8",
        "-\u215C" => "-3/8",
        "-\u215D" => "-5/8",
        "-\u215E" => "-7/8",
        "-\u2159" => "-1/6",
        "-\u215A" => "-5/6",
        "-\u2155" => "-1/5",
        "-\u2156" => "-2/5",
        "-\u2157" => "-3/5",
        "-\u2158" => "-4/5",
        "-\u00BC" => "-1/4",
        "-\u00BE" => "-3/4",
        "-\u2153" => "-1/3",
        "-\u2154" => "-2/3",
        "-\u00BD" => "-1/2",
        "\u215B" => " 1/8",
        "\u215C" => " 3/8",
        "\u215D" => " 5/8",
        "\u215E" => " 7/8",
        "\u2159" => " 1/6",
        "\u215A" => " 5/6",
        "\u2155" => " 1/5",
        "\u2156" => " 2/5",
        "\u2157" => " 3/5",
        "\u2158" => " 4/5",
        "\u00BC" => " 1/4",
        "\u00BE" => " 3/4",
        "\u2153" => " 1/3",
        "\u2154" => " 2/3",
        "\u00BD" => " 1/2"
      }.freeze

      STOP_WORDS = Set.new(%w[i me my myself we our ours ourselves you you're you've you'll you'd your yours yourself yourselves he him his himself she she's her hers herself it it's its itself they them their theirs themselves what which who whom this that that'll these those am is are was were be been being have has had having do does did doing a an the and but if or because as until while of at by for with about against between into through during before after above below to from up down in out on off over under again further then once here there when where why how all any each few more most other some such no nor not only own same so than too very can will just don't should should've now aren't couldn't didn't doesn't hadn't hasn't haven't isn't mightn't mustn't needn't shan't shouldn't wasn't weren't won't wouldn't]).freeze

      APPROXIMATE_PREFIXES = %w[about approx approximately nearly roughly ~ generous].freeze
      APPROXIMATE_SUFFIXES = [%w[or so].freeze].freeze
      SINGULAR_TOKENS = %w[each].freeze
      PREPARED_INGREDIENT_TOKENS = [%w[to yield].freeze, %w[to make].freeze].freeze

      UNIT_SYNONYMS = [
        Set["cup", "c"],
        Set["gram", "g", "gm"],
        Set["kilogram", "kg"],
        Set["litre", "liter", "l"],
        Set["ounce", "oz"],
        Set["pound", "lb"],
        Set["quart", "qt"],
        Set["tablespoon", "tbsp", "tbs", "tb"],
        Set["teaspoon", "tsp"],
        Set["pint", "pt"]
      ].each(&:freeze).freeze

      LENGTH_UNITS = Set.new(%w[centimeter centimeters centimetre centimetres cm in inch inches millimeter millimeters millimetre millimetres mm]).freeze

      DIMENSIONS = Set.new(%w[diameter inch-long inch-thick length long thick thickness wide width]).freeze

      INDEFINITE_QUANTIFIERS = Set.new(%w[couple few many plenty more several some]).freeze

      ASCII_SHAPE_TABLE = [
        *("a".."z").map { |c| [c, "x"] },
        *("A".."Z").map { |c| [c, "X"] },
        *("0".."9").map { |c| [c, "d"] }
      ].to_h.freeze

      OPEN_BRACKET = Set["(", "["].freeze
      CLOSE_BRACKET = Set[")", "]"].freeze
      BREAKS = Set[",", ";"].freeze
      OR_TOKENS = Set["or", "and/or"].freeze

      # Defined last: building it loads En::Regex, which reads the constants above.
      STRING_NUMBERS_REGEXES = STRING_NUMBERS.to_h do |s, n|
        [s, [Regex.compile("\\b(#{s})\\b", ignorecase: true), n].freeze]
      end.freeze
    end
  end
end
