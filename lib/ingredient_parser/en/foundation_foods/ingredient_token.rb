# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      IngredientToken = Data.define(:token, :pos_tag) do
        def inspect = Common.dataclass_repr("IngredientToken", token:, pos_tag:)

        alias_method :to_s, :inspect
      end
    end
  end
end
