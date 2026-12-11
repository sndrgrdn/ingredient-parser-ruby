# frozen_string_literal: true

module IngredientParser
  module Units
    # Python's numeric semantics for int, float and Fraction magnitudes, where
    # Ruby's Integer and Rational operators differ.
    module Arithmetic
      module_function

      # left OP right with Python's rules for mixing Fraction and float: the
      # Fraction is first converted to the nearest float.
      def operate(left, operator, right)
        if left.is_a?(Rational) && right.is_a?(Float)
          left = py_float(left)
        elsif left.is_a?(Float) && right.is_a?(Rational)
          right = py_float(right)
        end
        (operator == :/) ? truediv(left, right) : left.public_send(operator, right)
      end

      def truediv(left, right)
        raise ZeroDivisionError, "division by zero" if right.is_a?(Numeric) && right.zero?
        return py_float(Rational(left, right)) if left.is_a?(Integer) && right.is_a?(Integer)

        left / right
      end

      # Python's float(x): Rational converts to the correctly rounded nearest
      # float, which Rational#to_f does not guarantee for large terms.
      def py_float(value)
        return value.to_f unless value.is_a?(Rational)
        return value.to_f if value.numerator.abs < 2**53 && value.denominator < 2**53

        numerator = value.numerator.abs
        denominator = value.denominator
        shift = 55 - (numerator.bit_length - denominator.bit_length)
        shift.positive? ? (numerator <<= shift) : (denominator <<= -shift)
        quotient, remainder = numerator.divmod(denominator)
        extra = quotient.bit_length - 53
        low = quotient & ((1 << extra) - 1)
        quotient >>= extra
        half = 1 << (extra - 1)
        quotient += 1 if low > half || (low == half && (!remainder.zero? || quotient.odd?))
        Math.ldexp(value.negative? ? -quotient : quotient, extra - shift)
      end

      def floordiv(left, right)
        return left.floordiv(right) if left.is_a?(Quantity)
        return right.rfloordiv(left) if right.is_a?(Quantity)
        return left / right if left.is_a?(ParserHelper)
        raise TypeError, "unsupported operand type(s) for //" unless left.is_a?(Numeric) && right.is_a?(Numeric)
        raise ZeroDivisionError, "division by zero" if right.zero?

        quotient = (left / right.to_r).floor
        (left.is_a?(Float) || right.is_a?(Float)) ? quotient.to_f : quotient
      end

      def mod(left, right)
        return left % right if left.is_a?(Quantity)
        return right.rmod(left) if right.is_a?(Quantity)
        raise TypeError, "unsupported operand type(s) for %" unless left.is_a?(Numeric) && right.is_a?(Numeric)
        raise ZeroDivisionError, "division by zero" if right.zero?

        left % right
      end

      def pow(base, exponent)
        if base.is_a?(Integer) && exponent.is_a?(Integer) && exponent.negative?
          raise ZeroDivisionError, "zero to a negative power" if base.zero?

          return base.to_f**exponent
        end

        base**exponent
      end

      # pint's coerce_scalar: a Fraction magnitude turns a scale into
      # Fraction(str(scale)), the shortest decimal repr of the float.
      def coerce_scalar(value, scalar)
        return scalar unless value.is_a?(Rational) && !scalar.is_a?(Rational)
        return Rational(scalar) if scalar.is_a?(Integer)
        raise ArgumentError, "Invalid literal for Fraction: #{py_repr(scalar).inspect}" unless scalar.finite?

        Rational(scalar.to_s)
      end

      def zero_or_nan?(value)
        return false unless value.is_a?(Numeric)

        value.zero? || (value.is_a?(Float) && value.nan?)
      end

      def py_repr(value)
        case value
        when Float then float_repr(value)
        when Rational then (value.denominator == 1) ? value.numerator.to_s : "#{value.numerator}/#{value.denominator}"
        else value.to_s
        end
      end

      # Python's repr(float): shortest round-trip digits, in exponent form when
      # the decimal exponent is below -4 or above 15.
      def float_repr(value)
        return "nan" if value.nan?
        return (value.positive? ? "inf" : "-inf") if value.infinite?

        sign = (value.negative? || (value.zero? && (1.0 / value).negative?)) ? "-" : ""
        mantissa, exponent = value.abs.to_s.split("e")
        integer, fraction = mantissa.split(".")
        digits = (integer + fraction).sub(/\A0+/, "")
        decimal_point = integer.sub(/\A0+/, "").length + exponent.to_i
        decimal_point -= fraction[/\A0*/].length if integer == "0"
        digits = digits.sub(/0+\z/, "")
        return "#{sign}0.0" if digits.empty?

        if decimal_point > 16 || decimal_point < -3
          mantissa = (digits.length > 1) ? "#{digits[0]}.#{digits[1..]}" : digits
          "#{sign}#{mantissa}e#{format("%+03d", decimal_point - 1)}"
        elsif decimal_point <= 0
          "#{sign}0.#{"0" * -decimal_point}#{digits}"
        elsif decimal_point >= digits.length
          "#{sign}#{digits}#{"0" * (decimal_point - digits.length)}.0"
        else
          "#{sign}#{digits[0...decimal_point]}.#{digits[decimal_point..]}"
        end
      end
    end
  end
end
