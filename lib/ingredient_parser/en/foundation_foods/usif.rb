# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      # Python uSIF: Unsupervised Smooth Inverse Frequency sentence embeddings, without
      # common component removal, ranked by cosine distance.
      class USIF
        # Upper bound, with a wide margin, on the difference between the float32 score
        # Accelerate computes and the same score computed in double precision.
        SCORE_ERROR_BOUND = 1e-5

        attr_reader :embeddings, :embeddings_dimension, :fdc_ingredients, :token_prob, :min_prob, :a

        def initialize(embeddings, fdc_ingredients)
          @embeddings = embeddings
          @embeddings_dimension = embeddings.dimension

          @fdc_ingredients = fdc_ingredients
          @token_prob = estimate_token_probability(fdc_ingredients)
          @min_prob = token_prob.values.min
          @a = calculate_a_factor

          build_vector_index(embed_fdc_ingredients)
        end

        def rank_matches(tokens, top_k)
          vec, float32 = embed(tokens.map(&:token), tokens.map(&:pos_tag), [1] * tokens.size)
          norm = float32 ? Float32.round(Math.sqrt(Float32.sdot(vec, vec))) : Math.sqrt(vec.sum { |v| v * v })

          if norm > 0
            unit = float32 ? Float32.round_all(vec.map { |v| v / norm }) : vec.map { |v| v / norm }
            candidates, scores = scores_near_top_k(unit, top_k)
          else
            candidates = (0...fdc_ingredients.size).to_a
            scores = [1.0] * fdc_ingredients.size
          end

          order = Utils.top_k_indices(scores, top_k, bigger_is_better: false)
          order.map { |i| FDCIngredientMatch.new(fdc: fdc_ingredients[candidates[i]], score: scores[i]) }
        end

        private

        def estimate_token_probability(fdc_ingredients)
          token_counts = Hash.new(0)
          fdc_ingredients.each do |ingredient|
            ingredient.embedding_tokens.each { |token| token_counts[token] += 1 }
          end

          total = token_counts.values.sum
          token_counts.transform_values { |count| count.fdiv(total) }
        end

        def average_sentence_length
          token_count = fdc_ingredients.sum { |fdc| fdc.embedding_tokens.size }
          token_count.fdiv(fdc_ingredients.size).to_i
        end

        def calculate_a_factor
          average_sentence_length = self.average_sentence_length

          vocab_size = token_prob.size.to_f
          threshold = 1 - (1 - 1 / vocab_size)**average_sentence_length
          alpha = token_prob.count { |_token, prob| prob > threshold } / vocab_size
          z = 0.5 * vocab_size
          (1 - alpha) / (alpha * z)
        end

        # Python keeps unique unit vectors and scores them with one matrix-vector
        # product. Every row is scored on its own here, so equal rows still get equal
        # scores; only rows that can reach the top_k are scored exactly.
        def build_vector_index(vectors)
          @row_to_unique = []
          unique_index = {}
          @unique_unit_vectors = []
          vectors.each do |vector|
            norm = Float32.round(Math.sqrt(Float32.pairwise_sum(Float32.round_all(vector.map { |v| v * v }))))
            unit = Float32.round_all(vector.map { |v| v / ((norm > 0) ? norm : 1.0) }).freeze
            @row_to_unique << (unique_index[unit] ||= @unique_unit_vectors.push(unit).size - 1)
          end
          @unique_unit_vectors.freeze
          @row_to_unique.freeze
          @native_index = Native::USIFIndex.new(@unique_unit_vectors.flatten, @row_to_unique) if defined?(Native::USIFIndex)
        end

        def scores_near_top_k(unit, top_k)
          return @native_index.scores_near_top_k(unit, top_k, SCORE_ERROR_BOUND) if @native_index

          approximate = approximate_scores(unit)
          approximate_by_row = @row_to_unique.map { |u| approximate[u] }
          limit = approximate_by_row.min([top_k, approximate_by_row.size].min).last + (2 * SCORE_ERROR_BOUND)

          exact = {}
          candidates = approximate_by_row.each_index.select { |i| approximate_by_row[i] <= limit }
          scores = candidates.map do |i|
            u = @row_to_unique[i]
            exact[u] ||= Float32.round(1.0 - Float32.sgemv_row(@unique_unit_vectors[u], unit))
          end
          [candidates, scores]
        end

        def approximate_scores(unit)
          x0, x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21, x22,
            x23, x24, x25, x26, x27, x28, x29, x30, x31, x32, x33, x34 = unit
          @unique_unit_vectors.map do |r|
            1.0 - (r[0] * x0 + r[1] * x1 + r[2] * x2 + r[3] * x3 + r[4] * x4 + r[5] * x5 + r[6] * x6 + r[7] * x7 +
              r[8] * x8 + r[9] * x9 + r[10] * x10 + r[11] * x11 + r[12] * x12 + r[13] * x13 + r[14] * x14 +
              r[15] * x15 + r[16] * x16 + r[17] * x17 + r[18] * x18 + r[19] * x19 + r[20] * x20 + r[21] * x21 +
              r[22] * x22 + r[23] * x23 + r[24] * x24 + r[25] * x25 + r[26] * x26 + r[27] * x27 + r[28] * x28 +
              r[29] * x29 + r[30] * x30 + r[31] * x31 + r[32] * x32 + r[33] * x33 + r[34] * x34)
          end
        end

        def weight(token, pos_tag)
          weight = a / (0.5 * a + token_prob.fetch(token, min_prob))
          if pos_tag.start_with?("NN")
            1.2 * weight
          elsif pos_tag.start_with?("JJ")
            1.05 * weight
          elsif pos_tag.start_with?("VB")
            0.7 * weight
          else
            weight
          end
        end

        def embed_fdc_ingredients
          fdc_ingredients.map do |fdc|
            embed(fdc.embedding_tokens, fdc.embedding_pos_tags, fdc.embedding_weights).first
          end
        end

        # Returns the embedding and whether it is float32 (NumPy returns a float64 array
        # when no token is in the vocabulary).
        def embed(tokens, pos_tags, phrase_weight)
          tokens_in_vocab = tokens.zip(pos_tags, phrase_weight).select { |t, _, _| embeddings.include?(t) }

          return [[0.0 + a] * embeddings_dimension, false] if tokens_in_vocab.empty?

          token_vectors = tokens_in_vocab.map { |token, _, _| embeddings[token] }
          squares = token_vectors.map { |vector| Float32.round_all(vector.map { |v| v * v }) }
          norms = Float32.column_sums(squares).map { |sum| Float32.round(Math.sqrt(sum)) }
          inverse_norms = Float32.round_all(norms.map { |norm| 1.0 / norm })
          weighted = tokens_in_vocab.each_with_index.map do |(token, pos_tag, token_phrase_weight), i|
            scalar = Float32.round(token_phrase_weight * weight(token, pos_tag))
            normalised = Float32.round_all(token_vectors[i].each_with_index.map { |v, j| v * inverse_norms[j] })
            Float32.round_all(normalised.map { |v| scalar * v })
          end
          count = weighted.size
          [Float32.round_all(Float32.column_sums(weighted).map { |sum| sum / count }), true]
        end
      end
    end
  end
end
