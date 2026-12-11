# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestSeparateNames < Minitest::Test
    def test_separate_names
      sentence = "200 ml beef or chicken stock"
      parsed = IngredientParser.parse_ingredient(sentence, separate_names: true)
      assert_equal 2, parsed.name.size
    end

    def test_not_separate_names
      sentence = "200 ml beef of chicken stock"
      parsed = IngredientParser.parse_ingredient(sentence, separate_names: false)
      assert_equal 1, parsed.name.size
    end
  end
end
