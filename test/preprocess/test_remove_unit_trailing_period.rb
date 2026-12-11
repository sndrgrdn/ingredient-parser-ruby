# frozen_string_literal: true

require "test_helper"

class TestPreProcessorRemoveUnitTrailingPeriod < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_tsp
    input_sentence = "2 tsps. ground cinnamon"
    assert_equal "2 tsps ground cinnamon", @p.send(:remove_unit_trailing_period, input_sentence)
  end

  def test_tbsp
    input_sentence = "1 tbsp. tomato sauce"
    assert_equal "1 tbsp tomato sauce", @p.send(:remove_unit_trailing_period, input_sentence)
  end

  def test_lb
    input_sentence = "3 lbs. minced beef"
    assert_equal "3 lbs minced beef", @p.send(:remove_unit_trailing_period, input_sentence)
  end

  def test_oz_no_space
    input_sentence = "1 12oz. can chopped tomatoes"
    assert_equal "1 12oz can chopped tomatoes", @p.send(:remove_unit_trailing_period, input_sentence)
  end

  def test_no_match_within_word
    input_sentence = "2 bulbs."
    assert_equal input_sentence, @p.send(:remove_unit_trailing_period, input_sentence)
  end
end
