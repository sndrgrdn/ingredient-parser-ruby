# frozen_string_literal: true

module IngredientParser
  class IngredientText
    attr_accessor :text, :confidence, :starting_index

    def initialize(text:, confidence:, starting_index:)
      @text = text
      @confidence = confidence
      @starting_index = starting_index
    end

    def deconstruct = [text, confidence, starting_index]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect = Common.dataclass_repr("IngredientText", text:, confidence:, starting_index:)
  end
end
