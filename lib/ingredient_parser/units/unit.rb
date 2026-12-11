# frozen_string_literal: true

module IngredientParser
  module Units
    # A unit or product of units, the counterpart of pint.Unit.
    class Unit
      attr_reader :units_container, :registry

      def initialize(units, registry: Units.registry)
        @registry = registry
        @units_container = case units
        when UnitsContainer then units
        when Unit, Quantity then units.units_container
        when String then registry.parse_units_as_container(units)
        else raise TypeError, "units must be of type str, Unit or UnitsContainer; not #{units.class}."
        end
        freeze
      end

      def dimensionality = @registry.dimensionality(@units_container)

      def dimensionless? = dimensionality.empty?

      def to_s = Formatter.format_unit(@units_container)

      def format(spec) = Formatter.format_unit(@units_container, spec)

      def inspect = "Unit(\"#{self}\")"

      def ==(other)
        case other
        when String
          return true if to_s == other

          begin
            other = Unit.new(other, registry: @registry)
          rescue
            return false
          end
          @units_container == other.units_container
        when Unit then @units_container == other.units_container
        when Quantity then other == Quantity.new(1, self)
        when Numeric then Quantity.new(1, self) == other
        else false
        end
      end

      def eql?(other) = other.is_a?(Unit) && @units_container == other.units_container

      def hash = @units_container.hash

      def *(other)
        case other
        when Unit then Unit.new(@units_container * other.units_container, registry: @registry)
        when Quantity then Quantity.new(1, self) * other
        when Numeric
          return Quantity.new(other, self) if other == 1

          Quantity.new(1, self) * other
        else raise TypeError, "unsupported operand type(s) for *: 'Unit' and '#{other.class}'"
        end
      end

      def /(other)
        case other
        when Unit then Unit.new(@units_container / other.units_container, registry: @registry)
        else Arithmetic.truediv(Quantity.new(1, self), other)
        end
      end

      def **(other)
        raise TypeError, "Cannot power PlainUnit by #{other.class}" unless other.is_a?(Numeric)

        Unit.new(@units_container**other, registry: @registry)
      end

      def coerce(number) = [Reflected.new(number), self]

      # The left operand of a reflected operation, number OP unit.
      class Reflected
        def initialize(number)
          @number = number
        end

        def *(other) = other * @number

        def /(other) = Quantity.new(@number, other.units_container**-1)
      end
      private_constant :Reflected
    end
  end
end
