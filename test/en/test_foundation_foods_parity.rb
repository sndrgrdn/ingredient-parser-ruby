# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

# Oracle: script/fixtures/foundation_foods_fixture.py, which runs Python's
# match_foundation_foods under PYTHONHASHSEED=0 on a sample of the names the parser
# produces for the training sentences and the corpus lines.
class TestFoundationFoodsParity < Minitest::Test
  FoundationFoods = IngredientParser::En::FoundationFoods
  FIXTURE = JSON.parse(
    Zlib::GzipReader.open(
      File.expand_path("../fixtures/foundation_foods/match_foundation_foods.json.gz", __dir__), &:read
    )
  ).freeze
  FIELDS = %w[text confidence fdc_id category data_type url name_index].freeze
  THRESHOLDS = {
    top_k: 50, bm25_usif_agreement: 0.25, top_pc_diff: 0.01, semantic_score: 0.275, dataset_preference_size: 3,
    score_error_bound: 1e-5, floor_distance: 1e-30
  }.freeze

  def test_match_foundation_foods_matches_python
    FIXTURE.fetch("cases").each do |c|
      ff = FoundationFoods.match_foundation_foods(c["tokens"], c["pos_tags"], 0)
      actual = ff && FIELDS.to_h { |field| [field, ff.public_send(field)] }
      message = "#{c["tokens"].inspect} #{c["pos_tags"].inspect} #{c["categories"].inspect}"
      if c["expected"].nil?
        assert_nil actual, message
      else
        assert_equal c["expected"], actual, message
        assert_equal [c["expected"]["confidence"]].pack("G"), [actual["confidence"]].pack("G"), message
      end
    end
  end

  def test_fixture_covers_every_path
    categories = FIXTURE.fetch("cases").flat_map { |c| c["categories"] }.uniq
    %w[
      override no_prepared_tokens no_embedding_tokens no_embedding_tokens_no_bm25 consistent_top_result
      fuzzy no_fuzzy matched rejected_close_scores rejected_tied_top_score rejected_poor_quality
      hash_seed_dependent usif_tie_at_top_k fuzzy_tie_at_top_n non_ascii_token test_sentence
    ].each { |category| assert_includes categories, category }
  end

  def test_expf_matches_apple_libm
    FIXTURE.dig("kernels", "expf").each do |x, expected|
      assert_equal [expected].pack("G"), [FoundationFoods::Float32.expf(x)].pack("G"), x.to_s
    end
  end

  def test_sdot_matches_accelerate
    FIXTURE.dig("kernels", "sdot").each do |vector, expected|
      assert_equal expected, FoundationFoods::Float32.sdot(vector, vector), vector.inspect
    end
  end

  def test_str_hash_matches_python_with_hash_seed_zero
    {
      "salt" => 6928186764915103216,
      "créme" => -6692434730361468040,
      "a" * 20 => 3291541819775287794,
      "€" => -5529981157763016009
    }.each { |text, expected| assert_equal expected, FoundationFoods::PythonSet.str_hash(text), text }
  end

  def test_union_iterates_like_a_python_set
    # list(set(a) | set(b)) under PYTHONHASHSEED=0.
    assert_equal ["salt", "pepper", "black", "spice", "raw"],
      FoundationFoods::PythonSet.union(["salt", "pepper"], ["spice", "pepper", "black", "raw"])
    assert_equal [2709977, 2346409, 170106, 2258588],
      FoundationFoods::PythonSet.union([2258588, 170106], [2346409, 2709977, 170106])
  end

  def test_override_is_shared_and_takes_the_name_index
    first = FoundationFoods.match_foundation_foods(["salt"], ["NN"], 0)
    second = FoundationFoods.match_foundation_foods(["salt"], ["NN"], 3)
    assert_same first, second
    assert_equal 3, first.name_index
  ensure
    first&.name_index = 0
  end

  def test_native_matcher_raises_on_malformed_input
    skip "native extension not loaded" unless defined?(IngredientParser::Native::FoundationFoodMatcher)

    assert_raises(ArgumentError) do
      IngredientParser::Native::FoundationFoodMatcher.new({"salt" => 0}, [[0.0]], [1], [0], [["salt"]],
        [["NN"]], [[1.0]], {}, THRESHOLDS)
    end
    assert_raises(KeyError) do
      IngredientParser::Native::FoundationFoodMatcher.new({"salt" => 0}, [[0.0] * 35], [1], [0], [["pepper"]],
        [["NN"]], [[1.0]], {}, THRESHOLDS)
    end
    assert_raises(KeyError) do
      IngredientParser::Native::FoundationFoodMatcher.new({"salt" => 0}, [[0.0] * 35], [1], [0], [["salt"]],
        [["NN"]], [[1.0]], {}, THRESHOLDS.except(:top_k))
    end
    matcher = FoundationFoods.send(:native_matcher)
    assert_raises(ArgumentError) { matcher.best_match(["salt"], [], [], [], true) }
  end

  def test_top_k_indices_keeps_ties_with_the_top_kth
    assert_equal [1, 3, 0, 2],
      FoundationFoods::Utils.top_k_indices([0.5, 0.1, 0.5, 0.2, 0.9], 3, bigger_is_better: false)
    assert_equal [4, 0, 2], FoundationFoods::Utils.top_k_indices([0.5, 0.1, 0.5, 0.2, 0.9], 2, bigger_is_better: true)
  end
end
