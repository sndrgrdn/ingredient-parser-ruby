# frozen_string_literal: true

module IngredientParser
  module Units
    # Port of pint's ParserHelper: a product of unit names with a scale, used to
    # parse unit-only expressions such as the target of Quantity#to.
    class ParserHelper
      SUBSTITUTIONS = [
        [/°/, "degree"],
        [/([\p{Word}.\-+*\\^])[[:space:]]+/, '\1 '],
        [/([_a-zA-Z][_a-zA-Z0-9]*) squared/, '\1**2'],
        [/([_a-zA-Z][_a-zA-Z0-9]*) cubed/, '\1**3'],
        [/cubic ([_a-zA-Z][_a-zA-Z0-9]*)/, '\1**3'],
        [/square ([_a-zA-Z][_a-zA-Z0-9]*)/, '\1**2'],
        [/sq ([_a-zA-Z][_a-zA-Z0-9]*)/, '\1**2'],
        [/\b([0-9]+\.?[0-9]*)(?=[e|E][a-zA-Z]|[a-df-zA-DF-Z])/, '\1 ']
      ].freeze
      PRETTY_EXPONENT = /(⁻?[⁰¹²³⁴⁵⁶⁷⁸⁹]+(?:[.⋅][⁰¹²³⁴⁵⁶⁷⁸⁹]+)?(?:⸍[⁰¹²³⁴⁵⁶⁷⁸⁹]+)?)/
      private_constant :SUBSTITUTIONS, :PRETTY_EXPONENT

      # Port of pint.util.string_preprocessor.
      def self.string_preprocessor(input)
        input = input.delete(",").gsub(" per ", "/")
        SUBSTITUTIONS.each { |pattern, replacement| input = input.gsub(pattern, replacement) }
        input = input.gsub(PRETTY_EXPONENT) do
          text = Regexp.last_match(1).tr("⁰¹²³⁴⁵⁶⁷⁸⁹⁻", "0123456789-").tr("⋅", ".").tr("⸍", "/")
          "**(#{text})"
        end
        input.tr("·⋅", "**").gsub("^", "**")
      end

      def self.from_string(input)
        return new(1, {}) if input.empty?

        input = string_preprocessor(input)
        brackets = input.include?("[")
        input = input.gsub("[", "__obra__").gsub("]", "__cbra__") if brackets
        define_op = lambda do |token|
          (token.type == :number) ? Registry.eval_number(token.string) : new(1, {token.string => 1})
        end
        result = EvalTree.build(Tokenizer.tokenize(input)).evaluate(define_op)
        return new(result, {}) if result.is_a?(Numeric)

        if brackets
          result = new(result.scale, result.entries.to_h { |key, value| [key.gsub("__obra__", "[").gsub("__cbra__", "]"), value] })
        end
        nan_keys = result.entries.keys.select { |key| key.downcase == "nan" }
        return result if nan_keys.empty?

        new(Float::NAN, result.entries.except(*nan_keys))
      end

      attr_reader :scale, :entries

      def initialize(scale, entries)
        @scale = scale
        @entries = entries.transform_values { |value| (value.is_a?(Integer) || value.is_a?(Float)) ? value : value.to_f }.freeze
        freeze
      end

      def *(other)
        case other
        when Numeric then self.class.new(@scale * other, @entries)
        when ParserHelper then self.class.new(@scale * other.scale, operate(other.entries) { |a, b| a + b })
        else raise TypeError, "unsupported operand"
        end
      end

      def /(other)
        case other
        when Numeric then self.class.new(Arithmetic.truediv(@scale, other), @entries)
        when ParserHelper then self.class.new(Arithmetic.truediv(@scale, other.scale), operate(other.entries) { |a, b| a - b })
        else raise TypeError, "unsupported operand"
        end
      end

      def **(other)
        self.class.new(Arithmetic.pow(@scale, other), @entries.transform_values { |value| value * other })
      end

      def +(_other)
        raise DefinitionSyntaxError, "Cannot add or subtract units in a unit expression"
      end

      alias_method :-, :+

      def %(_other)
        raise TypeError, "unsupported operand type(s) for %"
      end

      def div(other) = self / other

      def coerce(number) = [Reflected.new(number), self]

      def rtruediv(number)
        inverse = self**-1
        self.class.new(inverse.scale * number, inverse.entries)
      end

      def rpow(_number)
        raise TypeError, "unsupported operand type(s) for ** or pow()"
      end

      private

      def operate(items)
        result = @entries.dup
        items.each { |key, value| result[key] = yield(result.fetch(key, 0), value) }
        result.reject { |_key, value| value.zero? }
      end

      # The left operand of a reflected operation, number OP helper.
      class Reflected
        def initialize(number)
          @number = number
        end

        def *(other) = other * @number

        def /(other) = other.rtruediv(@number)

        def **(other) = other.rpow(@number)

        def +(other) = other + @number

        def -(other) = other - @number
      end
      private_constant :Reflected
    end
  end
end
