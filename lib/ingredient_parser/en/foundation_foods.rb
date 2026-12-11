# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      autoload :BM25, "ingredient_parser/en/foundation_foods/bm25"
      autoload :Constants, "ingredient_parser/en/foundation_foods/constants"
      autoload :FDCIngredient, "ingredient_parser/en/foundation_foods/fdc_ingredient"
      autoload :FDCIngredientMatch, "ingredient_parser/en/foundation_foods/fdc_ingredient_match"
      autoload :Float32, "ingredient_parser/en/foundation_foods/float32"
      autoload :FuzzyEmbeddingMatcher, "ingredient_parser/en/foundation_foods/fuzzy_embedding_matcher"
      autoload :IngredientToken, "ingredient_parser/en/foundation_foods/ingredient_token"
      autoload :PythonSet, "ingredient_parser/en/foundation_foods/python_set"
      autoload :TokenizedFDCDescription, "ingredient_parser/en/foundation_foods/tokenized_fdc_description"
      autoload :USIF, "ingredient_parser/en/foundation_foods/usif"
      autoload :Utils, "ingredient_parser/en/foundation_foods/utils"

      TOP_K = 50
      BM25_USIF_AGREENMENT_THRESHOLD = 0.25
      TOP_PC_DIFF_THRESHOLD = 0.01
      SEMANTIC_SCORE_THRESHOLD = 0.275
      DATASET_PREFERENCE = {
        "survey_fndds_food" => 2,
        "sr_legacy_food" => 1,
        "foundation_food" => 0
      }.freeze

      MatchQuality = Data.define(:quality, :reason)

      MATCH_CACHE_SIZE = 4096
      RANKERS_MUTEX = Mutex.new
      MATCH_CACHE_MUTEX = Mutex.new
      private_constant :MATCH_CACHE_SIZE, :RANKERS_MUTEX, :MATCH_CACHE_MUTEX

      @match_cache = {}

      module_function

      def match_foundation_foods(tokens, pos_tags, name_idx)
        name_tokens = tokens.first(pos_tags.size).zip(pos_tags).map do |token, tag|
          IngredientToken.new(token: token, pos_tag: tag)
        end

        name_tokens = Utils.strip_ambiguous_leading_adjectives(name_tokens)
        IngredientParser.logger&.debug { "Matching FDC ingredient for ingredient name tokens: #{Common.py_repr(tokens)}" }
        prepared_tokens = Utils.prepare_tokens(name_tokens)
        if prepared_tokens.empty?
          IngredientParser.logger&.debug { "Ingredient name has no tokens valid for matching." }
          return nil
        end
        IngredientParser.logger&.debug { "Prepared tokens: [#{prepared_tokens.map(&:inspect).join(", ")}]." }

        prepared_token_tokens = prepared_tokens.map(&:token)

        if (match = Constants::FOUNDATION_FOOD_OVERRIDES[prepared_token_tokens])
          IngredientParser.logger&.debug { "Returning FDC ingredient from override list." }
          match.name_index = name_idx
          return match
        end

        embeddings = Loaders.load_embeddings_model
        normalised_embeddings_tokens = prepared_tokens.select { |t| embeddings.include?(t.token) }
        has_token_in_embeddings = !normalised_embeddings_tokens.empty?
        unless has_token_in_embeddings
          IngredientParser.logger&.debug do
            "Skipping semantic rankers (uSIF, Fuzzy) because ingredient name " \
              "does not contain any tokens present in the embeddings model."
          end
        end

        not_raw = prepared_token_tokens.any? do |t|
          Constants::NON_RAW_FOOD_VERB_STEMS.include?(t) || Constants::NON_RAW_FOOD_NOUN_STEMS.include?(t)
        end
        unless not_raw
          IngredientParser.logger&.debug { "Biasing tokens towards raw FDC ingredients." }
          prepared_tokens << IngredientToken.new(token: "raw", pos_tag: "JJ")
          normalised_embeddings_tokens << IngredientToken.new(token: "raw", pos_tag: "JJ")
        end

        fdc, confidence = cached_best_match(prepared_tokens) do
          best_match(prepared_tokens, normalised_embeddings_tokens, has_token_in_embeddings)
        end
        fdc && foundation_food(fdc, confidence, name_idx)
      end

      # The best FDC ingredient and its confidence, or nil. Depends only on the
      # prepared tokens, so results are memoised.
      def best_match(prepared_tokens, normalised_embeddings_tokens, has_token_in_embeddings)
        if !IngredientParser.logger && (matcher = native_matcher)
          row, confidence = matcher.best_match(
            prepared_tokens.map(&:token), prepared_tokens.map(&:pos_tag),
            normalised_embeddings_tokens.map(&:token), normalised_embeddings_tokens.map(&:pos_tag),
            has_token_in_embeddings
          )
          return row && [Utils.load_fdc_ingredients[row], confidence]
        end

        bm25_matches = get_bm25_ranker.rank_matches(prepared_tokens, TOP_K)

        unless has_token_in_embeddings
          return nil if bm25_matches.empty?

          return [bm25_matches[0].fdc, 1.0]
        end

        usif_matches = get_usif_ranker.rank_matches(normalised_embeddings_tokens, TOP_K)

        if (fdc = consistent_top_result(bm25_matches, usif_matches))
          IngredientParser.logger&.debug { "BM25 and uSIF rankers agree on best match: fdc.fdc_id=#{fdc.fdc_id}" }
          return [fdc, 1.0]
        end

        fuzzy_matches = []
        bm25_usif_agreement = estimate_bm25_usif_agreement(bm25_matches, usif_matches)
        if has_token_in_embeddings && bm25_usif_agreement < BM25_USIF_AGREENMENT_THRESHOLD
          candidate_fdc_ids = PythonSet.union(usif_matches.map { |m| m.fdc.fdc_id }, bm25_matches.map { |m| m.fdc.fdc_id })
          IngredientParser.logger&.debug do
            "BM25 and uSIF ranker alignment is below threshold " \
              "(bm25_usif_agreement=#{format("%.4f", bm25_usif_agreement)} < " \
              "BM25_USIF_AGREENMENT_THRESHOLD=#{format("%f", BM25_USIF_AGREENMENT_THRESHOLD)})."
          end
          IngredientParser.logger&.debug { "Using FuzzyMatcher on top #{TOP_K} matches from BM25 and uSIF to arbitrate." }

          fuzzy_matches = get_fuzzy_ranker.rank_matches(normalised_embeddings_tokens, fdc_ids: candidate_fdc_ids)
        end

        fused_matches = fuse_results(bm25_matches, fuzzy_matches, usif_matches, top_n: TOP_K)
        best_match = fused_matches[0]

        top_pc_diff = percent_difference(fused_matches[0].score, fused_matches[1].score)
        if best_match.score < 0.95 && top_pc_diff > 0 && top_pc_diff <= TOP_PC_DIFF_THRESHOLD
          IngredientParser.logger&.debug { "No FDC ingredients found with good enough match." }
          return nil
        end

        if top_pc_diff == 0
          matches_with_top_score = fused_matches.count { |m| m.score == best_match.score }
          if matches_with_top_score > DATASET_PREFERENCE.size
            IngredientParser.logger&.debug do
              "Top score shared by #{matches_with_top_score} FDC entries therefore cannot determine match."
            end
            return nil
          end
        end

        match_quality = determine_match_quality(best_match, usif_matches, fuzzy_matches)
        if match_quality.quality == "poor"
          IngredientParser.logger&.debug do
            "Rejected best match of #{Common.py_repr(best_match.fdc.description)} because #{match_quality.reason}."
          end
          return nil
        end

        [best_match.fdc, best_match.score]
      end

      def cached_best_match(prepared_tokens)
        key = prepared_tokens.dup.freeze
        MATCH_CACHE_MUTEX.synchronize do
          return @match_cache[key] if @match_cache.key?(key)
        end

        result = yield
        MATCH_CACHE_MUTEX.synchronize do
          @match_cache.clear if @match_cache.size >= MATCH_CACHE_SIZE
          @match_cache[key] = result
        end
      end

      def consistent_top_result(bm25_matches, usif_matches)
        return nil if bm25_matches.empty? || usif_matches.empty?

        best_matches = Set.new
        [bm25_matches, usif_matches].each do |matches|
          best_matches << matches[0].fdc
          best_score = matches[0].score
          matches.drop(1).each do |m|
            break unless (m.score - best_score).abs <= 1e-12

            best_matches << m.fdc
          end
        end

        (best_matches.size == 1) ? best_matches.first : nil
      end

      def percent_difference(score1, score2)
        return 0 if score1 == score2

        max_score = [score1, score2].max
        min_score = [score1, score2].min
        (max_score - min_score) / max_score
      end

      def estimate_bm25_usif_agreement(bm25_matches, usif_matches, p: 0.95)
        raise ArgumentError, "p should be between 0 and 1. Provided value is #{Common.py_repr(p)}." if p < 0 || p > 1

        bm25_ids = bm25_matches.first(TOP_K).map { |m| m.fdc.fdc_id }
        usif_ids = usif_matches.first(TOP_K).map { |m| m.fdc.fdc_id }

        bm25_set = Set.new
        usif_set = Set.new
        rbo_sum = 0
        (1..bm25_ids.size).each do |depth|
          bm25_set << bm25_ids[depth - 1]
          usif_set << usif_ids[depth - 1]

          overlap = (bm25_set & usif_set).size
          agreement = overlap.fdiv(depth)
          rbo_sum += agreement * (p**depth)
        end

        (1 - p) * rbo_sum
      end

      def estimate_ranker_confidence(scores)
        n = scores.size
        return 0 if n < 2

        sorted_scores = scores.sort.reverse
        max_score = sorted_scores[0]
        second_max = sorted_scores.find { |score| score != max_score } || 0

        gap = max_score - second_max
        relative_gap = gap / max_score

        distribution_factor = 1.0
        if n > 2
          remaining_scores = sorted_scores.drop(1)
          count = n - 1
          remaining_mean = fsum(remaining_scores) / count
          if remaining_mean > 0
            remaining_std = Math.sqrt(fsum(remaining_scores.map { |x| (x - remaining_mean)**2 }) / count)
            cv = remaining_std / remaining_mean
            distribution_factor = 1.0 / (1.0 + cv)
          end
        end

        0.7 * relative_gap + 0.3 * distribution_factor
      end

      def normalize_scores(scores)
        return [] if scores.empty?

        min = scores.min
        max = scores.max

        return [0.5] * scores.size if min == max

        range_val = max - min
        return scores.map { |score| (score - min) / range_val } if range_val >= 1e-9

        scores.map do |s|
          clipped = ((s - min) / range_val > 0.0) ? (s - min) / range_val : 0.0
          (clipped < 1.0) ? clipped : 1.0
        end
      end

      def fuse_results(bm25_matches, fuzzy_matches, usif_matches, top_n: 100)
        bm25_matches = bm25_matches.first(top_n)
        usif_matches = usif_matches.first(top_n)
        fuzzy_matches = fuzzy_matches.first(top_n)

        bm25_normalized = normalize_scores(bm25_matches.map(&:score))
        usif_normalized = normalize_scores(usif_matches.map(&:score))
        fuzzy_normalized = normalize_scores(fuzzy_matches.map(&:score))

        bm25_conf = estimate_ranker_confidence(bm25_normalized)
        fuzzy_conf = estimate_ranker_confidence(fuzzy_normalized)
        usif_conf = estimate_ranker_confidence(usif_normalized)
        total_conf = bm25_conf + usif_conf + fuzzy_conf
        bm25_conf = bm25_conf / total_conf * 3
        fuzzy_conf = fuzzy_conf / total_conf * 3
        usif_conf = usif_conf / total_conf * 3
        IngredientParser.logger&.debug do
          format("Ranker confidences: BM25=%.4f, uSIF=%.4f, Fuzzy=%.4f.", bm25_conf, usif_conf, fuzzy_conf)
        end

        usif_dict = usif_matches.zip(usif_normalized).to_h { |match, score| [match.fdc.fdc_id, score] }
        bm25_dict = bm25_matches.zip(bm25_normalized).to_h { |match, score| [match.fdc.fdc_id, score] }
        fuzzy_dict = fuzzy_matches.zip(fuzzy_normalized).to_h { |match, score| [match.fdc.fdc_id, score] }

        fdc_entries = bm25_matches.to_h { |m| [m.fdc.fdc_id, m.fdc] }
        fdc_entries.update(usif_matches.to_h { |m| [m.fdc.fdc_id, m.fdc] })

        scored_matches = fdc_entries.values.each_with_index.map do |fdc, idx|
          fused_score = bm25_conf * bm25_dict.fetch(fdc.fdc_id, 0) + usif_conf * (1 - usif_dict.fetch(fdc.fdc_id, 1))
          fused_score += fuzzy_conf * (1 - fuzzy_dict.fetch(fdc.fdc_id, 1)) if fuzzy_conf > 0

          [Common.py_round(fused_score / 3, 6), DATASET_PREFERENCE.fetch(fdc.data_type), -idx, fdc]
        end

        scored_matches.sort_by { |score, rank, neg_idx, _| [-score, -rank, -neg_idx] }.map do |score, _, _, fdc|
          FDCIngredientMatch.new(fdc: fdc, score: score)
        end
      end

      def determine_match_quality(best_match, usif_matches, fuzzy_matches)
        usif_match = get_matching_fdc_score(best_match.fdc.fdc_id, usif_matches)
        fuzzy_match = get_matching_fdc_score(best_match.fdc.fdc_id, fuzzy_matches)

        usif_score = usif_match ? usif_match.score : 1
        fuzzy_score = fuzzy_match ? fuzzy_match.score : 1
        best_semantic_score = (fuzzy_score < usif_score) ? fuzzy_score : usif_score
        if best_semantic_score > SEMANTIC_SCORE_THRESHOLD
          return MatchQuality.new(
            quality: "poor",
            reason: "best semantic score greater than threshold " \
              "(best_semantic_score=#{format("%.4f", best_semantic_score)} > " \
              "SEMANTIC_SCORE_THRESHOLD=#{Common.py_repr(SEMANTIC_SCORE_THRESHOLD)})"
          )
        end

        MatchQuality.new(quality: "good", reason: "")
      end

      def get_matching_fdc_score(fdc_id, matches)
        matches.find { |match| match.fdc.fdc_id == fdc_id }
      end

      def get_bm25_ranker
        RANKERS_MUTEX.synchronize do
          @bm25_ranker ||= begin
            IngredientParser.logger&.debug { "Initializing BM25 ranker." }
            BM25.new(Utils.load_fdc_ingredients, 1.5, 0.75)
          end
        end
      end

      def get_usif_ranker
        RANKERS_MUTEX.synchronize do
          @usif_ranker ||= begin
            IngredientParser.logger&.debug { "Initializing uSIF ranker." }
            USIF.new(Loaders.load_embeddings_model, Utils.load_fdc_ingredients)
          end
        end
      end

      def get_fuzzy_ranker
        RANKERS_MUTEX.synchronize do
          @fuzzy_ranker ||= begin
            IngredientParser.logger&.debug { "Initializing Fuzzy ranker." }
            FuzzyEmbeddingMatcher.new(Loaders.load_embeddings_model, Utils.load_fdc_ingredients)
          end
        end
      end

      # The BM25, uSIF and fuzzy rankers and their fusion in one native call. Skipped
      # while a logger is set, because only the Ruby rankers log their decisions.
      def native_matcher
        return unless defined?(Native::FoundationFoodMatcher)

        RANKERS_MUTEX.synchronize { return @native_matcher if @native_matcher }

        embeddings = Loaders.load_embeddings_model
        fdc_ingredients = Utils.load_fdc_ingredients
        matcher = Native::FoundationFoodMatcher.new(
          embeddings.index, embeddings.vectors,
          fdc_ingredients.map(&:fdc_id), fdc_ingredients.map { |fdc| DATASET_PREFERENCE.fetch(fdc.data_type) },
          fdc_ingredients.map(&:embedding_tokens), fdc_ingredients.map(&:embedding_pos_tags),
          fdc_ingredients.map(&:embedding_weights), get_bm25_ranker.postings,
          {
            top_k: TOP_K,
            bm25_usif_agreement: BM25_USIF_AGREENMENT_THRESHOLD,
            top_pc_diff: TOP_PC_DIFF_THRESHOLD,
            semantic_score: SEMANTIC_SCORE_THRESHOLD,
            dataset_preference_size: DATASET_PREFERENCE.size,
            score_error_bound: USIF::SCORE_ERROR_BOUND,
            floor_distance: FuzzyEmbeddingMatcher::FLOOR_DISTANCE
          }
        )
        RANKERS_MUTEX.synchronize { @native_matcher ||= matcher }
      end

      def foundation_food(fdc, confidence, name_idx)
        FoundationFood.new(
          text: fdc.description,
          confidence: confidence,
          fdc_id: fdc.fdc_id,
          category: fdc.category,
          data_type: fdc.data_type,
          name_index: name_idx
        )
      end

      # Python math.fsum: the correctly rounded sum.
      def fsum(values)
        Units::Arithmetic.py_float(values.sum(Rational(0)) { |value| Rational(value) })
      end
      private_class_method :best_match, :cached_best_match, :native_matcher, :foundation_food, :fsum
    end
  end
end
