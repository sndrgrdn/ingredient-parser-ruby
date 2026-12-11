# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      class FDCIngredient
        attr_reader :fdc_id, :data_type, :description, :category, :tokens, :pos_tags,
          :embedding_tokens, :embedding_pos_tags, :embedding_weights

        def initialize(fdc_id:, data_type:, description:, category:, tokens:, pos_tags:, embedding_tokens:,
          embedding_pos_tags:, embedding_weights:)
          @fdc_id = fdc_id
          @data_type = data_type
          @description = description
          @category = category
          @tokens = tokens
          @pos_tags = pos_tags
          @embedding_tokens = embedding_tokens
          @embedding_pos_tags = embedding_pos_tags
          @embedding_weights = embedding_weights
        end

        def ==(other) = other.is_a?(FDCIngredient) && fdc_id == other.fdc_id

        alias_method :eql?, :==

        def hash = fdc_id.hash

        def inspect
          Common.dataclass_repr("FDCIngredient", fdc_id:, data_type:, description:, category:, tokens:, pos_tags:,
            embedding_tokens:, embedding_pos_tags:, embedding_weights:)
        end
      end
    end
  end
end
