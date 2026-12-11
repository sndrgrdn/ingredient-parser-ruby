# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorMatchPattern < Minitest::Test
    def test_long_pattern_match
      pattern = ["QTY", "QTY", "UNIT", "QTY", "UNIT", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "UNIT", "QTY", "QTY", "UNIT", "QTY", "UNIT", "QTY", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[2, 3, 4, 5, 6, 7, 8, 9]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_medium_pattern_match
      pattern = ["QTY", "QTY", "UNIT", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "UNIT", "QTY", "UNIT", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[0, 1, 2, 3, 4, 5]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_short_pattern_match
      pattern = ["QTY", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "UNIT", "QTY", "QTY", "UNIT", "UNIT", "QTY", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[2, 3, 4, 5]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_impossible_match
      pattern = ["QTY", "QTY", "UNIT", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_multiple_non_consecutive_matches
      pattern = ["QTY", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "UNIT", "UNIT", "QTY", "QTY", "QTY", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[0, 1, 2, 3], [5, 6, 7, 8]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_multiple_consecutive_matches
      pattern = ["QTY", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "UNIT", "UNIT", "QTY", "QTY", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[0, 1, 2, 3], [4, 5, 6, 7]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end

    def test_interrupted_pattern_without_ignore
      pattern = ["QTY", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "COMMENT", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: false)
    end

    def test_interrupted_pattern_with_ignore
      pattern = ["QTY", "QTY", "UNIT", "UNIT"]
      token_labels = ["QTY", "QTY", "COMMENT", "UNIT", "UNIT"]
      labelled_tokens = token_labels.each_with_index.map do |label, i|
        LabelledToken.new(index: i, text: "", pos_tag: "", label: label, score: 0, plural: false)
      end
      p = En::PostProcessor.new("", [], {})
      assert_equal [[0, 1, 3, 4]], p.send(:match_pattern, labelled_tokens, pattern, ignore_other_labels: true)
    end
  end
end
