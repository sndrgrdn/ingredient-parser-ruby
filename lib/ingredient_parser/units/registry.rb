# frozen_string_literal: true

module IngredientParser
  module Units
    # Port of the parts of pint.UnitRegistry that ingredient-parser uses:
    # expression parsing (UREG(expr)), unit lookup with prefixes and plurals,
    # conversion factors, offset units and the density context from
    # pint_extensions.txt.
    class Registry
      SUFFIXES = ["", "s"].freeze
      DENSITY_GRAPH = {
        UnitsContainer.new("[length]" => 3) => UnitsContainer.new("[mass]" => 1),
        UnitsContainer.new("[mass]" => 1) => UnitsContainer.new("[length]" => 3)
      }.freeze
      CONTEXT_KEY = :ingredient_parser_units_context
      private_constant :SUFFIXES, :DENSITY_GRAPH, :CONTEXT_KEY

      # Python int(text), falling back to float(text), as pint evaluates
      # NUMBER tokens.
      def self.eval_number(text)
        digits = text.delete("_")
        return Integer(digits, 10) if text.match?(/\A[0-9](_?[0-9])*\z/)

        normalized = digits.sub(/\A\./, "0.").sub(/\.(?=[eE]|\z)/, ".0")
        raise ArgumentError, "could not convert string to float: '#{text}'" unless normalized.match?(/\A[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?\z/)

        Float(normalized)
      end

      def initialize
        @mutex = Mutex.new
        @definitions = Definitions::UNITS.to_h { |name, data| [name, UnitDefinition.from_data(name, data)] }
        @keys = Definitions::UNIT_KEYS.dup
      end

      # UREG(expression): parse an expression of numbers and units.
      def parse_expression(input, **values)
        return Quantity.new(1, registry: self) if input.empty?

        input = ParserHelper.string_preprocessor(apply_preprocessors(input))
        define_op = ->(token) { eval_token(token, values) }
        implicit_mul = lambda do |left, right|
          next left * right if left.is_a?(Quantity)
          next Quantity.new(left, right, registry: self) if right.is_a?(Quantity)

          left * right
        end
        bin_op = EvalTree::BINARY_OPERATORS.merge("" => implicit_mul)
        result = EvalTree.build(Tokenizer.tokenize(input)).evaluate(define_op, bin_op)
        result.is_a?(Quantity) ? result : Quantity.new(result, registry: self)
      end

      alias_method :call, :parse_expression

      # UREG(expression).units
      def unit(input) = parse_expression(input).units

      def parse_units(input, as_delta: true) = Unit.new(parse_units_as_container(input, as_delta:), registry: self)

      def parse_units_as_container(input, as_delta: true)
        input = apply_preprocessors(input)
        return UnitsContainer.new if input.empty?

        helper = ParserHelper.from_string(input.strip)
        raise ArgumentError, "Unit expression cannot have a scaling factor." unless helper.scale == 1

        many = helper.entries.size > 1
        helper.entries.reduce(UnitsContainer.new) do |result, (name, value)|
          canonical = get_name(name)
          next result if canonical.empty?

          if as_delta && (many || value != 1)
            definition = definition(canonical)
            canonical = "delta_#{canonical}" unless definition.multiplicative? || definition.logarithmic?
          end
          result.add(canonical, value)
        end
      end

      def apply_preprocessors(input)
        input.tr("×", "*").gsub("‰", " permille ").gsub("%", " percent ")
      end

      def definition(name) = @definitions.fetch(get_name(name))

      def get_name(name_or_alias)
        return "" if name_or_alias == "dimensionless"

        known = @keys[name_or_alias]
        return known if known

        candidates = parse_unit_name(name_or_alias)
        raise UndefinedUnitError, "'#{name_or_alias}' is not defined in the unit registry" if candidates.empty?

        prefix, unit_name = candidates.first
        IngredientParser.logger&.debug { "Parsing #{name_or_alias} yield multiple results. Options are: #{candidates.inspect}" } if candidates.size > 1
        return unit_name if prefix.empty?

        base = @definitions.fetch(unit_name)
        raise OffsetUnitCalculusError, "Prefixing a unit requires multiplying the unit." unless base.multiplicative?

        register_prefixed(prefix, unit_name)
      end

      def parse_unit_name(unit_name)
        candidates = []
        SUFFIXES.each do |suffix|
          Definitions::PREFIXES.each do |prefix, (prefix_name, _scale)|
            next unless unit_name.start_with?(prefix) && unit_name.end_with?(suffix)

            name = unit_name[prefix.length..]
            unless suffix.empty?
              name = name[0...-suffix.length]
              next if name.length == 1
            end
            canonical = @keys[name]
            candidate = [prefix_name, canonical]
            candidates << candidate if canonical && !candidates.include?(candidate)
          end
        end
        candidates.reject { |prefix, name| prefix.empty? && candidates.any? { |p, n| !p.empty? && p + n == name } }
      end

      def dimensionality(units)
        return UnitsContainer.new if units.empty?

        accumulator = Hash.new(0)
        dimensionality_recurse(units, 1, accumulator)
        accumulator.delete("[]")
        UnitsContainer.new(accumulator.transform_values { |value| clean_exponent(value) }.reject { |_key, value| value.zero? })
      end

      # pint's _get_root_units: the factor to the base units and the base units.
      def root_units(units)
        return [1, UnitsContainer.new] if units.empty?

        accumulators = Hash.new(0)
        numerator = ScaleTerms.new
        denominator = ScaleTerms.new
        root_units_recurse(units, 1, accumulators, numerator, denominator)

        until numerator.keys.none? { |key| denominator.include?(key) }
          numerator.each do |n_factor, n_exponent|
            next unless denominator.include?(n_factor)
            next unless n_exponent >= denominator[n_factor]

            numerator[n_factor] -= denominator[n_factor]
            denominator.delete(n_factor)
          end
          denominator.each do |d_factor, d_exponent|
            next unless numerator.include?(d_factor)
            next unless d_exponent >= numerator[d_factor]

            denominator[d_factor] -= numerator[d_factor]
            numerator.delete(d_factor)
          end
        end

        factor = 1
        numerator.each do |n_factor, n_exponent|
          next if n_exponent == 0

          factor = n_factor.is_a?(Array) ? Float::NAN : factor * Arithmetic.pow(n_factor, n_exponent)
        end
        denominator.each do |d_factor, d_exponent|
          next if d_exponent == 0

          factor = d_factor.is_a?(Array) ? Float::NAN : factor * Arithmetic.pow(d_factor, -d_exponent)
        end

        [factor, UnitsContainer.new(accumulators.reject { |_key, value| value.zero? })]
      end

      def conversion_factor(src, dst)
        src_dim = dimensionality(src)
        dst_dim = dimensionality(dst)
        raise dimensionality_error(src, dst, src_dim, dst_dim) unless src_dim == dst_dim

        root_units(src / dst).first
      end

      # Convert a magnitude between units, applying the active context.
      def convert(value, src, dst)
        return value if src == dst

        context = active_context
        if context
          path = shortest_path(dimensionality(src), dimensionality(dst))
          if path && path.size > 1
            quantity = Quantity.new(value, src, registry: self)
            path.each_cons(2) { |from, _to| quantity = transform_density(from, quantity, context.fetch(:p)) }
            value = quantity.magnitude
            src = quantity.units_container
          end
        end
        convert_non_multiplicative(value, src, dst)
      end

      # pint's `with UREG.context("density", p=density)`. The only context is
      # the density context from pint_extensions.txt.
      def context(name, p: 1)
        raise KeyError, "'#{name}' is not defined as a context" unless name == "density"

        previous = Thread.current[CONTEXT_KEY]
        Thread.current[CONTEXT_KEY] = {p:}
        yield
      ensure
        Thread.current[CONTEXT_KEY] = previous if name == "density"
      end

      private

      def active_context = Thread.current[CONTEXT_KEY]

      def eval_token(token, values)
        return self.class.eval_number(token.string) if token.type == :number

        text = token.string
        return Quantity.new(1, registry: self) if text == "dimensionless"
        return Float::INFINITY if %w[inf infinity].include?(text.downcase)
        return Float::NAN if text.downcase == "nan"
        return Quantity.new(values[text.to_sym], registry: self) if values.key?(text.to_sym)

        Quantity.new(1, UnitsContainer.new(get_name(text) => 1), registry: self)
      end

      def register_prefixed(prefix, unit_name)
        name = prefix + unit_name
        @mutex.synchronize do
          unless @definitions.key?(name)
            scale = Definitions::PREFIXES.fetch(prefix).last
            @definitions[name] = UnitDefinition.new(name, kind: :scale, scale:, reference: UnitsContainer.new(unit_name => 1))
            @keys[name] = name
          end
        end
        name
      end

      def dimensionality_recurse(reference, exponent, accumulator)
        reference.each do |key, value|
          exp2 = exponent * value
          if key.start_with?("[") && key.end_with?("]")
            accumulator[key] += exp2
          else
            name = get_name(key)
            next if name.empty?

            definition = @definitions.fetch(name)
            dimensionality_recurse(definition.reference, exp2, accumulator) if definition.reference
          end
        end
      end

      def root_units_recurse(reference, exponent, accumulators, numerator, denominator)
        reference.each do |key, value|
          exp2 = exponent * value
          key = get_name(key)
          next if key.empty?

          definition = @definitions.fetch(key)
          if definition.base?
            accumulators[key] += exp2
          else
            scale_key = (definition.scale.is_a?(Float) && definition.scale.nan?) ? [key, "nan"] : definition.scale
            if exp2.negative?
              denominator[scale_key] = denominator.fetch(scale_key, 0) - exp2
            else
              numerator[scale_key] = numerator.fetch(scale_key, 0) + exp2
            end
            root_units_recurse(definition.reference, exp2, accumulators, numerator, denominator) if definition.reference
          end
        end
      end

      def clean_exponent(value)
        return value unless value.is_a?(Float) && value.finite?

        nearby = limit_denominator(Rational(value), 1000)
        ((value - nearby.to_f).abs <= 1e-9) ? nearby.to_f : value
      end

      # Python's Fraction.limit_denominator.
      def limit_denominator(fraction, max_denominator)
        return fraction if fraction.denominator <= max_denominator

        p0, q0, p1, q1 = 0, 1, 1, 0
        n = fraction.numerator
        d = fraction.denominator
        loop do
          a = n / d
          q2 = q0 + a * q1
          break if q2 > max_denominator

          p0, q0, p1, q1 = p1, q1, p0 + a * p1, q2
          n, d = d, n - a * d
        end
        k = (max_denominator - q0) / q1
        bound1 = Rational(p0 + k * p1, q0 + k * q1)
        bound2 = Rational(p1, q1)
        ((bound2 - fraction).abs <= (bound1 - fraction).abs) ? bound2 : bound1
      end

      def shortest_path(start, finish)
        return [start] if start == finish

        queue = [[start, [start]]]
        visited = []
        until queue.empty?
          node, path = queue.shift
          visited << node
          neighbour = DENSITY_GRAPH[node]
          next if neighbour.nil? || visited.include?(neighbour)
          return path + [neighbour] if neighbour == finish

          queue << [neighbour, path + [neighbour]]
        end
        nil
      end

      def transform_density(from, quantity, density)
        density = Quantity.new(density, registry: self)
        (from == UnitsContainer.new("[length]" => 3)) ? quantity * density : quantity / density
      end

      def convert_non_multiplicative(value, src, dst)
        src_offset = offset_unit(src, src, dst, "source")
        dst_offset = offset_unit(dst, src, dst, "destination")
        return convert_plain(value, src, dst) unless src_offset || dst_offset

        src_dim = dimensionality(src)
        dst_dim = dimensionality(dst)
        raise dimensionality_error(src, dst, src_dim, dst_dim) unless src_dim == dst_dim

        if src_offset
          raise dimensionality_error(src, dst) if dst.keys.any? { |name| name.start_with?("delta_") }

          value = @definitions.fetch(src_offset).to_reference(value)
          src = reference_of_offset_unit(src_offset, src.remove([src_offset]))
        end
        if dst_offset
          raise dimensionality_error(src, dst) if src.keys.any? { |name| name.start_with?("delta_") }

          dst = reference_of_offset_unit(dst_offset, dst.remove([dst_offset]))
        end
        value = convert_plain(value, src, dst)
        value = @definitions.fetch(dst_offset).from_reference(value) if dst_offset
        value
      end

      def offset_unit(units, src, dst, side)
        non_multiplicative = units.select { |name, _exponent| !definition(name).multiplicative? }
        return nil if non_multiplicative.empty?

        message = if non_multiplicative.size > 1
          "more than one offset unit."
        elsif non_multiplicative.first.last != 1
          "offset units in higher order."
        elsif units.size > 1
          "offset unit used in multiplicative context."
        end
        raise dimensionality_error(src, dst, extra: " - In #{side} units, #{message}") if message

        non_multiplicative.first.first
      end

      def reference_of_offset_unit(name, all_units)
        definition = @definitions.fetch(name)
        if definition.logarithmic?
          definition.reference.each { |unit, exponent| all_units = all_units.add(unit, exponent) }
          return all_units
        end
        return definition.reference unless definition.multiplicative?

        all_units
      end

      def convert_plain(value, src, dst)
        factor = conversion_factor(src, dst)
        Arithmetic.operate(value, :*, Arithmetic.coerce_scalar(value, factor))
      end

      def dimensionality_error(src, dst, src_dim = nil, dst_dim = nil, extra: "")
        message = if src_dim && dst_dim
          "Cannot convert from '#{Formatter.format_unit(src)}' (#{Formatter.format_unit(src_dim)}) " \
          "to '#{Formatter.format_unit(dst)}' (#{Formatter.format_unit(dst_dim)})"
        else
          "Cannot convert from '#{Formatter.format_unit(src)}' to '#{Formatter.format_unit(dst)}'"
        end
        DimensionalityError.new(message + extra)
      end

      # A dict keyed by conversion scales with Python's key equality, where
      # 1 and 1.0 are the same key and insertion order is kept.
      class ScaleTerms
        def initialize
          @entries = []
        end

        def include?(key) = !find(key).nil?

        def [](key) = find(key)&.last

        def fetch(key, default) = include?(key) ? self[key] : default

        def []=(key, value)
          entry = find(key)
          entry ? entry[1] = value : @entries << [key, value]
        end

        def delete(key) = @entries.reject! { |entry| same_key?(entry.first, key) }

        def keys = @entries.map(&:first)

        def each
          @entries.dup.each do |key, _value|
            entry = find(key)
            yield entry.first, entry.last if entry
          end
        end

        private

        def find(key) = @entries.find { |entry| same_key?(entry.first, key) }

        def same_key?(left, right) = left.equal?(right) || left == right
      end
      private_constant :ScaleTerms
    end
  end
end
