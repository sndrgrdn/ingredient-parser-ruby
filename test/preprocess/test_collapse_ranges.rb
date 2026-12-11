# frozen_string_literal: true

require "test_helper"

class TestPreProcessorCollapseRanges < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_no_range
    input_sentence = "100-200 g grated cheese"
    assert_equal input_sentence, @p.send(:collapse_ranges, input_sentence)
  end

  def test_left_hand_expand
    input_sentence = "100 -200 g grated cheese"
    assert_equal "100-200 g grated cheese", @p.send(:collapse_ranges, input_sentence)
  end

  def test_right_hand_expand
    input_sentence = "100-  200 g grated cheese"
    assert_equal "100-200 g grated cheese", @p.send(:collapse_ranges, input_sentence)
  end

  def test_both_sides_expanded
    input_sentence = "100 -  200 g grated cheese"
    assert_equal "100-200 g grated cheese", @p.send(:collapse_ranges, input_sentence)
  end

  def test_fake_fraction
    input_sentence = "#1$2 - #3$4 cups grated cheese"
    assert_equal "#1$2-#3$4 cups grated cheese", @p.send(:collapse_ranges, input_sentence)
  end
end
