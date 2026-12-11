# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorPostprocessNames < Minitest::Test
    def test_single_name
      sentence = "2 14 ounce cans of coconut milk"
      tokens = ["2", "14", "ounce", "can", "of", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "IN", "NN", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK"]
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
      expected = [IngredientText.new(text: "coconut milk", confidence: 0, starting_index: 5)]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_multiple_independent_names
      sentence = "2 tbsp butter or olive oil"
      tokens = ["2", "tbsp", "butter", "or", "olive", "oil"]
      pos_tags = ["CD", "JJ", "NN", "CC", "JJ", "NN"]
      labels = ["QTY", "UNIT", "B_NAME_TOK", "NAME_SEP", "B_NAME_TOK", "I_NAME_TOK"]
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
      expected = [
        IngredientText.new(text: "butter", confidence: 0, starting_index: 2),
        IngredientText.new(text: "olive oil", confidence: 0, starting_index: 4)
      ]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_multiple_variant_names
      sentence = "2 cups beef or vegetable stock"
      tokens = ["2", "cup", "beef", "or", "vegetable", "stock"]
      pos_tags = ["CD", "NN", "NN", "CC", "JJ", "NN"]
      labels = ["QTY", "UNIT", "NAME_VAR", "NAME_SEP", "NAME_VAR", "B_NAME_TOK"]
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
      expected = [
        IngredientText.new(text: "beef stock", confidence: 0, starting_index: 2),
        IngredientText.new(text: "vegetable stock", confidence: 0, starting_index: 4)
      ]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_multiple_modified_names
      sentence = "1 handful of fresh basil or coriander"
      tokens = ["1", "handful", "of", "fresh", "basil", "or", "coriander"]
      pos_tags = ["CD", "NN", "IN", "JJ", "NN", "CC", "NN"]
      labels = ["QTY", "UNIT", "COMMENT", "NAME_MOD", "B_NAME_TOK", "NAME_SEP", "B_NAME_TOK"]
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
      expected = [
        IngredientText.new(text: "fresh basil", confidence: 0, starting_index: 3),
        IngredientText.new(text: "fresh coriander", confidence: 0, starting_index: 3)
      ]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_multiple_modified_variant_names
      sentence = "2 cups hot beef or vegetable stock"
      tokens = ["2", "cup", "hot", "beef", "or", "vegetable", "stock"]
      pos_tags = ["CD", "NN", "JJ", "NN", "CC", "JJ", "NN"]
      labels = ["QTY", "UNIT", "NAME_MOD", "NAME_VAR", "NAME_SEP", "NAME_VAR", "B_NAME_TOK"]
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
      expected = [
        IngredientText.new(text: "hot beef stock", confidence: 0, starting_index: 2),
        IngredientText.new(text: "hot vegetable stock", confidence: 0, starting_index: 2)
      ]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_deuplicate_ingredient_names
      sentence = "1/2 cup sugar plus 1 1/2 tablespoons sugar"
      tokens = ["#1$2", "cup", "sugar", "plus", "1#1$2", "tablespoon", "sugar"]
      pos_tags = ["CD", "NN", "NN", "CC", "CD", "NN", "NN"]
      labels = ["QTY", "UNIT", "B_NAME_TOK", "COMMENT", "QTY", "UNIT", "B_NAME_TOK"]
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
      expected = [IngredientText.new(text: "sugar", confidence: 0, starting_index: 2)]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end

    def test_or_a_mixture
      sentence = "3 pounds bone-in chicken thighs or drumsticks (or a mixture)"
      tokens = [
        "3", "pound", "bone-in", "chicken", "thighs", "or", "drumsticks", "(", "or", "a",
        "mixture", ")"
      ]
      pos_tags = ["CD", "NNS", "JJ", "NN", "NNS", "CC", "NNS", "(", "CC", "DT", "NN", ")"]
      labels = [
        "QTY", "UNIT", "NAME_MOD", "NAME_MOD", "B_NAME_TOK", "NAME_SEP", "B_NAME_TOK", "PUNC",
        "NAME_SEP", "B_NAME_TOK", "I_NAME_TOK", "PUNC"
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
      expected = [
        IngredientText.new(text: "bone-in chicken thighs", confidence: 0, starting_index: 2),
        IngredientText.new(text: "bone-in chicken drumsticks", confidence: 0, starting_index: 2),
        IngredientText.new(text: "a mixture", confidence: 0, starting_index: 9)
      ]
      p = En::PostProcessor.new(sentence, labelled_tokens, {})
      names, _ = p.send(:postprocess_names)
      assert_equal expected, names
    end
  end
end
