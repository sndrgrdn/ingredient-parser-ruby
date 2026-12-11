# frozen_string_literal: true

require "test_helper"

class TestPreProcessorNormalizeQuoteMarks < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_double_quotes
    assert_equal '1 2" piece ginger', @p.send(:noramlize_quote_marks, "1 2” piece ginger")
    assert_equal '1 2" piece ginger', @p.send(:noramlize_quote_marks, "1 2“ piece ginger")
    assert_equal '1 2" piece ginger', @p.send(:noramlize_quote_marks, "1 2″ piece ginger")
  end

  def test_single_quotes
    assert_equal "3' length sausage casing", @p.send(:noramlize_quote_marks, "3’ length sausage casing")
    assert_equal "3' length sausage casing", @p.send(:noramlize_quote_marks, "3′ length sausage casing")
  end
end
