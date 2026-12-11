# frozen_string_literal: true

module IngredientParser
  module Units
    # The subset of Python 3.14's tokenize module that pint's expression
    # parser sees, followed by pint's plain_tokenizer, which treats "$" as a
    # name character.
    module Tokenizer
      Token = Struct.new(:type, :string, :start, :stop)

      OPERATORS = [
        "**=", "//=", ">>=", "<<=", "...", "!=", "%=", "&=", "**", "*=", "+=", "-=", "->", "//", "/=", ":=",
        "<<", "<=", "==", ">=", ">>", "@=", "^=", "|="
      ].freeze
      NAME_START = /[A-Za-z_\u0080-\u{10FFFF}]/
      NAME_CHAR = /[A-Za-z0-9_\u0080-\u{10FFFF}]/
      STRING_PREFIXES = %w[r u b br rb f fr rf t tr rt].freeze
      CLOSERS = {")" => "(", "]" => "[", "}" => "{"}.freeze
      private_constant :OPERATORS, :NAME_START, :NAME_CHAR, :STRING_PREFIXES, :CLOSERS

      module_function

      def tokenize(input)
        merge_dollar_names(python_tokens(input))
      end

      def python_tokens(input)
        raise TokenError, "source code cannot contain null bytes" if input.include?("\0")

        tokens = []
        depth = []
        pos = 0
        line_has_content = false
        while pos < input.length
          char = input[pos]
          if char == " " || char == "\t" || char == "\f"
            pos += 1
          elsif char == "\\"
            raise TokenError, "unexpected EOF in multi-line statement" if pos + 1 >= input.length
            raise TokenError, "unexpected character after line continuation character" unless input[pos + 1] == "\n"

            pos += 2
          elsif char == "\n" || char == "\r"
            tokens << Token.new(line_has_content ? :newline : :nl, char, pos, pos + 1) if depth.empty?
            line_has_content = false if depth.empty?
            pos += 1
          elsif char == "#"
            stop = input.index("\n", pos) || input.length
            tokens << Token.new(:comment, input[pos...stop], pos, stop)
            pos = stop
          elsif char.match?(/[0-9]/) || (char == "." && input[pos + 1]&.match?(/[0-9]/))
            stop = number_end(input, pos)
            tokens << Token.new(:number, input[pos...stop], pos, stop)
            line_has_content = true
            pos = stop
          elsif char == "'" || char == '"'
            stop = string_end(input, pos)
            tokens << Token.new(:string, input[pos...stop], pos, stop)
            line_has_content = true
            pos = stop
          elsif char.match?(NAME_START)
            stop = pos
            stop += 1 while stop < input.length && input[stop].match?(NAME_CHAR)
            word = input[pos...stop]
            if STRING_PREFIXES.include?(word.downcase) && (input[stop] == "'" || input[stop] == '"')
              stop = string_end(input, stop)
              tokens << Token.new(:string, input[pos...stop], pos, stop)
            else
              tokens << Token.new(:name, word, pos, stop)
            end
            line_has_content = true
            pos = stop
          elsif char.ord < 32 || char.ord == 127
            raise TokenError, format("invalid non-printable character U+%04X", char.ord)
          else
            op = OPERATORS.find { |candidate| input[pos, candidate.length] == candidate } || char
            if "([{".include?(op)
              depth << op
            elsif CLOSERS.key?(op) && !depth.empty?
              depth.pop
            end
            tokens << Token.new(:op, op, pos, pos + op.length)
            line_has_content = true
            pos += op.length
          end
        end
        raise TokenError, "unexpected EOF in multi-line statement" unless depth.empty?

        tokens << Token.new(:newline, "", pos, pos) if line_has_content
        tokens << Token.new(:endmarker, "", pos, pos)
      end

      def merge_dollar_names(tokens)
        result = []
        pending = nil
        tokens.each do |token|
          token = Token.new(:name, token.string, token.start, token.stop) if token.type == :op && token.string == "$"
          if token.type == :name
            if pending && pending.stop == token.start && (pending.string + token.string).include?("$")
              pending = Token.new(:name, pending.string + token.string, pending.start, token.stop)
              next
            end
            result << pending if pending
            pending = token
            next
          end
          if pending
            result << pending
            pending = nil
          end
          result << token
        end
        result << pending if pending
        result
      end

      def number_end(input, pos)
        if input[pos] == "0" && input[pos + 1]&.match?(/[xXoObB]/)
          return radix_end(input, pos)
        end

        stop = pos
        stop = digits_end(input, stop) if input[stop].match?(/[0-9]/)
        if input[stop] == "."
          stop += 1
          stop = digits_end(input, stop) if input[stop]&.match?(/[0-9]/)
        end
        if input[stop]&.match?(/[eE]/)
          exponent = stop + 1
          exponent += 1 if input[exponent]&.match?(/[+-]/)
          if input[exponent]&.match?(/[0-9]/)
            stop = digits_end(input, exponent)
          elsif exponent > stop + 1
            raise TokenError, "invalid decimal literal"
          end
        end
        stop += 1 if input[stop]&.match?(/[jJ]/)
        stop
      end

      def digits_end(input, pos)
        stop = pos
        loop do
          stop += 1 while input[stop]&.match?(/[0-9]/)
          break unless input[stop] == "_"
          raise TokenError, "invalid decimal literal" unless input[stop + 1]&.match?(/[0-9]/)

          stop += 1
        end
        stop
      end

      def radix_end(input, pos)
        kind = input[pos + 1].downcase
        name, valid = {"x" => ["hexadecimal", /[0-9a-fA-F]/], "o" => ["octal", /[0-7]/], "b" => ["binary", /[01]/]}.fetch(kind)
        stop = pos + 2
        stop += 1 if input[stop] == "_"
        raise TokenError, "invalid #{name} literal" unless input[stop]&.match?(valid)

        loop do
          stop += 1 while input[stop]&.match?(valid)
          if input[stop] == "_"
            raise TokenError, "invalid #{name} literal" unless input[stop + 1]&.match?(valid)

            stop += 1
          elsif kind != "x" && input[stop]&.match?(/[0-9]/)
            raise TokenError, "invalid digit '#{input[stop]}' in #{name} literal"
          else
            break
          end
        end
        stop
      end

      def string_end(input, pos)
        quote = input[pos]
        stop = pos + 1
        while stop < input.length
          return stop + 1 if input[stop] == quote
          raise TokenError, "unterminated string literal (detected at line 1)" if input[stop] == "\n"

          stop += (input[stop] == "\\") ? 2 : 1
        end
        raise TokenError, "unterminated string literal (detected at line 1)"
      end
    end
  end
end
