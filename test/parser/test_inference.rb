# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestNumpyCRFInference < Minitest::Test
    class RecordingLogger
      attr_reader :messages

      def initialize
        @messages = []
      end

      def debug(message = nil)
        @messages << (block_given? ? yield : message)
      end
    end

    MODEL_FILE = File.join(DATA_DIR, "model.en.json.gz")

    def test_model_file_format
      error = assert_raises(ArgumentError) do
        CRFInference.new("test/path.json")
      end
      assert_match(/Model must be a .json.gz file./, error.message)
    end

    def test_single_NAME_VAR_group
      labels = ["QTY", "UNIT", "NAME_VAR", "COMMENT", "NAME_VAR", "B_NAME_TOK"]
      scores = [0.0] * labels.size
      model = CRFInference.new(MODEL_FILE)
      logger = RecordingLogger.new
      with_logger(logger) do
        model.send(:detect_invalid_label_sequence, labels, scores)
      end
      assert_equal(
        "Invalid label sequence for NAME_VAR label: NAME_VAR groups not " \
        "separated by NAME_SEP or PUNC. Parsed names may be incorrect.",
        logger.messages.last
      )
    end

    def test_NAME_MOD_with_single_B_NAME_TOK
      labels = ["QTY", "UNIT", "NAME_MOD", "NAME_MOD", "NAME_SEP", "B_NAME_TOK"]
      scores = [0.0] * labels.size
      model = CRFInference.new(MODEL_FILE)
      logger = RecordingLogger.new
      with_logger(logger) do
        model.send(:detect_invalid_label_sequence, labels, scores)
      end
      assert_equal(
        "Invalid label sequence for NAME_MOD label: NAME_MOD is not " \
        "followed by at least 2 NAME_VAR or 2 B_NAME_TOK. " \
        "Parsed names may be incorrect.",
        logger.messages.last
      )
    end

    def test_no_marginals
      model = CRFInference.new(MODEL_FILE)
      error = assert_raises(ArgumentError) do
        model.marginal("QTY", 0)
      end
      assert_match(/Cannot return marginals/, error.message)
    end

    private

    def with_logger(logger)
      previous = IngredientParser.logger
      IngredientParser.logger = logger
      yield
    ensure
      IngredientParser.logger = previous
    end
  end
end
