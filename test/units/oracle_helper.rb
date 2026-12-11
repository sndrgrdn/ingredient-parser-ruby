# frozen_string_literal: true

require "json"
require "zlib"

module OracleHelper
  FIXTURES = File.expand_path("fixtures", __dir__)

  module_function

  def load(name)
    JSON.parse(Zlib::GzipReader.open(File.join(FIXTURES, name), &:read))
  end

  def magnitude(encoded)
    kind, value = encoded.split(":", 2)
    case kind
    when "F"
      numerator, denominator = value.split("/")
      Rational(Integer(numerator), Integer(denominator))
    when "i" then Integer(value)
    when "f" then python_float(value)
    end
  end

  def encode(value)
    case value
    when Rational then "F:#{value.numerator}/#{value.denominator}"
    when Integer then "i:#{value}"
    when Float then "f:#{IngredientParser::Units::Arithmetic.float_repr(value)}"
    else "?#{value.class}"
    end
  end

  def python_float(text)
    {"nan" => Float::NAN, "inf" => Float::INFINITY, "-inf" => -Float::INFINITY}.fetch(text) { Float(text) }
  end

  def float_from_bits(bits)
    [bits].pack("Q").unpack1("d")
  end

  def outcome
    yield
  rescue IngredientParser::Units::Error, ArgumentError, ZeroDivisionError, TypeError => e
    "!#{e.class.name.split("::").last}"
  end
end
