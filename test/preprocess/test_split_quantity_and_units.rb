# frozen_string_literal: true

require "test_helper"

class TestPreProcessorSplitQuantityAndUnits < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_basic
    input_sentence = "100g plain flour"
    assert_equal "100 g plain flour", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_decimal
    input_sentence = "2.5cups orange juice"
    assert_equal "2.5 cups orange juice", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_inch
    input_sentence = "2.5\" square chocolate"
    assert_equal "2.5\" square chocolate", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_hyphen_seperator
    input_sentence = "2-pound whole chicken"
    assert_equal "2 pound whole chicken", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_unit_then_number
    input_sentence = "2lb1oz cherry tomatoes"
    assert_equal "2 lb 1 oz cherry tomatoes", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_unit_hyphen_number
    input_sentence = "2lb-1oz cherry tomatoes"
    assert_equal "2 lb - 1 oz cherry tomatoes", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_non_unit_c
    input_sentence = "1 4-chop rack of lamb"
    assert_equal "1 4-chop rack of lamb", @p.send(:split_quantity_and_units, input_sentence)
  end

  def test_non_unit_g
    input_sentence = "2 slices 5-grain bread"
    assert_equal "2 slices 5-grain bread", @p.send(:split_quantity_and_units, input_sentence)
  end
end
