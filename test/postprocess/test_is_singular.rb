# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorIsSingular < Minitest::Test
    def test_is_singular
      sentence = "4 salmon fillets 2 pounds each"
      tokens = ["4", "salmon", "fillets", "2", "pounds", "each"]
      pos_tags = ["CD", "JJ", "NNS", "CD", "NNS", "DT"]
      labels = ["QTY", "B_NAME_TOK", "I_NAME_TOK", "QTY", "UNIT", "COMMENT"]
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
      assert p.send(:singular?, 4, labelled_tokens)
      assert_equal [5], p.consumed
    end

    def test_is_singular_in_brackets
      sentence = "4 salmon fillets 2 pounds (900 g) each"
      tokens = ["4", "salmon", "fillets", "2", "pounds", "(", "900", "g", ")", "each"]
      pos_tags = ["CD", "JJ", "NNS", "CD", "NNS", "(", "CD", "NN", ")", "DT"]
      labels = [
        "QTY", "B_NAME_TOK", "I_NAME_TOK", "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "COMMENT",
        "COMMENT"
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert p.send(:singular?, 7, labelled_tokens)
      assert_equal [9], p.consumed
    end

    def test_not_singular
      sentence = "4 salmon fillets 2 pounds minimum"
      tokens = ["4", "salmon", "fillets", "2", "pounds", "minimum"]
      pos_tags = ["CD", "JJ", "NNS", "CD", "NNS", "JJ"]
      labels = ["QTY", "B_NAME_TOK", "I_NAME_TOK", "QTY", "UNIT", "COMMENT"]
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
      refute p.send(:singular?, 4, labelled_tokens)
      assert_equal [], p.consumed
    end
  end
end
