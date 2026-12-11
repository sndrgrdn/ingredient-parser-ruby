# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorIsPrepared < Minitest::Test
    def test_is_prepared_to_make
      sentence = "to make 5 cups orange juice"
      tokens = ["to", "make", "5", "cups", "orange", "juice"]
      pos_tags = ["TO", "VB", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:prepared?, 2, labelled_tokens)
      assert_equal [1, 0], p.consumed
    end

    def test_is_prepared_to_yield
      sentence = "to yield 5 cups orange juice"
      tokens = ["to", "yield", "5", "cups", "orange", "juice"]
      pos_tags = ["TO", "VB", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:prepared?, 2, labelled_tokens)
      assert_equal [1, 0], p.consumed
    end

    def test_is_prepared_and_approximate
      sentence = "to yield about 250 g"
      tokens = ["to", "yield", "about", "250", "g"]
      pos_tags = ["TO", "VB", "RB", "CD", "NNS"]
      labels = ["COMMENT", "COMMENT", "COMMENT", "QTY", "UNIT"]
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
      assert p.send(:prepared?, 3, labelled_tokens)
      assert_equal [1, 0], p.consumed
    end
  end
end
