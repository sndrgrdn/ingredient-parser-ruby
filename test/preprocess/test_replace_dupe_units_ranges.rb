# frozen_string_literal: true

require "test_helper"

class TestPreProcessorReplaceDupeUnitsRanges < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_no_dupes
    input_sentence = "100 g grated cheese"
    assert_equal "100 g grated cheese", @p.send(:replace_dupe_units_ranges, input_sentence)
  end

  def test_no_dupe_range_pattern
    input_sentence = "100 g - 20 oz goat's cheese"
    assert_equal "100 g - 20 oz goat's cheese", @p.send(:replace_dupe_units_ranges, input_sentence)
  end

  def test_single_match
    input_sentence = "400-500 g/14 oz - 17 oz rhubarb"
    assert_equal "400-500 g/14-17 oz rhubarb", @p.send(:replace_dupe_units_ranges, input_sentence)
  end

  def test_two_match
    input_sentence = "400 g - 500 g/14 oz - 17 oz rhubarb"
    assert_equal "400-500 g/14-17 oz rhubarb", @p.send(:replace_dupe_units_ranges, input_sentence)
  end

  def test_dupe_custom_units
    input_sentence = "1 EL - 2 EL Mehr"
    p = IngredientParser::En::PreProcessor.new(".", custom_units: {"EL" => "EL"})
    assert_equal "1-2 EL Mehr", p.send(:replace_dupe_units_ranges, input_sentence)
  end
end
