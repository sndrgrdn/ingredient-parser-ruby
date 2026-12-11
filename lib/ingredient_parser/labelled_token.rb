# frozen_string_literal: true

module IngredientParser
  class LabelledToken
    attr_accessor :index, :text, :pos_tag, :label, :score

    def initialize(index:, text:, pos_tag:, label:, score:, plural:)
      @index = index
      @text = text
      @pos_tag = pos_tag
      @label = label
      @score = score
      @plural = plural
    end

    def plural? = @plural

    def deconstruct = [index, text, pos_tag, label, score, plural?]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect = Common.dataclass_repr("LabelledToken", index:, text:, pos_tag:, label:, score:, plural: plural?)
  end
end
