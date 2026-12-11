# frozen_string_literal: true

module IngredientParser
  module Units
    # Immutable, insertion-ordered product of unit names and exponents, like
    # pint's UnitsContainer. Key order matters: it fixes the order of the
    # floating-point products when conversion factors are computed.
    class UnitsContainer
      include Enumerable

      def initialize(entries = {})
        @entries = {}
        entries.each { |key, value| @entries[key] = normalize(value) }
        @entries.freeze
        freeze
      end

      def each(&) = @entries.each(&)

      def keys = @entries.keys

      def [](key) = @entries.fetch(key, 0)

      def size = @entries.size

      def empty? = @entries.empty?

      def include?(key) = @entries.key?(key)

      def to_h = @entries.dup

      def add(key, value)
        entries = @entries.dup
        new_value = self[key] + normalize(value)
        if new_value.zero?
          entries.delete(key)
        else
          entries[key] = new_value
        end
        self.class.new(entries)
      end

      def remove(keys)
        entries = @entries.dup
        keys.each { |key| entries.delete(key) { raise KeyError, key } }
        self.class.new(entries)
      end

      def rename(old_key, new_key)
        entries = @entries.dup
        entries[new_key] = entries.delete(old_key)
        self.class.new(entries)
      end

      def *(other)
        combine(other) { |left, right| left + right }
      end

      def /(other)
        combine(other) { |left, right| left - normalize(right) }
      end

      def **(other)
        self.class.new(@entries.transform_values { |value| value * other })
      end

      def ==(other)
        other.is_a?(UnitsContainer) && @entries == other.to_h
      end

      alias_method :eql?, :==

      def hash
        @entries.to_h { |key, value| [key, (value.is_a?(Float) && value.finite? && value == value.to_i) ? value.to_i : value] }.hash
      end

      def to_s = Formatter.format_unit(self)

      def inspect = "UnitsContainer(#{@entries.inspect})"

      private

      def combine(other)
        entries = @entries.dup
        other.each do |key, value|
          entries[key] = yield(entries.fetch(key, 0), value)
          entries.delete(key) if entries[key].zero?
        end
        self.class.new(entries)
      end

      def normalize(value)
        return value if value.is_a?(Integer) || value.is_a?(Float)

        value.to_f
      end
    end
  end
end
