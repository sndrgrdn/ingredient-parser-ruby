# frozen_string_literal: true

require "test_helper"

class TestPreProcessorRemovePriceAnnotations < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_remove_dollar_price
    input_sentence = "1 cup flour ($0.20)"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_remove_pound_price
    input_sentence = "2 eggs (£1.50)"
    assert_equal "2 eggs ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_remove_euro_price
    input_sentence = "3 tomatoes (€2.00)"
    assert_equal "3 tomatoes ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_remove_yen_price
    input_sentence = "1 onion (¥100)"
    assert_equal "1 onion ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_remove_rupee_price
    input_sentence = "1 potato (₹10.50)"
    assert_equal "1 potato ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_multiple_prices
    input_sentence = "1 apple ($0.50) and 1 orange (£0.30)"
    assert_equal "1 apple  and 1 orange ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_no_price_annotation
    input_sentence = "1 cup sugar"
    assert_equal "1 cup sugar", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_malformed_price_annotation
    input_sentence = "1 cup flour ($0.20"
    assert_equal "1 cup flour ($0.20", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_with_comma
    input_sentence = "1 steak (€1,200.00)"
    assert_equal "1 steak ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_with_multiple_decimals
    input_sentence = "1 cheese ($1.99) and 1 bread ($2.49)"
    assert_equal "1 cheese  and 1 bread ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_at_start
    input_sentence = "($0.20) 1 cup flour"
    assert_equal " 1 cup flour", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_in_middle
    input_sentence = "1 cup ($0.20) flour"
    assert_equal "1 cup  flour", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_at_end
    input_sentence = "1 cup flour ($0.20)"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_leading_space
    input_sentence = "1 cup flour ( $0.20)"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_inner_spaces
    input_sentence = "1 cup flour ( $ 0.20 )"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_multiple_spaces
    input_sentence = "1 cup flour (  $  0.20  )"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_tab_spaces
    input_sentence = "1 cup flour (\t$0.20\t)"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_mixed_whitespace
    input_sentence = "1 cup flour ( \t $ 0.20  )"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_price_annotation_with_asterisk_suffix
    input_sentence = "1 cup flour ($0.20**)"
    assert_equal "1 cup flour ", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_non_price_parenthetical_remains
    input_sentence = "1 cup flour (organic)"
    assert_equal "1 cup flour (organic)", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_multiple_non_price_parentheticals
    input_sentence = "2 eggs (free-range) (large)"
    assert_equal "2 eggs (free-range) (large)", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_mixed_price_and_non_price_parentheticals
    input_sentence = "1 cup flour ($0.20) (organic)"
    assert_equal "1 cup flour  (organic)", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_non_price_parenthetical_with_spaces
    input_sentence = "1 cup flour ( see note )"
    assert_equal "1 cup flour ( see note )", @p.send(:remove_price_annotations, input_sentence)
  end

  def test_non_price_parenthetical_with_numbers
    input_sentence = "1 cup flour (2nd batch)"
    assert_equal "1 cup flour (2nd batch)", @p.send(:remove_price_annotations, input_sentence)
  end
end
