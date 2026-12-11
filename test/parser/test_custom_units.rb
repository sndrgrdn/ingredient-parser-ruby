# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestParserCustomUnits < Minitest::Test
    def test_unrecognised_units
      p = IngredientParser.parse_ingredient("2 brillig sausages")
      assert_equal "", p.amount[0].unit
      assert_equal "2", p.amount[0].text
    end

    def test_custom_units
      p = IngredientParser.parse_ingredient("2 brillig sausages", custom_units: {"brilligs" => "brillig"})
      assert_equal "brilligs", p.amount[0].unit
      assert_equal "2 brilligs", p.amount[0].text
    end

    def test_custom_unit_case_sensitivity
      p = IngredientParser.parse_ingredient("2 Brillig sausages", custom_units: {"brilligs" => "brillig"})
      refute_equal "Brilligs", p.amount[0].unit
      refute_equal "2 Brilligs", p.amount[0].text
    end

    def test_titlecase_custom_unit
      p = IngredientParser.parse_ingredient("2 Brillig sausages", custom_units: {"Brilligs" => "Brillig"})
      assert_equal "Brilligs", p.amount[0].unit
      assert_equal "2 Brilligs", p.amount[0].text
    end

    def test_uppercase_custom_unit
      p = IngredientParser.parse_ingredient("2 BLS sausages", custom_units: {"BLS" => "BL"})
      assert_equal "BLS", p.amount[0].unit
      assert_equal "2 BLS", p.amount[0].text
    end
  end
end
