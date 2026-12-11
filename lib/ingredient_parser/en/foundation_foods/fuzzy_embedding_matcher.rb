# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      # Fuzzy document distance between an ingredient name and FDC descriptions.
      class FuzzyEmbeddingMatcher
        FDCIngredientEmbedding = Data.define(:fdc, :vectors)

        FLOOR_DISTANCE = Float32.round(1e-30)
        SIMILARITY_CACHE_SIZE = 500_000

        # A membership value with its NumPy type: a Python float, or a float32 once a
        # float32 similarity has entered the sum (NumPy keeps the float32 type).
        Membership = Data.define(:value, :float32) do
          def +(other) = combine(other) { |a, b| a + b }

          def -(other) = combine(other) { |a, b| a - b }

          def *(other) = combine(other) { |a, b| a * b }

          def /(other) = combine(other) { |a, b| a / b }

          private

          def combine(other)
            float32 = self.float32 || other.float32
            result = yield value, other.value
            Membership.new(value: float32 ? Float32.round(result) : result, float32:)
          end
        end
        private_constant :Membership

        attr_reader :embeddings, :fdc_vector_cache

        def initialize(embeddings, fdc_ingredients)
          @embeddings = embeddings
          @similarity_cache = {}
          @similarity_count = 0
          @similarity_mutex = Mutex.new
          @fdc_vector_cache = fdc_ingredients.to_h do |fdc|
            [fdc.fdc_id, FDCIngredientEmbedding.new(fdc:, vectors: fdc.embedding_tokens.map { |t| get_vector(t) })]
          end
        end

        # fdc_ids is enumerated in the order Python iterates the set it passes.
        def rank_matches(tokens, fdc_ids: nil)
          fdc_ids = PythonSet.from(fdc_vector_cache.keys).to_a if fdc_ids.nil?

          ingredient_tokens = tokens.map(&:token)
          token_vectors = ingredient_tokens.map { |t| get_vector(t) }

          scored = fdc_ids.map do |fdc_id|
            fdc_embedding = fdc_vector_cache.fetch(fdc_id)
            score = fuzzy_document_distance(
              ingredient_tokens, fdc_embedding.fdc.embedding_tokens, token_vectors, fdc_embedding.vectors
            )
            FDCIngredientMatch.new(fdc: fdc_embedding.fdc, score: score.to_f)
          end

          scored.each_with_index.sort_by { |match, i| [match.score, i] }.map(&:first)
        end

        private

        def get_vector(token) = embeddings[token]

        def fuzzy_document_distance(ingredient_tokens, fdc_tokens, ingredient_vectors, fdc_vectors)
          similarities = ingredient_tokens.each_with_index.map do |ingredient_token, i|
            fdc_tokens.each_with_index.map do |fdc_token, j|
              similarity(ingredient_token, fdc_token, ingredient_vectors[i], fdc_vectors[j])
            end
          end
          best_fdc_for_ingred = similarities.map(&:max)
          best_ingred_for_fdc = similarities.transpose.map(&:max)

          one = Membership.new(value: 1.0, float32: false)
          zero = Membership.new(value: 0.0, float32: false)
          union_membership = ingred_membership = fdc_membership = zero

          PythonSet.union(ingredient_tokens, fdc_tokens).each do |token|
            in_ingredient = ingredient_tokens.include?(token)
            in_fdc = fdc_tokens.include?(token)
            token_ingred_score = token_fdc_score = zero
            if in_ingredient && in_fdc
              token_ingred_score = token_fdc_score = one
            elsif in_ingredient
              token_ingred_score = one
              token_fdc_score = float32(best_fdc_for_ingred[ingredient_tokens.index(token)])
            elsif in_fdc
              token_fdc_score = one
              token_ingred_score = float32(best_ingred_for_fdc[fdc_tokens.index(token)])
            end

            union_membership += token_ingred_score * token_fdc_score
            ingred_membership += token_ingred_score
            fdc_membership += token_fdc_score
          end

          denominator = ingred_membership + fdc_membership - union_membership
          if denominator.value > 0
            res = union_membership / denominator
            (one - res).value
          else
            1
          end
        end

        def float32(value) = Membership.new(value:, float32: true)

        # The float32 similarity of two embedding tokens, which only depends on the
        # tokens, so it is memoised.
        def similarity(ingredient_token, fdc_token, ingredient_vector, fdc_vector)
          cached = @similarity_mutex.synchronize { @similarity_cache.dig(ingredient_token, fdc_token) }
          return cached if cached

          value = compute_similarity(ingredient_vector, fdc_vector)
          @similarity_mutex.synchronize do
            if @similarity_count >= SIMILARITY_CACHE_SIZE
              @similarity_cache.clear
              @similarity_count = 0
            end
            @similarity_count += 1
            (@similarity_cache[ingredient_token] ||= {})[fdc_token] = value
          end
        end

        def compute_similarity(a, b)
          diff = Float32.round_all(a.each_with_index.map { |v, k| v - b[k] })
          squares = Float32.round_all(diff.map { |v| v * v })
          distance = Float32.round(Math.sqrt(Float32.pairwise_sum(squares)))
          distance = FLOOR_DISTANCE if distance < FLOOR_DISTANCE
          exponential = Float32.expf(Float32.round(-1.0 / distance))
          Float32.round(1.0 / Float32.round(1.0 + exponential))
        end
      end
    end
  end
end
