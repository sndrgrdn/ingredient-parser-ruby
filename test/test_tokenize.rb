# frozen_string_literal: true

require "test_helper"

module TestTokenize
  class TestTokenize < Minitest::Test
    def test_simple_sentence
      sentence = "1 tbsp mint sauce"
      assert_equal ["1", "tbsp", "mint", "sauce"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_parens
      sentence = "14 ounce (400 g) can chickpeas"
      assert_equal ["14", "ounce", "(", "400", "g", ")", "can", "chickpeas"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_square_brackets
      sentence = "14 ounce [400 g] can chickpeas"
      assert_equal ["14", "ounce", "[", "400", "g", "]", "can", "chickpeas"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_curly_braces
      sentence = "14 ounce {400 g} can chickpeas"
      assert_equal ["14", "ounce", "{", "400", "g", "}", "can", "chickpeas"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_comma_quote
      sentence = '1" piece ginger, finely grated'
      assert_equal ['1"', "piece", "ginger", ",", "finely", "grated"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_colon_semicolon
      sentence = "Egg wash: 2 egg yolks; whisked"
      assert_equal ["Egg", "wash", ":", "2", "egg", "yolks", ";", "whisked"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_degree_symbol
      sentence = "0.25 cup warm water (105°F)"
      assert_equal ["0.25", "cup", "warm", "water", "(", "105°F", ")"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_full_stop
      sentence = "Freshly grated Parmesan cheese, for garnish."
      assert_equal ["Freshly", "grated", "Parmesan", "cheese", ",", "for", "garnish", "."], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_full_stop_acronym
      sentence = "Sprigs of herbs (e.g., rosemary, thyme, or oregano)"
      assert_equal(
        ["Sprigs", "of", "herbs", "(", "e.g.", ",", "rosemary", ",", "thyme", ",", "or", "oregano", ")"],
        IngredientParser::En::Tokenize.tokenize(sentence)
      )
    end

    def test_asteriks
      sentence = "2 onions, finely chopped*"
      assert_equal ["2", "onions", ",", "finely", "chopped", "*"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_fake_fraction
      sentence = "#1$2 cups milk"
      assert_equal ["#1$2", "cups", "milk"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_and_or_with_space
      sentence = "2 cups beef and / or chicken stock"
      assert_equal ["2", "cups", "beef", "and/or", "chicken", "stock"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_and_or_without_space
      sentence = "2 cups beef and/or chicken stock"
      assert_equal ["2", "cups", "beef", "and/or", "chicken", "stock"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_and_or_with_capitials
      sentence = "2 cups beef AND/OR chicken stock"
      assert_equal ["2", "cups", "beef", "AND/OR", "chicken", "stock"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_no_followed_by_number
      sentence = "1 teaspoon No. 1 curing salt"
      assert_equal ["1", "teaspoon", "No. 1", "curing", "salt"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_no_followed_by_2_digit_number
      sentence = "3 fluid ounces Smirnoff No. 21 Vodka"
      assert_equal ["3", "fluid", "ounces", "Smirnoff", "No. 21", "Vodka"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_no_followed_by_number_multiple
      sentence = "1 cup fine or medium (No. 1 or No. 2) bulgur"
      assert_equal(
        ["1", "cup", "fine", "or", "medium", "(", "No. 1", "or", "No. 2", ")", "bulgur"],
        IngredientParser::En::Tokenize.tokenize(sentence)
      )
    end

    def test_no_followed_by_number_lower_case
      sentence = "1 teaspoon no. 1 curing salt"
      assert_equal ["1", "teaspoon", "no. 1", "curing", "salt"], IngredientParser::En::Tokenize.tokenize(sentence)
    end

    def test_no_followed_by_number_upper_case
      sentence = "1 teaspoon NO. 1 curing salt"
      assert_equal ["1", "teaspoon", "NO. 1", "curing", "salt"], IngredientParser::En::Tokenize.tokenize(sentence)
    end
  end
end
