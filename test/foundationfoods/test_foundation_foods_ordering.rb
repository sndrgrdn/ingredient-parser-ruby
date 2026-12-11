# frozen_string_literal: true

require "test_helper"

module TestFoundationFoodsOrdering
  class TestPostProcessorOrdering < Minitest::Test
    def test_split_ingredient_name
      p = p_mulitple_names
      assert_equal "olive oil", p.parsed.name[0].text
      assert_equal 2710186, p.parsed.foundation_foods[0].fdc_id
      assert_equal 0, p.parsed.foundation_foods[0].name_index

      assert_equal "sunflower oil", p.parsed.name[1].text
      assert_includes [2710192, 1750349], p.parsed.foundation_foods[1].fdc_id
      assert_equal 1, p.parsed.foundation_foods[1].name_index
    end

    private

    def p_mulitple_names
      sentence = "2 cups olive or sunflower oil"
      tokens = ["2", "cup", "olive", "or", "sunflower", "oil"]
      pos_tags = ["CD", "NNS", "NN", "CC", "NN", "NN"]
      labels = ["QTY", "UNIT", "NAME_VAR", "NAME_SEP", "NAME_VAR", "B_NAME_TOK"]
      scores = [
        0.9999916198218641,
        0.9999194173062287,
        0.9455381513097211,
        0.9996235422364157,
        0.9649807293441203,
        0.9668959628659927
      ]
      labelled_tokens = tokens.zip(pos_tags, labels, scores).each_with_index.map do |(text, tag, label, score), i|
        IngredientParser::LabelledToken.new(index: i, text: text, pos_tag: tag, label: label, score: score, plural: false)
      end

      IngredientParser::En::PostProcessor.new(
        sentence,
        labelled_tokens,
        {},
        discard_isolated_stop_words: false,
        foundation_foods: true
      )
    end
  end
end
