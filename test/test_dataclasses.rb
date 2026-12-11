# frozen_string_literal: true

require "test_helper"

# Expected values come from running ingredient_parser 2.10.0's dataclasses.
module IngredientParser
  class TestDataclasses < Minitest::Test
    def unit(name) = Units.registry.unit(name)

    def amount(quantity, unit, text, confidence: 0, starting_index: 0, **flags)
      IngredientAmount.new(quantity:, quantity_max: quantity, unit:, text:, confidence:, starting_index:, **flags)
    end

    def test_ingredient_amount_convert_to
      converted = amount(Rational(6, 5), unit("kg"), "1.2 kg").convert_to("g")
      assert_equal Rational(1200), converted.quantity
      assert_equal Rational(1200), converted.quantity_max
      assert_equal unit("gram"), converted.unit
      assert_equal "1200 grams", converted.text
      assert_equal UnitSystem::METRIC, converted.unit_system
    end

    def test_ingredient_amount_convert_to_text
      ml = amount(Rational(500), unit("ml"), "500 ml")
      assert_equal "16.907 ounces", ml.convert_to("fluid_ounce").text
      assert_equal "1.75975 cups", ml.convert_to("imperial_cup").text
      assert_equal "33.814 tablespoons", ml.convert_to("tbsp").text
      assert_equal "500 ml", ml.text
    end

    def test_ingredient_amount_convert_between_mass_and_volume_fails_like_python
      assert_raises(NoMethodError) { amount(Rational(500), unit("ml"), "500 ml").convert_to("g") }
    end

    def test_ingredient_amount_convert_to_requires_units
      assert_raises(TypeError) { amount(Rational(2), "cans", "2 cans").convert_to("ml") }
      assert_raises(TypeError) { amount("2-3", unit("cup"), "2-3 cups").convert_to("ml") }
    end

    def test_ingredient_amount_unit_system
      {
        "" => UnitSystem::NONE, "large clove" => UnitSystem::OTHER, "oz can" => UnitSystem::US_CUSTOMARY,
        "Tbsp" => UnitSystem::US_CUSTOMARY, "imperial_cup" => UnitSystem::IMPERIAL,
        "aus_pint" => UnitSystem::AUSTRALIAN, "jp_cup" => UnitSystem::JAPANESE,
        "metric_teaspoon" => UnitSystem::METRIC, "pinch" => UnitSystem::OTHER
      }.each do |name, expected|
        assert_equal expected, amount(Rational(1), name, "t").unit_system, name
      end
      assert_equal UnitSystem::US_CUSTOMARY, amount(Rational(1), unit("floz"), "t").unit_system
      assert_equal UnitSystem::IMPERIAL, amount(Rational(1), unit("imperial_pint"), "t").unit_system
    end

    def test_ingredient_amount_equality_follows_python
      as_string = amount(Rational(1), "cup", "1 cup", confidence: 0)
      as_unit = amount(Rational(1), unit("cup"), "1 cup", confidence: 0.0)
      assert_equal as_string, as_unit
      assert_equal as_unit, as_string
      refute_equal as_unit, amount(Rational(1), unit("cup"), "1 cup", approximate: true)
    end

    def test_ingredient_amount_flags
      am = amount(Rational(1), "cup", "1 cup", approximate: true, prepared_ingredient: true)
      assert am.approximate?
      refute am.singular?
      refute am.range?
      refute am.multiplier?
      assert am.prepared_ingredient?
      am.singular = true
      assert am.singular?
    end

    def test_composite_ingredient_amount
      pounds = amount(Rational(2), unit("lb"), "2 lb", confidence: 0.912345678, starting_index: 3)
      ounces = amount(Rational(2), unit("oz"), "2 oz", confidence: 0.1234567891, starting_index: 1)
      composite = CompositeIngredientAmount.new(amounts: [pounds, ounces], join: "", subtractive: false)
      assert_equal 0.517901, composite.confidence
      assert_equal "2 lb 2 oz", composite.text
      assert_equal 1, composite.starting_index
      assert_equal UnitSystem::US_CUSTOMARY, composite.unit_system
      assert_equal Rational(17, 8), composite.combined.magnitude
      assert_equal unit("pound"), composite.combined.units
      converted = composite.convert_to("kg")
      assert_equal Rational(77110702900000017, 80000000000000000), converted.magnitude
      assert_equal unit("kg"), converted.units
      assert_equal 963.8837862500001, composite.convert_to("ml").magnitude

      subtractive = CompositeIngredientAmount.new(amounts: [pounds, ounces], join: " minus ", subtractive: true)
      assert_equal "2 lb minus 2 oz", subtractive.text
      assert_equal Rational(15, 8), subtractive.combined.magnitude
    end

    def test_composite_ingredient_amount_unit_systems
      metric = amount(Rational(1), unit("g"), "1 g")
      aus = amount(Rational(1), unit("aus_tablespoon"), "1 tbsp")
      jp = amount(Rational(1), unit("jp_cup"), "1 cup")
      other = amount(Rational(1), "can", "1 can")
      build = ->(*amounts) { CompositeIngredientAmount.new(amounts:, join: "", subtractive: false).unit_system }
      assert_equal UnitSystem::AUSTRALIAN, build.call(metric, aus)
      assert_equal UnitSystem::JAPANESE, build.call(metric, jp)
      assert_equal UnitSystem::OTHER, build.call(metric, other)
      assert_equal UnitSystem::METRIC, build.call(metric, metric)
    end

    def test_composite_combined_rejects_string_units
      composite = CompositeIngredientAmount.new(
        amounts: [amount(Rational(1), "can", "1 can"), amount(Rational(2), unit("oz"), "2 oz")], join: "", subtractive: false
      )
      error = assert_raises(TypeError) { composite.combined }
      assert_equal "Incompatible quantity <Fraction> and unit <str> for combining.", error.message
    end

    def test_foundation_food
      food = FoundationFood.new(text: "x", confidence: 0.5, fdc_id: 123, category: "c", data_type: "d", name_index: 0)
      other = FoundationFood.new(text: "y", confidence: 0.1, fdc_id: 123, category: "e", data_type: "f", name_index: 2)
      assert_equal "https://fdc.nal.usda.gov/food-details/123/nutrients", food.url
      assert_equal food, other
      assert food.eql?(other)
      assert_equal 1, Set[food, other].size
    end

    def test_parsed_ingredient_marks_prepared_amounts
      before = amount(Rational(100), unit("g"), "100 g", starting_index: 0)
      parsed = ParsedIngredient.new(
        name: [IngredientText.new(text: "flour", confidence: 0.9, starting_index: 2)],
        size: nil, amount: [before],
        preparation: IngredientText.new(text: "sifted", confidence: 0.9, starting_index: 1),
        comment: nil, purpose: nil, foundation_foods: [], sentence: "100 g sifted flour"
      )
      assert parsed.amount.first.prepared_ingredient?

      after = amount(Rational(1), unit("cup"), "1 cup", starting_index: 5)
      in_composite = amount(Rational(1), unit("tbsp"), "1 tbsp", starting_index: 7)
      composite = CompositeIngredientAmount.new(amounts: [after, in_composite], join: "", subtractive: false)
      ParsedIngredient.new(
        name: [IngredientText.new(text: "onion", confidence: 0.9, starting_index: 0)],
        size: nil, amount: [composite],
        preparation: IngredientText.new(text: "thinly sliced", confidence: 0.9, starting_index: 2),
        comment: nil, purpose: nil, foundation_foods: [], sentence: "Onion, thinly sliced (about 1 cup)"
      )
      assert after.prepared_ingredient?
      assert in_composite.prepared_ingredient?

      untouched = amount(Rational(1), unit("cup"), "1 cup", starting_index: 0)
      ParsedIngredient.new(name: [], size: nil, amount: [untouched], preparation: nil, comment: nil,
        purpose: nil, foundation_foods: [], sentence: "1 cup")
      refute untouched.prepared_ingredient?
    end

    def test_token_dataclasses
      features = TokenFeatures.new(stem: "cup", shape: "xxx", is_punc: false, is_dimension: true, ends_with_inch_symbol: false)
      refute features.punc?
      assert features.dimension?
      refute features.ends_with_inch_symbol?
      token = Token.new(index: 0, text: "cup", feat_text: "cup", pos_tag: "NN", segment: 0, paren_depth: 0, features:)
      assert_equal token, Token.new(index: 0, text: "cup", feat_text: "cup", pos_tag: "NN", segment: 0, paren_depth: 0,
        features: features.dup)
      labelled = LabelledToken.new(index: 0, text: "cup", pos_tag: "NN", label: "UNIT", score: 1, plural: false)
      assert_equal labelled, LabelledToken.new(index: 0, text: "cup", pos_tag: "NN", label: "UNIT", score: 1.0, plural: false)
      refute labelled.plural?
      labelled.label = "NAME"
      assert_equal "NAME", labelled.label
    end

    def test_inspect_mirrors_python_repr
      am = amount(Rational(1200), unit("gram"), "1200 grams")
      assert_equal "IngredientAmount(quantity=Fraction(1200, 1), quantity_max=Fraction(1200, 1), " \
        "unit=Unit(\"gram\"), text='1200 grams', confidence=0, starting_index=0, unit_system='metric', " \
        "APPROXIMATE=False, SINGULAR=False, RANGE=False, MULTIPLIER=False, PREPARED_INGREDIENT=False)", am.inspect
      assert_equal "IngredientText(text=\"it's\", confidence=0.5, starting_index=1)",
        IngredientText.new(text: "it's", confidence: 0.5, starting_index: 1).inspect
    end

    def test_unit_system_constants
      assert_equal %w[metric us_customary imperial australian japanese other none], UnitSystem::ALL
      assert_equal "metric", UnitSystem::METRIC
    end
  end
end
