# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorIngredientAmount < Minitest::Test
    def test_float_quantity
      amount = En::Utils.ingredient_amount_factory("25", "g", "25 g", 0, 0)
      assert_equal 25, amount.quantity
      assert_equal 25, amount.quantity_max
      assert_equal UnitSystem::METRIC, amount.unit_system
    end

    def test_range_quantity
      amount = En::Utils.ingredient_amount_factory("25-30", "g", "25 g", 0, 0)
      assert_equal 25, amount.quantity
      assert_equal 30, amount.quantity_max
      assert amount.range?
      assert_equal UnitSystem::METRIC, amount.unit_system
    end

    def test_multiplier_quantity
      amount = En::Utils.ingredient_amount_factory("1x", "can", "1x can", 0, 0)
      assert_equal 1, amount.quantity
      assert_equal 1, amount.quantity_max
      assert amount.multiplier?
      assert_equal UnitSystem::OTHER, amount.unit_system
    end

    def test_pluralisation_string_unit
      amount = En::Utils.ingredient_amount_factory("2", "can", "2 can", 0, 0)
      assert_equal "cans", amount.unit
      assert_equal "2 cans", amount.text
      assert_equal UnitSystem::OTHER, amount.unit_system
    end

    def test_pluralisation_pint_unit
      amount = En::Utils.ingredient_amount_factory("200", "gram", "200 gram", 0, 0)
      assert_equal Units.registry.unit("gram"), amount.unit
      assert_equal "200 grams", amount.text
      assert_equal UnitSystem::METRIC, amount.unit_system
    end

    def test_fraction_range_quantity
      amount = En::Utils.ingredient_amount_factory("#1$4-#1$2", "tsp", "1/4-1/2 tsp", 0, 0)
      assert_equal 0.25, amount.quantity
      assert_equal 0.5, amount.quantity_max
      assert_equal "1/4-1/2 tsps", amount.text
      assert amount.range?
      assert_equal UnitSystem::US_CUSTOMARY, amount.unit_system
    end

    def test_no_unit
      amount = En::Utils.ingredient_amount_factory("2", "", "2", 0, 0)
      assert_equal 2, amount.quantity
      assert_equal 2, amount.quantity_max
      assert_equal "", amount.unit
      assert_equal "2", amount.text
      assert_equal UnitSystem::NONE, amount.unit_system
    end
  end

  class TestIngredientAmountVolumetricUnitSystem < Minitest::Test
    def test_metric_volumentric_measurements
      amount = En::Utils.ingredient_amount_factory(
        "1",
        "tbsp",
        "1 tbsp",
        0,
        0,
        volumetric_units_system: "metric"
      )
      assert_equal UnitSystem::METRIC, amount.unit_system
      assert_equal Units.registry.unit("metric_tablespoon"), amount.unit
    end

    def test_imperial_volumentric_measurements
      amount = En::Utils.ingredient_amount_factory(
        "1",
        "pint",
        "1 pint",
        0,
        0,
        volumetric_units_system: "imperial"
      )
      assert_equal UnitSystem::IMPERIAL, amount.unit_system
      assert_equal Units.registry.unit("imperial_pint"), amount.unit
    end

    def test_japanese_volumentric_measurements
      amount = En::Utils.ingredient_amount_factory(
        "1",
        "cup",
        "1 cup",
        0,
        0,
        volumetric_units_system: "japanese"
      )
      assert_equal UnitSystem::JAPANESE, amount.unit_system
      assert_equal Units.registry.unit("jp_cup"), amount.unit
    end

    def test_australian_volumentric_measurements
      amount = En::Utils.ingredient_amount_factory(
        "1",
        "pint",
        "1 pint",
        0,
        0,
        volumetric_units_system: "australian"
      )
      assert_equal UnitSystem::AUSTRALIAN, amount.unit_system
      assert_equal Units.registry.unit("aus_pint"), amount.unit
    end
  end

  class TestIngredientAmountConvertTo < Minitest::Test
    def test_convert
      amount = En::Utils.ingredient_amount_factory("1.2", "kg", "1.2 kg", 0, 0)
      converted = amount.convert_to("g")
      assert_equal 1000 * amount.quantity, converted.quantity
      assert_equal 1000 * amount.quantity_max, converted.quantity_max
      assert_equal Units.registry.unit("gram"), converted.unit
      assert_equal "1200 grams", converted.text
      assert_equal UnitSystem::METRIC, converted.unit_system
    end

    def test_convert_metric_to_us_customary
      amount = En::Utils.ingredient_amount_factory("500", "ml", "500 ml", 0, 0)
      converted = amount.convert_to("cup")
      assert_equal Rational(4226752837730377, 2000000000000000), converted.quantity
      assert_equal Rational(4226752837730377, 2000000000000000), converted.quantity_max
      assert_equal Units.registry.unit("cup"), converted.unit
      assert_equal "2.11338 cups", converted.text
      assert_equal UnitSystem::US_CUSTOMARY, converted.unit_system
    end

    def test_convert_metric_to_imperial
      amount = En::Utils.ingredient_amount_factory("500", "ml", "500 ml", 0, 0)
      converted = amount.convert_to("imperial_cup")
      assert_equal Rational(879876993196351, 500000000000000), converted.quantity
      assert_equal Rational(879876993196351, 500000000000000), converted.quantity_max
      assert_equal Units.registry.unit("imperial_cup"), converted.unit
      assert_equal "1.75975 cups", converted.text
      assert_equal UnitSystem::IMPERIAL, converted.unit_system
    end

    def test_string_unit
      amount = En::Utils.ingredient_amount_factory("1", "can", "1 can", 0, 0)
      assert_raises(TypeError) do
        amount.convert_to("ml")
      end
    end

    def test_string_quantity
      amount = En::Utils.ingredient_amount_factory("dozen", "ml", "dozen ml", 0, 0)
      assert_raises(TypeError) do
        amount.convert_to("ml")
      end
    end
  end
end
