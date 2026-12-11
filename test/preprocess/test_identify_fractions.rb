# frozen_string_literal: true

require "test_helper"

class TestPreProcessorIdentifyFractions < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_less_than_one
    input_sentence = "1/2 cup sugar"
    assert_equal "#1$2 cup sugar", @p.send(:identify_fractions, input_sentence)
  end

  def test_greater_than_one
    input_sentence = "1 pound melted butter, about 3 1/3 cups"
    assert_equal "1 pound melted butter, about 3#1$3 cups", @p.send(:identify_fractions, input_sentence)
  end

  def test_no_fraction
    input_sentence = "pinch of salt"
    assert_equal input_sentence, @p.send(:identify_fractions, input_sentence)
  end

  def test_leading_space
    input_sentence = " 1/2 cup sugar"
    assert_equal " #1$2 cup sugar", @p.send(:identify_fractions, input_sentence)
  end

  def test_vulgar_fraction
    input_sentence = "1⁄2 x 20g pack fresh thyme, leaves only"
    assert_equal "#1$2 x 20g pack fresh thyme, leaves only", @p.send(:identify_fractions, input_sentence)
  end

  def test_multiple_fractions
    input_sentence = "1/2 baguette, cut diagonally into about 1/4-inch slices"
    assert_equal "#1$2 baguette, cut diagonally into about #1$4-inch slices",
      @p.send(:identify_fractions, input_sentence)
  end

  def test_percentage_ratio_lean_grade_beef
    input_sentence = "1 lb 80/20 ground beef"
    assert_equal "1 lb 80/20 ground beef", @p.send(:identify_fractions, input_sentence)
  end

  def test_percentage_ratio_lean_grade_turkey
    input_sentence = "1 lb 93/7 ground turkey"
    assert_equal "1 lb 93/7 ground turkey", @p.send(:identify_fractions, input_sentence)
  end

  def test_percentage_ratio_50_50
    input_sentence = "1 lb 50/50 ground beef"
    assert_equal "1 lb 50/50 ground beef", @p.send(:identify_fractions, input_sentence)
  end

  def test_percentage_ratio_99_1
    input_sentence = "1 lb 99/1 ground turkey"
    assert_equal "1 lb 99/1 ground turkey", @p.send(:identify_fractions, input_sentence)
  end

  def test_compound_no_space_keeps_fraction_form
    input_sentence = "11/2 teaspoons sea salt"
    assert_equal "#11$2 teaspoons sea salt", @p.send(:identify_fractions, input_sentence)
  end

  def test_compound_no_space_thirteen_quarters
    input_sentence = "50g/13/4oz unsalted butter, cubed"
    assert_equal "50g/#13$4oz unsalted butter, cubed", @p.send(:identify_fractions, input_sentence)
  end

  def test_one_over_ninety_nine_documented_edge_case
    input_sentence = "1/99 cup of vinegar"
    assert_equal "1/99 cup of vinegar", @p.send(:identify_fractions, input_sentence)
  end

  def test_ratio_adjacent_to_word_no_space
    input_sentence = "80/20ground beef"
    assert_equal "80/20ground beef", @p.send(:identify_fractions, input_sentence)
  end

  def test_two_digit_denominator_small_numerator
    input_sentence = "1/16 inch slices"
    assert_equal "#1$16 inch slices", @p.send(:identify_fractions, input_sentence)
  end

  def test_two_digit_denominator_close_to_one
    input_sentence = "15/16 inch thick"
    assert_equal "#15$16 inch thick", @p.send(:identify_fractions, input_sentence)
  end
end
