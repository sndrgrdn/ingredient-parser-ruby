# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorIsSingularAndApproximate < Minitest::Test
    def test_is_singular_and_approximate
      sentence = "each nearly 2 kg"
      tokens = ["each", "nearly", "2", "kg"]
      pos_tags = ["DT", "RB", "CD", "NN"]
      labels = ["COMMENT", "COMMENT", "QTY", "UNIT"]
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert p.send(:singular_and_approximate?, 2, labelled_tokens)
      assert_equal [1, 0], p.consumed
    end

    def test_is_singular_and_approximate_or_so
      sentence = "2 kg or so each"
      tokens = ["2", "kg", "or", "so", "each"]
      pos_tags = ["CD", "ND", "CC", "RB", "DT"]
      labels = ["QTY", "UNIT", "COMMENT", "COMMENT", "COMMENT"]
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert p.send(:singular_and_approximate?, 1, labelled_tokens)
      assert_equal [2, 3, 4], p.consumed
    end

    def test_not_singular_and_approximate
      sentence = "both about 2 kg"
      tokens = ["both", "about", "2", "kg"]
      pos_tags = ["DT", "IN", "CD", "NNS"]
      labels = ["COMMENT", "COMMENT", "QTY", "UNIT"]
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      refute p.send(:singular_and_approximate?, 2, labelled_tokens)
      assert_equal [], p.consumed
    end
  end
end
