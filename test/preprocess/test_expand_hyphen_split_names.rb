# frozen_string_literal: true

require "test_helper"

class TestPreProcessorExpandHyphenSplitNames < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_single_hypen_split
    input_sentence = "15 cups hot unsalted stove- or air-popped popcorn"
    assert_equal "15 cups hot unsalted stove-popped or air-popped popcorn",
      @p.send(:expand_hyphen_split_names, input_sentence)
  end

  def test_single_hypen_split_with_apostrophe
    input_sentence = "2 tbsp semi-aged sheep's- or cow's-milk cheese"
    assert_equal "2 tbsp semi-aged sheep's-milk or cow's-milk cheese",
      @p.send(:expand_hyphen_split_names, input_sentence)
  end

  def test_no_hypen_split
    input_sentence = "4 tbsp tablespoons good- quality mayonnaise"
    assert_equal "4 tbsp tablespoons good- quality mayonnaise",
      @p.send(:expand_hyphen_split_names, input_sentence)
  end

  def test_multiple_hypen_splits
    input_sentence = "1/3 cup peanut- or garlic-flavored stir-fry sauce " \
      "or garlic- or ginger-infused oil"
    assert_equal "1/3 cup peanut-flavored or garlic-flavored stir-fry sauce " \
      "or garlic-infused or ginger-infused oil",
      @p.send(:expand_hyphen_split_names, input_sentence)
  end
end
