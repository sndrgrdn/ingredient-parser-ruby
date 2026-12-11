# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorCompositeAmountsPattern < Minitest::Test
    def test_lb_oz_pattern
      sentence = "500g/1lb 2oz pecorino romano cheese (or a vegetarian alternative)"
      tokens = [
        "500", "g", "/", "1", "lb", "2", "oz", "pecorino", "romano", "cheese", "(", "or", "a",
        "vegetarian", "alternative", ")"
      ]
      pos_tags = [
        "CD", "JJ", "$", "CD", "JJ", "CD", "NN", "NN", "NN", "NN", "(", "CC", "DT", "JJ", "NN",
        ")"
      ]
      labels = [
        "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK",
        "I_NAME_TOK", "COMMENT", "COMMENT", "COMMENT", "COMMENT", "COMMENT", "COMMENT"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "lb", "1 lb", 0, 3),
            En::Utils.ingredient_amount_factory("2", "oz", "2 oz", 0, 5)
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_pint_fl_oz_pattern
      sentence = "1.5 litres/2 pints 12¾fl oz water"
      tokens = ["1.5", "litre", "/", "2", "pint", "12.75", "fl", "oz", "water"]
      pos_tags = ["CD", "JJ", "$", "CD", "NN", "CD", "NN", "NN", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "UNIT", "QTY", "UNIT", "UNIT", "B_NAME_TOK"]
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("2", "pint", "2 pint", 0, 3),
            En::Utils.ingredient_amount_factory("12.75", "floz", "12.75 fl oz", 0, 5)
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_imperial_pint_fl_oz_pattern
      sentence = "1.5 litres/2 pints 12¾fl oz water"
      tokens = ["1.5", "litre", "/", "2", "pint", "12.75", "fl", "oz", "water"]
      pos_tags = ["CD", "JJ", "$", "CD", "NN", "CD", "NN", "NN", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "UNIT", "QTY", "UNIT", "UNIT", "B_NAME_TOK"]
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory(
              "2",
              "pint",
              "2 pint",
              0,
              3,
              volumetric_units_system: "imperial"
            ),
            En::Utils.ingredient_amount_factory(
              "12.75",
              "fluid ounce",
              "12.75 fl oz",
              0,
              5,
              volumetric_units_system: "imperial"
            )
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_string_pint_fl_oz_pattern
      sentence = "1.5 litres/2 pints 12¾fl oz water"
      tokens = ["1.5", "litre", "/", "2", "pint", "12.75", "fl", "oz", "water"]
      pos_tags = ["CD", "JJ", "$", "CD", "NN", "CD", "NN", "NN", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "UNIT", "QTY", "UNIT", "UNIT", "B_NAME_TOK"]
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("2", "pint", "2 pint", 0, 3, string_units: true),
            En::Utils.ingredient_amount_factory(
              "12.75",
              "fl oz",
              "12.75 fl oz",
              0,
              5,
              string_units: true
            )
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_raises(TypeError) do
          out.combined
        end
      end
    end

    def test_plus_pattern
      sentence = "1 cup plus 2 tablespoons (about 5 ounces) all-purpose flour"
      tokens = [
        "1", "cup", "plus", "2", "tablespoon", "(", "about", "5", "ounce", ")", "all-purpose",
        "flour"
      ]
      pos_tags = ["CD", "NN", "CC", "CD", "NN", "(", "IN", "CD", "NN", ")", "JJ", "NN"]
      labels = [
        "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 0),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0, 3)
          ],
          join: " plus ",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_plus_punc_pattern
      sentence = "1 cup + 2 tablespoons (about 5 ounces) all-purpose flour"
      tokens = [
        "1", "cup", "+", "2", "tablespoon", "(", "about", "5", "ounce", ")", "all-purpose",
        "flour"
      ]
      pos_tags = ["CD", "NN", "VBD", "CD", "NN", "(", "IN", "CD", "NN", ")", "JJ", "NN"]
      labels = [
        "QTY", "UNIT", "PUNC", "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 0),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0, 3)
          ],
          join: " + ",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_and_pattern
      sentence = "1 cup and 2 tablespoons (about 5 ounces) all-purpose flour"
      tokens = [
        "1", "cup", "and", "2", "tablespoon", "(", "about", "5", "ounce", ")", "all-purpose",
        "flour"
      ]
      pos_tags = ["CD", "NN", "CC", "CD", "NN", "(", "IN", "CD", "NN", ")", "JJ", "NN"]
      labels = [
        "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 0),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0, 3)
          ],
          join: " and ",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_minus_pattern
      sentence = "1 cup minus 2 tablespoons (about 5 ounces) all-purpose flour"
      tokens = [
        "1", "cup", "minus", "2", "tablespoon", "(", "about", "5", "ounce", ")", "all-purpose",
        "flour"
      ]
      pos_tags = ["CD", "NN", "CC", "CD", "NN", "(", "IN", "CD", "NN", ")", "JJ", "NN"]
      labels = [
        "QTY", "UNIT", "COMMENT", "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 0),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0, 3)
          ],
          join: " minus ",
          subtractive: true
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_no_pattern
      sentence = "2 pints or 40 fl oz water"
      tokens = ["2", "pint", "or", "40", "fl", "oz", "water"]
      pos_tags = ["CD", "NN", "CC", "CD", "JJ", "JJ", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "QTY", "UNIT", "UNIT", "B_NAME_TOK"]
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
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal [], output
    end

    def test_plus_punc_comment_pattern
      sentence = "1 cup, plus 2 tablespoons (about 5 ounces) all-purpose flour"
      tokens = [
        "1", "cup", ",", "plus", "2", "tablespoon", "(", "about", "5", "ounce", ")",
        "all-purpose", "flour"
      ]
      pos_tags = ["CD", "NN", ",", "CC", "CD", "NN", "(", "IN", "CD", "NN", ")", "JJ", "NN"]
      labels = [
        "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "PUNC",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "cup", "1 cup", 0, 0),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0, 4)
          ],
          join: " plus ",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
      end
    end

    def test_approximate_lb_oz_pattern
      sentence = "About 1lb 2oz pecorino romano cheese (or a vegetarian alternative)"
      tokens = [
        "About", "1", "lb", "2", "oz", "pecorino", "romano", "cheese", "(", "or", "a",
        "vegetarian", "alternative", ")"
      ]
      pos_tags = [
        "RB", "CD", "JJ", "CD", "NN", "NN", "NN", "NN", "(", "CC", "DT", "JJ", "NN", ")"
      ]
      labels = [
        "COMMENT", "QTY", "UNIT", "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK",
        "COMMENT", "COMMENT", "COMMENT", "COMMENT", "COMMENT", "COMMENT"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "lb", "1 lb", 0, 1, approximate: true),
            En::Utils.ingredient_amount_factory("2", "oz", "2 oz", 0, 3, approximate: true)
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
        out.amounts.each do |amount|
          assert amount.approximate?
        end
      end
    end

    def test_singular_lb_oz_pattern
      sentence = "1lb 2oz each pecorino romano and parmesan cheese"
      tokens = ["1", "lb", "2", "oz", "each", "pecorino", "romano", "and", "parmesan", "cheese"]
      pos_tags = ["CD", "JJ", "CD", "IN", "DT", "NN", "NN", "CC", "NN", "NN"]
      labels = [
        "QTY", "UNIT", "QTY", "UNIT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK", "NAME_SEP",
        "B_NAME_TOK", "I_NAME_TOK"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("1", "lb", "1 lb", 0, 0, singular: true),
            En::Utils.ingredient_amount_factory("2", "oz", "2 oz", 0, 2, singular: true)
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
        out.amounts.each do |amount|
          assert amount.singular?
        end
      end
    end

    def test_singular_and_approximate_lb_oz_pattern
      sentence = "2 large butternut squash, each about 1lb 1 oz"
      tokens = ["2", "large", "butternut", "squash", ",", "each", "about", "1", "lb", "1", "oz"]
      pos_tags = ["CD", "JJ", "NN", "NN", ",", "DT", "RB", "CD", "JJ", "CD", "NN"]
      labels = [
        "QTY", "SIZE", "B_NAME_TOK", "I_NAME_TOK", "PUNC", "COMMENT", "COMMENT", "QTY", "UNIT",
        "QTY", "UNIT"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory(
              "1",
              "lb",
              "1 lb",
              0,
              7,
              approximate: true,
              singular: true
            ),
            En::Utils.ingredient_amount_factory(
              "1",
              "oz",
              "1 oz",
              0,
              9,
              approximate: true,
              singular: true
            )
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
        out.amounts.each do |amount|
          assert amount.approximate?
          assert amount.singular?
        end
      end
    end

    def test_prepared_lb_oz_pattern
      sentence = "Strained homemade chicken stock, to yield 1 pint 3 fl oz"
      tokens = [
        "Strained", "homemade", "chicken", "stock", ",", "to", "yield", "1", "pint", "3", "fl",
        "oz"
      ]
      pos_tags = ["VBN", "JJ", "NN", "NN", ",", "TO", "VB", "CD", "NN", "CD", "NN", "NN"]
      labels = [
        "PREP", "B_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK", "PUNC", "COMMENT", "COMMENT", "QTY",
        "UNIT", "QTY", "UNIT", "UNIT"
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
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory(
              "1",
              "pint",
              "1 pint",
              0,
              7,
              prepared_ingredient: true
            ),
            En::Utils.ingredient_amount_factory(
              "3",
              "fl oz",
              "3 fl oz",
              0,
              9,
              prepared_ingredient: true
            )
          ],
          join: "",
          subtractive: false
        )
      ]
      output = p.send(:composite_amounts_pattern, labelled_tokens)
      assert_equal expected.size, output.size
      output.zip(expected).each do |out, expected|
        assert_equal expected.amounts, out.amounts
        assert_equal expected.join, out.join
        assert_equal expected.confidence, out.confidence
        assert_equal expected.starting_index, out.starting_index
        assert_equal expected.combined, out.combined
        out.amounts.each do |amount|
          assert amount.prepared_ingredient?
        end
      end
    end

    def test_combined_container_units_and_composite_amount
      sentence = "2 8 1/2-ounce cans, or 2 cups plus 2 tablespoons cream-style corn"
      tokens = [
        "2", "8#1$2", "ounce", "can", ",", "or", "2", "cup", "plus", "2", "tablespoon",
        "cream-style", "corn"
      ]
      pos_tags = ["CD", "CD", "NN", "NNS", ",", "CC", "CD", "NNS", "CC", "CD", "NNS", "JJ", "NN"]
      labels = [
        "QTY", "QTY", "UNIT", "UNIT", "PUNC", "COMMENT", "QTY", "UNIT", "COMMENT", "QTY", "UNIT",
        "B_NAME_TOK", "I_NAME_TOK"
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
        En::Utils.ingredient_amount_factory("2", "can", "2 can", 0.0, 0),
        En::Utils.ingredient_amount_factory("8.5", "ounce", "8#1$2 ounce", 0.0, 1, singular: true),
        CompositeIngredientAmount.new(
          amounts: [
            En::Utils.ingredient_amount_factory("2", "cup", "2 cup", 0.0, 6),
            En::Utils.ingredient_amount_factory("2", "tablespoon", "2 tablespoon", 0.0, 9)
          ],
          join: " plus ",
          subtractive: false
        )
      ]
      assert_equal expected, p.parsed.amount
    end
  end
end
