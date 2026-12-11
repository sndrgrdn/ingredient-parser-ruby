# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorIsApproximate < Minitest::Test
    def test_is_approximate_about
      sentence = "about 5 cups orange juice"
      tokens = ["about", "5", "cups", "orange", "juice"]
      pos_tags = ["IN", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 1, labelled_tokens)
      assert_equal [0], p.consumed
    end

    def test_is_approximate_approx_period
      sentence = "approx. 5 cups orange juice"
      tokens = ["approx", ".", "5", "cups", "orange", "juice"]
      pos_tags = ["NN", ".", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "PUNC", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 2, labelled_tokens)
      assert_equal [1, 0], p.consumed
    end

    def test_is_approximate_approx
      sentence = "approx 5 cups orange juice"
      tokens = ["approx", "5", "cups", "orange", "juice"]
      pos_tags = ["RB", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 1, labelled_tokens)
      assert_equal [0], p.consumed
    end

    def test_is_approximate_approximately
      sentence = "approximately 5 cups orange juice"
      tokens = ["approximately", "5", "cups", "orange", "juice"]
      pos_tags = ["RB", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 1, labelled_tokens)
      assert_equal [0], p.consumed
    end

    def test_is_approximate_nearly
      sentence = "nearly 5 cups orange juice"
      tokens = ["nearly", "5", "cups", "orange", "juice"]
      pos_tags = ["RB", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 1, labelled_tokens)
      assert_equal [0], p.consumed
    end

    def test_is_approximate_generous
      sentence = "6 generous cups orange juice"
      tokens = ["6", "generous", "cups", "orange", "juice"]
      pos_tags = ["CD", "JJ", "NNS", "NN", "NN"]
      labels = ["QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 2, labelled_tokens)
      assert_equal [1], p.consumed
    end

    def test_is_approximate_or_so_quantity
      sentence = "48 or so small black and green olives"
      tokens = ["48", "or", "so", "small", "black", "and", "green", "olives"]
      pos_tags = ["CD", "CC", "RB", "JJ", "JJ", "CC", "JJ", "NNS"]
      labels = [
        "QTY", "COMMENT", "COMMENT", "SIZE", "NAME_VAR", "NAME_SEP", "NAME_VAR", "B_NAME_TOK"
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
      assert p.send(:approximate?, 0, labelled_tokens)
      assert_equal [1, 2], p.consumed
    end

    def test_is_approximate_or_so_unit
      sentence = "2/3 cup or so low-fat milk"
      tokens = ["#2$3", "cup", "or", "so", "low-fat", "milk"]
      pos_tags = ["CD", "NN", "CC", "RB", "JJ", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK"]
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
      assert p.send(:approximate?, 1, labelled_tokens)
      assert_equal [2, 3], p.consumed
    end

    def test_not_approximate
      sentence = "maximum 5 cups orange juice"
      tokens = ["maximum", "5", "cups", "orange", "juice"]
      pos_tags = ["JJ", "CD", "NNS", "NN", "NN"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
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
      refute p.send(:approximate?, 1, labelled_tokens)
      assert_equal [], p.consumed
    end
  end
end
