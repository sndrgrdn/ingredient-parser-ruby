# frozen_string_literal: true

require "test_helper"
require_relative "oracle_helper"

# Differential tests against pint 0.26.2 with ingredient-parser's extensions.
# Regenerate the fixture with test/units/support/generate_oracle.py.
class TestUnitsRegistryOracle < Minitest::Test
  Units = IngredientParser::Units
  ORACLE = OracleHelper.load("pint_oracle.json.gz")

  def registry = Units.registry

  def test_parse_expression_units_match_pint
    mismatches = ORACLE.fetch("expressions").filter_map do |input, expected|
      actual = OracleHelper.outcome { registry.unit(input).to_s }
      [input, expected, actual] unless actual == expected
    end
    assert_empty mismatches.first(20), "#{mismatches.size} of #{ORACLE.fetch("expressions").size} differ"
  end

  def test_conversions_match_pint
    densities = {
      "default" => -> { registry.parse_expression("kg/m^3") * 1000 },
      "half" => -> { registry.parse_expression("0.5 g/ml") },
      "fraction" => -> { Rational(9, 10) * registry.unit("g/ml") }
    }
    mismatches = []
    ORACLE.fetch("conversions").each do |row|
      quantity = OracleHelper.magnitude(row.fetch("value")) * registry.unit(row.fetch("unit"))
      plain = OracleHelper.outcome do
        converted = quantity.to(row.fetch("target"))
        [OracleHelper.encode(converted.magnitude), converted.units.to_s, converted.units.format("P")]
      end
      mismatches << [row, "plain", plain] unless plain == row.fetch("plain")
      densities.each do |name, density|
        actual = OracleHelper.outcome do
          converted = registry.context("density", p: density.call) { quantity.to(row.fetch("target")) }
          [OracleHelper.encode(converted.magnitude), converted.units.to_s]
        end
        mismatches << [row, name, actual] unless actual == row.fetch(name)
      end
    end
    assert_empty mismatches.first(20), "#{mismatches.size} conversions differ"
  end

  def test_sums_match_pint
    mismatches = []
    ORACLE.fetch("sums").each do |row|
      left = OracleHelper.magnitude(row.dig("left", 0)) * registry.unit(row.dig("left", 1))
      right = OracleHelper.magnitude(row.dig("right", 0)) * registry.unit(row.dig("right", 1))
      {"add" => :+, "sub" => :-}.each do |key, operator|
        actual = OracleHelper.outcome do
          result = left.public_send(operator, right)
          [OracleHelper.encode(result.magnitude), result.units.to_s]
        end
        mismatches << [row, key, actual] unless actual == row.fetch(key)
      end
    end
    assert_empty mismatches.first(20), "#{mismatches.size} sums differ"
  end
end
