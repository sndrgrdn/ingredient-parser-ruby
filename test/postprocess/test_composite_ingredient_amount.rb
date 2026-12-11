# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorCompositeIngredientAmount < Minitest::Test
    def test_composite_ingredient_amount_us_customary
      am1 = En::Utils.ingredient_amount_factory("2", "cups", "2 cups", 0, 0)
      am2 = En::Utils.ingredient_amount_factory("2", "tbsp", "2 tbsp", 0, 0)
      amount = CompositeIngredientAmount.new(amounts: [am1, am2], join: "", subtractive: false)
      assert_equal UnitSystem::US_CUSTOMARY, amount.unit_system
    end

    def test_composite_ingredient_amount_imperial
      am1 = En::Utils.ingredient_amount_factory(
        "1",
        "cup",
        "1 cup",
        0,
        0,
        volumetric_units_system: "imperial"
      )
      am2 = En::Utils.ingredient_amount_factory(
        "2",
        "tbsp",
        "2 tbsp",
        0,
        0,
        volumetric_units_system: "imperial"
      )
      amount = CompositeIngredientAmount.new(amounts: [am1, am2], join: "", subtractive: false)
      assert_equal UnitSystem::IMPERIAL, amount.unit_system
    end
  end

  class TestPostProcessorCompositeIngredientAmountConvertTo < Minitest::Test
    def test_composite_ingredient_amount
      am1 = En::Utils.ingredient_amount_factory("2", "lbs", "2 lb", 0, 0)
      am2 = En::Utils.ingredient_amount_factory("2", "oz", "2 oz", 0, 0)
      amount = CompositeIngredientAmount.new(amounts: [am1, am2], join: "", subtractive: false)
      converted = amount.convert_to("kg")
      assert_equal Rational(77110702900000017, 80000000000000000), converted.magnitude
      assert_equal Units.registry.unit("kg"), converted.units
    end
  end
end
