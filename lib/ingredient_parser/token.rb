# frozen_string_literal: true

module IngredientParser
  class Token
    attr_accessor :index, :text, :feat_text, :pos_tag, :segment, :paren_depth, :features

    def initialize(index:, text:, feat_text:, pos_tag:, segment:, paren_depth:, features:)
      @index = index
      @text = text
      @feat_text = feat_text
      @pos_tag = pos_tag
      @segment = segment
      @paren_depth = paren_depth
      @features = features
    end

    def deconstruct = [index, text, feat_text, pos_tag, segment, paren_depth, features]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect
      Common.dataclass_repr("Token", index:, text:, feat_text:, pos_tag:, segment:, paren_depth:, features:)
    end
  end
end
