# frozen_string_literal: true

require "test_helper"

class TestPreProcessorUnescapeHtml < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_half
    input_sentence = "3&frac12; potatoes"
    assert_equal "3½ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_one_third
    input_sentence = "3&frac13; potatoes"
    assert_equal "3⅓ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_two_thirds
    input_sentence = "3&frac23; potatoes"
    assert_equal "3⅔ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_one_quarter
    input_sentence = "3&frac14; potatoes"
    assert_equal "3¼ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_three_quarters
    input_sentence = "3&frac34; potatoes"
    assert_equal "3¾ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_fifth
    input_sentence = "3 &frac15; potatoes"
    assert_equal "3 ⅕ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_two_fifth
    input_sentence = "3 &frac25; potatoes"
    assert_equal "3 ⅖ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_three_fifth
    input_sentence = "3 &frac35; potatoes"
    assert_equal "3 ⅗ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_four_fifth
    input_sentence = "3 &frac45; potatoes"
    assert_equal "3 ⅘ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_one_sixth
    input_sentence = "3 &frac16; potatoes"
    assert_equal "3 ⅙ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_five_sixths
    input_sentence = "3 &frac56; potatoes"
    assert_equal "3 ⅚ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_one_eighth
    input_sentence = "3 &frac18; potatoes"
    assert_equal "3 ⅛ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_three_eighths
    input_sentence = "3 &frac38; potatoes"
    assert_equal "3 ⅜ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_five_eighths
    input_sentence = "3 &frac58; potatoes"
    assert_equal "3 ⅝ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_seven_eighths
    input_sentence = "3 &frac78; potatoes"
    assert_equal "3 ⅞ potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_ndash
    input_sentence = "3 &ndash; 4 potatoes"
    assert_equal "3 – 4 potatoes", @p.send(:unescape_html, input_sentence)
  end

  def test_pound
    input_sentence = "3 potatoes (&pound;1.20)"
    assert_equal "3 potatoes (£1.20)", @p.send(:unescape_html, input_sentence)
  end
end
