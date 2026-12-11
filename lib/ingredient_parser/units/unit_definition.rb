# frozen_string_literal: true

module IngredientParser
  module Units
    # A unit in the registry: its converter to the reference units and,
    # for base units, its dimension.
    class UnitDefinition
      attr_reader :name, :kind, :scale, :offset, :logbase, :logfactor, :reference

      def self.from_data(name, data)
        converter, reference, base = data
        kind, scale, *rest = converter
        offset, logbase, logfactor = (kind == :offset) ? [rest[0], nil, nil] : [0, *rest]
        new(name, kind:, scale:, offset:, logbase:, logfactor:,
          reference: reference && UnitsContainer.new(reference.to_h), base:)
      end

      def initialize(name, kind:, scale:, reference:, base: false, offset: 0, logbase: nil, logfactor: nil)
        @name = name
        @kind = kind
        @scale = scale
        @offset = offset
        @logbase = logbase
        @logfactor = logfactor
        @reference = reference
        @base = base
        freeze
      end

      def base? = @base

      def multiplicative?
        case kind
        when :scale then true
        when :offset then offset.zero?
        else false
        end
      end

      def logarithmic? = kind == :logarithmic

      def to_reference(value)
        case kind
        when :offset
          value * Arithmetic.coerce_scalar(value, scale) + Arithmetic.coerce_scalar(value, offset)
        when :logarithmic
          scale * logbase**Arithmetic.truediv(value, logfactor)
        else
          value * Arithmetic.coerce_scalar(value, scale)
        end
      end

      def from_reference(value)
        case kind
        when :offset
          Arithmetic.truediv(value - Arithmetic.coerce_scalar(value, offset), Arithmetic.coerce_scalar(value, scale))
        when :logarithmic
          logfactor * Math.log(Arithmetic.truediv(value, scale)) / Math.log(logbase)
        else
          Arithmetic.truediv(value, Arithmetic.coerce_scalar(value, scale))
        end
      end
    end
  end
end
