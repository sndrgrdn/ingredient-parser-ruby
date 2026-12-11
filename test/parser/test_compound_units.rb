# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestParserCompoundUnitsNoCount < Minitest::Test
    [
      ["15 ounce can black beans-can-15-black beans", "15 ounce can black beans", "can", 15, "black beans"],
      ["15 oz can chickpeas-can-15-chickpeas", "15 oz can chickpeas", "can", 15, "chickpeas"],
      ["28 ounce can crushed tomatoes-can-28-crushed tomatoes", "28 ounce can crushed tomatoes", "can", 28, "crushed tomatoes"],
      ["6 ounce can tomato paste-can-6-tomato paste", "6 ounce can tomato paste", "can", 6, "tomato paste"],
      ["10 ounce can tomato sauce-can-10-tomato sauce", "10 ounce can tomato sauce", "can", 10, "tomato sauce"],
      ["8 ounce can tomato sauce-can-8-tomato sauce", "8 ounce can tomato sauce", "can", 8, "tomato sauce"],
      ["12-ounce jar apricot preserves-jar-12-apricot preserves", "12-ounce jar apricot preserves", "jar", 12, "apricot preserves"],
      ["16-ounce bag baby spinach-bag-16-baby spinach", "16-ounce bag baby spinach", "bag", 16, "baby spinach"]
    ].each do |id, sentence, expected_container, expected_weight_qty, expected_name|
      define_method(:"test_no_count_compound_unit[#{id}]") do
        parsed = IngredientParser.parse_ingredient(sentence)

        assert_equal 2, parsed.amount.size
        assert_equal 1, parsed.amount[0].quantity
        assert_equal expected_container, parsed.amount[0].unit.to_s
        assert_equal expected_weight_qty, parsed.amount[1].quantity
        assert_equal "ounce", parsed.amount[1].unit.to_s
        assert_equal expected_name, parsed.name[0].text
      end
    end
  end

  class TestParserCompoundUnitsRegression < Minitest::Test
    [
      [
        "2 1/2 (250 g) cups old-fashioned rolled oats-expected_primary_quantity0-cups-250-old-fashioned rolled oats",
        "2 1/2 (250 g) cups old-fashioned rolled oats",
        Rational(5, 2),
        "cups",
        250,
        "old-fashioned rolled oats"
      ],
      [
        "2/3 (237 g) cup honey-expected_primary_quantity1-cups-237-honey",
        "2/3 (237 g) cup honey",
        Rational(2, 3),
        "cups",
        237,
        "honey"
      ]
    ].each do |id, sentence, expected_primary_quantity, expected_primary_unit, expected_equivalent_quantity, expected_name|
      define_method(:"test_parenthesized_equivalent_precedes_primary_unit[#{id}]") do
        parsed = IngredientParser.parse_ingredient(sentence, string_units: true)

        assert_equal 2, parsed.amount.size
        assert_equal expected_primary_quantity, parsed.amount[0].quantity
        assert_equal expected_primary_unit, parsed.amount[0].unit.to_s
        assert_equal expected_equivalent_quantity, parsed.amount[1].quantity
        assert_equal "g", parsed.amount[1].unit.to_s
        assert_equal expected_name, parsed.name[0].text
      end
    end

    def test_primary_unit_precedes_parenthesized_equivalent
      parsed = IngredientParser.parse_ingredient("2 1/2 cups (250 g) old-fashioned rolled oats", string_units: true)

      assert_equal 2, parsed.amount.size
      assert_equal Rational(5, 2), parsed.amount[0].quantity
      assert_equal "cups", parsed.amount[0].unit.to_s
      assert_equal 250, parsed.amount[1].quantity
      assert_equal "g", parsed.amount[1].unit.to_s
      assert_equal "old-fashioned rolled oats", parsed.name[0].text
    end

    [
      "(4.5 ounce) can diced green chile peppers",
      "1 (4.5 ounce) can diced green chile peppers"
    ].each do |sentence|
      define_method(:"test_parenthesized_container_size_is_preserved[#{sentence}]") do
        parsed = IngredientParser.parse_ingredient(sentence, string_units: true)

        assert_equal 2, parsed.amount.size
        assert_equal 1, parsed.amount[0].quantity
        assert_equal "can", parsed.amount[0].unit.to_s
        assert_equal Rational(9, 2), parsed.amount[1].quantity
        assert_equal "ounces", parsed.amount[1].unit.to_s
        assert_equal "diced green chile peppers", parsed.name[0].text
      end
    end

    def test_1_parenthesized_15oz_can
      parsed = IngredientParser.parse_ingredient("1 (15 oz) can black beans")

      assert_equal 2, parsed.amount.size
      assert_equal 1, parsed.amount[0].quantity
      assert_equal "can", parsed.amount[0].unit.to_s
      assert_equal 15, parsed.amount[1].quantity
      assert_equal "ounce", parsed.amount[1].unit.to_s
      assert_equal "black beans", parsed.name[0].text
    end

    def test_2_parenthesized_6oz_cans
      parsed = IngredientParser.parse_ingredient("2 (6-oz) cans tomato paste")

      assert_equal 2, parsed.amount.size
      assert_equal 2, parsed.amount[0].quantity
      assert_equal "cans", parsed.amount[0].unit.to_s
      assert_equal 6, parsed.amount[1].quantity
      assert_equal "ounce", parsed.amount[1].unit.to_s
      assert_equal "tomato paste", parsed.name[0].text
    end

    def test_1_28_ounce_can
      parsed = IngredientParser.parse_ingredient("1 28-ounce can crushed tomatoes")

      assert_equal 2, parsed.amount.size
      assert_equal 1, parsed.amount[0].quantity
      assert_equal "can", parsed.amount[0].unit.to_s
      assert_equal 28, parsed.amount[1].quantity
      assert_equal "ounce", parsed.amount[1].unit.to_s
      assert_equal "crushed tomatoes", parsed.name[0].text
    end

    def test_simple_15_ounces_butter
      parsed = IngredientParser.parse_ingredient("15 ounces butter")

      assert_equal 1, parsed.amount.size
      assert_equal 15, parsed.amount[0].quantity
      assert_equal "ounce", parsed.amount[0].unit.to_s
      assert_equal "butter", parsed.name[0].text
    end

    def test_simple_2_cups_flour
      parsed = IngredientParser.parse_ingredient("2 cups flour")

      assert_equal 1, parsed.amount.size
      assert_equal 2, parsed.amount[0].quantity
      assert_equal "flour", parsed.name[0].text
    end

    def test_simple_1_clove_garlic
      parsed = IngredientParser.parse_ingredient("1 clove garlic")

      assert_equal 1, parsed.amount.size
      assert_equal 1, parsed.amount[0].quantity
      assert_equal "clove", parsed.amount[0].unit.to_s
      assert_equal "garlic", parsed.name[0].text
    end
  end
end
