# frozen_string_literal: true

module IngredientParser
  class ParsedIngredient
    attr_accessor :name, :size, :amount, :preparation, :comment, :purpose, :foundation_foods, :sentence

    def initialize(name:, size:, amount:, preparation:, comment:, purpose:, foundation_foods:, sentence:)
      @name = name
      @size = size
      @amount = amount
      @preparation = preparation
      @comment = comment
      @purpose = purpose
      @foundation_foods = foundation_foods
      @sentence = sentence
      mark_prepared_amounts
    end

    def deconstruct = [name, size, amount, preparation, comment, purpose, foundation_foods, sentence]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect
      Common.dataclass_repr("ParsedIngredient", name:, size:, amount:, preparation:, comment:, purpose:,
        foundation_foods:, sentence:)
    end

    private

    def mark_prepared_amounts
      return if name.nil? || name.empty? || preparation.nil?

      first_name_starting_index = name.map(&:starting_index).min
      last_name_starting_index = name.map(&:starting_index).max
      preparation_index = preparation.starting_index

      amount.each do |am|
        before = am.starting_index < preparation_index && preparation_index < first_name_starting_index
        after = last_name_starting_index < preparation_index && preparation_index < am.starting_index
        next unless before || after

        if am.is_a?(CompositeIngredientAmount)
          am.amounts.each { |composite_amount| composite_amount.prepared_ingredient = true }
        else
          am.prepared_ingredient = true
        end
      end
    end
  end
end
