# frozen_string_literal: true

require "test_helper"

module TestTokenizeFDCDescription
  # Python's `with tagger.cache_context() as t` is a block that yields the tagger and
  # clears its cache afterwards; `t.tag_with_cache` is passed as a callable.
  class TestTokenizeFDCDescription < Minitest::Test
    def test_simple_description
      expected_tokens = ["veget", "chip"]
      expected_pos_tags = ["JJ", "NNS"]
      expected_weights = [1.0, 1.0]
      assert_tokenized "Vegetable chips", expected_tokens, expected_pos_tags, expected_weights
    end

    def test_multiple_phrase_weights
      expected_tokens = ["chicken", "thigh", "meat", "and", "skin", "raw"]
      expected_pos_tags = ["NN", "NN", "NN", "CC", "NN", "JJ"]
      expected_weights = [1.0, 1.0 - 1e-3, 1.0 - 2e-3, 1.0 - 2e-3, 1.0 - 2e-3, 1.0 - 3e-3]
      assert_tokenized "Chicken, thigh, meat and skin, raw", expected_tokens, expected_pos_tags, expected_weights
    end

    def test_negated_tokens
      expected_tokens = ["chicken", "can", "no", "broth"]
      expected_pos_tags = ["NN", "VBD", "DT", "NN"]
      expected_weights = [1.0, 1.0 - 1e-3, 0, 0]
      assert_tokenized "Chicken, canned, no broth", expected_tokens, expected_pos_tags, expected_weights
    end

    def test_reduced_relevance_tokens
      expected_tokens = ["chicken", "can", "with", "broth"]
      expected_pos_tags = ["NN", "VBD", "IN", "NN"]
      expected_weights = [1.0, 1.0 - 1e-3, 1 - 0.5 - 2e-3, 1 - 0.5 - 2e-3]
      assert_tokenized "Chicken, canned, with broth", expected_tokens, expected_pos_tags, expected_weights
    end

    def test_percentage_range
      expected_tokens = ["chocol", "dark", "60%", "69%", "cacao", "solid"]
      expected_pos_tags = ["NN", "JJ", "JJ", "JJ", "NN", "NNS"]
      expected_weights = [1.0, 1.0 - 1e-3, 1 - 2e-3, 1 - 2e-3, 1 - 2e-3, 1 - 2e-3]
      assert_tokenized "Chocolate, dark, 60-69% cacao solids", expected_tokens, expected_pos_tags, expected_weights
    end

    private

    def assert_tokenized(description, expected_tokens, expected_pos_tags, expected_weights)
      tagger = IngredientParser::En::Utils.get_pos_tagger
      expected = IngredientParser::En::FoundationFoods::TokenizedFDCDescription.new(
        tokens: expected_tokens,
        pos_tags: expected_pos_tags,
        embedding_tokens: expected_tokens,
        embedding_pos_tags: expected_pos_tags,
        embedding_weights: expected_weights
      )
      tagger.cache_context do |t|
        assert_equal expected, IngredientParser::En::FoundationFoods::Utils.tokenize_fdc_description(description, t.method(:tag_with_cache))
      end
    end
  end
end
