# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorRemoveInvalidIndices < Minitest::Test
    def test_leading_punctuation
      p = fixture_p
      assert_equal [2, 3], p.send(:remove_invalid_indices, [1, 2, 3])
    end

    def test_trailing_punctuation
      p = fixture_p
      assert_equal [5, 6], p.send(:remove_invalid_indices, [5, 6, 7])
    end

    def test_open_parenthesis
      p = fixture_p
      assert_equal [8, 10, 11], p.send(:remove_invalid_indices, [8, 9, 10, 11])
    end

    def test_close_parenthesis
      p = fixture_p
      assert_equal [10, 11], p.send(:remove_invalid_indices, [10, 11, 12])
    end

    def test_valid_parenthesis
      p = fixture_p
      assert_equal [8, 9, 10, 11, 12], p.send(:remove_invalid_indices, [8, 9, 10, 11, 12])
    end

    private

    def fixture_p
      sentence = "2, 14 ounce cans coconut milk: opened (not chilled)"
      tokens = [
        "2", ",", "14", "ounce", "can", "coconut", "milk", ":", "opened", "(", "not", "chilled",
        ")"
      ]
      pos_tags = ["CD", ",", "CD", "NN", "MD", "VB", "NN", ":", "VBN", "(", "RB", "VBN", ")"]
      labels = [
        "QTY", "PUNC", "QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK", "PUNC", "PREP", "PUNC",
        "COMMENT", "COMMENT", "PUNC"
      ]
      labelled_tokens = tokens.zip(pos_tags, labels).each_with_index.map do |(text, tag, label), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: 0,
          plural: false
        )
      end
      En::PostProcessor.new(sentence, labelled_tokens, {})
    end
  end
end
