# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorContainerUnitPattern < Minitest::Test
    def test_long_pattern
      sentence = "1 28 ounce (400 g / 2 cups) can chickpeas"
      tokens = ["1", "28", "ounce", "(", "400", "g", "/", "2", "cup", ")", "can", "chickpeas"]
      pos_tags = ["CD", "CD", "NN", "(", "CD", "NN", "VBD", "CD", "NN", ")", "MD", "VB"]
      labels = [
        "QTY", "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "COMMENT",
        "UNIT", "B_NAME_TOK"
      ]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0),
        En::Utils.ingredient_amount_factory("28", "ounce", "28 ounce", 0, 1, singular: true),
        En::Utils.ingredient_amount_factory("400", "g", "400 g", 0, 4, singular: true),
        En::Utils.ingredient_amount_factory("2", "cup", "2 cup", 0, 7, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_medium_pattern
      sentence = "1 28 ounce (400 g) can chickpeas"
      tokens = ["1", "28", "ounce", "(", "400", "g", ")", "can", "chickpeas"]
      pos_tags = ["CD", "CD", "NN", "(", "CD", "NN", ")", "MD", "VB"]
      labels = ["QTY", "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "COMMENT", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0),
        En::Utils.ingredient_amount_factory("28", "ounce", "28 ounces", 0, 1, singular: true),
        En::Utils.ingredient_amount_factory("400", "g", "400 g", 0, 4, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_parenthesized_equivalent_before_primary_unit
      sentence = "2 (250 g) cups oats"
      tokens = ["2", "(", "250", "g", ")", "cup", "oats"]
      pos_tags = ["CD", "(", "CD", "NN", ")", "NNS", "NNS"]
      labels = ["QTY", "PUNC", "QTY", "UNIT", "PUNC", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("2", "cup", "2 cups", 0, 0),
        En::Utils.ingredient_amount_factory("250", "g", "250 g", 0, 2, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_parenthesized_equivalent_before_primary_unit_identical_amounts
      sentence = "2 (500 ml) cups milk"
      tokens = ["2", "(", "500", "ml", ")", "cup", "milk"]
      pos_tags = ["CD", "(", "CD", "NN", ")", "NNS", "NN"]
      labels = ["QTY", "PUNC", "QTY", "UNIT", "PUNC", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {}, volumetric_units_system: "metric")
      expected = [
        En::Utils.ingredient_amount_factory(
          "2",
          "cup",
          "2 cups",
          0.0,
          0,
          volumetric_units_system: "metric"
        ),
        En::Utils.ingredient_amount_factory(
          "500",
          "ml",
          "500 ml",
          0.0,
          2,
          singular: false,
          volumetric_units_system: "metric"
        )
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_bracketed_equivalent_before_primary_unit
      sentence = "2 [250 g] cups oats"
      tokens = ["2", "[", "250", "g", "]", "cup", "oats"]
      pos_tags = ["CD", "[", "CD", "NN", "]", "NNS", "NNS"]
      labels = ["QTY", "PUNC", "QTY", "UNIT", "PUNC", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("2", "cups", "2 cups", 0, 0),
        En::Utils.ingredient_amount_factory("250", "g", "250 g", 0, 2, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_parenthesized_container_size
      sentence = "1 (4.5 ounce) can diced green chile peppers"
      tokens = ["1", "(", "4.5", "ounce", ")", "can", "diced", "green", "chile", "peppers"]
      pos_tags = ["CD", "(", "CD", "NN", ")", "MD", "VBN", "JJ", "NN", "NNS"]
      labels = [
        "QTY", "PUNC", "QTY", "UNIT", "PUNC", "UNIT", "B_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK",
        "I_NAME_TOK"
      ]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0),
        En::Utils.ingredient_amount_factory("4.5", "ounce", "4.5 ounce", 0, 2, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_short_pattern
      sentence = "1 28 ounce can chickpeas"
      tokens = ["1", "28", "ounce", "can", "chickpeas"]
      pos_tags = ["CD", "CD", "NN", "MD", "VB"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "NAME"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0),
        En::Utils.ingredient_amount_factory("28", "ounce", "28 ounces", 0, 1, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_no_pattern
      sentence = "400 g chickpeas or black beans"
      tokens = ["400", "g", "chickpeas", "or", "black", "beans"]
      pos_tags = ["CD", "JJ", "NNS", "CC", "JJ", "NNS"]
      labels = ["QTY", "UNIT", "NAME", "NAME", "NAME", "NAME"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert_equal [], p.send(:container_unit_pattern, labelled_tokens)
    end

    def test_mixed_pattern
      sentence = "2 cups or 1 28 ounce can chickpeas"
      tokens = ["2", "cup", "or", "1", "28", "ounce", "can", "chickpeas"]
      pos_tags = ["CD", "NN", "CC", "CD", "CD", "NN", "MD", "VB"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "QTY", "UNIT", "UNIT", "NAME"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 3),
        En::Utils.ingredient_amount_factory("28", "ounce", "28 ounces", 0, 4, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_mixed_pattern_imperial
      sentence = "2 cups or 1 28 ounce can chickpeas"
      tokens = ["2", "cup", "or", "1", "28", "ounce", "can", "chickpeas"]
      pos_tags = ["CD", "NN", "CC", "CD", "CD", "NN", "MD", "VB"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "QTY", "UNIT", "UNIT", "NAME"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(
        sentence,
        labelled_tokens,
        {},
        volumetric_units_system: "imperial"
      )
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 3),
        En::Utils.ingredient_amount_factory(
          "28",
          "ounce",
          "28 ounces",
          0,
          4,
          singular: true,
          volumetric_units_system: "imperial"
        )
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_mixed_pattern_string_units
      sentence = "2 cups or 1 28 ounce can chickpeas"
      tokens = ["2", "cup", "or", "1", "28", "ounce", "can", "chickpeas"]
      pos_tags = ["CD", "NN", "CC", "CD", "CD", "NN", "MD", "VB"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "QTY", "UNIT", "UNIT", "NAME"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {}, string_units: true)
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 3),
        En::Utils.ingredient_amount_factory(
          "28",
          "ounce",
          "28 ounces",
          0,
          4,
          singular: true,
          string_units: true
        )
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.quantity, out.quantity
        assert_equal expected.unit, out.unit
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.singular?, out.singular?
        assert_equal expected.approximate?, out.approximate?
      end
    end

    def test_no_count_pattern
      sentence = "15 ounce can chickpeas"
      tokens = ["15", "ounce", "can", "chickpeas"]
      pos_tags = ["CD", "NN", "MD", "VB"]
      labels = ["QTY", "UNIT", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      expected = [
        En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0),
        En::Utils.ingredient_amount_factory("15", "ounce", "15 ounce", 0, 0, singular: true)
      ]
      output = p.send(:container_unit_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, exp|
        assert_equal exp.quantity, out.quantity
        assert_equal exp.unit, out.unit
        assert_equal exp.text, out.text
        assert_equal exp.starting_index, out.starting_index
        assert_equal exp.singular?, out.singular?
        assert_equal exp.approximate?, out.approximate?
      end
    end

    def test_no_count_pattern_plural
      sentence = "4 thick slices bread"
      tokens = ["4", "thick", "slice", "bread"]
      pos_tags = ["CD", "JJ", "NNS", "NN"]
      labels = ["QTY", "UNIT", "UNIT", "B_NAME_TOK"]
      plurals = [false, false, true, false]
      scores = [0.0] * tokens.size
      labelled_tokens = tokens.zip(pos_tags, labels, scores, plurals).each_with_index.map do |(text, tag, label, score, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: score,
          plural: plural
        )
      end
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert_equal [], p.send(:container_unit_pattern, labelled_tokens)
    end

    def test_no_count_pattern_non_container_end
      sentence = "15 ounce cup chickpeas"
      tokens = ["15", "ounce", "cup", "chickpeas"]
      pos_tags = ["CD", "NN", "NN", "NNS"]
      labels = ["QTY", "UNIT", "UNIT", "B_NAME_TOK"]
      scores = [0.0] * tokens.size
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
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      assert_equal [], p.send(:container_unit_pattern, labelled_tokens)
    end
  end
end
