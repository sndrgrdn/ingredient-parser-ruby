# frozen_string_literal: true

module IngredientParser
  module En
    module Regex
      WORD_CLASS = '\p{L}\p{N}_'
      SPACE_CLASS = '[:space:]\x1c-\x1f'
      DIGIT_CLASS = '\p{Nd}'
      WORD_BOUNDARY = "(?:(?<=[#{WORD_CLASS}])(?![#{WORD_CLASS}])|(?<![#{WORD_CLASS}])(?=[#{WORD_CLASS}]))"
      CASE_VARIANTS = {"i" => "İı", "k" => "\u212A", "s" => "ſ"}.freeze
      private_constant :WORD_CLASS, :SPACE_CLASS, :DIGIT_CLASS, :WORD_BOUNDARY, :CASE_VARIANTS

      # Compiles a Python 3 `re` str pattern into a Regexp that matches the same
      # strings: Unicode-aware \w \d \s \b, Python ^ $ \Z, and IGNORECASE by
      # Python's per-character case equivalence rather than Onigmo case folding.
      def self.compile(source, ignorecase: false, verbose: false)
        Regexp.new(translate(source, ignorecase:, verbose:))
      end

      def self.translate(source, ignorecase:, verbose:)
        out = +""
        chars = source.chars
        i = 0
        while i < chars.size
          char = chars[i]
          if char == "\\"
            out << translate_escape(chars[i + 1], in_class: false)
            i += 2
          elsif char == "["
            i = translate_class(chars, i + 1, out, ignorecase)
          elsif verbose && char.match?(/\s/)
            i += 1
          elsif verbose && char == "#"
            i += 1 while i < chars.size && chars[i] != "\n"
          else
            out << case char
            when "^" then '\A'
            when "$" then '(?=\n?\z)'
            else
              variants = ignorecase ? case_variants(char) : char
              (variants.size > 1) ? "[#{variants}]" : char
            end
            i += 1
          end
        end
        out
      end
      private_class_method :translate

      def self.translate_class(chars, i, out, ignorecase)
        body = +""
        negated = chars[i] == "^"
        i += 1 if negated
        literals = []
        first = true
        while first || chars[i] != "]"
          raise ArgumentError, "unterminated character class" if i >= chars.size

          first = false
          if chars[i] == "\\"
            body << translate_escape(chars[i + 1], in_class: true)
            i += 2
          elsif chars[i + 1] == "-" && chars[i + 2] && chars[i + 2] != "]"
            body << "#{class_literal(chars[i])}-#{class_literal(chars[i + 2])}"
            literals.concat((chars[i]..chars[i + 2]).to_a)
            i += 3
          else
            body << class_literal(chars[i])
            literals << chars[i]
            i += 1
          end
        end
        if ignorecase
          raise ArgumentError, "negated class with ignorecase" if negated

          written = Regexp.new("[#{body}]")
          extra = literals.flat_map { |c| case_variants(c).chars }.uniq.reject { |c| written.match?(c) }
          body << extra.map { |c| class_literal(c) }.join
        end
        out << "[#{"^" if negated}#{body}]"
        i + 1
      end
      private_class_method :translate_class

      def self.translate_escape(char, in_class:)
        case char
        when "d" then in_class ? DIGIT_CLASS : "[#{DIGIT_CLASS}]"
        when "w" then in_class ? WORD_CLASS : "[#{WORD_CLASS}]"
        when "s" then in_class ? SPACE_CLASS : "[#{SPACE_CLASS}]"
        when "S" then "[^#{SPACE_CLASS}]"
        when "b" then WORD_BOUNDARY
        when "A" then '\A'
        when "Z", "z" then '\z'
        when /\A[1-9]\z/ then "\\#{char}"
        when /\A[a-zA-Z0-9]\z/, nil
          raise ArgumentError, "unsupported escape \\#{char}"
        else
          in_class ? class_literal(char) : Regexp.escape(char)
        end
      end
      private_class_method :translate_escape

      def self.class_literal(char)
        "[]\\^-&".include?(char) ? "\\#{char}" : Regexp.escape(char)
      end
      private_class_method :class_literal

      def self.case_variants(char)
        return char unless char.match?(/\A[a-zA-Z]\z/)

        char.downcase + char.upcase + CASE_VARIANTS.fetch(char.downcase, "")
      end
      private_class_method :case_variants

      units_list = Constants::FLATTENED_UNITS_LIST | ["x"] | Constants::LENGTH_UNITS
      # Python sorts a set by length only, so ties follow hash order; ties never
      # change which span matches, so ties are ordered by string here.
      sorted_units = units_list.sort_by { |unit| [-unit.length, unit] }.join("|")
      string_numbers = Constants::STRING_NUMBERS.keys.sort.join("|")

      FRACTION_PARTS_PATTERN = compile('(\d*\s*\d/\d+)')
      QUANTITY_UNITS_PATTERN = compile("(\\d)\\-?(#{sorted_units})(?![a-wyzA-WYZ])")
      UNITS_QUANTITY_PATTERN = compile("(#{sorted_units})(\\d)")
      UNITS_HYPHEN_QUANTITY_PATTERN = compile("(#{sorted_units})\\-(\\d)")
      STRING_QUANTITY_HYPHEN_PATTERN = compile(
        "\\b(#{string_numbers})\\b\\-\\b(#{sorted_units})\\b", ignorecase: true
      )
      STRING_RANGE_PATTERN = compile(<<~'PATTERN', verbose: true)
        (0\.[0-9]+|[1-9][\d\.]*?|\d*\#\d+\$\d+)
        \s*
        (\-)?
        \s*
        (to|or)
        \s*
        (\-)*
        \s*
        (
        (0\.[0-9]+|[1-9][\d\.]*?|\d*\#\d+\$\d+)
        (\-)?
        )
      PATTERN
      FRACTION_SPLIT_AND_PATTERN = compile('((\d+)\sand\s(\d/\d+))')
      DUPE_UNIT_RANGES_PATTERN = compile(<<~'PATTERN', ignorecase: true, verbose: true)
        (
            ([\d\.]+|\d*\#\d+\$\d+)
            \s
            ([a-zA-Z]+)\b
            \s*
            (?:\-|to|or)
            \s*
            ([\d\.]+|\d*\#\d+\$\d+)
            \s
            ([a-zA-Z]+)
        )
      PATTERN
      QUANTITY_X_PATTERN = compile('([\d\.]+|\d*\#\d+\$\d+)\s[xX]\b\s*')
      EXPANDED_RANGE = compile('(\d)\s*\-\s*([\d\#])')
      currency_pattern = ["$", "£", "€", "¥", "₹"].map { |c| Regexp.escape(c) }.join("|")
      CURRENCY_PATTERN = compile("\\(\\s*(?:#{currency_pattern})\\s*[0-9.,]+\\**\\s*\\)")
      HYPHEN_SPLIT_NAME_PATTERN = compile(<<~'PATTERN', verbose: true)
        \b([a-zA-Z\']+\-)
        \s+
        or
        \s+
        \b[a-zA-Z\']+\-([a-zA-Z]+)\b
      PATTERN
      INCH_SIZE_PATTERN = compile('\d\"$')
      UNITS_WITH_TRAILING_PERIOD = compile('(?<=[\s\d])(tsps?|tbsps?|tbs|tb|lbs?|oz)\.', ignorecase: true)
      PLURAL_UNIT_PATTERN = compile('\w+')
      WORD_SHAPE_RUN_PATTERN = compile('(.)\1{3,}')
    end
  end
end
