# frozen_string_literal: true

require "test_helper"

class TestPreProcessorReplaceUnicodeFractions < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_half
    input_sentence = "3½ potatoes"
    assert_equal "3 1/2 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_third
    input_sentence = "3⅓ potatoes"
    assert_equal "3 1/3 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_two_thirds
    input_sentence = "3⅔ potatoes"
    assert_equal "3 2/3 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_quarter
    input_sentence = "3¼ potatoes"
    assert_equal "3 1/4 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_three_quarters
    input_sentence = "3¾ potatoes"
    assert_equal "3 3/4 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_fifth
    input_sentence = "3 ⅕ potatoes"
    assert_equal "3  1/5 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_two_fifth
    input_sentence = "3 ⅖ potatoes"
    assert_equal "3  2/5 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_three_fifth
    input_sentence = "3 ⅗ potatoes"
    assert_equal "3  3/5 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_four_fifth
    input_sentence = "3 ⅘ potatoes"
    assert_equal "3  4/5 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_one_sixth
    input_sentence = "3 ⅙ potatoes"
    assert_equal "3  1/6 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_five_sixths
    input_sentence = "3 ⅚ potatoes"
    assert_equal "3  5/6 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_one_eighth
    input_sentence = "3 ⅛ potatoes"
    assert_equal "3  1/8 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_three_eighths
    input_sentence = "3 ⅜ potatoes"
    assert_equal "3  3/8 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_five_eighths
    input_sentence = "3 ⅝ potatoes"
    assert_equal "3  5/8 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_seven_eighths
    input_sentence = "3 ⅞ potatoes"
    assert_equal "3  7/8 potatoes", @p.send(:replace_unicode_fractions, input_sentence)
  end

  def test_range
    input_sentence = "¼-½ teaspoon"
    assert_equal " 1/4-1/2 teaspoon", @p.send(:replace_unicode_fractions, input_sentence)
  end
end
