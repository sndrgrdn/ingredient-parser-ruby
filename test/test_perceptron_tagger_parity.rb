# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

class TestPerceptronTaggerParity < Minitest::Test
  FIXTURES = File.expand_path("fixtures/nltk", __dir__)
  PerceptronTagger = IngredientParser::PerceptronTagger

  INGREDIENT_TAGDICT = JSON.parse(
    Zlib::GzipReader.open(File.join(IngredientParser::DATA_DIR, "ingredient_tagdict.json.gz"), &:read)
  ).freeze

  def setup
    @tagger = PerceptronTagger.new(extra_tagdict: INGREDIENT_TAGDICT)
  end

  # Tokens that the Python PreProcessor passes to pos_tag for 2000 training
  # sentences, with the tags from get_pos_tagger() with and without the tagdict.
  def test_matches_python_tagger_on_training_sentences
    each_row("pos_tags.jsonl.gz") do |row|
      tokens = row["tokens"]
      assert_equal row["tags"], @tagger.tag(tokens).map(&:last), tokens.join(" ")
      assert_equal row["tags_without_tagdict"], @tagger.tag(tokens, use_tagdict: false).map(&:last), tokens.join(" ")
    end
  end

  # Tokens of FDC descriptions passed to tag_with_cache by load_fdc_ingredients.
  def test_tag_with_cache_matches_python
    @tagger.cache_context do |tagger|
      each_row("pos_tags_fdc.jsonl.gz") do |row|
        assert_equal row["tags"], tagger.tag_with_cache(row["tokens"]).map(&:last), row["tokens"].join(" ")
      end
    end
  end

  def test_cache_is_bounded_and_cleared
    tagger = PerceptronTagger.new(max_cache_size: 2, extra_tagdict: INGREDIENT_TAGDICT)
    rows = []
    each_row("pos_tags_fdc.jsonl.gz") { |row| rows << row if rows.size < 50 }
    tagger.cache_context do |t|
      rows.each { |row| assert_equal row["tags"], t.tag_with_cache(row["tokens"]).map(&:last) }
      assert_operator t.instance_variable_get(:@tag_cache).size, :<=, 3
    end
    assert_empty tagger.instance_variable_get(:@tag_cache)
  end

  def test_instances_share_model_but_not_tagdict
    other = PerceptronTagger.new
    assert_same @tagger.model, other.model
    assert_equal "VBN", @tagger.tagdict["pureed"]
    refute other.tagdict.key?("pureed")
    assert_equal "CD", other.tagdict["four"]
  end

  def test_tag_order_and_end_constant
    assert_equal ["-END-", "-END2-"], PerceptronTagger::END
    assert_equal @tagger.model.tags.sort.reverse, @tagger.model.tags
  end

  def test_normalize
    assert_equal "!HYPHEN", @tagger.send(:normalize, "half-cup")
    assert_equal "-x", @tagger.send(:normalize, "-X")
    assert_equal "!YEAR", @tagger.send(:normalize, "1999")
    assert_equal "!DIGITS", @tagger.send(:normalize, "²x")
    assert_equal "!DIGITS", @tagger.send(:normalize, "12")
    assert_equal "½", @tagger.send(:normalize, "½")
    assert_equal "", @tagger.send(:normalize, "")
  end

  def test_tags_tokens_in_other_encodings_like_utf8_tokens
    assert_raises(ArgumentError) { @tagger.tag(["caf\xE9", "x"]) }
    assert_equal @tagger.tag(%w[2 cups salt]), @tagger.tag(%w[2 cups salt].map { |token| token.encode("US-ASCII") })
  end

  def test_native_model_matches_ruby_prediction
    native = @tagger.model.native_model
    skip "native extension not loaded" unless native

    ruby_model = IngredientParser::AveragedPerceptron.allocate
    ruby_model.instance_variable_set(:@tags, @tagger.model.tags)
    ruby_model.instance_variable_set(:@n_tags, @tagger.model.n_tags)
    ruby_model.instance_variable_set(:@weights, @tagger.model.weights)
    [[], ["bias"], ["bias", "i word salt", "i suffix alt", ""], ["i word ½", "i pref1 ½"]].each do |features|
      assert_equal ruby_model.predict(features), @tagger.model.predict(features), features.inspect
    end
  end

  def test_native_model_rejects_bad_input_with_ruby_exceptions
    skip "native extension not loaded" unless defined?(IngredientParser::Native::PerceptronModel)

    model = IngredientParser::Native::PerceptronModel
    assert_raises(ArgumentError) { model.new(["NN"], {"bias" => [0]}) }
    assert_raises(ArgumentError) { model.new(["NN"], {"bias" => [1, 0.5]}) }
    assert_raises(ArgumentError) { model.new([], {}) }
    assert_raises(TypeError) { model.new(["NN"], {"bias" => ["0", 0.5]}) }
    native = model.new(["NN"], {"bias" => [0, 0.5]})
    assert_raises(ArgumentError) { native.tag(["a"], ["a"], [nil]) }
    assert_equal [0, nil], native.tag(["a", "b"], %w[-START- -START2- a b -END- -END2-], [nil, "DT"])
  end

  private

  def each_row(name, &)
    Zlib::GzipReader.open(File.join(FIXTURES, name)) { |gz| gz.each_line.map { |line| JSON.parse(line) }.each(&) }
  end
end
