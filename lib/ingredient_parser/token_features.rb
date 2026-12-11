# frozen_string_literal: true

module IngredientParser
  class TokenFeatures
    attr_accessor :stem, :shape

    def initialize(stem:, shape:, is_punc:, is_dimension:, ends_with_inch_symbol:)
      @stem = stem
      @shape = shape
      @is_punc = is_punc
      @is_dimension = is_dimension
      @ends_with_inch_symbol = ends_with_inch_symbol
    end

    def punc? = @is_punc

    def dimension? = @is_dimension

    def ends_with_inch_symbol? = @ends_with_inch_symbol

    def deconstruct = [stem, shape, punc?, dimension?, ends_with_inch_symbol?]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect
      Common.dataclass_repr("TokenFeatures", stem:, shape:, is_punc: punc?, is_dimension: dimension?,
        ends_with_inch_symbol: ends_with_inch_symbol?)
    end
  end
end
