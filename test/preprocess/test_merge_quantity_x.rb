# frozen_string_literal: true

require "test_helper"

class TestPreProcessorMergeQuantityX < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_no_x
    input_sentence = "100 g grated cheese"
    assert_equal "100 g grated cheese", @p.send(:merge_quantity_x, input_sentence)
  end

  def test_single_match
    input_sentence = "1 x 390 g jar roasted red peppers"
    assert_equal "1x 390 g jar roasted red peppers", @p.send(:merge_quantity_x, input_sentence)
  end

  def test_two_match
    input_sentence = "1 x can or 0.5 x large jar tomato paste"
    assert_equal "1x can or 0.5x large jar tomato paste", @p.send(:merge_quantity_x, input_sentence)
  end
end
