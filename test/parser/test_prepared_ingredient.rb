# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPreparedIngredient < Minitest::Test
    def test_no_preparation
      sentence = "3 cups (750 g) flour"
      parsed = IngredientParser.parse_ingredient(sentence)
      parsed.amount.each do |amount|
        refute amount.prepared_ingredient?
      end
    end

    def test_preparation_between_amount_and_name
      sentence = "3 cups (750 g) sifted flour"
      parsed = IngredientParser.parse_ingredient(sentence)
      parsed.amount.each do |amount|
        assert amount.prepared_ingredient?
      end
    end

    def test_preparation_between_name_and_amount
      sentence = "Onion, finely chopped (about 1 cup)"
      parsed = IngredientParser.parse_ingredient(sentence)
      parsed.amount.each do |amount|
        assert amount.prepared_ingredient?
      end
    end

    def test_preparation_after_amount_and_name
      sentence = "3 cups (750 g) flour, sifted"
      parsed = IngredientParser.parse_ingredient(sentence)
      parsed.amount.each do |amount|
        refute amount.prepared_ingredient?
      end
    end

    def test_multiple_names
      sentence = "3 cups (750 ml) diced red or yellow pepper"
      parsed = IngredientParser.parse_ingredient(sentence)
      parsed.amount.each do |amount|
        assert amount.prepared_ingredient?
      end
    end
  end
end
