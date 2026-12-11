# frozen_string_literal: true

module IngredientParser
  module Units
    class Error < IngredientParser::Error; end

    class UndefinedUnitError < Error; end

    class DefinitionSyntaxError < Error; end

    class DimensionalityError < Error; end

    class OffsetUnitCalculusError < Error; end

    class TokenError < Error; end

    autoload :Arithmetic, "ingredient_parser/units/arithmetic"
    autoload :Definitions, "ingredient_parser/units/definitions"
    autoload :EvalTree, "ingredient_parser/units/eval_tree"
    autoload :Formatter, "ingredient_parser/units/formatter"
    autoload :ParserHelper, "ingredient_parser/units/parser_helper"
    autoload :Quantity, "ingredient_parser/units/quantity"
    autoload :Registry, "ingredient_parser/units/registry"
    autoload :Tokenizer, "ingredient_parser/units/tokenizer"
    autoload :Unit, "ingredient_parser/units/unit"
    autoload :UnitDefinition, "ingredient_parser/units/unit_definition"
    autoload :UnitsContainer, "ingredient_parser/units/units_container"

    REGISTRY_MUTEX = Mutex.new
    private_constant :REGISTRY_MUTEX

    def self.registry
      @registry || REGISTRY_MUTEX.synchronize { @registry ||= Registry.new }
    end
  end
end
