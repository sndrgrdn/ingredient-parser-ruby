# frozen_string_literal: true

require "test_helper"

module TestNormaliseSpelling
  class TestNormaliseSpelling < Minitest::Test
    def test_phrase
      assert_normalised ["doubl", "cream"], ["", ""], ["heavi", "cream"]
    end

    def test_token_chilli
      assert_normalised ["red", "hot", "chilli"], ["", "", ""], ["red", "hot", "chili"]
    end

    def test_token_chile
      assert_normalised ["red", "hot", "chile"], ["", "", ""], ["red", "hot", "chili"]
    end

    def test_token_rocket
      assert_normalised ["rocket"], [""], ["arugula"]
    end

    def test_token_symbols
      assert_normalised ["REESE'S®"], [""], ["REESE'S"]
    end

    def test_token_diacritics
      assert_normalised ["créme", "fraîche"], ["", ""], ["creme", "fraiche"]
    end

    private

    def assert_normalised(tokens, pos_tags, expected)
      ing_tokens = tokens.zip(pos_tags).map { |t, p| IngredientParser::En::FoundationFoods::IngredientToken.new(token: t, pos_tag: p) }
      normalised_tokens = IngredientParser::En::FoundationFoods::Utils.normalise_spelling(ing_tokens)
      assert_equal tokens.size, normalised_tokens.size
      assert_equal expected, normalised_tokens.map(&:token)
    end
  end
end
