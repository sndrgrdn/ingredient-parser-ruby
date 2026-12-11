# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      TokenizedFDCDescription = Data.define(:tokens, :pos_tags, :embedding_tokens, :embedding_pos_tags, :embedding_weights) do
        def inspect
          Common.dataclass_repr("TokenizedFDCDescription", tokens:, pos_tags:, embedding_tokens:,
            embedding_pos_tags:, embedding_weights:)
        end
      end
    end
  end
end
