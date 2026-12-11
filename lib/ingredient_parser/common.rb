# frozen_string_literal: true

require "rbconfig"

module IngredientParser
  # Port of ingredient_parser/_common.py.
  module Common
    SUPPORTED_LANGUAGES = ["en"].freeze

    # The characters Python's str.isspace, str.strip and re's \s treat as whitespace.
    PY_WHITESPACE = "\t\n\v\f\r\x1c-\x1f \u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000"

    RANGE_PATTERN = /\A[\p{Nd}\#$.]+[#{PY_WHITESPACE}]*-[\p{Nd}\#$.]+\n?\z/

    FLOAT_CANDIDATE_PREFIXES = Set["-", "."].freeze

    INTERMEDIATE_FRACTION_PATTERN = /(\p{Nd}*)(\#\p{Nd}+\$\p{Nd}+)/
    INTERMEDIATE_FRACTION_FULL_PATTERN = /\A#{INTERMEDIATE_FRACTION_PATTERN}\z/

    INTERMEDIATE_FRAC_TO_UNICODE = {
      "#1$8" => "\u215b", "#3$8" => "\u215c", "#5$8" => "\u215d", "#7$8" => "\u215e",
      "#1$6" => "\u2159", "#5$6" => "\u215a",
      "#1$5" => "\u2155", "#2$5" => "\u2156", "#3$5" => "\u2157", "#4$5" => "\u2158",
      "#1$4" => "\u00bc", "#3$4" => "\u00be",
      "#1$3" => "\u2153", "#2$3" => "\u2154",
      "#1$2" => "\u00bd"
    }.freeze

    TEXT_FRAC_TO_UNICODE = INTERMEDIATE_FRAC_TO_UNICODE.transform_keys { |key| key.delete("#").tr("$", "/") }.freeze

    DIGIT_PART = "[0-9](?:_?[0-9])*"
    PY_FLOAT_PATTERN = /\A[+-]?(?:(?:(?:#{DIGIT_PART}(?:\.(?:#{DIGIT_PART})?)?|\.#{DIGIT_PART})(?:[eE][+-]?#{DIGIT_PART})?)|inf|infinity|nan)\z/i
    private_constant :DIGIT_PART, :PY_FLOAT_PATTERN, :INTERMEDIATE_FRACTION_FULL_PATTERN

    module_function

    # Advance iterator n steps, or to the end when n is nil.
    def consume(iterator, n)
      if n.nil?
        loop { iterator.next }
      else
        n.times { iterator.next }
      end
    rescue StopIteration
      nil
    end

    def group_consecutive_idx(idx)
      idx.each_with_index.chunk { |value, index| index - value }.map { |_key, group| group.map(&:first) }
    end

    def incremental_sublists(sequence, reverse: false)
      sequence = sequence.reverse if reverse
      Array.new(sequence.size) { |i| sequence[0..i] }
    end

    def show_model_card(lang: "en")
      raise ArgumentError, "Unsupported language \"#{lang}\"" unless SUPPORTED_LANGUAGES.include?(lang)

      path = File.expand_path("#{lang}/data/ModelCard.#{lang}.md", __dir__)
      raise Errno::ENOENT, "Could not find Model Card at #{path}" unless File.exist?(path)

      case RbConfig::CONFIG["host_os"]
      when /darwin/ then system("open", path)
      when /mswin|mingw|cygwin/ then system("cmd", "/c", "start", "", path)
      else system("xdg-open", path)
      end
    end

    def float?(value)
      return false if value.empty? || value == "nan" || value.end_with?("inf")
      return false unless value[0].match?(/\p{Nd}/) || FLOAT_CANDIDATE_PREFIXES.include?(value[0])

      PY_FLOAT_PATTERN.match?(py_strip(ascii_digits(value)))
    end

    def range?(value)
      RANGE_PATTERN.match?(value)
    end

    def intermediate_fraction_to_unicode(token)
      replaced = token.gsub(INTERMEDIATE_FRACTION_PATTERN) do
        integer = Regexp.last_match(1)
        fraction = Regexp.last_match(2)
        integer + INTERMEDIATE_FRAC_TO_UNICODE.fetch(fraction) { fraction.tr("#", " ").tr("$", "/") }
      end
      py_strip(replaced)
    end

    def fraction?(value)
      INTERMEDIATE_FRACTION_FULL_PATTERN.match?(value)
    end

    def fraction_obj_to_str(frac)
      raise NoMethodError, "'#{py_type_name(frac)}' object has no attribute 'denominator'" unless frac.is_a?(Integer) || frac.is_a?(Rational)

      frac = frac.to_r
      frac = py_round(frac, 12) unless TEXT_FRAC_TO_UNICODE.key?(fraction_str(frac))
      return fraction_str(frac) if frac.denominator == 1

      integer = frac.truncate
      fraction = frac - integer
      if TEXT_FRAC_TO_UNICODE.key?(fraction_str(fraction))
        integer_text = integer.zero? ? "" : integer.to_s
        integer_text + TEXT_FRAC_TO_UNICODE.fetch(fraction_str(fraction))
      else
        format("%g", Units::Arithmetic.py_float(frac))
      end
    end

    # Python's round(number, ndigits): Rational and Integer round exactly,
    # Float rounds its exact binary value half to even, as CPython does.
    def py_round(number, ndigits)
      case number
      when Integer then number.round(ndigits, half: :even)
      when Rational then number.round(ndigits, half: :even)
      when Float
        return number unless number.finite?

        rounded = Units::Arithmetic.py_float(Rational(number).round(ndigits, half: :even))
        (rounded.zero? && (number.negative? || (1.0 / number).negative?)) ? -0.0 : rounded
      else raise TypeError, "type #{number.class} doesn't define __round__ method"
      end
    end

    # Python's statistics.mean: the exact mean, rounded once to a float.
    def py_mean(values)
      raise ArgumentError, "mean requires at least one data point" if values.empty?

      total = values.sum { |value| value.is_a?(Float) ? Rational(value) : value }
      mean = Rational(total, values.size)
      values.any?(Float) ? Units::Arithmetic.py_float(mean) : mean
    end

    # Python's str.split() with no arguments.
    def py_split(text)
      text.split(/[#{PY_WHITESPACE}]+/o).reject(&:empty?)
    end

    # Python's repr() for the values held by the dataclasses.
    def py_repr(value)
      case value
      when String then py_string_repr(value)
      when nil then "None"
      when true then "True"
      when false then "False"
      when Rational then "Fraction(#{value.numerator}, #{value.denominator})"
      when Float then Units::Arithmetic.float_repr(value)
      when Array then "[#{value.map { |item| py_repr(item) }.join(", ")}]"
      else value.inspect
      end
    end

    def dataclass_repr(class_name, **fields)
      "#{class_name}(#{fields.map { |key, value| "#{key}=#{py_repr(value)}" }.join(", ")})"
    end

    # Python's str(Fraction): "3/2", or "2" for a whole number.
    def fraction_str(frac)
      (frac.denominator == 1) ? frac.numerator.to_s : "#{frac.numerator}/#{frac.denominator}"
    end

    def py_strip(text)
      text.gsub(/\A[#{PY_WHITESPACE}]+|[#{PY_WHITESPACE}]+\z/o, "")
    end

    # Python's str.lower(): Ruby's downcase plus the final-sigma rule.
    def py_lower(text)
      return text.downcase unless text.include?("Σ")

      chars = text.chars
      chars.each_with_index.map { |c, i| (c == "Σ" && final_sigma?(chars, i)) ? "ς" : c.downcase }.join
    end

    def final_sigma?(chars, index)
      j = index - 1
      j -= 1 while j >= 0 && chars[j].match?(/\p{Case_Ignorable}/)
      return false unless j >= 0 && chars[j].match?(/\p{Cased}/)

      j = index + 1
      j += 1 while j < chars.length && chars[j].match?(/\p{Case_Ignorable}/)
      j == chars.length || !chars[j].match?(/\p{Cased}/)
    end
    private_class_method :final_sigma?

    def py_type_name(value)
      case value
      when Rational then "Fraction"
      when Integer then "int"
      when Float then "float"
      when String then "str"
      when nil then "NoneType"
      when true, false then "bool"
      when Array then "list"
      when Hash then "dict"
      when Set then "set"
      when Units::Unit then "Unit"
      when Units::Quantity then "Quantity"
      else value.class.name.split("::").last
      end
    end

    def py_string_repr(text)
      quote = (text.include?("'") && !text.include?('"')) ? '"' : "'"
      escaped = text.gsub(/[\\\n\r\t\x00-\x1f\x7f]|#{quote}/) do |char|
        case char
        when "\\" then "\\\\"
        when "\n" then "\\n"
        when "\r" then "\\r"
        when "\t" then "\\t"
        when quote then "\\#{quote}"
        else format("\\x%02x", char.ord)
        end
      end
      "#{quote}#{escaped}#{quote}"
    end
    private_class_method :py_string_repr

    def ascii_digits(text)
      text.gsub(/\p{Nd}/) do |digit|
        codepoint = digit.ord
        offset = 0
        offset += 1 while (codepoint - offset - 1).positive? && (codepoint - offset - 1).chr(Encoding::UTF_8).match?(/\p{Nd}/)
        (offset % 10).to_s
      end
    end
  end
end
