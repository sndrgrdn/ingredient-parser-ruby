# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestParserNamesWithDuplicateWords < Minitest::Test
    def test_mahi_mahi
      parsed = IngredientParser.parse_ingredient("3/4 pound mahi mahi fillets ")
      assert_equal "mahi mahi fillets", parsed.name[0].text
    end

    def test_agar_agar
      parsed = IngredientParser.parse_ingredient("1/2 tsp agar agar")
      assert_equal "agar agar", parsed.name[0].text
    end

    def test_cara_cara
      parsed = IngredientParser.parse_ingredient("1 Cara Cara orange, cut into 8 slices")
      assert_equal "Cara Cara orange", parsed.name[0].text
    end

    def test_chow_chow
      parsed = IngredientParser.parse_ingredient("2 tablespoons mild Tennessee chow chow (optional")
      assert_equal "mild Tennessee chow chow", parsed.name[0].text
    end
  end
end
