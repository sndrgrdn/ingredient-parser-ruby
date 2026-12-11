# frozen_string_literal: true

module IngredientParser
  class CompositeIngredientAmount
    attr_accessor :amounts, :join, :subtractive, :text, :confidence, :starting_index, :unit_system

    def initialize(amounts:, join:, subtractive:)
      @amounts = amounts
      @join = join
      @subtractive = subtractive

      texts = amounts.map(&:text)
      @text = (join == "") ? texts.join(" ") : texts.join(join)
      @starting_index = amounts.map(&:starting_index).min
      raise ArgumentError, "min() iterable argument is empty" if @starting_index.nil?

      @confidence = Common.py_round(Common.py_mean(amounts.map(&:confidence)), 6)

      unit_systems = amounts.map(&:unit_system).uniq
      @unit_system = if unit_systems.size > 1 && unit_systems.include?(UnitSystem::AUSTRALIAN)
        UnitSystem::AUSTRALIAN
      elsif unit_systems.size > 1 && unit_systems.include?(UnitSystem::JAPANESE)
        UnitSystem::JAPANESE
      elsif unit_systems.size > 1
        UnitSystem::OTHER
      else
        unit_systems.first
      end
    end

    def combined
      amounts.each do |amount|
        next if amount.quantity.is_a?(Rational) && amount.unit.is_a?(Units::Unit)

        raise TypeError, "Incompatible quantity <#{Common.py_type_name(amount.quantity)}> " \
          "and unit <#{Common.py_type_name(amount.unit)}> for combining."
      end

      operator = subtractive ? :- : :+
      amounts.map { |amount| amount.quantity * amount.unit }.reduce(operator)
    end

    def convert_to(unit, density: IngredientAmount.default_density)
      Units.registry.context("density", p: density) { combined.to(unit) }
    end

    def deconstruct = [amounts, join, subtractive, text, confidence, starting_index, unit_system]

    def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

    def inspect
      Common.dataclass_repr("CompositeIngredientAmount", amounts:, join:, subtractive:, text:, confidence:,
        starting_index:, unit_system:)
    end
  end
end
