# frozen_string_literal: true

require "test_helper"

class TestPreProcessorIsUnit < Minitest::Test
  def test_true
    p = IngredientParser::En::PreProcessor.new("8-10 teaspoons pine nuts (ground), toasted", custom_units: {})
    assert p.send(:unit?, 1)
  end

  def test_false
    p = IngredientParser::En::PreProcessor.new("8-10 teaspoons pine nuts (ground), toasted", custom_units: {})
    refute p.send(:unit?, 2)
  end

  def test_ambiguous_unit_clove_is_unit
    p = IngredientParser::En::PreProcessor.new("2 garlic cloves", custom_units: {})
    assert p.send(:unit?, 2)
  end

  def test_ambiguous_unit_clove_is_unit_capitalised
    p = IngredientParser::En::PreProcessor.new("2 Garlic Cloves", custom_units: {})
    assert p.send(:unit?, 2)
  end

  def test_ambiguous_unit_clove_is_not_unit
    p = IngredientParser::En::PreProcessor.new("2 cloves", custom_units: {})
    refute p.send(:unit?, 1)
  end

  def test_ambiguous_unit_clove_is_not_unit_capitalised
    p = IngredientParser::En::PreProcessor.new("2 Cloves", custom_units: {})
    refute p.send(:unit?, 1)
  end

  def test_ambiguous_unit_clove_long_range
    p = IngredientParser::En::PreProcessor.new("1 head of garlic, about 10 cloves", custom_units: {})
    assert p.send(:unit?, 7)
  end

  def test_ambiguous_unit_pound_is_not_unit
    p = IngredientParser::En::PreProcessor.new("1 package pound cake", custom_units: {})
    refute p.send(:unit?, 2)
  end

  def test_ambiguous_unit_pound_is_unit
    p = IngredientParser::En::PreProcessor.new("1 pound cake flour", custom_units: {})
    assert p.send(:unit?, 1)
  end

  def test_unit_unambiguous_due_to_plural
    p = IngredientParser::En::PreProcessor.new("2 slabs of bacon", custom_units: {})
    assert p.send(:unit?, 1)
  end
end

class TestPreProcessorIsSize < Minitest::Test
  def test_true
    p = IngredientParser::En::PreProcessor.new("1 large avocado", custom_units: {})
    assert p.send(:size?, 1)
  end

  def test_false
    p = IngredientParser::En::PreProcessor.new("1 large avocado", custom_units: {})
    refute p.send(:size?, 2)
  end

  def test_medium_is_size
    p = IngredientParser::En::PreProcessor.new("1 medium banana", custom_units: {})
    assert p.send(:size?, 1)
  end

  def test_medium_is_not_size
    p = IngredientParser::En::PreProcessor.new("1 medium ripe banana", custom_units: {})
    refute p.send(:size?, 1)
  end

  def test_medium_is_size_with_disambiguator
    p = IngredientParser::En::PreProcessor.new("1 medium banana, ripe", custom_units: {})
    assert p.send(:size?, 1)
  end
end

class TestPreProcessorIsPunc < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_true
    assert @p.send(:punc?, "/")
  end

  def test_false
    refute @p.send(:punc?, "beer")
  end
end

class TestPreProcessorIsInsideParentheses < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new("8-10 teaspoons pine nuts (ground), toasted", custom_units: {})
  end

  def test_inside
    assert @p.send(:inside_parentheses?, 5)
  end

  def test_before
    refute @p.send(:inside_parentheses?, 2)
  end

  def test_after
    refute @p.send(:inside_parentheses?, 7)
  end

  def test_open_parens
    assert @p.send(:inside_parentheses?, 4)
  end

  def test_close_parens
    assert @p.send(:inside_parentheses?, 6)
  end

  def test_multiple_parens
    p = IngredientParser::En::PreProcessor.new("8-10 teaspoons (10 ml) pine nuts (ground), toasted", custom_units: {})
    assert p.send(:inside_parentheses?, 3)
    refute p.send(:inside_parentheses?, 6)
    assert p.send(:inside_parentheses?, 9)
  end
end

class TestPreProcessFollowsPlus < Minitest::Test
  def test_no_plus
    p = IngredientParser::En::PreProcessor.new("freshly ground black pepper", custom_units: {})
    refute p.send(:follows_plus, 2)
  end

  def test_before_plus
    p = IngredientParser::En::PreProcessor.new("freshly ground black pepper, plus more to taste", custom_units: {})
    refute p.send(:follows_plus, 1)
  end

  def test_after_plus
    p = IngredientParser::En::PreProcessor.new("freshly ground black pepper, plus more to taste", custom_units: {})
    assert p.send(:follows_plus, 7)
  end

  def test_index_is_plus
    p = IngredientParser::En::PreProcessor.new("freshly ground black pepper, plus more to taste", custom_units: {})
    refute p.send(:follows_plus, 5)
  end

  def test_index_is_plus_and_follows_plus
    p = IngredientParser::En::PreProcessor.new(
      "freshly ground black pepper, plus white pepper, plus more to taste", custom_units: {}
    )
    assert p.send(:follows_plus, 9)
  end
end

class TestPreProcessorWordShape < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_word_shape
    assert_equal "xxx", @p.send(:word_shape, "pepper")
    assert_equal "Xxxx", @p.send(:word_shape, "Pepper")
    assert_equal "xxx", @p.send(:word_shape, "béchamel")
    assert_equal "d-xxx", @p.send(:word_shape, "2-pound")
    assert_equal "d#d$d", @p.send(:word_shape, "2#1$2")
    assert_equal "d-d", @p.send(:word_shape, "1-2")
    assert_equal ",", @p.send(:word_shape, ",")
  end
end

class TestPreProccessorIsDimension < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_full_tokens
    IngredientParser::En::Constants::DIMENSIONS.each do |token|
      assert @p.send(:dimension?, token), "expected #{token.inspect} to be a dimension"
    end
  end

  def test_partial_token
    assert @p.send(:dimension?, '2"-long')
    assert @p.send(:dimension?, '1"-thick')
    assert @p.send(:dimension?, '1/2"-wide')
  end
end

class TestPreProcessorEndsWithInchSymbol < Minitest::Test
  def setup
    @p = IngredientParser::En::PreProcessor.new(".", custom_units: {})
  end

  def test_single_digit
    assert @p.send(:ends_with_inch_symbol, '1"')
  end

  def test_range
    assert @p.send(:ends_with_inch_symbol, '2-3"')
  end

  def test_contains_inch_symbol
    refute @p.send(:ends_with_inch_symbol, '3"-long')
  end
end
