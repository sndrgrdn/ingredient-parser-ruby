# frozen_string_literal: true

require "test_helper"

class TestUnits < Minitest::Test
  Units = IngredientParser::Units

  def registry = Units.registry

  def test_unit_to_s_matches_pint
    assert_equal "cup", registry.unit("cups").to_s
    assert_equal "fluid_ounce", registry.unit("floz").to_s
    assert_equal "gram / milliliter", registry.unit("g/ml").to_s
    assert_equal "count / pound", registry.unit("count per pound").to_s
    assert_equal "ounce * pound", registry.unit("lb oz").to_s
    assert_equal "microgram", registry.unit("mug").to_s
    assert_equal "dimensionless", registry.unit("1/2").to_s
  end

  def test_pretty_format
    assert_equal "kilogram/meter³", registry.unit("kg/m^3").format("P")
    assert_equal "fluid_ounce", registry.unit("fluid_ounce").format("P")
  end

  def test_errors
    assert_raises(Units::UndefinedUnitError) { registry.unit("pinchy") }
    assert_raises(Units::DefinitionSyntaxError) { registry.unit("g/") }
    assert_raises(Units::DefinitionSyntaxError) { registry.unit("/") }
    assert_raises(Units::DefinitionSyntaxError) { registry.unit("+") }
    assert_raises(Units::DefinitionSyntaxError) { registry.unit("oz.") }
    assert_raises(Units::TokenError) { registry.unit("(cup") }
    assert_raises(Units::OffsetUnitCalculusError) { registry.unit("celsius g") }
    assert_raises(Units::DimensionalityError) { registry.unit("cup + g") }
    assert_operator Units::UndefinedUnitError, :<, Units::Error
    assert_operator Units::Error, :<, IngredientParser::Error
  end

  def test_unit_equality_follows_pint
    cup = registry.unit("cup")
    assert_equal registry.unit("cp"), cup
    assert_equal "speed_of_light", registry.unit("c").to_s
    assert cup == Units::Quantity.new(1, cup)
    refute Units::Quantity.new(1, cup) == cup
    refute cup == Units::Quantity.new(2, cup)
    assert cup == "cup"
    assert cup == "cups"
    refute cup == "pinch"
    assert cup.eql?(registry.unit("cups"))
    assert_equal cup.hash, registry.unit("cups").hash
  end

  def test_quantity_arithmetic_keeps_fractions
    pound = registry.unit("lb")
    ounce = registry.unit("oz")
    total = Rational(1) * pound + Rational(1) * ounce
    assert_equal Rational(17, 16), total.magnitude
    assert_equal pound, total.units
    assert_equal Rational(15, 16), (Rational(1) * pound - Rational(1) * ounce).magnitude
  end

  def test_conversion_coerces_factor_through_its_repr
    converted = Units::Quantity.new(Rational(3, 2), registry.unit("cup")).to("ml")
    assert_equal Rational(35488235474999991, 100000000000000), converted.magnitude
    assert_equal registry.unit("milliliter"), converted.units
  end

  def test_density_context_converts_volume_to_mass_as_float
    density = registry.parse_expression("kg/m^3") * 1000
    assert_equal 1000.0, density.magnitude
    converted = registry.context("density", p: density) { (Rational(2) * registry.unit("cup")).to("g") }
    assert_equal 473.17647299999993, converted.magnitude
    assert_raises(Units::DimensionalityError) { (Rational(2) * registry.unit("cup")).to("g") }
  end

  def test_offset_units_convert
    converted = Units::Quantity.new(Rational(212), registry.unit("fahrenheit")).to("celsius")
    assert_equal Rational(250000000000000043, 2500000000000000), converted.magnitude
    assert_raises(Units::OffsetUnitCalculusError) { Rational(212) * registry.unit("fahrenheit") }
    assert_equal registry.unit("celsius"), (Rational(1) * registry.unit("celsius")).units
  end

  def test_registry_is_shared_and_thread_safe
    units = 8.times.map { Thread.new { Units.registry.unit("kilocup").to_s } }.map(&:value)
    assert_equal ["kilocup"], units.uniq
    assert_same Units.registry, Units.registry
  end
end
