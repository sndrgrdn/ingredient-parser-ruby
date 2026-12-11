# frozen_string_literal: true

require "test_helper"

module TestCommon
  class TestConsume < Minitest::Test
    def test_conume
      iterator = (0...10).each
      assert_equal 0, iterator.next
      IngredientParser::Common.consume(iterator, 2)
      assert_equal 3, iterator.next
    end

    def test_consume_all
      iterator = (0...10).each
      assert_equal 0, iterator.next
      IngredientParser::Common.consume(iterator, nil)
      assert_raises(StopIteration) { iterator.next }
    end
  end

  class TestIsFloat < Minitest::Test
    def test_int
      assert IngredientParser::Common.float?("1")
    end

    def test_float
      assert IngredientParser::Common.float?("2.5")
    end

    def test_float_without_leading_0
      assert IngredientParser::Common.float?(".25")
    end

    def test_range
      refute IngredientParser::Common.float?("1-2")
    end

    def test_x
      refute IngredientParser::Common.float?("1x")
    end
  end

  class TestIsRange < Minitest::Test
    def test_int
      refute IngredientParser::Common.range?("1")
    end

    def test_float
      refute IngredientParser::Common.range?("2.5")
    end

    def test_range
      assert IngredientParser::Common.range?("1-2")
    end

    def test_range_extra
      refute IngredientParser::Common.range?("1-2 dozen")
    end

    def test_decimal_range
      assert IngredientParser::Common.range?("2.5-3.5")
    end

    def test_x
      refute IngredientParser::Common.range?("1x")
    end

    def test_mixed_formats
      assert IngredientParser::Common.range?("1.5-3#1$2")
    end
  end

  class TestGroupConsecutiveIndices < Minitest::Test
    def test_single_group
      input_indices = [0, 1, 2, 3, 4]
      groups = IngredientParser::Common.group_consecutive_idx(input_indices)
      assert_equal [input_indices], groups.map(&:to_a)
    end

    def test_multiple_groups
      input_indices = [0, 1, 2, 4, 5, 6, 8, 9]
      groups = IngredientParser::Common.group_consecutive_idx(input_indices)
      assert_equal [[0, 1, 2], [4, 5, 6], [8, 9]], groups.map(&:to_a)
    end
  end

  class TestShowModelCard < Minitest::Test
    # Python mocks os.startfile and subprocess.call. The Ruby contract is that
    # Common.show_model_card(lang:) opens the card through Kernel#system called on Common.
    def test_model_card_found
      calls = []
      IngredientParser::Common.define_singleton_method(:system) do |*args|
        calls << args
        true
      end
      begin
        IngredientParser::Common.show_model_card(lang: "en")
      ensure
        IngredientParser::Common.singleton_class.remove_method(:system)
      end
      assert_equal 1, calls.size
      assert File.exist?(calls.first.last.to_s)
    end
  end

  class TestIncrementalSublists < Minitest::Test
    def test_integer_list
      input_sequence = [1, 2, 3]
      expected = [[1], [1, 2], [1, 2, 3]]
      assert_equal expected, IngredientParser::Common.incremental_sublists(input_sequence)
      assert_equal input_sequence.size, IngredientParser::Common.incremental_sublists(input_sequence).size
    end

    def test_single_element_list
      input_sequence = ["text"]
      expected = [["text"]]
      assert_equal expected, IngredientParser::Common.incremental_sublists(input_sequence)
      assert_equal input_sequence.size, IngredientParser::Common.incremental_sublists(input_sequence).size
    end
  end

  class TestIntermediateFractionToUnicode < Minitest::Test
    def test_fractions_less_than_one
      assert_equal "½", IngredientParser::Common.intermediate_fraction_to_unicode("#1$2")
      assert_equal "¼", IngredientParser::Common.intermediate_fraction_to_unicode("#1$4")
      assert_equal "⅙", IngredientParser::Common.intermediate_fraction_to_unicode("#1$6")
      assert_equal "⅝", IngredientParser::Common.intermediate_fraction_to_unicode("#5$8")
    end

    def test_fractions_greater_than_one
      assert_equal "1½", IngredientParser::Common.intermediate_fraction_to_unicode("1#1$2")
      assert_equal "4¼", IngredientParser::Common.intermediate_fraction_to_unicode("4#1$4")
    end

    def test_fraction_range
      assert_equal "½-¾", IngredientParser::Common.intermediate_fraction_to_unicode("#1$2-#3$4")
    end

    def test_partial_fraction_token
      assert_equal "1½-inch", IngredientParser::Common.intermediate_fraction_to_unicode("1#1$2-inch")
      assert_equal "⅙-inch-wide", IngredientParser::Common.intermediate_fraction_to_unicode("#1$6-inch-wide")
    end

    def test_non_unicode_fractions
      assert_equal "2/6", IngredientParser::Common.intermediate_fraction_to_unicode("#2$6")
      assert_equal "1 2/6", IngredientParser::Common.intermediate_fraction_to_unicode("1#2$6")
      assert_equal "1 2/6-1 4/6", IngredientParser::Common.intermediate_fraction_to_unicode("1#2$6-1#4$6")
      assert_equal "2/4-inch", IngredientParser::Common.intermediate_fraction_to_unicode("#2$4-inch")
    end
  end

  class TestFractionObjToStr < Minitest::Test
    def test_integer
      assert_equal "2", IngredientParser::Common.fraction_obj_to_str(Rational(2))
    end

    def test_fraction_greater_than_1
      assert_equal "2½", IngredientParser::Common.fraction_obj_to_str(Rational(5, 2))
    end

    def test_fraction_less_than_one
      assert_equal "¾", IngredientParser::Common.fraction_obj_to_str(Rational(0.75))
    end

    def test_fraction_without_unicode_representation
      assert_equal "473.176", IngredientParser::Common.fraction_obj_to_str(Rational(11829411824999997, 25000000000000))
    end

    def test_fraction_with_recurring_decimal_represetnation
      assert_equal "⅓", IngredientParser::Common.fraction_obj_to_str(Rational(1, 3))
    end

    def test_rounding
      assert_equal "2½",
        IngredientParser::Common.fraction_obj_to_str(Rational(10000000000000000933605979589053, 4000000000000000000000000000000))
    end
  end
end
