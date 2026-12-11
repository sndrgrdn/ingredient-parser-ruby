# frozen_string_literal: true

module IngredientParser
  # Python's UnitSystem StrEnum. Its members are strings, so plain frozen
  # String constants keep its equality and hashing.
  module UnitSystem
    METRIC = "metric"
    US_CUSTOMARY = "us_customary"
    IMPERIAL = "imperial"
    AUSTRALIAN = "australian"
    JAPANESE = "japanese"
    OTHER = "other"
    NONE = "none"
    ALL = [METRIC, US_CUSTOMARY, IMPERIAL, AUSTRALIAN, JAPANESE, OTHER, NONE].freeze
  end
end
