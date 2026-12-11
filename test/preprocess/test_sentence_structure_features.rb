# frozen_string_literal: true

require "test_helper"

class TestMultiIngredientPhraseFeatures < Minitest::Test
  def test_multi_ingredient_phrase_detection
    p = IngredientParser::En::PreProcessor.new("2 tbsp chicken or beef stock", custom_units: {})
    assert_equal [[[2, 3, 4, 5], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_multi_ingredient_phrase_detection_with_name_mod
    p = IngredientParser::En::PreProcessor.new("2 tbsp hot chicken or beef stock", custom_units: {})
    assert_equal [[[2, 3, 4, 5, 6], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_multi_ingredient_phrase_detection_with_leading_size
    p = IngredientParser::En::PreProcessor.new("2 small red or green chilli peppers", custom_units: {})
    assert_equal [[[2, 3, 4, 5, 6], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_extended_multi_ingredient_phrase_detection
    p = IngredientParser::En::PreProcessor.new("2 tbsp olive, vegetable or sunflower oil", custom_units: {})
    assert_equal [[[2, 3, 4, 5, 6, 7], "EMIP"]], p.sentence_structure.mip_phrases
  end

  def test_extended_multi_ingredient_phrase_detection_comma
    p = IngredientParser::En::PreProcessor.new("2 tbsp olive, vegetable, or sunflower oil", custom_units: {})
    assert_equal [[[2, 3, 4, 5, 6, 7, 8], "EMIP"]], p.sentence_structure.mip_phrases
  end

  def test_multi_ingredient_phrase_detection_determinant
    p = IngredientParser::En::PreProcessor.new("½ c grapeseed oil or any mild-flavored oil", custom_units: {})
    assert_equal [[[2, 3, 4, 5, 6, 7], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_multi_ingredient_phrase_detection_and_or
    p = IngredientParser::En::PreProcessor.new("2 tbsp red and/or white wine", custom_units: {})
    assert_equal [[[2, 3, 4, 5], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_multi_ingredient_phrase_detection_custom_units
    p = IngredientParser::En::PreProcessor.new("2 barrels red or white wine", custom_units: {"barrels" => "barrel"})
    assert_equal [[[2, 3, 4, 5], "MIP"]], p.sentence_structure.mip_phrases
  end

  def test_extended_multi_ingredient_phrase_detection_custom_units
    p = IngredientParser::En::PreProcessor.new("2 barrels red, white or rose wine", custom_units: {"barrels" => "barrel"})
    assert_equal [[[2, 3, 4, 5, 6, 7], "EMIP"]], p.sentence_structure.mip_phrases
  end

  def test_mip_start_feature_unit
    p = IngredientParser::En::PreProcessor.new("2 tbsp olive, vegetable or sunflower oil", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i == 2
        assert token_features.fetch("mip_start", false)
      else
        refute token_features.fetch("mip_start", false)
      end
    end
  end

  def test_mip_start_feature
    p = IngredientParser::En::PreProcessor.new("1 large sweet or Yukon Gold potato", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i == 2
        assert token_features.fetch("mip_start", false)
      else
        refute token_features.fetch("mip_start", false)
      end
    end
  end

  def test_mip_end_feature
    p = IngredientParser::En::PreProcessor.new("2 tbsp hot chicken or beef stock", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i == p.sentence_features.size - 1
        assert token_features.fetch("mip_end", false)
      else
        refute token_features.fetch("mip_end", false)
      end
    end
  end

  def test_within_mip_feature
    p = IngredientParser::En::PreProcessor.new("2 tbsp hot chicken or beef stock", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i > 1
        assert token_features.fetch("within_mip", false)
      else
        refute token_features.fetch("within_mip", false)
      end
    end
  end

  def test_within_mip_clause_feature_mip
    p = IngredientParser::En::PreProcessor.new("2 tbsp chicken or beef stock", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i == 2
        assert_equal "-1", token_features["mip_clause"]
      else
        # Python compares against the integer -1, so this branch can never fail; ported as written.
        refute_equal(-1, token_features["mip_clause"])
      end
    end
  end

  def test_within_mip_clause_feature_emip
    p = IngredientParser::En::PreProcessor.new("2 tbsp olive, vegetable or sunflower oil", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i == 2
        assert_equal "-2", token_features["mip_clause"]
      elsif i == 4
        assert_equal "-1", token_features["mip_clause"]
      elsif [6, 7].include?(i)
        assert_equal "0", token_features["mip_clause"]
      else
        assert_nil token_features["mip_clause"]
      end
    end
  end
end

class TestCompoundSentenceFeatures < Minitest::Test
  def test_detect_compound_sentence_number_unit
    p = IngredientParser::En::PreProcessor.new("2 tbsp oil or 1 cup butter", custom_units: {})
    assert_equal [3], p.sentence_structure.sentence_splits
  end

  def test_detect_compound_sentence_double_number_unit
    p = IngredientParser::En::PreProcessor.new(
      "1 1/4 cups squash, or 1 10-ounce package frozen squash", custom_units: {}
    )
    assert_equal [4], p.sentence_structure.sentence_splits
  end

  def test_detect_compound_sentence_number_noun
    p = IngredientParser::En::PreProcessor.new("2 serrano peppers or 1 jalapeño pepper", custom_units: {})
    assert_equal [3], p.sentence_structure.sentence_splits
  end

  def test_detect_compound_sentence_number_size
    p = IngredientParser::En::PreProcessor.new("2 small carrots or 1 large carrot", custom_units: {})
    assert_equal [3], p.sentence_structure.sentence_splits
  end

  def test_detect_compound_sentence_multiple_splits
    p = IngredientParser::En::PreProcessor.new(
      "2 medium-ripe tomatoes or 4 plum tomatoes or 8 to 10 cherry tomatoes", custom_units: {}
    )
    assert_equal [3, 7], p.sentence_structure.sentence_splits
  end

  def test_detect_no_compound_sentence_alternative_units
    p = IngredientParser::En::PreProcessor.new(
      "3 cups or 1 lb thinly sliced leeks including the tender green", custom_units: {}
    )
    assert_equal [], p.sentence_structure.sentence_splits
  end

  def test_after_sentence_split_feature
    p = IngredientParser::En::PreProcessor.new("2 small carrots or 1 large carrot", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i >= 3
        assert token_features.fetch("after_sentence_split", false)
      else
        refute token_features.fetch("after_sentence_split", false)
      end
    end
  end
end

class TestExamplePhraseFeatures < Minitest::Test
  def test_example_phrase_detection_like
    p = IngredientParser::En::PreProcessor.new("2 tbsp chopped fresh herbs, like parsley and chives", custom_units: {})
    assert_equal [[6, 7, 8, 9]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_such_as
    p = IngredientParser::En::PreProcessor.new("2 tbsp chopped fresh herbs, such as parsley and chives", custom_units: {})
    assert_equal [[6, 7, 8, 9, 10]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_eg
    p = IngredientParser::En::PreProcessor.new("2 tbsp chopped fresh herbs, e.g. parsley and chives", custom_units: {})
    assert_equal [[6, 7, 8, 9]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_invalid_start_adjective
    p = IngredientParser::En::PreProcessor.new("1 bottle dry red wine, heavy and coarse like a Zinfandel", custom_units: {})
    assert_equal [[9, 10, 11]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_multiple_examples
    p = IngredientParser::En::PreProcessor.new("2 cups ale, like Boddingtons, or lager, like Carlsburg", custom_units: {})
    assert_equal [[4, 5], [10, 11]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_duplicate_examples
    p = IngredientParser::En::PreProcessor.new("2 cups ale, like Carlsburg, or lager, like Carlsburg", custom_units: {})
    assert_equal [[4, 5], [10, 11]], p.sentence_structure.example_phrases
  end

  def test_example_phrase_detection_feature
    p = IngredientParser::En::PreProcessor.new("1 bottle dry red wine, heavy and coarse like a Zinfandel", custom_units: {})

    p.sentence_features.each_with_index do |token_features, i|
      if i >= 9
        assert token_features.fetch("example_phrase", false)
      else
        refute token_features.fetch("example_phrase", false)
      end
    end
  end

  def test_example_phrase_detection_no_conjunction
    p = IngredientParser::En::PreProcessor.new("5 oz passion fruit liqueur, such as Aliz", custom_units: {})
    assert_equal [[6, 7, 8]], p.sentence_structure.example_phrases
  end
end

class TestDimensionalPhraseFeatures < Minitest::Test
  def test_dimensional_phrase_detection
    p = IngredientParser::En::PreProcessor.new("1 2 in thick piece of steak", custom_units: {})
    assert_equal [[1, 2, 3]], p.sentence_structure.dimensional_phrases
  end

  def test_dimensional_phrase_no_dimension
    p = IngredientParser::En::PreProcessor.new("2in/5cm piece of ginger", custom_units: {})
    assert_equal [[0, 1, 2, 3, 4]], p.sentence_structure.dimensional_phrases
  end

  def test_dimensional_phrase_with_parenthesis
    p = IngredientParser::En::PreProcessor.new("1 2 in (5 cm) long piece of steak", custom_units: {})
    assert_equal [[1, 2, 3, 4, 5, 6, 7]], p.sentence_structure.dimensional_phrases
  end

  def test_dimensional_phrase_with_slash
    p = IngredientParser::En::PreProcessor.new("1 2 in / 5 cm wide piece of steak", custom_units: {})
    assert_equal [[1, 2, 3, 4, 5, 6]], p.sentence_structure.dimensional_phrases
  end

  def test_dimensional_phrase_with_preposition
    p = IngredientParser::En::PreProcessor.new("1 potato, 3 inches in diameter", custom_units: {})
    assert_equal [[3, 4, 5, 6]], p.sentence_structure.dimensional_phrases
  end

  def test_dimensional_features
    p = IngredientParser::En::PreProcessor.new("1 2 in thick piece of steak", custom_units: {})
    p.tokenized_sentence.size.times do |i|
      structure_features = p.sentence_structure.token_features(i)
      if [1, 2, 3].include?(i)
        assert structure_features.fetch("dimensional_phrase", false)
      else
        refute structure_features.fetch("dimensional_phrase", false)
      end
    end
  end
end

class TestSegmentFeatures < Minitest::Test
  def test_simple_sentence
    p = IngredientParser::En::PreProcessor.new("1 cup flour")
    segment_features = p.sentence_structure.segment_features

    assert p.tokenized_sentence.all? { |t| t.segment == 0 }
    assert_equal ["FIRST", "MID", "LAST"], segment_features.map { |feat| feat["segment_position"] }
    assert_equal ["3-4", "3-4", "3-4"], segment_features.map { |feat| feat["segment_length"] }
    assert_equal [true, true, true], segment_features.map { |feat| feat["segment_starts_with_qty"] }
  end

  def test_multiple_segments
    p = IngredientParser::En::PreProcessor.new("2 cups cubes made from crusty bread, such as a baguette, toasted")
    segments = p.tokenized_sentence.map(&:segment)
    segment_features = p.sentence_structure.segment_features

    assert_equal [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2], segments

    [7, 12].each do |idx|
      assert_equal "SEP", segment_features[idx]["segment_position"]
      refute segment_features[idx].key?("segment_starts_with_qty")
      refute segment_features[idx].key?("qty_in_earlier_segment")
    end

    assert segment_features[0]["segment_starts_with_qty"]
    refute segment_features[8]["segment_starts_with_qty"]
    refute segment_features[13]["segment_starts_with_qty"]

    refute segment_features[0].key?("qty_in_earlier_segment")
    assert segment_features[8]["qty_in_earlier_segment"]
    assert segment_features[13]["qty_in_earlier_segment"]
  end
end

class TestParenthesisSpanFeatures < Minitest::Test
  def test_no_parentheses
    p = IngredientParser::En::PreProcessor.new("1 cup flour")
    assert_equal [{}, {}, {}], p.sentence_structure.paren_span_features
  end

  def test_single_parenthesis_span
    p = IngredientParser::En::PreProcessor.new("3 (14 ounce) cans chicken broth")
    paren_span_features = p.sentence_structure.paren_span_features

    assert_equal [0, 1, 1, 1, 1, 0, 0, 0], p.tokenized_sentence.map(&:paren_depth)

    p.tokenized_sentence.each_with_index do |token, i|
      assert_equal({}, paren_span_features[i]) if token.paren_depth == 0
    end

    [2, 3].each do |idx|
      assert_equal p.tokenized_sentence[2].pos_tag, paren_span_features[idx]["paren_first_pos"]
    end
  end

  def test_multiple_parenthesis_span
    p = IngredientParser::En::PreProcessor.new("3 (14 ounce) cans chicken broth [or stock]")
    paren_span_features = p.sentence_structure.paren_span_features

    assert_equal [0, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1], p.tokenized_sentence.map(&:paren_depth)

    p.tokenized_sentence.each_with_index do |token, i|
      assert_equal({}, paren_span_features[i]) if token.paren_depth == 0
    end

    [2, 3].each do |idx|
      assert_equal p.tokenized_sentence[2].pos_tag, paren_span_features[idx]["paren_first_pos"]
    end
    [9, 10].each do |idx|
      assert_equal p.tokenized_sentence[9].pos_tag, paren_span_features[idx]["paren_first_pos"]
    end
  end
end
