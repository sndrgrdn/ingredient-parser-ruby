# frozen_string_literal: true

require "test_helper"

module TestUtils
  class TestUtilsPluraliseUnits < Minitest::Test
    def test_single
      assert_equal "teaspoons", IngredientParser::En::Utils.pluralise_units("teaspoon", {})
      assert_equal "cups", IngredientParser::En::Utils.pluralise_units("cup", {})
      assert_equal "loaves", IngredientParser::En::Utils.pluralise_units("loaf", {})
      assert_equal "leaves", IngredientParser::En::Utils.pluralise_units("leaf", {})
      assert_equal "chunks", IngredientParser::En::Utils.pluralise_units("chunk", {})
      assert_equal "Boxes", IngredientParser::En::Utils.pluralise_units("Box", {})
      assert_equal "Wedges", IngredientParser::En::Utils.pluralise_units("Wedge", {})
    end

    def test_embedded
      assert_equal "2 tablespoons olive oil", IngredientParser::En::Utils.pluralise_units("2 tablespoon olive oil", {})
      assert_equal "3 cups (750 milliliters) milk", IngredientParser::En::Utils.pluralise_units("3 cup (750 milliliter) milk", {})
    end

    def test_custom_units
      assert_equal "blargs", IngredientParser::En::Utils.pluralise_units("blarg", {"blarg" => "blargs"})
      assert_equal "Blargs", IngredientParser::En::Utils.pluralise_units("Blarg", {"Blarg" => "Blargs"})
    end
  end

  class TestConvertToPintUnit < Minitest::Test
    def test_missing_operand_returns_literal_unit_slash
      assert_equal "/", IngredientParser::En::Utils.convert_to_pint_unit("/")
    end

    def test_missing_operand_returns_literal_unit_g_slash
      assert_equal "g/", IngredientParser::En::Utils.convert_to_pint_unit("g/")
    end

    def test_missing_operand_returns_literal_unit_plus
      assert_equal "+", IngredientParser::En::Utils.convert_to_pint_unit("+")
    end

    def test_missing_operand_returns_literal_unit_asterisk
      assert_equal "*", IngredientParser::En::Utils.convert_to_pint_unit("*")
    end

    def test_invalid_expression_preserves_original_spelling
      assert_equal "G/", IngredientParser::En::Utils.convert_to_pint_unit("G/")
    end

    def test_valid_compound_unit_still_converts
      assert_equal IngredientParser::Units.registry.unit("gram/milliliter"), IngredientParser::En::Utils.convert_to_pint_unit("g/ml")
    end

    def test_empty_string
      assert_equal "", IngredientParser::En::Utils.convert_to_pint_unit("")
    end

    def test_simple_cases
      assert_equal IngredientParser::Units.registry.unit("g"), IngredientParser::En::Utils.convert_to_pint_unit("g")
      assert_equal IngredientParser::Units.registry.unit("g"), IngredientParser::En::Utils.convert_to_pint_unit("gram")
      assert_equal IngredientParser::Units.registry.unit("g"), IngredientParser::En::Utils.convert_to_pint_unit("grams")
      assert_equal IngredientParser::Units.registry.unit("oz"), IngredientParser::En::Utils.convert_to_pint_unit("oz")
      assert_equal IngredientParser::Units.registry.unit("oz"), IngredientParser::En::Utils.convert_to_pint_unit("ounce")
      assert_equal IngredientParser::Units.registry.unit("oz"), IngredientParser::En::Utils.convert_to_pint_unit("ounces")
    end

    def test_modified_cases
      assert_equal IngredientParser::Units.registry.unit("fluid_ounce"), IngredientParser::En::Utils.convert_to_pint_unit("fl oz")
      assert_equal IngredientParser::Units.registry.unit("fluid_ounce"), IngredientParser::En::Utils.convert_to_pint_unit("fluid oz")
      assert_equal IngredientParser::Units.registry.unit("fluid_ounce"), IngredientParser::En::Utils.convert_to_pint_unit("fl ounce")
      assert_equal IngredientParser::Units.registry.unit("fluid_ounce"), IngredientParser::En::Utils.convert_to_pint_unit("fluid ounce")
      assert_equal IngredientParser::Units.registry.unit("centiliter"), IngredientParser::En::Utils.convert_to_pint_unit("Cl")
      assert_equal IngredientParser::Units.registry.unit("gram"), IngredientParser::En::Utils.convert_to_pint_unit("G")
      assert_equal IngredientParser::Units.registry.unit("milliliter"), IngredientParser::En::Utils.convert_to_pint_unit("Ml")
      assert_equal IngredientParser::Units.registry.unit("pint"), IngredientParser::En::Utils.convert_to_pint_unit("Pt")
      assert_equal IngredientParser::Units.registry.unit("tablespoon"), IngredientParser::En::Utils.convert_to_pint_unit("Tb")
      assert_equal IngredientParser::Units.registry.unit("tablespoon"), IngredientParser::En::Utils.convert_to_pint_unit("tb")
      assert_equal IngredientParser::Units.registry.unit("cup"), IngredientParser::En::Utils.convert_to_pint_unit("C")
      assert_equal IngredientParser::Units.registry.unit("cup"), IngredientParser::En::Utils.convert_to_pint_unit("c")
      assert_equal IngredientParser::Units.registry.unit("tablespoon"), IngredientParser::En::Utils.convert_to_pint_unit("T")
      assert_equal IngredientParser::Units.registry.unit("teaspoon"), IngredientParser::En::Utils.convert_to_pint_unit("t")
      assert_equal IngredientParser::Units.registry.unit("teaspoon"), IngredientParser::En::Utils.convert_to_pint_unit("ts")
      assert_equal IngredientParser::Units.registry.unit("tablespoon"), IngredientParser::En::Utils.convert_to_pint_unit("Ts")
    end

    def test_alternative_pints
      assert_equal IngredientParser::Units.registry.unit("imperial_pint"),
        IngredientParser::En::Utils.convert_to_pint_unit("pint", volumetric_units_system: "imperial")
      assert_equal IngredientParser::Units.registry.unit("aus_pint"),
        IngredientParser::En::Utils.convert_to_pint_unit("pint", volumetric_units_system: "australian")
      assert_equal IngredientParser::Units.registry.unit("pint"),
        IngredientParser::En::Utils.convert_to_pint_unit("pint", volumetric_units_system: "metric")
    end

    def test_imperial_units
      assert_equal IngredientParser::Units.registry.unit("imperial_fluid_ounce"),
        IngredientParser::En::Utils.convert_to_pint_unit("fl oz", volumetric_units_system: "imperial")
      assert_equal IngredientParser::Units.registry.unit("imperial_cup"),
        IngredientParser::En::Utils.convert_to_pint_unit("cup", volumetric_units_system: "imperial")
      assert_equal IngredientParser::Units.registry.unit("imperial_quart"),
        IngredientParser::En::Utils.convert_to_pint_unit("quart", volumetric_units_system: "imperial")
      assert_equal IngredientParser::Units.registry.unit("imperial_pint"),
        IngredientParser::En::Utils.convert_to_pint_unit("pint", volumetric_units_system: "imperial")
      assert_equal IngredientParser::Units.registry.unit("imperial_gallon"),
        IngredientParser::En::Utils.convert_to_pint_unit("gallon", volumetric_units_system: "imperial")
    end

    def test_metric_volumetric_units
      assert_equal IngredientParser::Units.registry.unit("metric_cup"),
        IngredientParser::En::Utils.convert_to_pint_unit("cup", volumetric_units_system: "metric")
      assert_equal IngredientParser::Units.registry.unit("metric_tbsp"),
        IngredientParser::En::Utils.convert_to_pint_unit("tbsp", volumetric_units_system: "metric")
      assert_equal IngredientParser::Units.registry.unit("metric_teaspoon"),
        IngredientParser::En::Utils.convert_to_pint_unit("teaspoon", volumetric_units_system: "metric")
    end

    def test_australian_units
      assert_equal IngredientParser::Units.registry.unit("metric_cup"),
        IngredientParser::En::Utils.convert_to_pint_unit("cup", volumetric_units_system: "australian")
      assert_equal IngredientParser::Units.registry.unit("aus_tbsp"),
        IngredientParser::En::Utils.convert_to_pint_unit("tbsp", volumetric_units_system: "australian")
      assert_equal IngredientParser::Units.registry.unit("metric_teaspoon"),
        IngredientParser::En::Utils.convert_to_pint_unit("teaspoon", volumetric_units_system: "australian")
    end

    def test_japanese_units
      assert_equal IngredientParser::Units.registry.unit("jp_cup"),
        IngredientParser::En::Utils.convert_to_pint_unit("cup", volumetric_units_system: "japanese")
      assert_equal IngredientParser::Units.registry.unit("metric_tbsp"),
        IngredientParser::En::Utils.convert_to_pint_unit("tbsp", volumetric_units_system: "japanese")
      assert_equal IngredientParser::Units.registry.unit("metric_teaspoon"),
        IngredientParser::En::Utils.convert_to_pint_unit("teaspoon", volumetric_units_system: "japanese")
    end

    def test_unit_with_hypen
      assert_equal "medium-size", IngredientParser::En::Utils.convert_to_pint_unit("medium-size")
    end

    def test_unit_with_quote
      assert_equal '2"', IngredientParser::En::Utils.convert_to_pint_unit('2"')
      assert_equal "2'", IngredientParser::En::Utils.convert_to_pint_unit("2'")
    end

    def test_misinterpreted_units
      assert_equal "pinch", IngredientParser::En::Utils.convert_to_pint_unit("pinch")
      assert_equal "bars", IngredientParser::En::Utils.convert_to_pint_unit("bars")
      assert_equal "Tin", IngredientParser::En::Utils.convert_to_pint_unit("Tin")
      assert_equal "Links", IngredientParser::En::Utils.convert_to_pint_unit("Links")
      assert_equal "shake", IngredientParser::En::Utils.convert_to_pint_unit("shake")
    end

    # Python compares pint.Unit == pint.Quantity here, which pint treats as equal when
    # the quantity has magnitude 1. The reverse comparison is False in pint, so the
    # unit stays on the left.
    def test_upper_case_units
      assert IngredientParser::En::Utils.convert_to_pint_unit("TSP") == IngredientParser::Units::Quantity.new(1, IngredientParser::Units.registry.unit("teaspoon"))
      assert IngredientParser::En::Utils.convert_to_pint_unit("TB") == IngredientParser::Units::Quantity.new(1, IngredientParser::Units.registry.unit("tablespoon"))
      assert IngredientParser::En::Utils.convert_to_pint_unit("CUP") == IngredientParser::Units::Quantity.new(1, IngredientParser::Units.registry.unit("cup"))
      assert_equal "PINCH", IngredientParser::En::Utils.convert_to_pint_unit("PINCH")
      assert_equal "CASK", IngredientParser::En::Utils.convert_to_pint_unit("CASK")
    end

    def test_mixed_case_units
      assert IngredientParser::En::Utils.convert_to_pint_unit("Cup") == IngredientParser::Units::Quantity.new(1, IngredientParser::Units.registry.unit("cup"))
      assert IngredientParser::En::Utils.convert_to_pint_unit("Cup", volumetric_units_system: "metric") == IngredientParser::Units::Quantity.new(1, IngredientParser::Units.registry.unit("metric_cup"))
    end

    # Python clears the lru_cache and patches the UREG name in en._utils. The Ruby
    # contract is that Utils looks up Units.registry on every uncached call and
    # exposes Utils.convert_to_pint_unit_cache_clear.
    def test_unrelated_registry_errors_are_not_suppressed
      IngredientParser::En::Utils.convert_to_pint_unit_cache_clear
      failing_registry = Class.new(BasicObject) do
        def method_missing(*) = ::Kernel.raise(::RuntimeError, "Registry failure")

        def respond_to_missing?(*) = true
      end.new
      units = IngredientParser::Units
      original_registry = units.method(:registry)
      units.define_singleton_method(:registry) { failing_registry }
      begin
        error = assert_raises(RuntimeError) { IngredientParser::En::Utils.convert_to_pint_unit("g") }
        assert_match(/Registry failure/, error.message)
      ensure
        units.define_singleton_method(:registry, original_registry)
        IngredientParser::En::Utils.convert_to_pint_unit_cache_clear
      end
    end
  end

  class TestCombineQuantitiesSplitByAnd < Minitest::Test
    def test_half
      input_sentence = "1 and 1/2 tsp salt"
      assert_equal "1#1$2 tsp salt", IngredientParser::En::Utils.combine_quantities_split_by_and(input_sentence)
    end

    def test_quarter
      input_sentence = "1 and 1/4 tsp salt"
      assert_equal "1#1$4 tsp salt", IngredientParser::En::Utils.combine_quantities_split_by_and(input_sentence)
    end

    def test_three_quarters
      input_sentence = "1 and 3/4 tsp salt"
      assert_equal "1#3$4 tsp salt", IngredientParser::En::Utils.combine_quantities_split_by_and(input_sentence)
    end

    def test_third
      input_sentence = "1 and 1/3 tsp salt"
      assert_equal "1#1$3 tsp salt", IngredientParser::En::Utils.combine_quantities_split_by_and(input_sentence)
    end
  end

  class TestReplaceStringRange < Minitest::Test
    def test_integers
      input_sentence = "4 9 or 10 inch flour tortillas"
      assert_equal "4 9-10 inch flour tortillas", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_decimals
      input_sentence = "1 15.5 or 16 ounce can black beans"
      assert_equal "1 15.5-16 ounce can black beans", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_decimals_less_than_one
      input_sentence = "0.5 to 0.75 teaspoon hot Hungarian paprika"
      assert_equal "0.5-0.75 teaspoon hot Hungarian paprika", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_hyphens
      input_sentence = "1 6- or 7-ounce can of wild salmon"
      assert_equal "1 6-7-ounce can of wild salmon", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_hyphens_with_spaces
      input_sentence = "1 6 - or 7 - ounce can of wild salmon"
      assert_equal "1 6-7 - ounce can of wild salmon", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_first_starts_with_zero
      input_sentence = "Type 00 or 1 flour"
      assert_equal "Type 00 or 1 flour", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end

    def test_second_starts_with_zero
      input_sentence = "Type 1 or 00 flour"
      assert_equal "Type 1 or 00 flour", IngredientParser::En::Utils.replace_string_range(input_sentence)
    end
  end

  class TestIsUnitSynonym < Minitest::Test
    def test_singular
      assert IngredientParser::En::Utils.unit_synonym?("oz", "ounce")
    end

    def test_plural_singular
      assert IngredientParser::En::Utils.unit_synonym?("cups", "c")
    end

    def test_plural
      assert IngredientParser::En::Utils.unit_synonym?("lbs", "pounds")
    end

    def test_not_synonym
      refute IngredientParser::En::Utils.unit_synonym?("kg", "gram")
    end
  end

  class TestPreProcessorIsNumeric < Minitest::Test
    def test_integer
      assert IngredientParser::En::Utils.numeric?("1")
    end

    def test_negative_integer
      assert IngredientParser::En::Utils.numeric?("-5")
    end

    def test_decimal
      assert IngredientParser::En::Utils.numeric?("2.667")
    end

    def test_integer_range
      assert IngredientParser::En::Utils.numeric?("1-2")
    end

    def test_decimal_range
      assert IngredientParser::En::Utils.numeric?("3.5-5.5")
    end

    def test_mixed_range
      assert IngredientParser::En::Utils.numeric?("1-1.5")
    end

    def test_fraction
      assert IngredientParser::En::Utils.numeric?("#1$2")
    end

    def test_fraction_range
      assert IngredientParser::En::Utils.numeric?("#1$2-1#1$2")
    end

    def test_false
      refute IngredientParser::En::Utils.numeric?("1/2")
    end

    def test_false_range
      refute IngredientParser::En::Utils.numeric?("red-wine")
    end

    def test_dozen
      assert IngredientParser::En::Utils.numeric?("dozen")
    end

    def test_quart
      assert IngredientParser::En::Utils.numeric?("one-quarter")
    end
  end
end
