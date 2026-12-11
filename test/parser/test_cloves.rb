# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestParserCloves < Minitest::Test
    def test_clove_ingredient_singular
      parsed = IngredientParser.parse_ingredient("1 clove")

      assert_includes parsed.name[0].text, "clove"
      refute_includes parsed.amount[0].unit, "clove"
    end

    def test_clove_ingredient_plural
      parsed = IngredientParser.parse_ingredient("1 tsp cloves")

      assert_includes parsed.name[0].text, "cloves"
      refute_equal "cloves", parsed.amount[0].unit
    end

    def test_clove_unit_singular
      parsed = IngredientParser.parse_ingredient("1 garlic clove")

      refute_includes parsed.name[0].text, "clove"
      assert_includes parsed.amount[0].unit, "clove"
    end

    def test_clove_unit_singular_switched_order
      parsed = IngredientParser.parse_ingredient("1 clove garlic")

      refute_includes parsed.name[0].text, "clove"
      assert_includes parsed.amount[0].unit, "clove"
    end

    def test_clove_unit_plural
      parsed = IngredientParser.parse_ingredient("2 garlic cloves")

      refute_includes parsed.name[0].text, "cloves"
      assert_includes parsed.amount[0].unit, "cloves"
    end

    def test_clove_unit_plural_switched_order
      parsed = IngredientParser.parse_ingredient("2 cloves garlic")

      refute_includes parsed.name[0].text, "cloves"
      assert_includes parsed.amount[0].unit, "cloves"
    end
  end
end
