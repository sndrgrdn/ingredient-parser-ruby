# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

# Differential test against the Python PreProcessor: a fixed-seed sample of training
# and corpus sentences plus edge cases, from script/fixtures/preprocess_fixture.py.
# Feature dicts are compared as [key, value] pairs, so key order and value types count.
module TestEn
  class TestPreProcessorParity < Minitest::Test
    FIXTURE = File.expand_path("../fixtures/preprocess/preprocess.jsonl.gz", __dir__)
    PYTHON_ERRORS = {"ValueError" => ArgumentError, "IndexError" => IndexError, "KeyError" => KeyError}.freeze
    PreProcessor = IngredientParser::En::PreProcessor

    def self.records
      @records ||= Zlib::GzipReader.open(FIXTURE, encoding: Encoding::UTF_8) do |gz|
        gz.each_line.map { |line| JSON.parse(line) }
      end
    end

    def test_fixture_covers_sample_and_edge_cases
      sources = self.class.records.map { |record| record["source"] }.tally
      assert_equal 800, sources.except("edge").values.sum
      assert_operator sources.fetch("edge"), :>=, 20
    end

    def test_matches_python_preprocessor
      self.class.records.each do |record|
        label = "#{record["source"]} #{record["id"]}: #{record["sentence"].inspect}"
        if record.key?("error")
          assert_raises(PYTHON_ERRORS.fetch(record["error"]["class"]), label) { PreProcessor.new(record["sentence"]) }
          next
        end

        p = PreProcessor.new(record["sentence"])
        assert_equal record["normalised"], p.sentence, label
        assert_equal record["tokens"], p.tokenized_sentence.map(&:text), label
        assert_equal record["pos"], p.tokenized_sentence.map(&:pos_tag), label
        assert_equal record["singularised_indices"], p.singularised_indices, label

        if record.key?("features_error")
          assert_raises(PYTHON_ERRORS.fetch(record["features_error"]["class"]), label) { p.sentence_features }
        else
          assert_equal record["features"], p.sentence_features.map(&:to_a), label
        end
      end
    end

    def test_rejects_empty_sentence
      error = assert_raises(ArgumentError) { PreProcessor.new("") }
      assert_equal "Cannot pre-process empty sentence.", error.message
    end
  end
end
