# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorFallbackPattern < Minitest::Test
    def test_basic
      p = fixture_p
      tokens = ["3", "large", "handful", "cherry", "tomatoes"]
      labels = ["QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      plurals = [false, false, true, false, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("3", "large handful", "3 large handful", 0, 0)
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_imperial
      p = En::PostProcessor.new("", [], {}, volumetric_units_system: "imperial")
      tokens = ["About", "2", "cup", "flour"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK"]
      plurals = [false, false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory(
          "2",
          "cup",
          "2 cup",
          0,
          1,
          approximate: true,
          volumetric_units_system: "imperial"
        )
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_string_units
      p = En::PostProcessor.new("", [], {}, string_units: true)
      tokens = ["About", "2", "cup", "flour"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK"]
      plurals = [false, false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory(
          "2",
          "cup",
          "2 cup",
          0,
          1,
          approximate: true,
          string_units: true
        )
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_approximate
      p = fixture_p
      tokens = ["About", "2", "cup", "flour"]
      labels = ["COMMENT", "QTY", "UNIT", "B_NAME_TOK"]
      plurals = [false, false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("2", "cup", "2 cup", 0, 1, approximate: true)
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_singular
      p = fixture_p
      tokens = ["2", "bananas", ",", "4", "ounce", "each"]
      labels = ["QTY", "B_NAME_TOK", "PUNC", "QTY", "UNIT", "COMMENT"]
      plurals = [false, false, false, false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      p.consumed = [0, 1, 2, 3]
      expected = [
        En::Utils.ingredient_amount_factory("2", "", "2", 0, 0),
        En::Utils.ingredient_amount_factory(
          "4",
          "ounce",
          "4 ounce",
          0,
          3,
          approximate: false,
          singular: true
        )
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_singular_and_approximate
      p = fixture_p
      tokens = ["2", "bananas", ",", "each", "about", "4", "ounce"]
      labels = ["QTY", "B_NAME_TOK", "PUNC", "COMMENT", "COMMENT", "QTY", "UNIT"]
      plurals = [false, false, false, false, false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("2", "", "2", 0, 0),
        En::Utils.ingredient_amount_factory(
          "4",
          "ounce",
          "4 ounce",
          0,
          5,
          approximate: true,
          singular: true
        )
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_prepared
      p = fixture_p
      tokens = [
        "2", "bananas", ",", "mashed", ",", "to", "yield", "1", "cup", "(", "200", "g", ")"
      ]
      labels = [
        "QTY", "B_NAME_TOK", "PUNC", "PREP", "PUNC", "COMMENT", "COMMENT", "QTY", "UNIT", "PUNC",
        "QTY", "UNIT", "PUNC"
      ]
      plurals = [
        false, false, false, false, false, false, false, false, false, false, false, false, false
      ]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("2", "", "2", 0, 0),
        En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 7, prepared_ingredient: true),
        En::Utils.ingredient_amount_factory("200", "g", "200 g", 0, 10, prepared_ingredient: true)
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_dozen
      p = fixture_p
      tokens = ["2", "dozen", "bananas", ",", "each", "about", "4", "ounce"]
      labels = ["QTY", "QTY", "B_NAME_TOK", "PUNC", "COMMENT", "COMMENT", "QTY", "UNIT"]
      plurals = [false, false, false, false, false, false, false, true]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("2 dozen", "", "2 dozen", 0, 0),
        En::Utils.ingredient_amount_factory(
          "4",
          "ounce",
          "4 ounce",
          0,
          6,
          approximate: true,
          singular: true
        )
      ]
      assert_equal expected, p.send(:fallback_pattern, labelled_tokens)
    end

    def test_range
      p = fixture_p
      tokens = ["1-2", "tablespoon", "local", "honey"]
      labels = ["QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      plurals = [false, true, false, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [
        En::Utils.ingredient_amount_factory("1-2", "tablespoon", "1-2 tablespoon", 0, 0)
      ]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert actual[0].range?
      assert_equal 1, actual[0].quantity
      assert_equal 2, actual[0].quantity_max
    end

    def test_multiplier
      p = fixture_p
      tokens = ["1x", "tin", "condensed", "milk"]
      labels = ["QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      plurals = [false, false, false, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0.0,
          plural: plural
        )
      end
      expected = [En::Utils.ingredient_amount_factory("1x", "tin", "1x tin", 0, 0)]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert actual[0].multiplier?
      assert_equal 1, actual[0].quantity
    end

    def test_implicit_quantity
      p = fixture_p
      tokens = ["#1$4", "inch", "piece", "of", "ginger"]
      labels = ["SIZE", "SIZE", "UNIT", "COMMENT", "B_NAME_TOK"]
      labelled_tokens = tokens.zip(labels).each_with_index.map do |(text, label), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0,
          plural: false
        )
      end
      expected = [En::Utils.ingredient_amount_factory("1", "piece", "1 piece", 0, 2)]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert_equal 1, actual[0].quantity
    end

    def test_no_implicit_quantity_plural
      p = fixture_p
      tokens = ["Chervil", "sprig", "(", "optional", ")"]
      labels = ["B_NAME_TOK", "UNIT", "PUNC", "COMMENT", "PUNC"]
      plurals = [false, true, false, false, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0,
          plural: plural
        )
      end
      expected = [En::Utils.ingredient_amount_factory("", "sprigs", "sprigs", 0, 1)]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert_equal "", actual[0].quantity
    end

    def test_no_implicit_quantity_multiple_units
      p = fixture_p
      tokens = ["Thin", "slice", "peach"]
      labels = ["UNIT", "UNIT", "B_NAME_TOK"]
      plurals = [false, true, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0,
          plural: plural
        )
      end
      expected = [En::Utils.ingredient_amount_factory("", "Thin slices", "Thin slices", 0, 0)]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert_equal "", actual[0].quantity
    end

    def test_no_implicit_quantity_indefinite_quantifier
      p = fixture_p
      tokens = ["Several", "sprig", "fresh", "rosemary"]
      labels = ["COMMENT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      plurals = [false, false, false, false]
      labelled_tokens = tokens.zip(labels, plurals).each_with_index.map do |(text, label, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: "",
          label: label,
          score: 0,
          plural: plural
        )
      end
      expected = [En::Utils.ingredient_amount_factory("", "sprig", "sprig", 0, 1)]
      actual = p.send(:fallback_pattern, labelled_tokens)
      assert_equal expected, actual
      assert_equal "", actual[0].quantity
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
