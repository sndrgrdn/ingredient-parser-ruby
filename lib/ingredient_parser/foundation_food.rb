# frozen_string_literal: true

module IngredientParser
  class FoundationFood
    attr_accessor :text, :confidence, :fdc_id, :category, :data_type, :url, :name_index

    def initialize(text:, confidence:, fdc_id:, category:, data_type:, name_index:)
      @text = text
      @confidence = confidence
      @fdc_id = fdc_id
      @category = category
      @data_type = data_type
      @name_index = name_index
      @url = "https://fdc.nal.usda.gov/food-details/#{fdc_id}/nutrients"
    end

    def deconstruct = [text, confidence, fdc_id, category, data_type, url, name_index]

    def ==(other) = other.is_a?(FoundationFood) && fdc_id == other.fdc_id

    alias_method :eql?, :==

    def hash = fdc_id.hash

    def inspect
      Common.dataclass_repr("FoundationFood", text:, confidence:, fdc_id:, category:, data_type:, url:, name_index:)
    end
  end
end
