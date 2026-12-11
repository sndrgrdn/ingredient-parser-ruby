# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestShreddedChicken < Minitest::Test
    [
      ["1 shredded chicken-chicken-True", "1 shredded chicken", "chicken", true],
      ["1 shredded whole chicken-whole chicken-True", "1 shredded whole chicken", "whole chicken", true],
      ["1 whole shredded chicken-whole chicken-False", "1 whole shredded chicken", "whole chicken", false],
      ["1 whole chicken shredded-whole chicken-False", "1 whole chicken shredded", "whole chicken", false],
      ["1 whole chicken, shredded-whole chicken-False", "1 whole chicken, shredded", "whole chicken", false]
    ].each do |id, sentence, expected_name, expected_prepared|
      [true, false].each do |separate_names|
        define_method(:"test_shredded_chicken_preparation[#{id}-#{separate_names ? "True" : "False"}]") do
          parsed = IngredientParser.parse_ingredient(sentence, separate_names: separate_names)

          assert_equal [expected_name], parsed.name.map(&:text)
          refute_nil parsed.preparation
          assert_equal "shredded", parsed.preparation.text
          assert_nil parsed.size
          assert_equal 1, parsed.amount.size
          assert_equal 1, parsed.amount[0].quantity
          assert_equal "", parsed.amount[0].unit
          assert_same expected_prepared, parsed.amount[0].prepared_ingredient?
        end
      end
    end

    [
      "1 shredded chicken",
      "1 shredded whole chicken",
      "1 whole shredded chicken",
      "1 whole chicken shredded",
      "1 whole chicken, shredded"
    ].each do |sentence|
      define_method(:"test_shredded_token_is_preparation[#{sentence}]") do
        debug = IngredientParser.inspect_parser(sentence)
        shredded = debug.post_processor.tokens.find { |t| t.text == "shredded" }

        assert_equal "PREP", shredded.label
      end
    end

    [
      ["2 whole shredded chickens-whole chickens-2--False", "2 whole shredded chickens", "whole chickens", 2, "", false],
      ["2 whole chickens, shredded-whole chickens-2--False", "2 whole chickens, shredded", "whole chickens", 2, "", false],
      ["2 cups shredded chicken-chicken-2-cup-True", "2 cups shredded chicken", "chicken", 2, "cup", true],
      ["1/2 cup shredded chicken-chicken-quantity3-cup-True", "1/2 cup shredded chicken", "chicken", Rational(1, 2), "cup", true]
    ].each do |id, sentence, expected_name, quantity, unit, prepared|
      [true, false].each do |separate_names|
        define_method(:"test_shredded_chicken_quantities[#{id}-#{separate_names ? "True" : "False"}]") do
          parsed = IngredientParser.parse_ingredient(sentence, separate_names: separate_names)

          assert_equal [expected_name], parsed.name.map(&:text)
          refute_nil parsed.preparation
          assert_equal "shredded", parsed.preparation.text
          assert_nil parsed.size
          assert_equal 1, parsed.amount.size
          assert_equal quantity, parsed.amount[0].quantity
          assert_equal unit, parsed.amount[0].unit.to_s
          assert_same prepared, parsed.amount[0].prepared_ingredient?
        end
      end
    end

    [
      ["1 cup whole milk-whole milk-None", "1 cup whole milk", "whole milk", nil],
      ["1 cup whole wheat flour-whole wheat flour-None", "1 cup whole wheat flour", "whole wheat flour", nil],
      ["1 whole bay leaf-whole bay leaf-None", "1 whole bay leaf", "whole bay leaf", nil],
      ["1 whole onion, diced-whole onion-diced", "1 whole onion, diced", "whole onion", "diced"]
    ].each do |id, sentence, expected_name, expected_preparation|
      define_method(:"test_whole_remains_in_name[#{id}]") do
        parsed = IngredientParser.parse_ingredient(sentence)

        assert_equal [expected_name], parsed.name.map(&:text)
        if expected_preparation.nil?
          assert_nil parsed.preparation&.text
        else
          assert_equal expected_preparation, parsed.preparation&.text
        end
        assert_nil parsed.size
      end
    end
  end
end
