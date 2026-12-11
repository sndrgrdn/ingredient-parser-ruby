# frozen_string_literal: true

module IngredientParser
  class ParserDebugInfo
    attr_accessor :sentence, :pre_processor, :post_processor, :tagger

    def initialize(sentence:, pre_processor:, post_processor:, tagger:)
      @sentence = sentence
      @pre_processor = pre_processor
      @post_processor = post_processor
      @tagger = tagger
    end

    def deconstruct = [sentence, pre_processor, post_processor, tagger]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect
      Common.dataclass_repr("ParserDebugInfo", sentence:, PreProcessor: pre_processor, PostProcessor: post_processor, tagger:)
    end
  end
end
