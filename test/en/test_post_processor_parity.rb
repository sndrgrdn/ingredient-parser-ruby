# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

module IngredientParser
  # Feeds the LabelledTokens Python passed to PostProcessor into En::PostProcessor
  # under each option set of script/fixtures/postprocess_fixture.py and compares
  # the parse result (canonical form of docs/parity.md), the tokens left behind
  # and the consumed indices. POSTPROCESS_FIXTURE=path runs another dump, such
  # as the full differential written by `postprocess_fixture.py all`.
  class TestParserValidationMessages < Minitest::Test
    def test_empty_sentence
      error = assert_raises(ArgumentError) { IngredientParser.parse_ingredient("") }
      assert_equal "Cannot parse an empty string.", error.message
      assert_raises(ArgumentError) { IngredientParser.inspect_parser(nil) }
    end

    def test_custom_units_must_be_a_hash
      error = assert_raises(TypeError) { IngredientParser.parse_ingredient("1 apple", custom_units: ["a"]) }
      assert_equal "Custom units should be a dict not a list.", error.message
      error = assert_raises(TypeError) { IngredientParser.inspect_parser("1 apple", custom_units: "g") }
      assert_equal "Custom units should be a dict not a str.", error.message
    end

    def test_unsupported_options
      error = assert_raises(ArgumentError) { IngredientParser.inspect_parser("1 apple", lang: "fr") }
      assert_equal 'Unsupported language "fr"', error.message
      error = assert_raises(ArgumentError) do
        IngredientParser.parse_multiple_ingredients(["1 apple"], volumetric_units_system: "uk")
      end
      assert_equal 'Unsupported volumetric_units_system "uk"', error.message
    end
  end

  class TestPostProcessorParity < Minitest::Test
    FIXTURE = ENV.fetch("POSTPROCESS_FIXTURE", File.expand_path("../fixtures/postprocess/sentences.jsonl.gz", __dir__))

    CONFIGS = {
      "default" => {},
      "string_units" => {string_units: true},
      "no_separate_names" => {separate_names: false},
      "keep_stop_words" => {discard_isolated_stop_words: false},
      "imperial" => {volumetric_units_system: "imperial"},
      "metric" => {volumetric_units_system: "metric"},
      "australian" => {volumetric_units_system: "australian"},
      "japanese" => {volumetric_units_system: "japanese"}
    }.freeze

    def test_matches_python_postprocessor
      counts = Hash.new { |hash, key| hash[key] = [0, 0] }
      failures = []
      Zlib::GzipReader.open(FIXTURE) do |gz|
        gz.each_line do |line|
          record = JSON.parse(line, allow_nan: true)
          assert_equal CONFIGS.keys, record["results"].keys
          CONFIGS.each do |name, options|
            diffs = compare(record, record["results"][name], options)
            counts[name][0] += 1 if diffs.empty?
            counts[name][1] += 1
            failures << "#{record["source"]} #{record["id"]} #{name}: #{record["sentence"]}\n  #{diffs.first(3).join("\n  ")}" unless diffs.empty?
          end
        end
      end

      warn counts.map { |name, (ok, total)| "#{name}: #{ok}/#{total}" }.join(", ") if ENV["POSTPROCESS_FIXTURE"]
      assert_empty failures, failures.first(20).join("\n")
    end

    def test_fixture_covers_option_sets
      records = Zlib::GzipReader.open(FIXTURE) { |gz| gz.each_line.count }
      assert_operator records, :>=, 1000
    end

    private

    def compare(record, expected, options)
      tokens = record["tokens"].map do |index, text, pos_tag, label, score, plural|
        LabelledToken.new(index:, text:, pos_tag:, label:, score:, plural:)
      end
      processor = En::PostProcessor.new(record["sentence"], tokens, record.fetch("custom_units", {}), **options)
      actual = begin
        canonical_parsed(processor.parsed)
      rescue => e
        {"error" => {"class" => e.class.name, "message" => e.message}}
      end

      diffs = []
      diff(expected["parsed"], actual, "$", diffs)
      diff(expected["tokens_after"], processor.tokens.map { |t| token_row(t) }, "$tokens", diffs)
      diff(expected["consumed"], processor.consumed, "$consumed", diffs)
      diffs
    end

    def token_row(t) = [t.index, t.text, t.pos_tag, t.label, t.score, t.plural?]

    def diff(expected, actual, path, out)
      if expected.is_a?(Hash) && actual.is_a?(Hash)
        (expected.keys | actual.keys).each { |key| diff(expected[key], actual[key], "#{path}.#{key}", out) }
      elsif expected.is_a?(Array) && actual.is_a?(Array) && expected.size == actual.size
        expected.zip(actual).each_with_index { |(e, a), i| diff(e, a, "#{path}[#{i}]", out) }
      elsif !(expected.instance_of?(actual.class) && expected.eql?(actual))
        out << "#{path}: expected #{expected.inspect}, got #{actual.inspect}"
      end
    end

    def canonical_parsed(parsed)
      {
        "name" => parsed.name.map { |n| canonical_text(n) },
        "size" => canonical_text(parsed.size),
        "amount" => parsed.amount.map { |a| canonical_amount(a) },
        "preparation" => canonical_text(parsed.preparation),
        "comment" => canonical_text(parsed.comment),
        "purpose" => canonical_text(parsed.purpose),
        "foundation_foods" => parsed.foundation_foods,
        "sentence" => parsed.sentence
      }
    end

    def canonical_text(text)
      return nil if text.nil?

      {"text" => text.text, "confidence" => text.confidence, "starting_index" => text.starting_index}
    end

    def canonical_amount(amount)
      if amount.respond_to?(:amounts)
        return {
          "type" => "CompositeIngredientAmount",
          "amounts" => amount.amounts.map { |a| canonical_amount(a) },
          "join" => amount.join,
          "subtractive" => amount.subtractive,
          "text" => amount.text,
          "confidence" => amount.confidence,
          "starting_index" => amount.starting_index,
          "unit_system" => amount.unit_system.to_s
        }
      end

      {
        "type" => "IngredientAmount",
        "quantity" => canonical_value(amount.quantity),
        "quantity_type" => value_type(amount.quantity),
        "quantity_max" => canonical_value(amount.quantity_max),
        "quantity_max_type" => value_type(amount.quantity_max),
        "unit" => amount.unit.to_s,
        "unit_type" => value_type(amount.unit),
        "text" => amount.text,
        "confidence" => amount.confidence,
        "starting_index" => amount.starting_index,
        "unit_system" => amount.unit_system.to_s,
        "APPROXIMATE" => amount.approximate?,
        "SINGULAR" => amount.singular?,
        "RANGE" => amount.range?,
        "MULTIPLIER" => amount.multiplier?,
        "PREPARED_INGREDIENT" => amount.prepared_ingredient?
      }
    end

    def canonical_value(value)
      value.is_a?(Rational) ? "#{value.numerator}/#{value.denominator}" : value
    end

    def value_type(value)
      case value
      when Rational then "Fraction"
      when Units::Unit then "Unit"
      when String then "str"
      else "ruby:#{value.class}"
      end
    end
  end
end
