# frozen_string_literal: true

module IngredientParser
  module En
    module Tokenize
      WHITESPACE_TOKENISER = Regex.compile('\S+')
      PUNCTUATION_TOKENISER = Regex.compile('([\(\)\[\]\{\}\,/:;\?\!\*\~])')
      FULL_STOP_TOKENISER = Regex.compile('(?<!\.\w)(\.)$')
      TRAILING_FULL_STOP = Regex.compile('\.(?:\s|\Z)')

      module_function

      def tokenize(sentence)
        padded_punctation = sentence.gsub(PUNCTUATION_TOKENISER, ' \1 ')
        tokens = padded_punctation.scan(WHITESPACE_TOKENISER)

        tokens = combine_and_or(tokens) if tokens.include?("/")
        tokens = combine_no_number(tokens) if padded_punctation.downcase.include?("no.")
        tokens = split_full_stops(tokens) if TRAILING_FULL_STOP.match?(padded_punctation)

        tokens
      end

      def combine_and_or(tokens)
        combined = []
        n = tokens.size
        i = 0
        while i < n
          if tokens[i].downcase == "and" && i + 2 < n && tokens[i + 1] == "/" && tokens[i + 2].downcase == "or"
            combined << "#{tokens[i]}/#{tokens[i + 2]}"
            i += 3
          else
            combined << tokens[i]
            i += 1
          end
        end
        combined
      end

      def combine_no_number(tokens)
        combined = []
        n = tokens.size
        i = 0
        while i < n
          if tokens[i].downcase == "no." && i + 1 < n && Common.float?(tokens[i + 1])
            combined << "#{tokens[i]} #{tokens[i + 1]}"
            i += 2
          else
            combined << tokens[i]
            i += 1
          end
        end
        combined
      end

      def split_full_stops(tokens)
        tokens.flat_map do |tok|
          tok.end_with?(".") ? tok.split(FULL_STOP_TOKENISER).reject(&:empty?) : [tok]
        end
      end
    end
  end
end
