# frozen_string_literal: true

require "test_helper"

module IngredientParser
  class TestPostProcessorBuiltins < Minitest::Test
    def test__str__
      p = fixture_p
      truth = "Post-processed recipe ingredient sentence\n\t[('2', 'QTY'), ('14', 'QTY'), ('ounce', 'UNIT'), ('can', 'UNIT'), ('of', 'COMMENT'), ('coconut', 'B_NAME_TOK'), ('milk', 'I_NAME_TOK')]"
      assert_equal truth, p.to_s
    end

    def test__repr__
      p = fixture_p
      assert_equal "PostProcessor(\"2 14 ounce cans of coconut milk\")", p.inspect
    end

    private

    def fixture_p
      sentence = "2 14 ounce cans of coconut milk"
      tokens = ["2", "14", "ounce", "can", "of", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "VB", "NN", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9995971493946465, 0.9941502269360797, 0.9978571790476597, 0.9343053167729019,
        0.8352859914316577, 0.9907929042080257, 0.9954196827665529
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: true)
    end
  end

  class TestPostProcessorParsed < Minitest::Test
    def test_
      p = fixture_p
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "coconut milk", confidence: 0.993106, starting_index: 5)],
        size: nil,
        amount: [
          En::Utils.ingredient_amount_factory(
            "2",
            "can",
            "2 can",
            0.966951,
            0,
            approximate: false,
            singular: false
          ),
          En::Utils.ingredient_amount_factory(
            "14",
            "ounce",
            "14 ounce",
            0.99415,
            1,
            approximate: false,
            singular: true
          )
        ],
        preparation: nil,
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "2 14 ounce cans of coconut milk"
      )
      assert_equal expected, p.parsed
    end

    def test_string_numbers
      p_string_numbers = fixture_p_string_numbers
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(text: "butternut squash", confidence: 0.998642, starting_index: 1)
        ],
        size: nil,
        amount: [
          En::Utils.ingredient_amount_factory(
            "2",
            "",
            "2",
            0.998438,
            0,
            approximate: false,
            singular: false
          ),
          En::Utils.ingredient_amount_factory(
            "1.5",
            "pound",
            "1#1$2 pound",
            0.768515,
            5,
            approximate: true,
            singular: true
          )
        ],
        preparation: nil,
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "2 butternut squash, about one and one-half pounds each"
      )
      assert_equal expected, p_string_numbers.parsed
    end

    def test_string_numbers_range
      p_string_numbers_range = fixture_p_string_numbers_range
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(text: "butternut squash", confidence: 0.998642, starting_index: 1)
        ],
        size: nil,
        amount: [
          En::Utils.ingredient_amount_factory(
            "2",
            "",
            "2",
            0.998438,
            0,
            approximate: false,
            singular: false
          ),
          En::Utils.ingredient_amount_factory(
            "1-2",
            "pound",
            "1-2 pound",
            0.768515,
            5,
            approximate: true,
            singular: true
          )
        ],
        preparation: nil,
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "2 butternut squash, about one or two pounds each"
      )
      assert_equal expected, p_string_numbers_range.parsed
    end

    def test_postprep_amounts
      p_postprep = fixture_p_postprep
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "pistachios", confidence: 0.998841, starting_index: 3)],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("1", "tbsp", "1 tbsp", 0.998644, 0)],
        preparation: IngredientText.new(text: "chopped", confidence: 0.99367, starting_index: 2),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "1 tbsp chopped pistachios"
      )
      assert_equal expected, p_postprep.parsed
    end

    def test_no_discard_isolated_stop_words
      p_no_discard = fixture_p_no_discard
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "coconut milk", confidence: 0.993106, starting_index: 5)],
        size: nil,
        amount: [
          En::Utils.ingredient_amount_factory(
            "2",
            "can",
            "2 can",
            0.966951,
            0,
            approximate: false,
            singular: false
          ),
          En::Utils.ingredient_amount_factory(
            "14",
            "ounce",
            "14 ounce",
            0.99415,
            1,
            approximate: false,
            singular: true
          )
        ],
        preparation: nil,
        comment: IngredientText.new(text: "of", confidence: 0.835286, starting_index: 4),
        purpose: nil,
        foundation_foods: [],
        sentence: "2 14 ounce cans of coconut milk"
      )
      assert_equal expected, p_no_discard.parsed
    end

    def test_fraction_in_prep
      p_fraction_in_prep = fixture_p_fraction_in_prep
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "carrots", confidence: 0.998212, starting_index: 1)],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("3", "", "3", 0.999468, 0)],
        preparation: IngredientText.new(
          text: "peeled and sliced into 5 mm (¼ in) coins",
          confidence: 0.905338,
          starting_index: 3
        ),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "3 carrots, peeled and sliced into 5mm (¼in) coins"
      )
      assert_equal expected, p_fraction_in_prep.parsed
    end

    def test_fraction_range_in_prep
      p_fraction_range_in_prep = fixture_p_fraction_range_in_prep
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "carrots", confidence: 0.998212, starting_index: 1)],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("3", "", "3", 0.999468, 0)],
        preparation: IngredientText.new(
          text: "peeled and sliced into 5-10 mm (¼-½ in) coins",
          confidence: 0.905338,
          starting_index: 3
        ),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "3 carrots, peeled and sliced into 5-10mm (¼-½in) coins"
      )
      assert_equal expected, p_fraction_range_in_prep.parsed
    end

    def test_fraction_multiplier_size
      p_fraction_multiplier_size = fixture_p_fraction_multiplier_size
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(
            text: "boneless, skinless chicken breast",
            confidence: 0.969172,
            starting_index: 2
          )
        ],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("9", "oz", "9 oz", 0.999092, 0)],
        preparation: IngredientText.new(
          text: "cut into thin strips (¾x 1¾ in)",
          confidence: 0.819766,
          starting_index: 8
        ),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "9 oz boneless, skinless chicken breast, cut into thin strips (¾ x 1¾in)"
      )
      assert_equal expected, p_fraction_multiplier_size.parsed
    end

    def test_fraction_subtoken_in_name
      p_fraction_subtoken_in_name = fixture_p_fraction_subtoken_in_name
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(text: "Gruyère cheese", confidence: 0.981209, starting_index: 2),
          IngredientText.new(
            text: "a mixture with ¼-part Parmesan",
            confidence: 0.669286,
            starting_index: 8
          )
        ],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("4", "ounce", "4 ounce", 0.999919, 0)],
        preparation: IngredientText.new(text: "grated", confidence: 0.999233, starting_index: 5),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "4 ounces Gruyère cheese, grated, or a mixture with 1/4-part Parmesan"
      )
      assert_equal expected, p_fraction_subtoken_in_name.parsed
    end

    def test_split_ingredient_name
      p_split_name = fixture_p_split_name
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(text: "fresh basil leaves", confidence: 0.82192, starting_index: 1)
        ],
        size: IngredientText.new(text: "large", confidence: 0.958822, starting_index: 2),
        amount: [En::Utils.ingredient_amount_factory("5", "", "5", 0.999385, 0)],
        preparation: nil,
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "5 fresh large basil leaves"
      )
      assert_equal expected, p_split_name.parsed
    end

    def test_multiplier_range
      p_multiplier_range_amount = fixture_p_multiplier_range_amount
      expected = ParsedIngredient.new(
        name: [IngredientText.new(text: "olive oil", confidence: 0.999498, starting_index: 4)],
        size: nil,
        amount: [
          En::Utils.ingredient_amount_factory("3-4x", "", "3-4x", 0.999954, 0),
          En::Utils.ingredient_amount_factory(
            "15",
            "ml tablespoons",
            "15 ml tablespoon",
            0.99988,
            1,
            singular: true
          )
        ],
        preparation: nil,
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "3 - 4 x 15ml tablespoons olive oil"
      )
      assert_equal expected, p_multiplier_range_amount.parsed
      assert expected.amount[0].multiplier?
      assert expected.amount[0].range?
    end

    def test_duplicate_token_in_mod_and_tok
      p_duplicate_token_in_mod_and_tok = fixture_p_duplicate_token_in_mod_and_tok
      expected = ParsedIngredient.new(
        name: [
          IngredientText.new(text: "smoked turkey", confidence: 0.55085, starting_index: 2),
          IngredientText.new(text: "smoked chicken", confidence: 0.696934, starting_index: 2),
          IngredientText.new(text: "smoked pork", confidence: 0.769391, starting_index: 2)
        ],
        size: nil,
        amount: [En::Utils.ingredient_amount_factory("1", "pound", "1 pound", 0.999916, 0)],
        preparation: IngredientText.new(
          text: "skin removed",
          confidence: 0.99876,
          starting_index: 7
        ),
        comment: nil,
        purpose: nil,
        foundation_foods: [],
        sentence: "1 pound smoked turkey or chicken, skin removed, or smoked pork"
      )
      assert_equal expected, p_duplicate_token_in_mod_and_tok.parsed
    end

    private

    def fixture_p
      sentence = "2 14 ounce cans of coconut milk"
      tokens = ["2", "14", "ounce", "can", "of", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "VB", "NN", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9995971493946465, 0.9941502269360797, 0.9978571790476597, 0.9343053167729019,
        0.8352859914316577, 0.9907929042080257, 0.9954196827665529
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: true)
    end

    def fixture_p_string_numbers
      sentence = "2 butternut squash, about one and one-half pounds each"
      tokens = [
        "2", "butternut", "squash", ",", "about", "one", "and", "one-half", "pound", "each"
      ]
      pos_tags = ["CD", "NN", "NN", ",", "IN", "CD", "CC", "JJ", "NN", "DT"]
      labels = [
        "QTY", "B_NAME_TOK", "I_NAME_TOK", "PUNC", "COMMENT", "QTY", "QTY", "QTY", "UNIT",
        "COMMENT"
      ]
      scores = [
        0.9984380824450226, 0.9978651159111281, 0.9994189046396519, 0.9999962272946663,
        0.9922077606027025, 0.8444345718042952, 0.711112570789477, 0.7123166610204924,
        0.7810746702425934, 0.9447105511029686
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: true)
    end

    def fixture_p_string_numbers_range
      sentence = "2 butternut squash, about one or two pounds each"
      tokens = ["2", "butternut", "squash", ",", "about", "one", "or", "two", "pound", "each"]
      pos_tags = ["CD", "NN", "NN", ",", "IN", "CD", "CC", "CD", "NNS", "DT"]
      labels = [
        "QTY", "B_NAME_TOK", "I_NAME_TOK", "PUNC", "COMMENT", "QTY", "QTY", "QTY", "UNIT",
        "COMMENT"
      ]
      scores = [
        0.9984380824450226, 0.9978651159111281, 0.9994189046396519, 0.9999962272946663,
        0.9922077606027025, 0.8444345718042952, 0.711112570789477, 0.7123166610204924,
        0.7810746702425934, 0.9447105511029686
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: true)
    end

    def fixture_p_postprep
      sentence = "1 tbsp chopped pistachios"
      tokens = ["1", "tbsp", "chopped", "pistachios"]
      pos_tags = ["CD", "NN", "VBD", "NNS"]
      labels = ["QTY", "UNIT", "PREP", "B_NAME_TOK"]
      scores = [0.9997566777785302, 0.9975314001146002, 0.9936702913782429, 0.9988409678348467]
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: false)
    end

    def fixture_p_no_discard
      sentence = "2 14 ounce cans of coconut milk"
      tokens = ["2", "14", "ounce", "can", "of", "coconut", "milk"]
      pos_tags = ["CD", "CD", "NN", "MD", "IN", "NN", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "COMMENT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9995971493946465, 0.9941502269360797, 0.9978571790476597, 0.9343053167729019,
        0.8352859914316577, 0.9907929042080257, 0.9954196827665529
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: false)
    end

    def fixture_p_fraction_in_prep
      sentence = "3 carrots, peeled and sliced into 5mm (¼in) coins"
      tokens = [
        "3", "carrots", ",", "peeled", "and", "sliced", "into", "5", "mm", "(", "#1$4", "in", ")",
        "coins"
      ]
      pos_tags = [
        "CD", "NNS", ",", "VBD", "CC", "VBD", "IN", "CD", "NN", "(", "NNP", "IN", ")", "NNS"
      ]
      labels = [
        "QTY", "B_NAME_TOK", "PUNC", "PREP", "PREP", "PREP", "PREP", "PREP", "PREP", "PUNC",
        "PREP", "PREP", "PUNC", "PREP"
      ]
      scores = [
        0.9994675946370136, 0.9982121821692039, 0.9999986664162547, 0.9999349193863984,
        0.999720763986239, 0.9999682855629554, 0.9999116643460678, 0.9998989415285744,
        0.9994126452404396, 0.999365113705119, 0.649315853101702, 0.651598144547812,
        0.9992304409607873, 0.660356736493678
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

    def fixture_p_fraction_range_in_prep
      sentence = "3 carrots, peeled and sliced into 5-10mm (¼-½in) coins"
      tokens = [
        "3", "carrots", ",", "peeled", "and", "sliced", "into", "5-10", "mm", "(", "#1$4-#1$2",
        "in", ")", "coins"
      ]
      pos_tags = [
        "CD", "NNS", ",", "VBD", "CC", "VBD", "IN", "JJ", "NN", "(", "JJ", "IN", ")", "NNS"
      ]
      labels = [
        "QTY", "B_NAME_TOK", "PUNC", "PREP", "PREP", "PREP", "PREP", "PREP", "PREP", "PUNC",
        "PREP", "PREP", "PUNC", "PREP"
      ]
      scores = [
        0.9994675946370136, 0.9982121821692039, 0.9999986664162547, 0.9999349193863984,
        0.999720763986239, 0.9999682855629554, 0.9999116643460678, 0.9998989415285744,
        0.9994126452404396, 0.999365113705119, 0.649315853101702, 0.651598144547812,
        0.9992304409607873, 0.660356736493678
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

    def fixture_p_fraction_multiplier_size
      sentence = "9 oz boneless, skinless chicken breast, cut into thin strips (¾ x 1¾in)"
      tokens = [
        "9", "oz", "boneless", ",", "skinless", "chicken", "breast", ",", "cut", "into", "thin",
        "strip", "(", "#3$4x", "1#3$4", "in", ")"
      ]
      pos_tags = [
        "CD", "JJ", "JJ", ",", "JJ", "NN", "NN", ",", "VBN", "IN", "JJ", "NNS", "(", "CD", "CD",
        "NN", ")"
      ]
      labels = [
        "QTY", "UNIT", "B_NAME_TOK", "PUNC", "I_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK", "PUNC",
        "PREP", "PREP", "PREP", "PREP", "PUNC", "PREP", "PREP", "PREP", "PUNC"
      ]
      scores = [
        0.9999893537546699, 0.9981938178422948, 0.8506037085268775, 0.9985192500887348,
        0.997999889494879, 0.9992767217106394, 0.9994629081432607, 0.9999962602567518,
        0.999582306931633, 0.9996687766624078, 0.9999766436571353, 0.9998952388185688,
        0.9989079669008221, 0.45396881337880235, 0.46392260022876336, 0.4620409914471675,
        0.9999265767783522
      ]
      plurals = [false] * tokens.size
      plurals[11] = true
      labelled_tokens = tokens.zip(pos_tags, labels, scores, plurals).each_with_index.map do |(text, tag, label, score, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: score,
          plural: plural
        )
      end
      En::PostProcessor.new(sentence, labelled_tokens, {})
    end

    def fixture_p_fraction_subtoken_in_name
      sentence = "4 ounces Gruyère cheese, grated, or a mixture with 1/4-part Parmesan"
      tokens = [
        "4", "ounce", "Gruyère", "cheese", ",", "grated", ",", "or", "a", "mixture", "with",
        "#1$4-part", "Parmesan"
      ]
      pos_tags = ["CD", "NNS", "NNP", "NN", ",", "VBN", ",", "CC", "DT", "NN", "IN", "CD", "NNP"]
      labels = [
        "QTY", "UNIT", "B_NAME_TOK", "I_NAME_TOK", "PUNC", "PREP", "PUNC", "NAME_SEP",
        "B_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK", "I_NAME_TOK"
      ]
      scores = [
        0.9999842715883475, 0.9998544249395854, 0.9811047518517215, 0.981313226581661,
        0.9999987202976345, 0.9992334794573822, 0.9999478184843615, 0.569284255225948,
        0.5603426104490784, 0.5870288345439654, 0.7273310378354662, 0.7351191214749928,
        0.7366090045516512
      ]
      plurals = [false] * tokens.size
      plurals[11] = true
      labelled_tokens = tokens.zip(pos_tags, labels, scores, plurals).each_with_index.map do |(text, tag, label, score, plural), i|
        LabelledToken.new(
          index: i,
          text: text,
          pos_tag: tag,
          label: label,
          score: score,
          plural: plural
        )
      end
      En::PostProcessor.new(sentence, labelled_tokens, {})
    end

    def fixture_p_split_name
      sentence = "5 fresh large basil leaves"
      tokens = ["5", "fresh", "large", "basil", "leaves"]
      pos_tags = ["CD", "JJ", "JJ", "NN", "NN"]
      labels = ["QTY", "B_NAME_TOK", "SIZE", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.99938548647492, 0.968725226931013, 0.9588222550056443, 0.5092435116086577,
        0.9877923155569212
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
      En::PostProcessor.new(sentence, labelled_tokens, {}, discard_isolated_stop_words: false)
    end

    def fixture_p_multiplier_range_amount
      sentence = "3 - 4 x 15ml tablespoons olive oil"
      tokens = ["3-4x", "15", "ml", "tablespoon", "olive", "oil"]
      pos_tags = ["CD", "CD", "NN", "NNS", "JJ", "NN"]
      labels = ["QTY", "QTY", "UNIT", "UNIT", "B_NAME_TOK", "I_NAME_TOK"]
      scores = [
        0.9999535063384082, 0.9997353684954745, 0.9999941074194176, 0.999910213422632,
        0.9994944350996183, 0.9995007468043913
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

    def fixture_p_duplicate_token_in_mod_and_tok
      sentence = "1 pound smoked turkey or chicken, skin removed, or smoked pork"
      tokens = [
        "1", "pound", "smoked", "turkey", "or", "chicken", ",", "skin", "removed", ",", "or",
        "smoked", "pork"
      ]
      pos_tags = ["CD", "NN", "VBN", "NN", "CC", "NN", ",", "NN", "VBN", ",", "CC", "VBN", "NN"]
      labels = [
        "QTY", "UNIT", "NAME_MOD", "B_NAME_TOK", "NAME_SEP", "B_NAME_TOK", "PUNC", "PREP", "PREP",
        "PUNC", "NAME_SEP", "B_NAME_TOK", "I_NAME_TOK"
      ]
      scores = [
        0.9999659557009596, 0.9998660888919204, 0.5502268673082731, 0.5514723193410653,
        0.8520264469887686, 0.8436409211416562, 0.9999974581212332, 0.9982213002668826,
        0.9992993933143473, 0.9999868864197562, 0.7805252771902836, 0.7744775564507543,
        0.7643047109708179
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
