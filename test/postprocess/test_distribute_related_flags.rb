# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorDistributeRelatedFlags < Minitest::Test
    def test_distribute_approximate
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          approximate: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      approximate_flags = outputs.map { |am| am.approximate? }
      singular_flags = outputs.map { |am| am.singular? }
      assert approximate_flags.all?
      refute singular_flags.all?
    end

    def test_distribute_singular
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true,
          singular: true
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      approximate_flags = outputs.map { |am| am.approximate? }
      singular_flags = outputs.map { |am| am.singular? }
      refute approximate_flags.all?
      assert singular_flags.all?
    end

    def test_no_distribute
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          approximate: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          singular: true
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      assert_equal [true, false, false], outputs.map { |a| a.approximate? }
      assert_equal [false, false, true], outputs.map { |a| a.singular? }
    end

    def test_mixed_distribute
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          approximate: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true,
          singular: true
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      assert_equal [false, true, true], outputs.map { |a| a.approximate? }
      assert_equal [false, true, true], outputs.map { |a| a.singular? }
    end

    def test_singular_after_multiplier
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "2x",
          unit: [""],
          confidence: [0],
          starting_index: 0
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      assert_equal [false, true, true], outputs.map { |a| a.singular? }
    end

    def test_singular_after_multiplier_only_related
      p = fixture_p
      amounts = [
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "2x",
          unit: [""],
          confidence: [0],
          starting_index: 0
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: true
        ),
        En::PostProcessor::PartialIngredientAmount.new(
          quantity: "",
          unit: [""],
          confidence: [0],
          starting_index: 0,
          related_to_previous: false
        )
      ]
      outputs = p.send(:distribute_related_flags, amounts)
      assert_equal [false, true, false], outputs.map { |a| a.singular? }
    end

    private

    def fixture_p
      sentence = "2 14 ounce cans coconut milk"
      tokens = ["2", "14", "ounce", "can", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "VB", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9991370577083561, 0.9725378063405858, 0.9978510889596651, 0.9922350007952175,
        0.9886087821704076, 0.9969237827902526
      ]
      labelled_tokens = tokens.zip(pos_tags, labels, scores).each_with_index.map do |(text, tag, label, score), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: score,
          plural: false
        )
      end
      En::PostProcessor.new(sentence, labelled_tokens, {})
    end
  end
end
