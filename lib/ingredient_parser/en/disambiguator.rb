# frozen_string_literal: true

module IngredientParser
  module En
    class Disambiguator
      FeatureDisambiguator = Data.define(
        :context_window, :disambiguating_tokens, :feature_applicability, :plural, :same_segment_only,
        :unambiguous_after_quantity
      ) do
        def initialize(context_window:, disambiguating_tokens:, feature_applicability:, plural: nil,
          same_segment_only: true, unambiguous_after_quantity: false)
          super
        end
      end

      def self.create_rule(window, tokens, feature_applicability, **kwargs)
        FeatureDisambiguator.new(
          context_window: window.freeze, disambiguating_tokens: tokens.to_set.freeze, feature_applicability:,
          **kwargs
        )
      end
      private_class_method :create_rule

      AMBIGUOUS_TOKENS = {
        ["clove", "is_unit"] => create_rule([20, 20], ["garlic"], true, same_segment_only: false),
        ["leaf", "is_unit"] => create_rule([2, 2], ["gelatine"], true),
        ["slab", "is_unit"] => create_rule([0, 1], ["bacon"], false, plural: false),
        ["rib", "is_unit"] => create_rule([2, 2], ["celery"], true),
        ["gram", "is_unit"] => create_rule(
          [0, 1], ["flour"], false, plural: false, unambiguous_after_quantity: true
        ),
        ["glass", "is_unit"] => create_rule([0, 1], ["noodles"], false, plural: false),
        ["stem", "is_unit"] => create_rule([0, 1], ["ginger"], false, plural: false),
        ["pound", "is_unit"] => create_rule(
          [0, 1], ["cake"], false, plural: false, unambiguous_after_quantity: true
        ),
        ["medium", "is_size"] => create_rule(
          [0, 3], %w[firm ripe dry roast curry strength heat rare hot], false, plural: false
        )
      }.freeze

      AMBIGUOUS_WORDS = AMBIGUOUS_TOKENS.keys.to_set { |word, _feature| word }.freeze

      attr_reader :tokens, :plural_tokens

      def initialize(tokens, singularised_indices)
        @tokens = tokens
        @plural_tokens = singularised_indices
        @lower = tokens.map { |t| Common.py_lower(t.text) }
      end

      def inspect
        "Disambiguator(tokens=#{Common.py_repr(@lower)}, plural_tokens=#{Common.py_repr(@plural_tokens)})"
      end

      def ambiguous?(index, feature)
        !get_rule(index, feature).nil?
      end

      def does_feature_apply(index, feature)
        rule = get_rule(index, feature)
        if rule.nil?
          IngredientParser.logger&.debug { "#{@lower[index]} is not ambiguous for #{feature}" }
          return true
        end

        apply_rule(index, rule)
      end

      private

      def get_rule(index, feature)
        word = @lower[index]
        return nil unless AMBIGUOUS_WORDS.include?(word)

        rule = AMBIGUOUS_TOKENS[[word, feature]]
        return nil if rule.nil?
        return nil if !rule.plural.nil? && rule.plural != @plural_tokens.include?(index)

        rule
      end

      def apply_rule(index, rule)
        if rule.unambiguous_after_quantity && index > 0 && @tokens[index - 1].feat_text == "!num"
          return true
        end

        before, after = rule.context_window
        segment = @tokens[index].segment
        context_min = [index - before, 0].max
        context_max = [index + after + 1, @tokens.size].min
        (context_min...context_max).each do |context_index|
          next if context_index == index
          next if rule.same_segment_only && @tokens[context_index].segment != segment

          return rule.feature_applicability if rule.disambiguating_tokens.include?(@lower[context_index])
        end

        !rule.feature_applicability
      end
    end
  end
end
