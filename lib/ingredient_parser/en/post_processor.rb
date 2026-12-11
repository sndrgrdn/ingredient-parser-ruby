# frozen_string_literal: true

module IngredientParser
  module En
    class PostProcessor
      class PartialIngredientAmount
        attr_accessor :quantity, :unit, :confidence, :starting_index, :related_to_previous, :implicit_quantity
        attr_writer :approximate, :singular, :prepared_ingredient

        def initialize(quantity:, unit:, confidence:, starting_index:, related_to_previous: false,
          approximate: false, singular: false, prepared_ingredient: false, implicit_quantity: false)
          @quantity = quantity
          @unit = unit
          @confidence = confidence
          @starting_index = starting_index
          @related_to_previous = related_to_previous
          @approximate = approximate
          @singular = singular
          @prepared_ingredient = prepared_ingredient
          @implicit_quantity = implicit_quantity
        end

        def approximate? = @approximate

        def singular? = @singular

        def prepared_ingredient? = @prepared_ingredient

        def deconstruct
          [quantity, unit, confidence, starting_index, related_to_previous, approximate?, singular?,
            prepared_ingredient?, implicit_quantity]
        end

        def ==(other) = other.instance_of?(self.class) && deconstruct == other.deconstruct

        def inspect
          Common.dataclass_repr("_PartialIngredientAmount", quantity:, unit:, confidence:, starting_index:,
            related_to_previous:, APPROXIMATE: approximate?, SINGULAR: singular?,
            PREPARED_INGREDIENT: prepared_ingredient?, implicit_quantity:)
        end
      end

      RELATED_AMOUNT_PREFIXES = Set["(", "/", "["].freeze
      INVALID_LEADING_PUNCTUATION = Set[")", "]", "}", ",", ":", ";", "-", ".", "!", "?", "*", "&", "/", "--"].freeze
      INVALID_TRAILING_PUNCTUATION = Set["[", "(", "{", ",", ":", ";", "-", "&", "/", "*", "--", "+"].freeze
      MERGE_WITH_NEXT_POS_TAGS = Set["DT", "IN", "JJ"].freeze
      MIXTURE_PHRASES = [%w[a mixture].freeze, %w[a mix].freeze, %w[a combination].freeze].freeze

      CONTAINER_UNIT_PATTERNS = [
        %w[QTY QTY UNIT QTY UNIT QTY UNIT UNIT].freeze,
        %w[QTY QTY UNIT QTY UNIT UNIT].freeze,
        %w[QTY QTY UNIT UNIT].freeze,
        %w[QTY UNIT UNIT].freeze
      ].freeze
      CONTAINER_END_UNITS = Set[
        "bag", "block", "bottle", "box", "bucket", "can", "carton", "container", "envelope", "jar", "loaf",
        "package", "packet", "piece", "sachet", "slice", "tin"
      ].freeze
      PARENTHESIZED_EQUIVALENT_DELIMITERS = [["(", ")"].freeze, ["[", "]"].freeze].freeze

      COMPOSITE_AMOUNT_PATTERNS = {
        "ptfloz" => {pattern: %w[QTY UNIT QTY UNIT UNIT], conjunction: nil, conj_index: nil, start1: 0, start2: 2,
                     join: "", subtractive: false},
        "lboz" => {pattern: %w[QTY UNIT QTY UNIT], conjunction: nil, conj_index: nil, start1: 0, start2: 2,
                   join: "", subtractive: false},
        "plus" => {pattern: %w[QTY UNIT COMMENT QTY UNIT], conjunction: "plus", conj_index: 2, start1: 0, start2: 3,
                   join: " plus ", subtractive: false},
        "plus_punc" => {pattern: %w[QTY UNIT PUNC QTY UNIT], conjunction: "+", conj_index: 2, start1: 0, start2: 3,
                        join: " + ", subtractive: false},
        "plus_punc_comment" => {pattern: %w[QTY UNIT PUNC COMMENT QTY UNIT], conjunction: "plus", conj_index: 3,
                                start1: 0, start2: 4, join: " plus ", subtractive: false},
        "and" => {pattern: %w[QTY UNIT COMMENT QTY UNIT], conjunction: "and", conj_index: 2, start1: 0, start2: 3,
                  join: " and ", subtractive: false},
        "minus" => {pattern: %w[QTY UNIT COMMENT QTY UNIT], conjunction: "minus", conj_index: 2, start1: 0, start2: 3,
                    join: " minus ", subtractive: true},
        "less" => {pattern: %w[QTY UNIT COMMENT QTY UNIT], conjunction: "less", conj_index: 2, start1: 0, start2: 3,
                   join: " minus ", subtractive: true}
      }.freeze
      COMPOSITE_VALID_FIRST_UNITS = Set["lb", "pound", "pt", "pint"].freeze
      COMPOSITE_VALID_LAST_UNITS = Set["oz", "ounce"].freeze
      LETTER = /\p{L}/
      FIX_PUNCTUATION_SPACED = [" ,", " :", " ;", " .", " !", " ?", " *"].freeze
      private_constant :RELATED_AMOUNT_PREFIXES, :INVALID_LEADING_PUNCTUATION, :INVALID_TRAILING_PUNCTUATION,
        :MERGE_WITH_NEXT_POS_TAGS, :MIXTURE_PHRASES, :CONTAINER_UNIT_PATTERNS, :CONTAINER_END_UNITS,
        :PARENTHESIZED_EQUIVALENT_DELIMITERS, :COMPOSITE_AMOUNT_PATTERNS, :COMPOSITE_VALID_FIRST_UNITS,
        :COMPOSITE_VALID_LAST_UNITS, :LETTER, :FIX_PUNCTUATION_SPACED

      attr_accessor :sentence, :tokens, :custom_units, :separate_names, :discard_isolated_stop_words, :string_units,
        :volumetric_units_system, :foundation_foods, :consumed

      def initialize(sentence, labelled_tokens, custom_units, separate_names: true, discard_isolated_stop_words: true,
        string_units: false, volumetric_units_system: "us_customary", foundation_foods: false)
        @sentence = sentence
        @tokens = labelled_tokens
        @custom_units = custom_units.to_h { |plural, singular| [singular, plural] }
        @separate_names = separate_names
        @discard_isolated_stop_words = discard_isolated_stop_words
        @string_units = string_units
        @volumetric_units_system = volumetric_units_system
        @foundation_foods = foundation_foods
        @consumed = []
      end

      def inspect = "PostProcessor(\"#{sentence}\")"

      def to_s
        tokens_labels = "[#{tokens.map { |t| "(#{Common.py_repr(t.text)}, #{Common.py_repr(t.label)})" }.join(", ")}]"
        ["Post-processed recipe ingredient sentence", "\t#{tokens_labels}"].join("\n")
      end

      def parsed
        @parsed ||= build_parsed
      end

      private

      def build_parsed
        amounts = postprocess_amounts

        foundationfoods = []
        if separate_names
          name, foundationfoods = postprocess_names
        else
          tokens.each { |t| t.label = "NAME" if t.label.include?("NAME") }
          IngredientParser.logger&.debug do
            "Relabelled tokens to #{Common.py_repr(tokens.map(&:label))} because seperate_name=False."
          end

          processed_name = postprocess("NAME")
          if processed_name
            name = [processed_name]
            if foundation_foods
              name_pos = tokens.select { |t| t.label == "NAME" }
              ff = FoundationFoods.match_foundation_foods(name_pos.map(&:text), name_pos.map(&:pos_tag), 0)
              foundationfoods = [ff] if ff
            end
          else
            name = []
          end
        end

        size = postprocess("SIZE")
        preparation = postprocess("PREP")
        comment = postprocess("COMMENT")
        purpose = postprocess("PURPOSE")

        ParsedIngredient.new(
          name:,
          size:,
          amount: amounts,
          preparation:,
          comment:,
          purpose:,
          foundation_foods: foundationfoods,
          sentence:
        )
      end

      # Python's _mean: sum() then true division, not statistics.mean.
      def mean(values)
        values.sum.fdiv(values.size)
      end

      # Python's ==, which falls back to pint.Unit.__eq__ when only the right operand is a unit.
      def py_equal?(first, second)
        (second.is_a?(Units::Unit) && !first.is_a?(Units::Unit)) ? second == first : first == second
      end

      # label_idx holds positions in tokens but consumed holds LabelledToken#index values; the two
      # diverge once convert_string_number_qty has removed tokens. Python mixes them the same way.
      def postprocess(selected_label)
        label_idx = []
        tokens.each_with_index do |t, i|
          label_idx << i if (t.label == selected_label || t.label == "PUNC") && !consumed.include?(i)
        end

        return nil if label_idx.empty? || label_idx.all? { |i| tokens[i].label == "PUNC" }

        postprocess_indices(label_idx, selected_label)
      end

      def postprocess_names
        name_idx = []
        tokens.each_with_index do |t, i|
          name_idx << i if (t.label.include?("NAME") || t.label == "PUNC") && !consumed.include?(i)
        end

        return [[], []] if name_idx.empty? || name_idx.all? { |i| tokens[i].label == "PUNC" }

        name_labels = name_idx.map { |i| tokens[i].label }
        bio_groups = group_name_labels(name_labels)
        constructed_names = construct_names_from_bio_groups(bio_groups, name_idx)
        convert_name_indices_to_object(name_idx, constructed_names)
      end

      def merge(objs)
        sorted_objs = objs.each_with_index.sort_by { |obj, i| [obj.starting_index, i] }.map(&:first)

        text = if sorted_objs.map(&:text).uniq.size == 1
          sorted_objs[0].text
        else
          sorted_objs.map(&:text).join(" ")
        end

        IngredientText.new(
          text:,
          confidence: Common.py_round(mean(sorted_objs.map(&:confidence)), 6),
          starting_index: sorted_objs.map(&:starting_index).min
        )
      end

      def group_name_labels(name_labels)
        name_groups = []
        current_group = []
        prev_label = nil
        name_labels.each_with_index do |label, idx|
          if label == "NAME_SEP"
            name_groups << current_group unless current_group.empty?
            current_group = []
          elsif label.start_with?("B_")
            name_groups << current_group unless current_group.empty?
            current_group = [[idx, label]]
          elsif label == "NAME_MOD" || label == "NAME_VAR"
            if prev_label == label
              current_group << [idx, label]
            else
              name_groups << current_group unless current_group.empty?
              current_group = [[idx, label]]
            end
          else
            current_group << [idx, label]
          end

          prev_label = label
        end

        name_groups << current_group unless current_group.empty?
        name_groups
      end

      def construct_names_from_bio_groups(name_groups, name_idx)
        constructed_names = []
        last_encountered_name = nil
        last_encountered_name_used = false

        name_groups.reverse_each do |group|
          current_group_idx = group.map(&:first)
          current_label = get_name_group_label(group.map(&:last))

          case current_label
          when "TOK"
            constructed_names << last_encountered_name if last_encountered_name && !last_encountered_name_used
            last_encountered_name = current_group_idx
            last_encountered_name_used = false
          when "VAR"
            if last_encountered_name
              constructed_names << current_group_idx + last_encountered_name
              last_encountered_name_used = true
            else
              constructed_names << current_group_idx
            end
          when "MOD"
            if last_encountered_name && !last_encountered_name_used
              constructed_names << last_encountered_name
              last_encountered_name_used = true
            end

            constructed_names = constructed_names.map do |name|
              mixture_phrase?(name, name_idx) ? name : current_group_idx + name
            end
          end
        end

        constructed_names << last_encountered_name if last_encountered_name && !last_encountered_name_used
        constructed_names.reverse
      end

      def mixture_phrase?(phrase_indices, name_idx)
        phrase = phrase_indices.first(2).map { |i| tokens[name_idx[i]].text }
        MIXTURE_PHRASES.include?(phrase)
      end

      def get_name_group_label(labels)
        labels.each do |label|
          return label.split("_", -1).last if label != "PUNC"
        end
        ""
      end

      def convert_name_indices_to_object(name_idx, name_index_groups)
        merge_with_next = false
        merge_with_next_idx = []

        merged_name_idx = []
        name_index_groups.each do |group|
          token_idx = group.map { |idx| name_idx[idx] }
          token_idx = merge_with_next_idx + token_idx if merge_with_next && !merge_with_next_idx.empty?

          if MERGE_WITH_NEXT_POS_TAGS.include?(last_non_punc_token_pos(token_idx))
            merge_with_next = true
            merge_with_next_idx = token_idx
          else
            merged_name_idx << token_idx
            merge_with_next = false
            merge_with_next_idx = []
          end
        end

        merged_name_idx << merge_with_next_idx if merge_with_next && !merge_with_next_idx.empty?

        names = []
        foundation_foods = []
        merged_name_idx.each do |token_idx|
          ing_text = postprocess_indices(token_idx, "NAME")
          next unless ing_text

          if names.any? { |n| n.text == ing_text.text }
            dupe_idx = names.each_index.select { |i| names[i].text == ing_text.text }
            names[dupe_idx[0]] = merge([*dupe_idx.map { |i| names[i] }, ing_text])
          else
            names << ing_text

            if self.foundation_foods
              ff = FoundationFoods.match_foundation_foods(
                token_idx.map { |i| tokens[i].text }, token_idx.map { |i| tokens[i].pos_tag }, names.size - 1
              )
              foundation_foods << ff if ff
            end
          end
        end

        [names, foundation_foods]
      end

      def last_non_punc_token_pos(token_idx)
        token_idx.reverse_each do |idx|
          next if tokens[idx].label == "PUNC"

          return tokens[idx].pos_tag
        end
        ""
      end

      def postprocess_indices(label_idx, selected_label)
        parts = []
        confidence_parts = []
        starting_index = label_idx[-1]
        Common.group_consecutive_idx(label_idx).each do |group|
          idx = remove_invalid_indices(group)

          next if idx.all? { |i| tokens[i].label == "PUNC" }

          group_tokens = idx.map do |i|
            token = tokens[i]
            if Common::INTERMEDIATE_FRACTION_PATTERN.match?(token.text)
              Common.intermediate_fraction_to_unicode(token.text)
            elsif token.plural?
              Utils.pluralise_units(token.text, custom_units)
            else
              token.text
            end
          end

          joined = group_tokens.join(" ")
          next if discard_isolated_stop_words && Constants::STOP_WORDS.include?(joined.downcase)

          consumed.concat(idx)
          if selected_label == "NAME"
            parts << group_tokens
            confidence_parts.concat(idx.map { |i| tokens[i].score })
          else
            parts << joined
            confidence_parts << mean(idx.map { |i| tokens[i].score })
          end

          starting_index = [starting_index, idx[0]].min
        end

        if selected_label == "NAME"
          keep_idx = remove_boundary_duplicates(parts)
          flattened_name_parts = parts.flatten(1)
          parts = keep_idx.map { |i| flattened_name_parts[i] }
        else
          keep_idx = remove_adjacent_duplicates(parts)
          parts = keep_idx.map { |i| parts[i] }
        end
        confidence_parts = keep_idx.map { |i| confidence_parts[i] }

        return nil if parts.empty?

        if selected_label == "NAME"
          text = parts.join(" ")
        else
          text = +parts[0]
          parts.drop(1).each do |part|
            text << ((part[0] == "(" || part[0] == "[") ? " " : ", ") << part
          end
        end

        IngredientText.new(
          text: fix_punctuation(text),
          confidence: Common.py_round(mean(confidence_parts), 6),
          starting_index:
        )
      end

      def postprocess_amounts
        convert_string_number_qty

        amounts = []
        %i[container_unit_pattern composite_amounts_pattern fallback_pattern].each do |func|
          amounts.concat(send(func, unconsumed(tokens)))
        end

        amounts.each_with_index.sort_by { |amount, i| [amount.starting_index, i] }.map(&:first)
      end

      def unconsumed(list)
        return list if consumed.empty?

        list.reject { |el| consumed.include?(el.index) }
      end

      def remove_invalid_indices(idx)
        idx = idx.drop(1) while idx.size > 1 && INVALID_LEADING_PUNCTUATION.include?(tokens[idx[0]].text)
        idx = idx[0...-1] while idx.size > 1 && INVALID_TRAILING_PUNCTUATION.include?(tokens[idx[-1]].text)

        idx_to_remove = []
        tok_name = nil
        stack = Hash.new { |hash, key| hash[key] = [] }
        idx.map { |i| tokens[i].text }.each_with_index do |tok, i|
          if tok == "(" || tok == ")"
            tok_name = "PAREN"
          elsif tok == "[" || tok == "]"
            tok_name = "SQAURE"
          end

          if tok == "(" || tok == "["
            stack[tok_name] << i
          elsif tok == ")" || tok == "]"
            if stack[tok_name].empty?
              idx_to_remove << i
            else
              stack[tok_name].pop
            end
          end
        end

        stack.each_value { |stack_idx| idx_to_remove.concat(stack_idx) }
        idx.each_with_index.reject { |_, i| idx_to_remove.include?(i) }.map(&:first)
      end

      def fix_punctuation(text)
        return text if text == ""

        text = text.gsub("( ", "(") if text.include?("( ")
        text = text.gsub(" )", ")") if text.include?(" )")
        text = text.gsub(" / ", "/") if text.include?(" / ")
        FIX_PUNCTUATION_SPACED.each { |spaced| text = text.gsub(spaced, spaced[1]) if text.include?(spaced) }
        Common.py_strip(text)
      end

      def remove_adjacent_duplicates(parts)
        [*parts, ""].each_cons(2).each_with_index.filter_map { |(first, second), i| i if first != second }
      end

      def remove_boundary_duplicates(groups)
        counter = -1
        indices = groups.map { |group| group.map { counter += 1 } }

        idx_to_discard = []
        groups.zip(indices).each_cons(2) do |(group1_tokens, group1_idx), (group2_tokens, _)|
          idx_to_discard << group1_idx[-1] if group1_tokens[-1] == group2_tokens[0]
        end

        indices.flatten(1).reject { |idx| idx_to_discard.include?(idx) }
      end

      def replace_string_numbers(text)
        return text unless LETTER.match?(text)

        Constants::STRING_NUMBERS_REGEXES.each_value do |regex, substitution|
          text = text.gsub(regex, substitution.to_s)
        end
        text
      end

      # Python indexes self.tokens by LabelledToken#index here, assuming it equals the position.
      def convert_string_number_qty
        tokens.each do |t|
          tokens[t.index].text = replace_string_numbers(t.text) if t.label == "QTY"
        end

        qty_idx = tokens.select { |t| t.label == "QTY" }.map(&:index)

        idx_to_remove = []
        Common.group_consecutive_idx(qty_idx).each do |idx_group|
          next if idx_group.size == 1

          fragment = idx_group.map { |i| tokens[i].text }.join(" ")

          replacement = Utils.combine_quantities_split_by_and(fragment)
          replacement = Utils.replace_string_range(fragment) if replacement == fragment
          next if replacement == fragment

          mod_idx = idx_group[0]
          tokens[mod_idx].score = mean(idx_group.map { |i| tokens[i].score })
          tokens[mod_idx].text = replacement
          idx_to_remove.concat(idx_group.drop(1))
        end

        @tokens = tokens.reject { |t| idx_to_remove.include?(t.index) } unless idx_to_remove.empty?
      end

      def container_unit_pattern(tokens)
        amounts = []
        CONTAINER_UNIT_PATTERNS.each do |pattern|
          implicit_count = pattern.equal?(CONTAINER_UNIT_PATTERNS[3])
          match_pattern(tokens, pattern, ignore_other_labels: true).each do |match|
            next if match.any? { |i| consumed.include?(tokens[i].index) }
            next if implicit_count && tokens[match[-1]].plural?

            opening = (match[1] > 0) ? tokens[match[1] - 1].text : nil
            closing = (match[-1] > 0) ? tokens[match[-1] - 1].text : nil
            primary_unit_follows_parenthesized_equivalent = PARENTHESIZED_EQUIVALENT_DELIMITERS.include?([opening, closing])

            next unless CONTAINER_END_UNITS.include?(tokens[match[-1]].text) || primary_unit_follows_parenthesized_equivalent

            matching_tokens = match.map { |i| tokens[i].text }
            matching_scores = match.map { |i| tokens[i].score }

            consumed.concat(match.map { |i| tokens[i].index })

            if implicit_count
              unit = matching_tokens.pop
              first = Utils.ingredient_amount_factory(
                "1", unit, "1 " + unit, matching_scores.pop, tokens[match[0]].index,
                approximate: approximate?(match[0], tokens),
                string_units:,
                volumetric_units_system:,
                custom_units:
              )
              amounts << first
              match.pop

              IngredientParser.logger&.debug { "Implicit quantity of '1' applied to '1 #{unit}'." }
            else
              quantity = matching_tokens.shift
              unit = matching_tokens.pop
              text = Common.py_strip([quantity, unit].join(" "))

              first = Utils.ingredient_amount_factory(
                quantity, unit, text, mean([matching_scores.shift, matching_scores.pop]), tokens[match[0]].index,
                approximate: approximate?(match[0], tokens),
                string_units:,
                volumetric_units_system:,
                custom_units:
              )
              amounts << first
              match.shift
              match.pop
            end

            (0...matching_tokens.size).step(2) do |i|
              quantity = matching_tokens[i]
              unit = matching_tokens[i + 1]
              text = Common.py_strip([quantity, unit].join(" "))
              # Python averages matching_scores[i : i + 1], the quantity's score alone.
              confidence = mean(matching_scores[i, 1])

              amounts << Utils.ingredient_amount_factory(
                quantity, unit, text, confidence, tokens[match[i]].index,
                singular: true,
                approximate: first.approximate?,
                string_units:,
                volumetric_units_system:,
                custom_units:
              )
            end
          end
        end

        amounts.drop(1).each do |amount|
          amount.singular = false if are_equivalent_amounts(amounts[0], amount)
        end

        amounts
      end

      def are_equivalent_amounts(first, second)
        if py_equal?(first.quantity, second.quantity) && py_equal?(first.quantity_max, second.quantity_max) &&
            py_equal?(first.unit, second.unit)
          return true
        end

        if first.quantity.is_a?(String) || second.quantity.is_a?(String) || first.unit.is_a?(String) ||
            second.unit.is_a?(String)
          return false
        end

        first_quantity = first.quantity * first.unit
        first_quantity_max = first.quantity_max * first.unit
        second_quantity = second.quantity * second.unit
        second_quantity_max = second.quantity_max * second.unit
        first_quantity == second_quantity && first_quantity_max == second_quantity_max
      end

      def composite_amounts_pattern(tokens)
        composite_amounts = []
        COMPOSITE_AMOUNT_PATTERNS.each do |pattern_name, pattern_info|
          start1 = pattern_info[:start1]
          start2 = pattern_info[:start2]
          conj_index = pattern_info[:conj_index]

          match_pattern(tokens, pattern_info[:pattern], ignore_other_labels: false).each do |match|
            if pattern_name == "ptfloz" || pattern_name == "lboz"
              first_unit = tokens[match[start1 + 1]].text
              last_unit = tokens[match[-1]].text
              next unless COMPOSITE_VALID_FIRST_UNITS.include?(first_unit) && COMPOSITE_VALID_LAST_UNITS.include?(last_unit)
            elsif tokens[match[conj_index]].text.downcase != pattern_info[:conjunction]
              next
            end

            mstart1 = match[start1]
            quantity_1 = tokens[mstart1].text
            unit_1 = tokens[match[start1 + 1]].text
            score_1 = mean(match[start1, 2].map { |i| tokens[i].score })
            text_1 = Common.py_strip([quantity_1, unit_1].join(" "))

            first_amount = Utils.ingredient_amount_factory(
              quantity_1, unit_1, text_1, score_1, tokens[mstart1].index,
              string_units:,
              volumetric_units_system:,
              custom_units:
            )

            mstart2 = match[start2]
            quantity_2 = tokens[mstart2].text
            unit_2 = match[(start2 + 1)..].map { |i| tokens[i].text }.join(" ")
            score_2 = mean(match[start2..].map { |i| tokens[i].score })
            text_2 = Common.py_strip([quantity_2, unit_2].join(" "))

            second_amount = Utils.ingredient_amount_factory(
              quantity_2, unit_2, text_2, score_2, tokens[mstart2].index,
              string_units:,
              volumetric_units_system:,
              custom_units:
            )

            prepared = prepared?(mstart1, tokens) || prepared?(mstart2, tokens)
            approximate = approximate?(mstart1, tokens) || approximate?(mstart2, tokens)
            singular = singular?(mstart1 + 1, tokens) || singular?(match[-1], tokens)

            if singular_and_approximate?(mstart1, tokens) || singular_and_approximate?(mstart2, tokens)
              approximate = true
              singular = true
            end

            if approximate
              first_amount.approximate = true
              second_amount.approximate = true
            end

            if singular
              first_amount.singular = true
              second_amount.singular = true
            end

            if prepared
              first_amount.prepared_ingredient = true
              second_amount.prepared_ingredient = true
            end

            composite_amounts << CompositeIngredientAmount.new(
              amounts: [first_amount, second_amount],
              join: pattern_info[:join],
              subtractive: pattern_info[:subtractive]
            )

            consumed.concat(match.map { |i| tokens[i].index })
          end
        end

        composite_amounts
      end

      def match_pattern(tokens, pattern, ignore_other_labels: true)
        labels = tokens.map(&:label)

        plen = pattern.size
        plabels = pattern.uniq

        return [] unless plabels.all? { |label| labels.include?(label) }

        if ignore_other_labels
          idx = labels.each_index.select { |i| plabels.include?(labels[i]) }
          lbls = idx.map { |i| labels[i] }
        else
          lbls = labels
          idx = labels.each_index.to_a
        end

        return [] if plen > lbls.size

        matches = []
        i = 0
        while i < lbls.size
          if lbls[i] == pattern[0] && lbls[i, plen] == pattern
            matches << idx[i, plen]
            i += plen
          else
            i += 1
          end
        end

        matches
      end

      def fallback_pattern(tokens)
        amounts = []

        related_idx = tokens.select { |t| RELATED_AMOUNT_PREFIXES.include?(t.text) }.map { |t| t.index + 1 }

        tokens.each_with_index do |token, i|
          if token.label == "QTY"
            prev = (i > 0) ? tokens[i - 1] : nil
            if prev && token.text == "dozen" && prev.label == "QTY"
              amounts[-1].quantity = amounts[-1].quantity + " dozen"
              amounts[-1].confidence << token.score
            else
              after_multiplier = !prev.nil? && prev.label == "QTY" && prev.text.end_with?("x")
              amounts << PartialIngredientAmount.new(
                quantity: token.text,
                unit: [],
                confidence: [token.score],
                starting_index: token.index,
                related_to_previous: after_multiplier || related_idx.include?(token.index)
              )
            end
          elsif token.label == "UNIT"
            if amounts.empty?
              implicit_quantity = false
              quantity = ""
              if !token.plural? && tokens[0, i].none? { |t| Constants::INDEFINITE_QUANTIFIERS.include?(t.text.downcase) }
                quantity = "1"
                implicit_quantity = true
              end

              amounts << PartialIngredientAmount.new(
                quantity:,
                unit: [],
                confidence: [token.score],
                starting_index: token.index,
                implicit_quantity:
              )
            end

            current_amount = amounts[-1]
            text = token.text
            if token.plural? && current_amount.implicit_quantity
              current_amount.quantity = ""
              current_amount.implicit_quantity = false
              text = Utils.pluralise_units(token.text, custom_units)
            elsif token.plural? && current_amount.quantity == ""
              text = Utils.pluralise_units(token.text, custom_units)
            end

            current_amount.unit << text
            current_amount.confidence << token.score
          else
            next
          end

          current_amount = amounts[-1]
          current_amount.approximate = true if approximate?(i, tokens)
          current_amount.singular = true if singular?(i, tokens)

          if singular_and_approximate?(i, tokens)
            current_amount.approximate = true
            current_amount.singular = true
          end

          current_amount.prepared_ingredient = true if prepared?(i, tokens)
        end

        amounts = distribute_related_flags(amounts)

        amounts.map do |amount|
          unit = amount.unit.join(" ")
          text = Common.py_strip([amount.quantity, unit].join(" "))

          processed = Utils.ingredient_amount_factory(
            amount.quantity, unit, text, mean(amount.confidence), amount.starting_index,
            approximate: amount.approximate?,
            singular: amount.singular?,
            prepared_ingredient: amount.prepared_ingredient?,
            string_units:,
            volumetric_units_system:,
            custom_units:
          )

          if amount.implicit_quantity
            IngredientParser.logger&.debug { "Implicit quantity of '#{amount.quantity}' applied to '#{text}'." }
          end

          processed
        end
      end

      def approximate?(i, tokens)
        if tokens[i].label == "QTY" && i > 0 && Constants::APPROXIMATE_PREFIXES.include?(tokens[i - 1].text.downcase)
          consumed << tokens[i - 1].index
          true
        elsif tokens[i].label == "QTY" && i > 1 && tokens[i - 1].text == "." &&
            Constants::APPROXIMATE_PREFIXES.include?(tokens[i - 2].text.downcase)
          consumed << tokens[i - 1].index
          consumed << tokens[i - 2].index
          true
        elsif tokens[i].label == "UNIT" && i > 0 && Constants::APPROXIMATE_PREFIXES.include?(tokens[i - 1].text.downcase)
          consumed << tokens[i - 1].index
          true
        elsif (tokens[i].label == "UNIT" || tokens[i].label == "QTY") && i < tokens.size - 2 &&
            Constants::APPROXIMATE_SUFFIXES.include?(tokens[i + 1, 2].map { |t| t.text.downcase })
          consumed << tokens[i + 1].index
          consumed << tokens[i + 2].index
          true
        else
          false
        end
      end

      def singular?(i, tokens)
        return false if i == tokens.size - 1

        if tokens[i].label == "UNIT" && Constants::SINGULAR_TOKENS.include?(tokens[i + 1].text.downcase)
          consumed << tokens[i + 1].index
          return true
        end

        return false if i == tokens.size - 2

        if tokens[i].label == "UNIT" && (tokens[i + 1].text == ")" || tokens[i + 1].text == "]") &&
            Constants::SINGULAR_TOKENS.include?(tokens[i + 2].text.downcase)
          consumed << tokens[i + 2].index
          return true
        end

        false
      end

      def singular_and_approximate?(i, tokens)
        if tokens[i].label == "QTY" && i > 1 && Constants::APPROXIMATE_PREFIXES.include?(tokens[i - 1].text.downcase) &&
            Constants::SINGULAR_TOKENS.include?(tokens[i - 2].text.downcase)
          consumed << tokens[i - 1].index
          consumed << tokens[i - 2].index
          true
        elsif tokens[i].label == "UNIT" && i < tokens.size - 3 &&
            Constants::APPROXIMATE_SUFFIXES.include?(tokens[i + 1, 2].map { |t| t.text.downcase }) &&
            Constants::SINGULAR_TOKENS.include?(tokens[i + 3].text.downcase)
          consumed << tokens[i + 1].index
          consumed << tokens[i + 2].index
          consumed << tokens[i + 3].index
          true
        else
          false
        end
      end

      def prepared?(i, tokens)
        return false if i < 2
        return false if tokens[i].label != "QTY"

        Constants::PREPARED_INGREDIENT_TOKENS.each do |pattern|
          if tokens[i - 2, 2].map { |t| t.text.downcase } == pattern
            consumed << tokens[i - 1].index
            consumed << tokens[i - 2].index
            return true
          elsif i > 2 && Constants::APPROXIMATE_PREFIXES.include?(tokens[i - 1].text.downcase) &&
              tokens[i - 3, 2].map { |t| t.text.downcase } == pattern
            consumed << tokens[i - 2].index
            consumed << tokens[i - 3].index
            return true
          end
        end

        false
      end

      def distribute_related_flags(amounts)
        grouped = []
        amounts.each do |amount|
          if !grouped.empty? && amount.related_to_previous
            grouped[-1] << amount
          else
            grouped << [amount]
          end
        end

        grouped.each do |group|
          group.each { |am| am.approximate = true } if group.any?(&:approximate?)
          group.each { |am| am.singular = true } if group.any?(&:singular?)
          group.each { |am| am.prepared_ingredient = true } if group.any?(&:prepared_ingredient?)

          singular_after_multiplier = false
          group.each do |amount|
            if singular_after_multiplier
              amount.singular = true
              next
            end

            singular_after_multiplier = true if amount.quantity.end_with?("x")
          end
        end

        grouped.flatten(1)
      end
    end
  end
end
