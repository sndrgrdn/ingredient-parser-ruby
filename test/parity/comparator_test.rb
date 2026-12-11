# frozen_string_literal: true

require "test_helper"

load File.expand_path("../../script/parity", __dir__) unless defined?(Parity)

class ParityComparatorTest < Minitest::Test
  Fake = Parity::SelfCheck::Fake
  FakeUnit = Parity::SelfCheck::FakeUnit

  def paths(expected, actual)
    Parity::Compare.outcome_diff(expected, actual).map(&:first)
  end

  def test_equal_outcomes_have_no_diffs
    record = {"name" => [{"text" => "flour", "confidence" => 0.5, "starting_index" => 2}], "size" => nil}

    assert_empty paths(record, Marshal.load(Marshal.dump(record)))
  end

  def test_floats_compare_exactly
    assert_equal ["$.c"], paths({"c" => 0.999846}, {"c" => 0.999846.next_float})
    assert_equal ["$.c"], paths({"c" => 0.0}, {"c" => -0.0})
    assert_empty paths({"c" => Float::NAN}, {"c" => Float::NAN})
  end

  def test_integer_and_float_differ
    assert_equal ["$.i"], paths({"i" => 1}, {"i" => 1.0})
    assert_equal ["$.c"], paths({"c" => 1.0}, {"c" => 1})
  end

  def test_null_differs_from_missing_and_extra_keys_are_reported
    assert_equal ["$.size"], paths({"size" => nil}, {})
    assert_equal ["$.extra"], paths({}, {"extra" => nil})
    assert_equal ["$.size"], paths({"size" => nil}, {"size" => false})
  end

  def test_array_length_difference_is_one_diff
    assert_equal ["$.tokens"], paths({"tokens" => %w[a b]}, {"tokens" => %w[a]})
    assert_equal ["$.tokens[1]"], paths({"tokens" => %w[a b]}, {"tokens" => %w[a c]})
  end

  def test_error_against_result_is_one_root_diff
    error = {"error" => {"class" => "ValueError", "message" => "Cannot parse an empty string."}}

    assert_equal ["$"], paths(error, {"name" => []})
    assert_empty paths(error, Parity::Canonical.error(ArgumentError.new("Cannot parse an empty string.")))
  end

  def test_parsed_verdicts_accept_variants_and_explain_ff_confidence
    stage = Parity::Stage.new("parsed", "ff")
    primary = {"foundation_foods" => [{"confidence" => 0.642888}]}
    variant = {"foundation_foods" => [{"confidence" => 0.642887}]}
    record = {"parsed" => primary, "parsed_variants" => [variant]}

    assert_equal :matched, stage.judge(record, primary).first
    assert_equal :matched_variant, stage.judge(record, variant).first
    assert_equal :ff_confidence_only, stage.judge(record, {"foundation_foods" => [{"confidence" => 0.642889}]}).first
    assert_equal :differs, stage.judge(record, {"foundation_foods" => [{"confidence" => 0.64289}]}).first
  end

  def test_amount_converts_rational_unit_and_flags
    amount = Fake.new(
      quantity: Rational(3, 2), quantity_max: "dozen", unit: FakeUnit.new("cup"), text: "1½ cups",
      confidence: 0.9, starting_index: 0, unit_system: "us_customary", approximate?: true,
      singular?: false, range?: false, multiplier?: false, prepared_ingredient?: true
    )
    canonical = Parity::Canonical.amount(amount, Parity::SelfCheck::FAKE_UNIT)

    assert_equal "3/2", canonical["quantity"]
    assert_equal "Fraction", canonical["quantity_type"]
    assert_equal ["dozen", "str"], canonical.values_at("quantity_max", "quantity_max_type")
    assert_equal ["cup", "Unit"], canonical.values_at("unit", "unit_type")
    assert_equal [true, true], canonical.values_at("APPROXIMATE", "PREPARED_INGREDIENT")
  end

  def test_integer_quantity_is_flagged_not_fraction
    amount = Fake.new(
      quantity: 2, quantity_max: Rational(2), unit: "", text: "2", confidence: 0.9, starting_index: 0,
      unit_system: "none", approximate?: false, singular?: false, range?: false, multiplier?: false,
      prepared_ingredient?: false
    )
    canonical = Parity::Canonical.amount(amount, Parity::SelfCheck::FAKE_UNIT)

    assert_equal ["2", "ruby:Integer"], canonical.values_at("quantity", "quantity_type")
    assert_equal ["2/1", "Fraction"], canonical.values_at("quantity_max", "quantity_max_type")
    assert_equal ["", "str"], canonical.values_at("unit", "unit_type")
  end
end
