# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      class FDCIngredientMatch
        attr_reader :fdc, :score

        def initialize(fdc:, score:)
          @fdc = fdc
          @score = score
        end

        def ==(other) = other.is_a?(FDCIngredientMatch) && score == other.score && fdc.fdc_id == other.fdc.fdc_id

        alias_method :eql?, :==

        def hash = [score, fdc.fdc_id].hash

        def inspect = "FDCIngredientMatch(fdc=#{fdc.inspect}, score=#{Common.py_repr(score)})"
      end
    end
  end
end
