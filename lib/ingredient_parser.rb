# frozen_string_literal: true

require_relative "ingredient_parser/version"

module IngredientParser
  class Error < StandardError; end

  DATA_DIR = File.expand_path("ingredient_parser/en/data", __dir__).freeze

  SUPPORTED_VOLUMETRIC_UNITS_SYSTEMS = Set["us_customary", "imperial", "metric", "australian", "japanese"].freeze

  class << self
    attr_accessor :logger

    def parse_ingredient(sentence, lang: "en", separate_names: true, discard_isolated_stop_words: true,
      expect_name_in_output: true, string_units: false, imperial_units: false,
      volumetric_units_system: "us_customary", foundation_foods: false, custom_units: nil)
      volumetric_units_system = validate_arguments(sentence, lang, imperial_units, volumetric_units_system, custom_units)

      case lang
      when "en"
        En.parse_ingredient_en(
          sentence,
          separate_names:,
          discard_isolated_stop_words:,
          expect_name_in_output:,
          string_units:,
          volumetric_units_system:,
          foundation_foods:,
          custom_units:
        )
      else
        raise ArgumentError, "Unrecognised value \"#{lang}\""
      end
    end

    def parse_multiple_ingredients(sentences, lang: "en", separate_names: true, discard_isolated_stop_words: true,
      expect_name_in_output: true, string_units: false, imperial_units: false,
      volumetric_units_system: "us_customary", foundation_foods: false, custom_units: nil)
      sentences.map do |sentence|
        parse_ingredient(
          sentence,
          lang:,
          separate_names:,
          discard_isolated_stop_words:,
          expect_name_in_output:,
          string_units:,
          imperial_units:,
          volumetric_units_system:,
          foundation_foods:,
          custom_units:
        )
      end
    end

    def inspect_parser(sentence, lang: "en", separate_names: true, discard_isolated_stop_words: true,
      expect_name_in_output: true, string_units: false, imperial_units: false,
      volumetric_units_system: "us_customary", foundation_foods: false, custom_units: nil)
      volumetric_units_system = validate_arguments(sentence, lang, imperial_units, volumetric_units_system, custom_units)

      case lang
      when "en"
        En.inspect_parser_en(
          sentence,
          separate_names:,
          discard_isolated_stop_words:,
          expect_name_in_output:,
          string_units:,
          volumetric_units_system:,
          foundation_foods:,
          custom_units:
        )
      else
        raise ArgumentError, "Unrecognised value \"#{lang}\""
      end
    end

    private

    def validate_arguments(sentence, lang, imperial_units, volumetric_units_system, custom_units)
      raise ArgumentError, "Cannot parse an empty string." if sentence.nil? || sentence == ""
      raise ArgumentError, "Unsupported language \"#{lang}\"" unless Common::SUPPORTED_LANGUAGES.include?(lang)

      if py_truthy?(custom_units) && !custom_units.is_a?(Hash)
        raise TypeError, "Custom units should be a dict not a #{Common.py_type_name(custom_units)}."
      end

      if py_truthy?(imperial_units)
        warn("imperial_units=True argument is deprecated. Use volumetric_units_system='imperial'",
          uplevel: 2, category: :deprecated)
        volumetric_units_system = "imperial"
      end

      unless SUPPORTED_VOLUMETRIC_UNITS_SYSTEMS.include?(volumetric_units_system)
        raise ArgumentError, "Unsupported volumetric_units_system \"#{volumetric_units_system}\""
      end

      volumetric_units_system
    end

    def py_truthy?(value)
      return false if value.nil? || value == false
      return !value.empty? if value.respond_to?(:empty?)
      return !value.zero? if value.is_a?(Numeric)

      true
    end
  end

  autoload :AlternativeSequence, "ingredient_parser/alternative_sequence"
  autoload :AveragedPerceptron, "ingredient_parser/averaged_perceptron"
  autoload :Common, "ingredient_parser/common"
  autoload :CompositeIngredientAmount, "ingredient_parser/composite_ingredient_amount"
  autoload :CRFInference, "ingredient_parser/crf_inference"
  autoload :En, "ingredient_parser/en"
  autoload :FoundationFood, "ingredient_parser/foundation_food"
  autoload :HTML, "ingredient_parser/html"
  autoload :IngredientAmount, "ingredient_parser/ingredient_amount"
  autoload :IngredientText, "ingredient_parser/ingredient_text"
  autoload :LabelledToken, "ingredient_parser/labelled_token"
  autoload :ParsedIngredient, "ingredient_parser/parsed_ingredient"
  autoload :ParserDebugInfo, "ingredient_parser/parser_debug_info"
  autoload :PerceptronTagger, "ingredient_parser/perceptron_tagger"
  autoload :Token, "ingredient_parser/token"
  autoload :TokenFeatures, "ingredient_parser/token_features"
  autoload :Units, "ingredient_parser/units"
  autoload :UnitSystem, "ingredient_parser/unit_system"
  autoload :ViterbiInference, "ingredient_parser/viterbi_inference"

  unless ENV["INGREDIENT_PARSER_PURE_RUBY"]
    [
      "ingredient_parser/#{RUBY_VERSION[/\A\d+\.\d+/]}/ingredient_parser_native",
      "ingredient_parser/ingredient_parser_native"
    ].each do |native_extension|
      require native_extension
      break
    rescue LoadError => error
      next if error.path == native_extension

      warn "ingredient-parser: the native extension failed to load, using pure Ruby: #{error.message}"
      break
    end
  end
end
