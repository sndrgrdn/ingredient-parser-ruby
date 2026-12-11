# frozen_string_literal: true

module IngredientParser
  module Units
    # Port of pint.pint_eval: builds an evaluation tree from tokens following
    # operator priority, with implicit multiplication between adjacent operands.
    class EvalTree
      OP_PRIORITY = {
        "+/-" => 4, "**" => 3, "^" => 3, "unary" => 2,
        "*" => 1, "" => 1, "//" => 1, "/" => 1, "%" => 1, "+" => 0, "-" => 0
      }.freeze
      MAX_RECURSION_DEPTH = 100

      BINARY_OPERATORS = {
        "**" => ->(left, right) { Arithmetic.pow(left, right) },
        "*" => ->(left, right) { left * right },
        "" => ->(left, right) { left * right },
        "/" => ->(left, right) { Arithmetic.truediv(left, right) },
        "+" => ->(left, right) { left + right },
        "-" => ->(left, right) { left - right },
        "%" => ->(left, right) { Arithmetic.mod(left, right) },
        "//" => ->(left, right) { Arithmetic.floordiv(left, right) }
      }.freeze
      UNARY_OPERATORS = {
        "+" => ->(value) { value },
        "-" => ->(value) { value * -1 }
      }.freeze

      attr_reader :left, :operator, :right

      def self.build(tokens)
        new_tree, = build_tree(tokens, 0, 0, "<none>")
        new_tree
      end

      def self.build_tree(tokens, index, depth, prev_op)
        if depth > MAX_RECURSION_DEPTH
          raise DefinitionSyntaxError,
            "maximum recursion depth exceeded in expression parsing (#{MAX_RECURSION_DEPTH}); expression is too deeply nested"
        end

        result = nil
        loop do
          current = tokens[index]
          text = current.string
          case current.type
          when :op
            if text == ")"
              raise DefinitionSyntaxError, "unopened parentheses in tokens: #{text}" if prev_op == "<none>"
              raise DefinitionSyntaxError, "missing operand" if result.nil?

              return [result, (prev_op == "(") ? index : index - 1]
            elsif text == "("
              right, index = build_tree(tokens, index + 1, 0, text)
              raise DefinitionSyntaxError, "weird exit from parentheses" unless tokens[index].string == ")"

              result = result ? new(result, nil, right) : right
            elsif OP_PRIORITY.key?(text)
              if result
                if OP_PRIORITY[text] <= OP_PRIORITY.fetch(prev_op, -1) && text != "**" && text != "^"
                  return [result, index - 1]
                end

                right, index = build_tree(tokens, index + 1, depth + 1, text)
                result = new(result, current, right)
              else
                right, index = build_tree(tokens, index + 1, depth + 1, "unary")
                result = new(right, current, nil)
              end
            else
              raise DefinitionSyntaxError, "unknown operator '#{text}'"
            end
          when :number, :name
            if result
              return [result, index - 1] if OP_PRIORITY[""] <= OP_PRIORITY.fetch(prev_op, -1)

              right, index = build_tree(tokens, index, depth + 1, "")
              result = new(result, nil, right)
            else
              result = new(current)
            end
          end

          if tokens[index].type == :endmarker
            raise DefinitionSyntaxError, "unclosed parentheses in tokens" if prev_op == "("
            raise DefinitionSyntaxError, "missing operand" if result.nil?

            return [result, index]
          end
          raise DefinitionSyntaxError, "unexpected end to tokens" if index + 1 >= tokens.size

          index += 1
        end
      end
      private_class_method :build_tree

      def initialize(left, operator = nil, right = nil)
        @left = left
        @operator = operator
        @right = right
      end

      def evaluate(define_op, bin_op = BINARY_OPERATORS, un_op = UNARY_OPERATORS)
        if right
          op_text = operator ? operator.string : ""
          raise DefinitionSyntaxError, "missing binary operator '#{op_text}'" unless bin_op.key?(op_text)

          bin_op[op_text].call(left.evaluate(define_op, bin_op, un_op), right.evaluate(define_op, bin_op, un_op))
        elsif operator
          op_text = operator.string
          raise DefinitionSyntaxError, "missing unary operator '#{op_text}'" unless un_op.key?(op_text)

          un_op[op_text].call(left.evaluate(define_op, bin_op, un_op))
        else
          define_op.call(left)
        end
      end
    end
  end
end
