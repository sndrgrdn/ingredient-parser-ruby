# frozen_string_literal: true

require "test_helper"

class TestPreProcessorSinglariseUnits < Minitest::Test
  def test_embedded
    p = IngredientParser::En::PreProcessor.new("2.5 cups beer", custom_units: {})
    assert_equal ["2.5", "cup", "beer"], p.tokenized_sentence.map(&:text)
    assert_equal [1], p.singularised_indices
  end

  def test_capitalised
    p = IngredientParser::En::PreProcessor.new("2.5 Boxes Candy", custom_units: {})
    assert_equal ["2.5", "Box", "Candy"], p.tokenized_sentence.map(&:text)
    assert_equal [1], p.singularised_indices
  end

  def test_start
    p = IngredientParser::En::PreProcessor.new("leaves of basil", custom_units: {})
    assert_equal ["leaf", "of", "basil"], p.tokenized_sentence.map(&:text)
    assert_equal [0], p.singularised_indices
  end

  def test_start_capitalised
    p = IngredientParser::En::PreProcessor.new("Wedges of lemon", custom_units: {})
    assert_equal ["Wedge", "of", "lemon"], p.tokenized_sentence.map(&:text)
    assert_equal [0], p.singularised_indices
  end

  def test_multiple_units
    p = IngredientParser::En::PreProcessor.new("2 tablespoons plus 2 teaspoons", custom_units: {})
    assert_equal ["2", "tablespoon", "plus", "2", "teaspoon"], p.tokenized_sentence.map(&:text)
    assert_equal [1, 4], p.singularised_indices
  end

  def test_identical_singular_plural_forms
    p = IngredientParser::En::PreProcessor.new("2 kg potatoes", custom_units: {})
    assert_equal ["2", "kg", "potatoes"], p.tokenized_sentence.map(&:text)
    assert_equal [], p.singularised_indices
  end
end
