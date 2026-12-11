# frozen_string_literal: true

module IngredientParser
  module En
    autoload :ChunkParser, "ingredient_parser/en/chunk_parser"
    autoload :Constants, "ingredient_parser/en/constants"
    autoload :Disambiguator, "ingredient_parser/en/disambiguator"
    autoload :FoundationFoods, "ingredient_parser/en/foundation_foods"
    autoload :GloVeModel, "ingredient_parser/en/glove_model"
    autoload :Loaders, "ingredient_parser/en/loaders"
    autoload :PostProcessor, "ingredient_parser/en/post_processor"
    autoload :PreProcessor, "ingredient_parser/en/pre_processor"
    autoload :Regex, "ingredient_parser/en/regex"
    autoload :SentenceStructureFeatures, "ingredient_parser/en/sentence_structure_features"
    autoload :Stemmer, "ingredient_parser/en/stemmer"
    autoload :Tokenize, "ingredient_parser/en/tokenize"
    autoload :Utils, "ingredient_parser/en/utils"

    module_function

    def parse_ingredient_en(sentence, separate_names: true, discard_isolated_stop_words: true,
      expect_name_in_output: true, string_units: false, volumetric_units_system: "us_customary",
      foundation_foods: false, custom_units: nil)
      custom_units = {} if custom_units.nil?
      _, postprocessed_sentence = run_pipeline(
        sentence, custom_units, expect_name_in_output,
        separate_names:, discard_isolated_stop_words:, string_units:, volumetric_units_system:, foundation_foods:
      )
      postprocessed_sentence.parsed
    end

    # Unlike parse_ingredient_en, Python adds a capitalised entry for each custom unit here.
    def inspect_parser_en(sentence, separate_names: true, discard_isolated_stop_words: true,
      expect_name_in_output: true, string_units: false, volumetric_units_system: "us_customary",
      foundation_foods: false, custom_units: nil)
      custom_units = {} if custom_units.nil?

      capitalized_units = {}
      custom_units.each do |plural, singular|
        capitalized_units[plural.capitalize] = singular.capitalize unless custom_units.key?(plural.capitalize)
      end
      custom_units = custom_units.merge(capitalized_units)

      processed_sentence, postprocessed_sentence = run_pipeline(
        sentence, custom_units, expect_name_in_output,
        separate_names:, discard_isolated_stop_words:, string_units:, volumetric_units_system:, foundation_foods:
      )

      ParserDebugInfo.new(
        sentence:,
        pre_processor: processed_sentence,
        post_processor: postprocessed_sentence,
        tagger: Loaders.load_parser_model
      )
    end

    def run_pipeline(sentence, custom_units, expect_name_in_output, **post_processor_options)
      IngredientParser.logger&.debug { "Parsing sentence '#{sentence}' using 'en' parser." }
      tagger = Loaders.load_parser_model

      processed_sentence = PreProcessor.new(sentence, custom_units:)
      features = processed_sentence.sentence_features
      tagged = tagger.tag_from_features(features, expect_name_in_output:)
      raise ArgumentError, "not enough values to unpack (expected 2, got 0)" if tagged.empty?

      labels = tagged.map(&:first)
      scores = tagged.map(&:last)
      IngredientParser.logger&.debug { "Sentence token labels: #{Common.py_repr(labels)}." }

      singularised_indices = processed_sentence.singularised_indices
      labelled_tokens = processed_sentence.tokenized_sentence.zip(labels, scores).map do |token, label, score|
        LabelledToken.new(
          index: token.index,
          text: token.text,
          pos_tag: token.pos_tag,
          label:,
          score:,
          plural: singularised_indices.include?(token.index)
        )
      end

      postprocessed_sentence = PostProcessor.new(sentence, labelled_tokens, custom_units, **post_processor_options)
      [processed_sentence, postprocessed_sentence]
    end
    private_class_method :run_pipeline
  end
end
