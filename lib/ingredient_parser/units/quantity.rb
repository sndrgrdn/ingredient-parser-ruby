# frozen_string_literal: true

module IngredientParser
  module Units
    # A magnitude with units, the counterpart of pint.Quantity. Arithmetic
    # follows pint: offset units cannot be multiplied, and adding converts the
    # right operand to the units of the left one.
    class Quantity
      attr_reader :magnitude, :registry

      def initialize(magnitude, units = nil, registry: nil)
        if magnitude.is_a?(Quantity) && units.nil?
          @registry = registry || magnitude.registry
          @magnitude = magnitude.magnitude
          @units = magnitude.units_container
        else
          @registry = registry || ((units.is_a?(Unit) || units.is_a?(Quantity)) ? units.registry : Units.registry)
          @units = case units
          when nil then UnitsContainer.new
          when UnitsContainer then units
          when Unit, Quantity then units.units_container
          when String then @registry.parse_units_as_container(units)
          else raise TypeError, "units must be of type str, Unit or UnitsContainer; not #{units.class}."
          end
          @magnitude = magnitude.is_a?(Quantity) ? magnitude.to(@units).magnitude : magnitude
        end
        freeze
      end

      alias_method :m, :magnitude

      def units = Unit.new(@units, registry: @registry)

      def units_container = @units

      def dimensionality = @registry.dimensionality(@units)

      def dimensionless? = dimensionality.empty?

      def to(other = nil)
        target = target_container(other)
        self.class.new(@registry.convert(@magnitude, @units, target), target, registry: @registry)
      end

      def to_root_units
        _, root = @registry.root_units(@units)
        to(root)
      end

      def to_s
        unit_text = Formatter.format_unit(@units)
        "#{Arithmetic.py_repr(@magnitude)} #{unit_text}"
      end

      def inspect = "Quantity(#{Common.py_repr(@magnitude)}, \"#{Formatter.format_unit(@units)}\")"

      def ==(other)
        unless other.is_a?(Quantity)
          return false if other.nil? || !other.is_a?(Numeric)

          if Arithmetic.zero_or_nan?(other)
            raise OffsetUnitCalculusError, offset_message(@units) unless multiplicative?

            return @magnitude == other
          end
          return @registry.convert(@magnitude, @units, UnitsContainer.new) == other if dimensionless?

          return false
        end

        return dimensionality == other.dimensionality if @magnitude == 0 && other.magnitude == 0
        return @magnitude == other.magnitude if @units == other.units_container

        begin
          @registry.convert(@magnitude, @units, other.units_container) == other.magnitude
        rescue DimensionalityError
          false
        end
      end

      def -@ = self.class.new(-@magnitude, @units, registry: @registry)

      def +(other) = add_sub(other, :+)

      def -(other) = add_sub(other, :-)

      def *(other) = mul_div(other, :*)

      def /(other) = mul_div(other, :/)

      def **(other)
        raise TypeError, "unsupported operand type(s) for ** or pow()" unless other.is_a?(Numeric) || other.is_a?(Quantity)
        return self if other == 1
        return self.class.new(Arithmetic.pow(@magnitude, 0), UnitsContainer.new, registry: @registry) if other == 0
        raise OffsetUnitCalculusError, offset_message(@units) unless multiplicative?

        exponent = other
        if other.is_a?(Quantity)
          raise not_dimensionless_error(other.units_container) unless other.dimensionless?

          exponent = other.to_root_units.magnitude
        end
        self.class.new(Arithmetic.pow(@magnitude, exponent), @units**exponent, registry: @registry)
      end

      def floordiv(other)
        magnitude = if other.is_a?(Quantity)
          Arithmetic.floordiv(@magnitude, other.to(@units).magnitude)
        elsif dimensionless?
          Arithmetic.floordiv(to(UnitsContainer.new).magnitude, other)
        else
          raise not_dimensionless_error(@units)
        end
        self.class.new(magnitude, UnitsContainer.new, registry: @registry)
      end

      def rfloordiv(number)
        raise not_dimensionless_error(@units) unless dimensionless?

        self.class.new(Arithmetic.floordiv(number, to(UnitsContainer.new).magnitude), UnitsContainer.new, registry: @registry)
      end

      def %(other)
        other = self.class.new(other, UnitsContainer.new, registry: @registry) unless other.is_a?(Quantity)
        self.class.new(Arithmetic.mod(@magnitude, other.to(@units).magnitude), @units, registry: @registry)
      end

      def rmod(number)
        raise not_dimensionless_error(@units) unless dimensionless?

        self.class.new(Arithmetic.mod(number, to(UnitsContainer.new).magnitude), UnitsContainer.new, registry: @registry)
      end

      def coerce(number) = [Reflected.new(number), self]

      def non_multiplicative_units
        @units.keys.reject { |name| @registry.definition(name).multiplicative? }
      end

      def multiplicative? = non_multiplicative_units.empty?

      def rtruediv(number)
        offset_units = non_multiplicative_units
        raise OffsetUnitCalculusError, offset_message(@units) unless ok_for_muldiv?(offset_units.size)

        self.class.new(Arithmetic.truediv(number, @magnitude), @units**-1, registry: @registry)
      end

      def rpow(number)
        raise not_dimensionless_error(@units) unless dimensionless?

        Arithmetic.pow(number, to_root_units.magnitude)
      end

      private

      def target_container(other)
        case other
        when nil then UnitsContainer.new
        when UnitsContainer then other
        when Unit, Quantity then other.units_container
        when String then @registry.parse_units_as_container(@registry.apply_preprocessors(other))
        when Hash then UnitsContainer.new(other)
        else raise TypeError, "cannot convert #{other.class} to units"
        end
      end

      # pint refuses to multiply or divide by a quantity with an offset unit
      # unless autoconvert_offset_to_baseunit is set, which it is not.
      def ok_for_muldiv?(offset_count) = offset_count.zero?

      def mul_div(other, operator)
        offset_count = non_multiplicative_units.size
        unless other.is_a?(Quantity) || other.is_a?(Unit)
          raise TypeError, "unsupported operand type(s) for #{operator}: 'Quantity' and '#{other.class}'" unless other.is_a?(Numeric)
          raise OffsetUnitCalculusError, offset_message(@units, "") unless ok_for_muldiv?(offset_count)

          return self.class.new(Arithmetic.operate(@magnitude, operator, other), @units, registry: @registry)
        end

        other = Quantity.new(1, other) if other.is_a?(Unit)
        raise OffsetUnitCalculusError, offset_message(@units, other.units_container) unless ok_for_muldiv?(offset_count)
        raise OffsetUnitCalculusError, offset_message(@units, other.units_container) unless ok_for_muldiv?(other.non_multiplicative_units.size)

        units = (operator == :*) ? @units * other.units_container : @units / other.units_container
        self.class.new(Arithmetic.operate(@magnitude, operator, other.magnitude), units, registry: @registry)
      end

      def add_sub(other, operator)
        unless other.is_a?(Quantity)
          raise TypeError, "unsupported operand type(s) for #{operator}: 'Quantity' and '#{other.class}'" unless other.is_a?(Numeric)

          if Arithmetic.zero_or_nan?(other)
            return self.class.new(Arithmetic.operate(@magnitude, operator, other), @units, registry: @registry)
          elsif dimensionless?
            converted = to(UnitsContainer.new)
            return self.class.new(Arithmetic.operate(converted.magnitude, operator, other), converted.units_container, registry: @registry)
          end
          raise not_dimensionless_error(@units)
        end

        unless dimensionality == other.dimensionality
          raise DimensionalityError,
            "Cannot convert from '#{Formatter.format_unit(@units)}' (#{Formatter.format_unit(dimensionality)}) " \
            "to '#{Formatter.format_unit(other.units_container)}' (#{Formatter.format_unit(other.dimensionality)})"
        end
        raise OffsetUnitCalculusError, offset_message(@units, other.units_container) unless multiplicative? && other.multiplicative?

        if @units == other.units_container
          self.class.new(Arithmetic.operate(@magnitude, operator, other.magnitude), @units, registry: @registry)
        elsif delta_units?(@units) && !delta_units?(other.units_container)
          magnitude = Arithmetic.operate(@registry.convert(@magnitude, @units, other.units_container), operator, other.magnitude)
          self.class.new(magnitude, other.units_container, registry: @registry)
        else
          magnitude = Arithmetic.operate(@magnitude, operator, other.to(@units).magnitude)
          self.class.new(magnitude, @units, registry: @registry)
        end
      end

      def not_dimensionless_error(units)
        DimensionalityError.new("Cannot convert from '#{Formatter.format_unit(units)}' to 'dimensionless'")
      end

      def delta_units?(units) = units.keys.any? { |name| name.start_with?("delta_") }

      def offset_message(*units)
        names = units.map { |unit| unit.is_a?(UnitsContainer) ? Formatter.format_unit(unit) : unit.to_s }
        "Ambiguous operation with offset unit (#{names.join(", ")})."
      end

      # The left operand of a reflected operation, number OP quantity.
      class Reflected
        def initialize(number)
          @number = number
        end

        def *(other) = other * @number

        def /(other) = other.rtruediv(@number)

        def +(other) = other + @number

        def -(other) = -(other - @number)

        def **(other) = other.rpow(@number)
      end
      private_constant :Reflected
    end
  end
end
