# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestExpectNameInOutput < Minitest::Test
    def test_enabled
      sentence = "1 cup, plus 2 tablespoons olive oil"
      tagger = En::Loaders.load_parser_model

      parsed = with_predict_sequence(tagger.model, -2 => ["B_NAME_TOK", 0.3], -1 => ["I_NAME_TOK", 0.2]) do
        IngredientParser.parse_ingredient(sentence, expect_name_in_output: true)
      end

      refute_equal [], parsed.name
    end

    def test_disabled
      sentence = "1 cup, plus 2 tablespoons olive oil"
      tagger = En::Loaders.load_parser_model

      parsed = with_predict_sequence(tagger.model, -2 => ["B_NAME_TOK", 0.3], -1 => ["I_NAME_TOK", 0.2]) do
        IngredientParser.parse_ingredient(sentence, expect_name_in_output: false)
      end

      assert_equal [], parsed.name
    end

    def test_disabled_name_not_separate
      sentence = "1 cup, plus 2 tablespoons olive or vegetable oil"
      tagger = En::Loaders.load_parser_model

      parsed = with_predict_sequence(
        tagger.model,
        -4 => ["NAME_VAR", 0.17],
        -3 => ["NAME_SEP", 0.25],
        -2 => ["NAME_VAR", 0.3],
        -1 => ["B_NAME_TOK", 0.2]
      ) do
        IngredientParser.parse_ingredient(sentence, expect_name_in_output: false, separate_names: false)
      end

      assert_equal [], parsed.name
    end

    def test_enabled_but_no_name
      sentence = "2 tablespoons"
      parsed = IngredientParser.parse_ingredient(sentence, expect_name_in_output: true)
      assert_equal [], parsed.name
    end

    private

    def with_predict_sequence(model, marginal_overrides)
      model.define_singleton_method(:predict_sequence) do |features_seq, constrain_transitions: true|
        n = features_seq.size
        marginals = Array.new(n) { Array.new(model.n_labels, 0.01) }
        marginal_overrides.each do |position, (label, score)|
          marginals[position][model.label_to_idx[label]] = score
        end
        model.marginals = marginals
        [["COMMENT"] * n, [0.5] * n]
      end
      yield
    ensure
      model.singleton_class.remove_method(:predict_sequence)
    end
  end

  class TestGuessIngredientName < Minitest::Test
    def test_simple
      inference = crf_inference_without_model(
        2 => {"B_NAME_TOK" => 0.3, "I_NAME_TOK" => 0.0, "NAME_SEP" => 0.0, "NAME_VAR" => 0.05, "NAME_MOD" => 0.07},
        3 => {"B_NAME_TOK" => 0.02, "I_NAME_TOK" => 0.35, "NAME_SEP" => 0.0, "NAME_VAR" => 0.15, "NAME_MOD" => 0.02}
      )

      labels = ["QTY", "UNIT", "COMMENT", "COMMENT"]
      scores = [1.0, 1.0, 0.6, 0.5]

      new_labels, new_scores = inference.send(:guess_ingredient_name, labels, scores)
      assert_equal ["QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK"], new_labels
      assert_equal [1.0, 1.0, 0.3, 0.35], new_scores
    end

    def test_below_threshold
      inference = crf_inference_without_model(
        2 => {"B_NAME_TOK" => 0.3, "I_NAME_TOK" => 0.0, "NAME_SEP" => 0.0, "NAME_VAR" => 0.05, "NAME_MOD" => 0.07},
        3 => {"B_NAME_TOK" => 0.02, "I_NAME_TOK" => 0.15, "NAME_SEP" => 0.0, "NAME_VAR" => 0.15, "NAME_MOD" => 0.02}
      )

      labels = ["QTY", "UNIT", "COMMENT", "COMMENT"]
      scores = [1.0, 1.0, 0.6, 0.5]

      new_labels, new_scores = inference.send(:guess_ingredient_name, labels, scores)
      assert_equal ["QTY", "UNIT", "B_NAME_TOK", "COMMENT"], new_labels
      assert_equal [1.0, 1.0, 0.3, 0.5], new_scores
    end

    def test_multiple_options
      inference = crf_inference_without_model(
        2 => {"B_NAME_TOK" => 0.3, "I_NAME_TOK" => 0.0, "NAME_SEP" => 0.0, "NAME_VAR" => 0.05, "NAME_MOD" => 0.07},
        3 => {"B_NAME_TOK" => 0.02, "I_NAME_TOK" => 0.27, "NAME_SEP" => 0.0, "NAME_VAR" => 0.15, "NAME_MOD" => 0.02},
        5 => {"B_NAME_TOK" => 0.3, "I_NAME_TOK" => 0.0, "NAME_SEP" => 0.0, "NAME_VAR" => 0.05, "NAME_MOD" => 0.07},
        6 => {"B_NAME_TOK" => 0.02, "I_NAME_TOK" => 0.52, "NAME_SEP" => 0.0, "NAME_VAR" => 0.15, "NAME_MOD" => 0.02},
        7 => {"B_NAME_TOK" => 0.22, "I_NAME_TOK" => 0.3, "NAME_SEP" => 0.0, "NAME_VAR" => 0.05, "NAME_MOD" => 0.07}
      )

      labels = ["QTY", "UNIT", "COMMENT", "COMMENT", "PUNC", "PREP", "PREP", "PREP"]
      scores = [1.0, 1.0, 0.6, 0.5, 1.0, 0.4, 0.45, 0.28]

      new_labels, new_scores = inference.send(:guess_ingredient_name, labels, scores)
      assert_equal(
        ["QTY", "UNIT", "COMMENT", "COMMENT", "PUNC", "B_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK"],
        new_labels
      )
      assert_equal [1.0, 1.0, 0.6, 0.5, 1.0, 0.3, 0.52, 0.3], new_scores
    end

    private

    # pytest patches NumpyCRFInference.load; allocate skips loading the model file.
    def crf_inference_without_model(marginals)
      inference = CRFInference.allocate
      inference.define_singleton_method(:marginal) do |label, position|
        marginals.fetch(position, {}).fetch(label, 0.0)
      end
      inference
    end
  end
end
