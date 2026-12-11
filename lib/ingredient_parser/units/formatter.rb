# frozen_string_literal: true

module IngredientParser
  module Units
    # pint's default ("D") and pretty ("P") unit formats, with units sorted by
    # name as pint's default sort function does.
    module Formatter
      PRETTY_EXPONENTS = "⁰¹²³⁴⁵⁶⁷⁸⁹"
      private_constant :PRETTY_EXPONENTS

      module_function

      def format_unit(container, spec = "")
        entries = container.to_a
        entries = [["dimensionless", 1]] if entries.empty?
        denominator, numerator = entries.partition { |_name, exponent| exponent.negative? }
        numerator = numerator.sort_by(&:first)
        denominator = denominator.sort_by(&:first)

        if spec == "P"
          join(numerator, denominator, product: "⋅", division: "%s/%s", power: ->(name, exp) { name + pretty_exponent(exp) })
        else
          join(numerator, denominator, product: " * ", division: "%s / %s", power: ->(name, exp) { "#{name} ** #{format_number(exp)}" })
        end
      end

      def join(numerator, denominator, product:, division:, power:)
        pos_terms = numerator.map { |name, exp| (exp == 1) ? name : power.call(name, exp.abs) }
        neg_terms = denominator.map { |name, exp| (exp == -1) ? name : power.call(name, exp.abs) }
        return "" if pos_terms.empty? && neg_terms.empty?

        pos = pos_terms.empty? ? "1" : pos_terms.join(product)
        return pos if neg_terms.empty?

        [pos, *neg_terms].reduce { |left, right| format(division, left, right) }
      end

      def format_number(number)
        return number.to_s if number.is_a?(Integer)
        return Arithmetic.float_repr(number) unless number.finite?

        format("%g", number)
      end

      def pretty_exponent(number)
        format_number(number).tr("-", "⁻").tr(".", "⋅").gsub(/[0-9]/) { |digit| PRETTY_EXPONENTS[digit.to_i] }
      end
    end
  end
end
