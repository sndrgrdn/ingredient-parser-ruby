# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestParserArgumentValidation < Minitest::Test
    def test_unsupported_language
      error = assert_raises(ArgumentError) do
        IngredientParser.parse_ingredient("1 apple", lang: "es")
      end
      assert_match(/Unsupported language/, error.message)
    end

    def test_imperial_units_warning
      deprecated = Warning[:deprecated]
      Warning[:deprecated] = true
      assert_output(nil, /imperial_units=True argument is deprecated./) do
        IngredientParser.parse_ingredient("1 apple", imperial_units: true)
      end
    ensure
      Warning[:deprecated] = deprecated
    end

    def test_unsupported_volumetric_units_system
      error = assert_raises(ArgumentError) do
        IngredientParser.parse_ingredient("1 apple", volumetric_units_system: "uk")
      end
      assert_match(/Unsupported volumetric_units_system/, error.message)
    end
  end
end
