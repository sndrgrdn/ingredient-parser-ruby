# frozen_string_literal: true

require "test_helper"

module TestFoundationFoods
  OVERRIDE_EXAMPLES = [
    ["1 egg", 748967],
    ["2 eggs", 748967],
    ["1 tbsp salt", 746775],
    ["4 cloves garlic, crushed", 1104647]
  ].freeze

  SIMPLE_EXAMPLES = [
    ["½ yellow bell pepper, chopped", 2258589],
    ["8 large strawberries, hulled and halved", 2346409],
    ["1 cup white wine", 2710689],
    ["1 lg yellow onion, chopped", 790646],
    ["3 red chili peppers, seeded and finely chopped", 170106],
    ["1/2 teaspoon ground ginger", 170926],
    ["2 large red onions, sliced", 790577],
    ["3 skinless, boneless chicken breasts, chopped into 2 cm cubes", 2646170],
    ["200 g canned chopped tomatoes", 2685581],
    ["4 tbsp tomato ketchup", 2709733],
    ["small handful fresh parsley, leaves picked and chopped", 170416]
  ].freeze

  BIAS_EXAMPLES = [
    ["2 red or green peppers", [2258588, 2258590]],
    ["2 cooked red or green peppers", [2709976, 2709977]]
  ].freeze

  MULTIPLE_EXAMPLES = [
    ["salt and black pepper", [170931, 746775]],
    ["24 leaves fresh basil or dried basil", [172232, 171317]],
    ["2 red or green peppers", [2258588, 2258590]],
    ["250 ml hot beef or chicken stock", [172883, 172884]]
  ].freeze

  NO_MATCH_EXAMPLES = ["twelve bonbons"].freeze

  NO_EMBEDDING_TOKENS = [
    ["1 waxgourd", 170069],
    ["200 g lionfish", nil],
    ["1 cup x", nil]
  ].freeze

  # Every case here is pytest.mark.model_dependent.
  class TestPostProcessorMatchFoundationFoods < Minitest::Test
    def self.case_name(prefix, sentence)
      "#{prefix}_#{sentence.downcase.gsub(/[^a-z0-9]+/, "_").delete_suffix("_")}"
    end

    OVERRIDE_EXAMPLES.each do |sentence, fdc_id|
      define_method(case_name("test_match_foundation_foods_overrides", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        refute_equal [], p.foundation_foods
        assert_equal fdc_id, p.foundation_foods[0].fdc_id
        assert_equal 1, p.foundation_foods[0].confidence
      end
    end

    SIMPLE_EXAMPLES.each do |sentence, fdc_id|
      define_method(case_name("test_match_foundation_foods_simple", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        refute_equal [], p.foundation_foods
        assert_equal fdc_id, p.foundation_foods[0].fdc_id
      end
    end

    SIMPLE_EXAMPLES.each do |sentence, fdc_id|
      define_method(case_name("test_match_foundation_foods_simple_combined_names", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, separate_names: false, foundation_foods: true)
        refute_equal [], p.foundation_foods
        assert_equal fdc_id, p.foundation_foods[0].fdc_id
      end
    end

    MULTIPLE_EXAMPLES.each do |sentence, fdc_ids|
      define_method(case_name("test_match_foundation_foods_multiple", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        assert_operator p.foundation_foods.size, :>, 1
        p.foundation_foods.each { |ff| assert_includes fdc_ids, ff.fdc_id }
      end
    end

    BIAS_EXAMPLES.each do |sentence, fdc_ids|
      define_method(case_name("test_match_foundation_foods_bias", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        assert_operator p.foundation_foods.size, :>, 1
        p.foundation_foods.each { |ff| assert_includes fdc_ids, ff.fdc_id }
      end
    end

    NO_MATCH_EXAMPLES.each do |sentence|
      define_method(case_name("test_match_foundation_foods_no_match", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        assert_equal [], p.foundation_foods
      end
    end

    NO_EMBEDDING_TOKENS.each do |sentence, fdc_id|
      define_method(case_name("test_match_foundation_foods_no_embeddings", sentence)) do
        p = IngredientParser.parse_ingredient(sentence, foundation_foods: true)
        if fdc_id
          refute_equal [], p.foundation_foods
          assert_equal fdc_id, p.foundation_foods[0].fdc_id
        else
          assert_equal [], p.foundation_foods
        end
      end
    end
  end
end
