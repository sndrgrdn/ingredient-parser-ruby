# frozen_string_literal: true

module IngredientParser
  class IngredientAmount
    METRIC_UNITS = Set["g", "gram", "kg", "kilogram", "l", "liter", "litre", "ml", "milliliter", "millilitre"].freeze
    VOLUMETRIC_UNITS = Set[
      "lb", "pound", "oz", "ounce", "fluid_ounce", "st", "stone", "c", "cup", "tsp", "teaspoon",
      "tbsp", "tablespoon", "pt", "pint", "in", "inch"
    ].freeze
    private_constant :METRIC_UNITS, :VOLUMETRIC_UNITS

    attr_accessor :quantity, :quantity_max, :unit, :text, :confidence, :starting_index, :unit_system
    attr_writer :approximate, :singular, :range, :multiplier, :prepared_ingredient

    def self.default_density
      @default_density ||= Units.registry.parse_expression("kg/m^3") * 1000
    end

    def initialize(quantity:, quantity_max:, unit:, text:, confidence:, starting_index:,
      approximate: false, singular: false, range: false, multiplier: false, prepared_ingredient: false)
      @quantity = quantity
      @quantity_max = quantity_max
      @unit = unit
      @text = text
      @confidence = confidence
      @starting_index = starting_index
      @approximate = approximate
      @singular = singular
      @range = range
      @multiplier = multiplier
      @prepared_ingredient = prepared_ingredient
      @unit_system = determine_unit_system
    end

    def approximate? = @approximate

    def singular? = @singular

    def range? = @range

    def multiplier? = @multiplier

    def prepared_ingredient? = @prepared_ingredient

    # Converted copy of this amount. A mass <-> volume conversion uses density
    # and yields a float quantity, which fraction_obj_to_str then rejects, as
    # in Python.
    def convert_to(unit, density: self.class.default_density)
      if @unit.is_a?(String) || @quantity.is_a?(String) || @quantity_max.is_a?(String)
        raise TypeError, "Cannot convert where quantity or unit is a string."
      end

      q = @quantity * @unit
      q_max = @quantity_max * @unit
      q_converted, q_max_converted = Units.registry.context("density", p: density) do
        [q.to(unit), q_max.to(unit)]
      end

      converted_amount = copy
      converted_amount.quantity = q_converted.magnitude
      converted_amount.quantity_max = q_max_converted.magnitude
      converted_amount.unit = q_converted.units
      converted_amount.unit_system = converted_amount.send(:determine_unit_system)

      unit_text = q_converted.units.format("P")
      unit_text = unit_text.split("_", -1).last if unit_text.include?("_")
      unit_text += "s" if q_converted.magnitude != 1 && !unit_text.end_with?("s")

      converted_amount.text = "#{Common.fraction_obj_to_str(q_converted.magnitude)} #{unit_text}"
      converted_amount
    end

    def deconstruct
      [quantity, quantity_max, unit, text, confidence, starting_index, unit_system,
        approximate?, singular?, range?, multiplier?, prepared_ingredient?]
    end

    def ==(other)
      return false unless other.instance_of?(self.class)

      mine = deconstruct
      theirs = other.deconstruct
      mine.each_index.all? do |i|
        (theirs[i].is_a?(Units::Unit) && !mine[i].is_a?(Units::Unit)) ? theirs[i] == mine[i] : mine[i] == theirs[i]
      end
    end

    def inspect
      Common.dataclass_repr("IngredientAmount", quantity:, quantity_max:, unit:, text:, confidence:, starting_index:,
        unit_system:, APPROXIMATE: approximate?, SINGULAR: singular?, RANGE: range?, MULTIPLIER: multiplier?,
        PREPARED_INGREDIENT: prepared_ingredient?)
    end

    private

    def copy = dup

    def determine_unit_system
      return UnitSystem::NONE if @unit.is_a?(String) && @unit == ""

      str_unit = @unit.to_s
      imperial_unit = str_unit.include?("imperial_")
      metric_unit = str_unit.include?("metric_")
      aus_unit = str_unit.include?("aus_")
      jpn_unit = str_unit.include?("jp_")
      str_unit = str_unit.gsub("imperial_", "").gsub("metric_", "").gsub("aus_", "").gsub("jp_", "")

      Common.py_split(str_unit).each do |part|
        if METRIC_UNITS.include?(part.downcase)
          return UnitSystem::METRIC
        elsif VOLUMETRIC_UNITS.include?(part.downcase)
          return UnitSystem::IMPERIAL if imperial_unit
          return UnitSystem::METRIC if metric_unit
          return UnitSystem::AUSTRALIAN if aus_unit
          return UnitSystem::JAPANESE if jpn_unit

          return UnitSystem::US_CUSTOMARY
        end
      end
      UnitSystem::OTHER
    end
  end
end
