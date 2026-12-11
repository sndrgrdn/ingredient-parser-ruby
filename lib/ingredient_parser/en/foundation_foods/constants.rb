# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      module Constants
        def self.foundation_food(text, confidence, fdc_id, category, data_type, name_index)
          FoundationFood.new(text:, confidence:, fdc_id:, category:, data_type:, name_index:)
        end
        private_class_method :foundation_food

        # The values are mutable and shared: match_foundation_foods sets name_index on
        # the returned object, as Python does.
        FOUNDATION_FOOD_OVERRIDES = {
          ["salt"] => foundation_food("Salt, table, iodized", 1.0, 746775, "Spices and Herbs", "foundation_food", 0),
          ["sea", "salt"] => foundation_food("Salt, table, iodized", 1.0, 746775, "Spices and Herbs", "foundation_food", 0),
          ["pepper"] => foundation_food("Spices, pepper, black", 1.0, 170931, "Spices and Herbs", "sr_legacy_food", 0),
          ["white", "pepper"] => foundation_food("Spices, pepper, white", 1.0, 170933, "Spices and Herbs", "sr_legacy_food", 0),
          ["egg"] => foundation_food(
            "Eggs, Grade A, Large, egg whole", 1.0, 748967, "Dairy and Egg Products", "foundation_food", 0
          ),
          ["butter"] => foundation_food("Butter, stick, unsalted", 1.0, 789828, "Dairy and Egg Products", "foundation_food", 0),
          ["all-purpos", "flour"] => foundation_food(
            "Flour, wheat, all-purpose, unenriched, unbleached", 1.0, 790018, "Cereal Grains and Pasta", "foundation_food", 0
          ),
          ["all", "purpos", "flour"] => foundation_food(
            "Flour, wheat, all-purpose, unenriched, unbleached", 1.0, 790018, "Cereal Grains and Pasta", "foundation_food", 0
          ),
          ["sugar"] => foundation_food("Sugar, NFS", 1.0, 2710257, "Sugars and honey", "survey_fndds_food", 0),
          ["caster", "sugar"] => foundation_food("Sugar, NFS", 1.0, 2710257, "Sugars and honey", "survey_fndds_food", 0),
          ["rice"] => foundation_food("Rice, cooked, NFS", 1.0, 2708402, "Rice", "survey_fndds_food", 0),
          ["dill"] => foundation_food("Dill weed, fresh", 1.0, 172233, "Spices and Herbs", "sr_legacy_food", 0)
        }.freeze

        NON_RAW_FOOD_VERB_STEMS = Set[
          "age", "bake", "black", "blanch", "boil", "brais", "brew", "broil", "butter", "can", "cook", "crisp",
          "cultur", "cure", "decaffein", "dehydr", "devil", "distil", "dri", "ferment", "flavor", "fortifi",
          "fresh", "fri", "grill", "ground", "heat", "hull", "microwav", "parboil", "pasteur", "pickl", "poach",
          "precook", "prepar", "preserv", "powder", "reconstitut", "refin", "refri", "reheat", "rehydr", "render",
          "roast", "simmer", "smoke", "soak", "spice", "steam", "stew", "toast", "unbak", "unsalt", "raw"
        ].freeze

        NON_RAW_FOOD_NOUN_STEMS = Set[
          "bread", "broth", "butter", "cream", "custard", "fat", "ketchup", "mayonnais", "milk", "oliv", "pasta",
          "pure", "salt", "sauce", "stock", "sugar", "syrup"
        ].freeze

        NEGATION_TOKENS = Set["no", "not", "without", "NS"].freeze

        REDUCED_RELEVANCE_TOKENS = Set["with", "on"].freeze

        AMBIGUOUS_ADJECTIVES = ["hot", "cool", "strong", "hard"].freeze
      end
    end
  end
end
