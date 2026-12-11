# frozen_string_literal: true

module IngredientParser
  module En
    module Utils
      VOLUMETRIC_UNITS_W_ALTERNATIVES = {
        "cup" => {"imperial" => "imperial_cup", "japanese" => "jp_cup", "australian" => "metric_cup", "metric" => "metric_cup"},
        "floz" => {"imperial" => "imperial_fluid_ounce"},
        "fluid_ounce" => {"imperial" => "imperial_fluid_ounce"},
        "quart" => {"imperial" => "imperial_quart"},
        "pint" => {"imperial" => "imperial_pint", "australian" => "aus_pint"},
        "gallon" => {"imperial" => "imperial_gallon"},
        "tablespoon" => {
          "imperial" => "imperial_tablespoon",
          "japanese" => "metric_tablespoon",
          "australian" => "aus_tablespoon",
          "metric" => "metric_tablespoon"
        },
        "tbsp" => {
          "imperial" => "imperial_tablespoon",
          "japanese" => "metric_tablespoon",
          "australian" => "aus_tablespoon",
          "metric" => "metric_tablespoon"
        },
        "teaspoon" => {
          "imperial" => "imperial_teaspoon",
          "japanese" => "metric_teaspoon",
          "australian" => "metric_teaspoon",
          "metric" => "metric_teaspoon"
        },
        "tsp" => {
          "imperial" => "imperial_teaspoon",
          "japanese" => "metric_teaspoon",
          "australian" => "metric_teaspoon",
          "metric" => "metric_teaspoon"
        },
        "ounce" => {"imperial" => "imperial_ounce"},
        "oz" => {"imperial" => "imperial_ounce"},
        "pound" => {"imperial" => "imperial_pound"},
        "lb" => {"imperial" => "imperial_pound"}
      }.each_value(&:freeze).freeze

      MISINTERPRETED_UNITS = %w[
        pinch pinches bar bars link links shake shakes tin tins unit units fat
      ].freeze

      UNIT_REPLACEMENTS = [
        [Regex.compile('\b(fl oz)\b'), "floz"],
        [Regex.compile('\b(fluid oz)\b'), "fluid_ounce"],
        [Regex.compile('\b(fl ounce)\b'), "fluid_ounce"],
        [Regex.compile('\b(fluid ounce)\b'), "fluid_ounce"],
        [Regex.compile('\b(C)\b', ignorecase: true), "cup"],
        [Regex.compile('\b(qt)\b'), "quart"],
        [Regex.compile('\b(Cl)\b'), "centiliter"],
        [Regex.compile('\b(G)\b', ignorecase: true), "gram"],
        [Regex.compile('\b(Ml)\b'), "milliliter"],
        [Regex.compile('\b(Mm)\b'), "millimeter"],
        [Regex.compile('\b(Pt)\b'), "pint"],
        [Regex.compile('\b(Tb)\b', ignorecase: true), "tablespoon"],
        [Regex.compile('\b(T)\b'), "tablespoon"],
        [Regex.compile('\b(t)\b'), "teaspoon"],
        [Regex.compile('\b(Ts)\b'), "tablespoon"],
        [Regex.compile('\b(ts)\b'), "teaspoon"]
      ].each(&:freeze).freeze

      RATIONAL_FORMAT = Regex.compile(
        '\A\s*([-+]?)(?=\d|\.\d)(\d*|\d+(_\d+)*)' \
        '(?:(?:\s*/\s*(\d+(_\d+)*))?|(?:\.(\d*|\d+(_\d+)*))?(?:E([-+]?\d+(_\d+)*))?)\s*\Z',
        ignorecase: true
      )
      DIGIT = Regex.compile('\d')
      CONVERT_TO_PINT_UNIT_CACHE_SIZE = 512
      MUTEX = Mutex.new
      private_constant :RATIONAL_FORMAT, :DIGIT,
        :CONVERT_TO_PINT_UNIT_CACHE_SIZE, :MUTEX

      @convert_to_pint_unit_cache = {}

      module_function

      def stem(token) = Stemmer.stem(token)

      def get_pos_tagger
        MUTEX.synchronize do
          @pos_tagger ||= PerceptronTagger.new(extra_tagdict: Loaders.load_ingredient_tagdict)
        end
      end

      def pos_tag(tokens) = get_pos_tagger.tag(tokens)

      def numeric?(token)
        return false if token == "00"

        lower = token.downcase
        return true if Constants::STRING_NUMBERS.key?(lower) || lower == "dozen"

        token = token[0...-1] if token.end_with?("x")
        return true if Common.fraction?(token)
        return token.split("-", -1).all? { |part| numeric?(part) } if token.index("-", 1)

        Common.float?(token)
      end

      def pluralise_known_unit(s)
        s.gsub(Regex::PLURAL_UNIT_PATTERN) { |unit| Constants::UNITS_RINDEX.fetch(unit, unit) }
      end

      def pluralise_units(sentence, custom_units)
        sentence = pluralise_known_unit(sentence)
        sentence.gsub(Regex::PLURAL_UNIT_PATTERN) { |unit| custom_units.fetch(unit, unit) }
      end

      def convert_to_pint_unit(unit, volumetric_units_system: "us_customary")
        key = [unit, volumetric_units_system]
        cached = MUTEX.synchronize { @convert_to_pint_unit_cache.fetch(key, MUTEX) }
        return cached unless cached.equal?(MUTEX)

        result = uncached_convert_to_pint_unit(unit, volumetric_units_system)
        MUTEX.synchronize do
          @convert_to_pint_unit_cache.shift if @convert_to_pint_unit_cache.size >= CONVERT_TO_PINT_UNIT_CACHE_SIZE
          @convert_to_pint_unit_cache[key] = result
        end
      end

      def convert_to_pint_unit_cache_clear
        MUTEX.synchronize { @convert_to_pint_unit_cache.clear }
        nil
      end

      def unit_synonym?(unit1, unit2)
        units = Constants::FLATTENED_UNITS_LIST
        return false unless units.include?(unit1) && units.include?(unit2)

        unit1 = Constants::UNITS.fetch(unit1, unit1)
        unit2 = Constants::UNITS.fetch(unit2, unit2)
        Constants::UNIT_SYNONYMS.any? { |synonyms| synonyms.include?(unit1) && synonyms.include?(unit2) }
      end

      def combine_quantities_split_by_and(text)
        text.scan(Regex::FRACTION_SPLIT_AND_PATTERN).each do |whole, integer, fraction|
          replacement = "#{integer}##{fraction.tr("/", "$")}"
          text = text.gsub(whole) { replacement }
        end
        text
      end

      def replace_string_range(text) = text.gsub(Regex::STRING_RANGE_PATTERN, '\1-\5')

      def to_frac(token)
        if Common.fraction?(token)
          fraction_parts = token.split("#").reject(&:empty?).map { |part| part.tr("$", "/") }
          return fraction_parts.sum(Rational(0)) { |part| fraction_from_string(part) }
        end

        fraction_from_string(token)
      end

      def ingredient_amount_factory(
        quantity, unit, text, confidence, starting_index,
        approximate: false, singular: false, prepared_ingredient: false, string_units: false,
        volumetric_units_system: "us_customary", custom_units: nil
      )
        custom_units = {} if custom_units.nil?

        range = false
        multiplier = false

        if quantity.end_with?("x")
          multiplier = true
          quantity = quantity.delete_suffix("x")
        end

        if Common.range?(quantity)
          range_parts = quantity.split("-", -1).map { |part| to_frac(part) }
          amount_quantity = range_parts.min
          quantity_max = range_parts.max
          range = true
        elsif Common.float?(quantity) || Common.fraction?(quantity)
          amount_quantity = to_frac(quantity)
          quantity_max = amount_quantity
        else
          amount_quantity = quantity
          quantity_max = amount_quantity
        end

        amount_unit = unit
        amount_unit = convert_to_pint_unit(amount_unit, volumetric_units_system:) unless string_units

        if (amount_quantity != 1 && amount_quantity != "" && !range) ||
            (quantity_max != 1 && quantity_max != "" && range)
          text = pluralise_units(text, custom_units)
          amount_unit = pluralise_units(amount_unit, custom_units) if amount_unit.is_a?(String)
        end

        text = Common.intermediate_fraction_to_unicode(Common.py_strip(text))
        text = text.gsub("- ", "-")

        IngredientAmount.new(
          quantity: amount_quantity,
          quantity_max:,
          unit: amount_unit,
          text:,
          confidence: Common.py_round(confidence, 6),
          starting_index:,
          approximate:,
          singular:,
          range:,
          multiplier:,
          prepared_ingredient:
        )
      end

      def uncached_convert_to_pint_unit(unit, volumetric_units_system)
        return unit if unit.include?("-")
        return unit if unit.include?('"') || unit.include?("'")

        original_unit = unit
        return original_unit if MISINTERPRETED_UNITS.include?(unit.downcase)

        UNIT_REPLACEMENTS.each { |regex, replacement| unit = unit.gsub(regex, replacement) }
        unit = unit.downcase
        if volumetric_units_system != "us_customary" && VOLUMETRIC_UNITS_W_ALTERNATIVES.key?(unit)
          alt = VOLUMETRIC_UNITS_W_ALTERNATIVES[unit][volumetric_units_system]
          unit = alt if alt
        end
        return original_unit if unit == ""

        begin
          Units.registry.unit(unit)
        rescue Units::UndefinedUnitError, Units::DefinitionSyntaxError
          original_unit
        end
      end

      # Python's Fraction(str): Unicode digits, underscores between digits,
      # surrounding Unicode white space and an exponent are all accepted.
      def fraction_from_string(string)
        match = RATIONAL_FORMAT.match(string)
        raise ArgumentError, "Invalid literal for Fraction: #{string.inspect}" if match.nil?

        sign, num, denom, decimal, exp = match.values_at(1, 2, 4, 6, 8)
        numerator = python_int(num.empty? ? "0" : num)
        denominator = 1
        if denom
          denominator = python_int(denom)
        else
          if decimal && !decimal.empty?
            decimal = decimal.delete("_")
            scale = 10**decimal.length
            numerator = numerator * scale + python_int(decimal)
            denominator *= scale
          end
          if exp
            exp = python_int(exp)
            if exp >= 0
              numerator *= 10**exp
            else
              denominator *= 10**-exp
            end
          end
        end
        numerator = -numerator if sign == "-"
        Rational(numerator, denominator)
      end

      def python_int(string)
        negative = string.start_with?("-")
        digits = string.delete_prefix("-").delete_prefix("+").delete("_")
        value = digits.each_char.reduce(0) { |acc, char| acc * 10 + decimal_digit_value(char) }
        negative ? -value : value
      end

      # Unicode lays out every decimal digit set as a contiguous 0..9 run, and
      # adjacent sets follow each other directly, so the value is the offset
      # from the start of the contiguous \p{Nd} run modulo 10.
      def decimal_digit_value(char)
        codepoint = char.ord
        start = codepoint
        start -= 1 while start.positive? && DIGIT.match?((start - 1).chr(Encoding::UTF_8))
        (codepoint - start) % 10
      end

      private_class_method :uncached_convert_to_pint_unit, :fraction_from_string, :python_int,
        :decimal_digit_value
    end
  end
end
