# frozen_string_literal: true

require "test_helper"
require_relative "oracle_helper"

# Differential tests of the Python numeric helpers against CPython 3.14.
# Regenerate the fixture with test/units/support/generate_common_oracle.py.
class TestCommonOracle < Minitest::Test
  Common = IngredientParser::Common
  Arithmetic = IngredientParser::Units::Arithmetic
  ORACLE = OracleHelper.load("common_oracle.json.gz")

  def test_float_repr_and_round_match_python
    mismatches = ORACLE.fetch("floats").filter_map do |bits, repr, rounded|
      value = OracleHelper.float_from_bits(bits)
      actual = [Arithmetic.float_repr(value), Arithmetic.float_repr(Common.py_round(value, 6))]
      [repr, rounded, actual] unless actual == [repr, rounded]
    end
    assert_empty mismatches.first(20), "#{mismatches.size} floats differ"
  end

  def test_fraction_to_float_and_str_match_python
    mismatches = ORACLE.fetch("fractions").filter_map do |numerator, denominator, float, text|
      fraction = Rational(Integer(numerator), Integer(denominator))
      actual = [Arithmetic.float_repr(Arithmetic.py_float(fraction)), Common.fraction_obj_to_str(fraction)]
      [fraction, [float, text], actual] unless actual == [float, text]
    end
    assert_empty mismatches.first(20), "#{mismatches.size} fractions differ"
  end

  def test_rounded_mean_matches_python
    mismatches = ORACLE.fetch("means").filter_map do |bits, expected|
      values = bits.map { |b| OracleHelper.float_from_bits(b) }
      actual = Arithmetic.float_repr(Common.py_round(Common.py_mean(values), 6))
      [values, expected, actual] unless actual == expected
    end
    assert_empty mismatches.first(20), "#{mismatches.size} means differ"
  end

  def test_string_checks_match_python
    mismatches = ORACLE.fetch("checks").filter_map do |text, *expected|
      actual = [Common.float?(text), Common.range?(text), Common.fraction?(text), Common.intermediate_fraction_to_unicode(text)]
      [text, expected, actual] unless actual == expected
    end
    assert_empty mismatches.first(20), "#{mismatches.size} strings differ"
  end

  def test_py_round_keeps_types
    assert_equal Rational(1, 2), Common.py_round(Rational(1, 2), 12)
    assert_equal 3, Common.py_round(3, 6)
    assert_equal(-0.0, Common.py_round(-1e-9, 6))
    assert Common.py_round(-1e-9, 6).to_s.start_with?("-")
  end

  def test_fraction_obj_to_str_rejects_floats_like_python
    assert_raises(NoMethodError) { Common.fraction_obj_to_str(2.5) }
  end
end
