# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      # ATIRE BM25 ranking of FDC ingredients.
      class BM25
        attr_reader :k1, :b, :avgdl, :doc_len, :corpus, :postings

        def initialize(fdc_ingredients, k1, b)
          @k1 = k1
          @b = b
          @avgdl = 0
          @doc_len = []
          @corpus = []
          @postings = {}
          initialize_postings(fdc_ingredients)
        end

        def corpus_size = doc_len.size

        def rank_matches(tokens, top_k)
          scores = Hash.new(0.0)
          shares_noun = {}

          tokens.each do |token|
            posting = postings[token.token]
            next unless posting

            indices, contributions = posting
            indices.each_with_index { |idx, i| scores[idx] += contributions[i] }
            indices.each { |idx| shares_noun[idx] = true } if token.pos_tag.start_with?("N")
          end

          candidates = shares_noun.keys.sort
          if candidates.empty?
            IngredientParser.logger&.debug do
              "BM25 ranker found no FDC entries that had a noun common with the ingredient name."
            end
            return []
          end

          candidate_scores = candidates.map { |idx| scores[idx] }
          order = Utils.top_k_indices(candidate_scores, top_k, bigger_is_better: true)
          order.first(top_k).map do |i|
            idx = candidates[i]
            FDCIngredientMatch.new(fdc: corpus[idx], score: scores[idx])
          end
        end

        private

        def initialize_postings(fdc_ingredients)
          @corpus = fdc_ingredients

          t2d = {}
          fdc_ingredients.each_with_index do |ingredient, i|
            doc_len << ingredient.tokens.size
            ingredient.tokens.each do |token|
              frequencies = (t2d[token] ||= Hash.new(0))
              frequencies[i] += 1
            end
          end

          mean = Common.py_mean(doc_len)
          @avgdl = (mean.denominator == 1) ? mean.numerator : Units::Arithmetic.py_float(mean)

          idf = t2d.transform_values { |ingredients| Math.log(corpus_size.fdiv(ingredients.size)) }

          denom_constant = doc_len.map { |length| k1 * ((1 - b) + ((b * length) / avgdl)) }
          t2d.each do |token, ingredients|
            indices = ingredients.keys
            contributions = ingredients.map do |idx, frequency|
              freq = frequency.to_f
              idf[token] + ((freq * (k1 + 1)) / (denom_constant[idx] + freq))
            end
            postings[token] = [indices.freeze, contributions.freeze].freeze
          end
        end
      end
    end
  end
end
