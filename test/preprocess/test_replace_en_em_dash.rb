# frozen_string_literal: true

require "test_helper"

class TestPreProcessorReplaceEnEmDash < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_en_dash
    input_sentence = "2 cups flour – white or self-raising"
    assert_equal "2 cups flour - white or self-raising", @p.send(:replace_en_em_dash, input_sentence)
  end

  def test_em_dash
    input_sentence = "2 cups flour — white or self-raising"
    assert_equal "2 cups flour  -  white or self-raising", @p.send(:replace_en_em_dash, input_sentence)
  end
end
