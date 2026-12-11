# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

module IngredientParser
  class TestCRFInferenceParity < Minitest::Test
    MODEL_FILE = File.join(DATA_DIR, "model.en.json.gz")
    FIXTURE_FILE = File.expand_path("fixtures/inference/sentences.json.gz", __dir__)
    MODES = {
      "default" => {},
      "expect_name_false" => {expect_name_in_output: false},
      "unconstrained" => {constrain_transitions: false}
    }.freeze
    # The fixture was made by Python on arm64-darwin. Raw scores go through the C library's
    # exp and log1p, and another libm, or Ruby < 4.0 without Math.log1p, moves them by up to
    # 5.7e-14 (docs/parity.md, "Platform maths"). Labels must still match exactly.
    FIXTURE_LIBM = RUBY_PLATFORM.start_with?("arm64-darwin") && Math.respond_to?(:log1p)
    SCORE_TOLERANCE = 1e-12

    def self.tagger
      @tagger ||= CRFInference.new(MODEL_FILE)
    end

    def self.cases
      @cases ||= JSON.parse(Zlib.gunzip(File.binread(FIXTURE_FILE)))
    end

    MODES.each do |mode, kwargs|
      define_method(:"test_matches_python_#{mode}") do
        self.class.cases.each do |c|
          result = tagger.tag_from_features(c["features"], **kwargs)
          expected = c[mode]
          message = "#{mode}: #{c["sentence"]}"
          assert_equal expected["labels"], result.map(&:first), message
          expected_scores = expected["scores"].map { |hex| Float(hex) }
          actual_scores = result.map(&:last)
          if FIXTURE_LIBM
            assert_equal expected_scores, actual_scores, message
          else
            expected_scores.zip(actual_scores) do |expected_score, actual_score|
              assert_in_delta expected_score, actual_score, SCORE_TOLERANCE, message
            end
          end
        end
      end
    end

    def test_marginals_cover_every_label_and_sum_to_one
      features = self.class.cases.first["features"]
      tagger.tag_from_features(features)
      marginals = tagger.model.marginals
      assert_equal features.size, marginals.size
      marginals.each do |row|
        assert_equal tagger.model.n_labels, row.size
        assert_in_delta 1.0, row.sum, 1e-5
      end
    end

    def test_marginal_with_exclusions_returns_best_remaining_label
      tagger.tag_from_features(self.class.cases.first["features"])
      row = tagger.model.marginals[0]
      best_idx = row.index(row.max)
      best_label = tagger.model.idx_to_label[best_idx]

      assert_equal [best_label, row.max], tagger.marginal_with_exclusions(0, Set[])
      label, score = tagger.marginal_with_exclusions(0, Set[best_label])
      refute_equal best_label, label
      assert_equal row.each_with_index.reject { |_, i| i == best_idx }.map(&:first).max, score
    end

    def test_marginal_with_exclusions_rejects_excluding_every_label
      tagger.tag_from_features(self.class.cases.first["features"])
      error = assert_raises(ArgumentError) do
        tagger.marginal_with_exclusions(0, tagger.model.label_to_idx.keys.to_set)
      end
      assert_match(/all labels have been excluded/, error.message)
    end

    def test_concurrent_tagging_matches_sequential
      cases = self.class.cases.first(40)
      expected = cases.map { |c| tagger.tag_from_features(c["features"]) }
      results = Array.new(4) { Thread.new { cases.map { |c| tagger.tag_from_features(c["features"]) } } }.map(&:value)
      results.each { |result| assert_equal expected, result }
    end

    def test_feature_strings_produced_twice_count_once
      features = self.class.cases.first["features"]
      token = features[0]
      stem = token.fetch("stem")
      duplicated = features.dup
      duplicated[0] = token.merge("stem:#{stem}" => true)

      assert_equal tagger.tag_from_features(features), tagger.tag_from_features(duplicated)
    end

    def test_feature_values_are_converted_with_to_s
      features = self.class.cases.first["features"]
      expected = tagger.tag_from_features(features)
      converted = features.map do |token|
        token.transform_values { |value| (value.is_a?(String) && value.match?(/\A(0|[1-9]\d*)\z/)) ? Integer(value) : value }
      end
      refute_equal features, converted

      assert_equal expected, tagger.tag_from_features(converted)
    end

    def test_rejects_token_features_that_are_not_a_hash
      assert_raises(TypeError, NoMethodError) { tagger.tag_from_features(["not a hash"]) }
    end

    def test_marginals_match_returned_scores
      c = self.class.cases.first
      result = tagger.tag_from_features(c["features"], expect_name_in_output: false)
      marginals = tagger.model.marginals
      result.each_with_index do |(label, score), t|
        assert_equal score, marginals[t][tagger.model.label_to_idx.fetch(label)]
      end
    end

    def test_inspect
      assert_equal "CRFInference(model_file='#{MODEL_FILE}', combined_name_labels=false)", tagger.inspect
      assert_match(/\AViterbiInference\(labels=\['B_NAME_TOK', 'COMMENT', /, tagger.model.inspect)
    end

    private

    def tagger
      self.class.tagger
    end
  end
end
