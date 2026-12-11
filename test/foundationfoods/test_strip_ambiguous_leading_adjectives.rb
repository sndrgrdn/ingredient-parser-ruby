# frozen_string_literal: true

require "test_helper"

module TestStripAmbiguousLeadingAdjectives
  class TestStripAmbiguousLeadingAdjectievs < Minitest::Test
    def test_leading_ambiguous_adjective
      ing_tokens = ingredient_tokens(["hot", "chicken", "stock"], ["JJ", "NN", "NN"])
      assert_equal ing_tokens[1..], IngredientParser::En::FoundationFoods::Utils.strip_ambiguous_leading_adjectives(ing_tokens)
    end

    def test_ambiguous_adjective_but_not_first
      ing_tokens = ingredient_tokens(["red", "hot", "chilli"], ["JJ", "JJ", "NN"])
      assert_equal ing_tokens, IngredientParser::En::FoundationFoods::Utils.strip_ambiguous_leading_adjectives(ing_tokens)
    end

    def test_all_ambiguous_adjectives
      ing_tokens = ingredient_tokens(["hot", "hot", "hot"], ["JJ", "JJ", "JJ"])
      assert_equal ing_tokens, IngredientParser::En::FoundationFoods::Utils.strip_ambiguous_leading_adjectives(ing_tokens)
    end

    private

    def ingredient_tokens(tokens, pos_tags)
      tokens.zip(pos_tags).map { |t, p| IngredientParser::En::FoundationFoods::IngredientToken.new(token: t, pos_tag: p) }
    end
  end
end
