# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorRemoveAdjacentDuplicates < Minitest::Test
    def test_adjacent_duplicate
      p = fixture_p
      input_list = ["finely", "finely", "chopped"]
      assert_equal [1, 2], p.send(:remove_adjacent_duplicates, input_list)
    end

    def test_non_adjacent_duplicate
      p = fixture_p
      input_list = ["finely", "chopped", "finely"]
      assert_equal [0, 1, 2], p.send(:remove_adjacent_duplicates, input_list)
    end

    private

    def fixture_p
      sentence = "2 14 ounce cans coconut milk"
      tokens = ["2", "14", "ounce", "can", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "VB", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9991370577083561, 0.9725378063405858, 0.9978510889596651, 0.9922350007952175,
        0.9886087821704076, 0.9969237827902526
      ]
      labelled_tokens = tokens.zip(pos_tags, labels, scores).each_with_index.map do |(text, tag, label, score), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: score,
          plural: false
        )
      end
      En::PostProcessor.new(sentence, labelled_tokens, {})
    end
  end
end
