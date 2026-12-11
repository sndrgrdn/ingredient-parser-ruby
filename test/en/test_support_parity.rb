# frozen_string_literal: true

require "test_helper"
require "digest"
require "json"
require "zlib"

# Differential tests against the Python library for En::Constants, En::Regex,
# En::Tokenize, En::Utils and En::GloVeModel. The fixture comes from
# test/fixtures/en_support/generate.py; most cases store SHA-256 digests of the
# Python results per chunk of inputs rather than the results themselves.
module TestSupportParity
  FIXTURE_PATH = File.expand_path("../fixtures/en_support/parity.json.gz", __dir__)

  def self.fixture
    @fixture ||= Zlib::GzipReader.open(FIXTURE_PATH, encoding: Encoding::UTF_8) { |gz| JSON.parse(gz.read) }
  end

  module Helpers
    En = IngredientParser::En

    PYTHON_ERRORS = {ArgumentError => "ValueError", ZeroDivisionError => "ZeroDivisionError"}.freeze

    def fixture = TestSupportParity.fixture

    def enc(value)
      case value
      when nil then "n"
      when true then "t"
      when false then "f"
      when String then "s#{value.length}:#{value}"
      when Integer then "i#{value};"
      when Rational then "r#{value.numerator}/#{value.denominator};"
      when Float then "d#{[value].pack("G").unpack1("H*")};"
      when Array then "[#{value.map { |v| enc(v) }.join}]"
      when Exception then "e#{PYTHON_ERRORS.fetch(value.class)};"
      else raise TypeError, value.class.name
      end
    end

    def finditer(regexp)
      ->(string) { string.to_enum(:scan, regexp).map { [$~.begin(0), $~.end(0), *$~.captures] } }
    end

    def assert_case(name, &fn)
      expected = fixture.fetch("cases").fetch(name)
      inputs = fixture.fetch(expected.fetch("pool"))
      chunk = fixture.fetch("chunk")
      inputs.each_slice(chunk).with_index do |slice, index|
        results = slice.map do |input|
          fn.call(input)
        rescue ArgumentError, ZeroDivisionError => e
          e
        end
        digest = Digest::SHA256.hexdigest(results.map { |r| enc(r) }.join)
        next if digest == expected.fetch("digests")[index]

        flunk "#{name}: chunk #{index} differs from Python. Ruby results:\n" +
          slice.zip(results).map { |input, result| "#{input.inspect} => #{result.inspect}" }.join("\n")
      end
    end

    def require_constants(*names)
      names.each { |name| IngredientParser.const_get(name) }
    rescue LoadError, NameError => e
      skip "#{names.join(", ")} not available yet: #{e.message}"
    end

    def regex_cases
      cases = {}
      En::Regex.constants.grep(/_PATTERN\z|\AEXPANDED_RANGE\z|\AUNITS_WITH_TRAILING_PERIOD\z/).each do |name|
        cases["Regex::#{name}"] = En::Regex.const_get(name)
      end
      %i[WHITESPACE_TOKENISER PUNCTUATION_TOKENISER FULL_STOP_TOKENISER TRAILING_FULL_STOP].each do |name|
        cases["Tokenize::#{name}"] = En::Tokenize.const_get(name)
      end
      En::Constants::STRING_NUMBERS_REGEXES.each do |word, (regexp, _)|
        cases["Constants::STRING_NUMBERS_REGEXES[#{word}]"] = regexp
      end
      En::Utils::UNIT_REPLACEMENTS.each_with_index do |(regexp, _), i|
        cases["Utils::UNIT_REPLACEMENTS[#{i}]"] = regexp
      end
      cases
    end
  end

  class TestRegexParity < Minitest::Test
    include Helpers

    def test_every_python_regex_is_ported
      assert_equal fixture.fetch("cases").keys.grep(/::/).map { |k| k.delete_suffix("@tokens") }.uniq.sort,
        regex_cases.keys.sort
    end

    def test_regexes_match_like_python_on_sentences
      regex_cases.each { |name, regexp| assert_case(name, &finditer(regexp)) }
    end

    def test_regexes_match_like_python_on_tokens
      regex_cases.each { |name, regexp| assert_case("#{name}@tokens", &finditer(regexp)) }
    end
  end

  class TestTokenizeParity < Minitest::Test
    include Helpers

    def test_tokenize
      require_constants(:Common)
      assert_case("Tokenize.tokenize") { |sentence| En::Tokenize.tokenize(sentence) }
    end

    def test_split_full_stops
      assert_case("Tokenize.split_full_stops") { |token| En::Tokenize.split_full_stops([token]) }
    end
  end

  class TestUtilsParity < Minitest::Test
    include Helpers

    def test_combine_quantities_split_by_and
      assert_case("Utils.combine_quantities_split_by_and") { |s| En::Utils.combine_quantities_split_by_and(s) }
    end

    def test_replace_string_range
      assert_case("Utils.replace_string_range") { |s| En::Utils.replace_string_range(s) }
    end

    def test_pluralise_units
      assert_case("Utils.pluralise_units") { |s| En::Utils.pluralise_units(s, {}) }
      assert_case("Utils.pluralise_units@tokens") { |s| En::Utils.pluralise_units(s, {}) }
      custom = {"blarg" => "blargs", "Pinch" => "Pinches", "cup" => "CUPS"}
      assert_case("Utils.pluralise_units[custom]@tokens") { |s| En::Utils.pluralise_units(s, custom) }
    end

    def test_numeric
      require_constants(:Common)
      assert_case("Utils.numeric?@tokens") { |token| En::Utils.numeric?(token) }
    end

    def test_to_frac
      require_constants(:Common)
      assert_case("Utils.to_frac@tokens") { |token| En::Utils.to_frac(token) }
    end

    def test_python_strip
      assert_case("Utils.python_strip@tokens") { |token| IngredientParser::Common.py_strip(token) }
    end

    def test_unit_synonym
      units = fixture.fetch("synonym_units")
      ruby_pairs = units.product(units).select { |a, b| En::Utils.unit_synonym?(a, b) }
      assert_equal fixture.fetch("synonym_pairs"), ruby_pairs
    end

    def test_round_half_even_matches_python_round
      fixture.fetch("round6").each do |input, expected|
        assert_equal Float(expected), IngredientParser::Common.py_round(Float(input), 6), input
      end
    end

    def test_convert_to_pint_unit
      require_constants(:Units)
      units = fixture.fetch("convert_to_pint_unit").fetch("units")
      fixture.fetch("convert_to_pint_unit").fetch("results").each do |system, rows|
        units.zip(rows).each do |unit, (kind, value)|
          actual =
            begin
              result = En::Utils.convert_to_pint_unit(unit, volumetric_units_system: system)
              result.is_a?(String) ? ["str", result] : ["unit", result.to_s]
            rescue ZeroDivisionError, IngredientParser::Units::TokenError => e
              ["error", e.class.name.split("::").last]
            end
          assert_equal [kind, value], actual, "convert_to_pint_unit(#{unit.inspect}, #{system})"
        end
      end
    end

    def test_ingredient_amount_factory
      require_constants(:Common, :IngredientAmount)
      fixture.fetch("ingredient_amount_factory").each do |call|
        kwargs = call.fetch("args")[1]
        result = begin
          amount = En::Utils.ingredient_amount_factory(
            kwargs.fetch("quantity"), kwargs.fetch("unit"), kwargs.fetch("text"),
            kwargs.fetch("confidence"), kwargs.fetch("starting_index"),
            approximate: kwargs.fetch("APPROXIMATE", false),
            singular: kwargs.fetch("SINGULAR", false),
            prepared_ingredient: kwargs.fetch("PREPARED_INGREDIENT", false),
            string_units: kwargs.fetch("string_units"),
            volumetric_units_system: kwargs.fetch("volumetric_units_system", "us_customary"),
            custom_units: call.fetch("custom_units")
          )
          [amount.quantity, amount.quantity_max, amount.unit, amount.text, amount.confidence,
            amount.starting_index, amount.approximate?, amount.singular?, amount.range?,
            amount.multiplier?, amount.prepared_ingredient?]
        rescue ArgumentError, ZeroDivisionError => e
          e
        end
        assert_equal call.fetch("expected"), enc(result), kwargs.inspect
      end
    end
  end

  class TestConstantsParity < Minitest::Test
    include Helpers

    def as_json(value)
      case value
      when Set then value.map { |v| as_json(v) }.sort
      when Hash then value.map { |k, v| [as_json(k), as_json(v)] }
      when Array then value.map { |v| as_json(v) }
      else value
      end
    end

    def test_constants_equal_python
      fixture.fetch("constants").each do |name, expected|
        assert_equal expected, as_json(En::Constants.const_get(name)), name
      end
    end

    def test_constants_are_frozen
      fixture.fetch("constants").each_key do |name|
        assert_predicate En::Constants.const_get(name), :frozen?, name
      end
    end
  end

  class TestGloVeModelParity < Minitest::Test
    include Helpers

    def test_vectors_and_binarized_vectors_equal_python
      expected = fixture.fetch("glove")
      model = En::Loaders.load_embeddings_model
      assert_equal expected.fetch("vocab_size"), model.size
      assert_equal expected.fetch("dimension"), model.dimension
      assert_equal "GloVeModel(vocab_size=#{model.size}, dimensions=#{model.dimension})", model.to_s

      vectors = Digest::SHA256.new
      model.index.each_key { |word| vectors << enc([word, model[word]]) }
      assert_equal expected.fetch("vectors_sha256"), vectors.hexdigest

      model.send(:binarize_vectors)
      binarized = Digest::SHA256.new
      model.index.each_key { |word| binarized << enc([word, model.binarized_vectors.fetch(word)]) }
      assert_equal expected.fetch("binarized_sha256"), binarized.hexdigest
    end

    def test_loader_returns_one_instance
      assert_same En::Loaders.load_embeddings_model, En::Loaders.load_embeddings_model
      assert_same En::Loaders.load_ingredient_tagdict, En::Loaders.load_ingredient_tagdict
    end
  end
end
