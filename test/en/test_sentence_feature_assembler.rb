# frozen_string_literal: true

require "test_helper"

# The native assembler must build the same feature Hashes as
# PreProcessor#assemble_features, in the same key order.
module TestEn
  class TestSentenceFeatureAssembler < Minitest::Test
    PreProcessor = IngredientParser::En::PreProcessor
    SENTENCES = [
      "1",
      "salt",
      "2 cups (500 g) flour, e.g. sifted, or 3 large eggs",
      "1 1/2 tablespoons Crème fraîche plus 2 tbsp. olive oil: for frying",
      "1 to 2 lb. ΑΣ potatoes, about 3 inches long",
      "4 x 400g cans chopped tomatoes"
    ].freeze

    def setup
      @native = PreProcessor.const_get(:NATIVE_FEATURE_ASSEMBLER)
      skip "native extension not loaded" unless @native
    end

    def test_matches_ruby_assembly
      SENTENCES.each do |sentence|
        processor = PreProcessor.new(sentence)
        assert_equal assemble_in_ruby(processor).map(&:to_a), assemble_natively(processor).map(&:to_a), sentence
      end
    end

    def test_returns_the_given_array_with_its_hashes_extended
      processor = PreProcessor.new("2 cups flour")
      features, pos_tags, whole = inputs(processor)
      first = features.first
      assert_same features, @native.assemble(features, pos_tags, whole)
      assert_same first, features.first
      assert_equal "!num+cup", features[1]["prev_stem+stem"]
    end

    def test_converts_non_string_values_with_to_s
      features = [{"stem" => :a, "pos" => 7, "segment" => nil, "is_unit" => nil}]
      @native.assemble(features, ["NN"], {})
      assert_equal "<BOS>+a", features[0]["prev_stem+stem"]
      assert_equal "False+False", features[0]["is_unit+prev_num"]
      assert_equal "7+", features[0]["pos+segment"]
    end

    def test_rejects_bad_input_with_ruby_exceptions
      assert_raises(ArgumentError) { @native.assemble([{}], [], {}) }
      assert_raises(TypeError) { @native.assemble([1], ["NN"], {}) }
      assert_raises(FrozenError) { @native.assemble([{}.freeze], ["NN"], {}) }
      error = assert_raises(KeyError) do
        @native.assemble([{"stem" => "!num"}, {"stem" => "x"}], %w[CD NN], {})
      end
      assert_equal 'key not found: "number_type"', error.message
    end

    private

    def inputs(processor)
      [
        processor.tokenized_sentence.map { |token| processor.send(:common_features, token) },
        processor.tokenized_sentence.map(&:pos_tag),
        processor.send(:whole_sentence_features)
      ]
    end

    def assemble_in_ruby(processor)
      processor.send(:assemble_features, *inputs(processor))
    end

    def assemble_natively(processor)
      @native.assemble(*inputs(processor))
    end
  end
end
