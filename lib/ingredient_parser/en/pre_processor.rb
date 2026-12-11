# frozen_string_literal: true

module IngredientParser
  module En
    class PreProcessor
      CONSECUTIVE_SPACES = Regex.compile('\s+')
      PUNCTUATION = Set.new("!\"\#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".chars + ["--"]).freeze

      CONTEXT_FEATURES = Set[
        "after_sentence_split", "dimensional_phrase", "ends_with_inch_symbol", "example_phrase", "is_after_plus",
        "is_dimension", "is_in_parens", "is_length_unit", "is_punc", "is_size", "is_unit", "mip_end", "mip_start",
        "number_type", "pos", "stem", "within_mip", "within_mip_clause_-1", "within_mip_clause_-2",
        "within_mip_clause_0", "word_shape"
      ].freeze
      LIMITED_CONTEXT_FEATURES = Set["word_shape"].freeze
      CONTEXT_TOKEN_PREFIXES = {-3 => "prev3_", -2 => "prev2_", -1 => "prev_", 1 => "next_", 2 => "next2_",
                                3 => "next3_"}.freeze
      CONTEXT_FEATURE_OFFSETS = CONTEXT_TOKEN_PREFIXES.map do |offset, prefix|
        [offset, prefix, CONTEXT_FEATURES.to_h { |feature| [feature, (prefix + feature).freeze] }.freeze].freeze
      end.freeze

      POS_NGRAM_FEATURES = CONTEXT_TOKEN_PREFIXES.values.to_h { |prefix| [prefix, "#{prefix}pos_ngram".freeze] }.freeze
      UNITS_QUANTITY_CANDIDATE = Regex.compile(
        "[#{(Constants::FLATTENED_UNITS_LIST | ["x"] | Constants::LENGTH_UNITS).map { |unit| unit[-1] }.uniq.join}]\\d"
      )
      DEFAULT_SINGULAR_UNITS = Constants::UNITS.values.to_set.freeze
      LENGTH_BUCKETS = [2, 4, 8, 12, 16, 20, 32, 64].freeze
      SHAPE_FROM = "a-zA-Z0-9"
      SHAPE_TO = "#{"x" * 26}#{"X" * 26}#{"d" * 10}"
      NATIVE_FEATURE_ASSEMBLER = if defined?(Native::SentenceFeatureAssembler)
        Native::SentenceFeatureAssembler.new(
          CONTEXT_FEATURES.to_a, LIMITED_CONTEXT_FEATURES.to_a, CONTEXT_TOKEN_PREFIXES.to_a
        )
      end
      private_constant :CONTEXT_TOKEN_PREFIXES, :POS_NGRAM_FEATURES, :UNITS_QUANTITY_CANDIDATE, :LENGTH_BUCKETS, :SHAPE_FROM, :SHAPE_TO,
        :NATIVE_FEATURE_ASSEMBLER

      attr_reader :input, :sentence, :singularised_indices, :tokenized_sentence, :disambiguator, :token_is_unit,
        :n_tokens, :sentence_structure

      def initialize(input_sentence, custom_units: nil)
        raise ArgumentError, "Cannot pre-process empty sentence." if input_sentence == ""

        @input = input_sentence
        if custom_units.nil?
          @units = Constants::UNITS
          @flattened_units = Constants::FLATTENED_UNITS_LIST
          @singular_custom_units = Set.new.freeze
        else
          @units = Constants::UNITS.merge(custom_units)
          @flattened_units = Constants::FLATTENED_UNITS_LIST | custom_units.flat_map { |plural, singular| [plural, singular] }
          @singular_custom_units = custom_units.values.to_set.freeze
        end

        @sentence = normalise(input_sentence)
        IngredientParser.logger&.debug { "Normalised sentence: '#{@sentence}'." }

        @singularised_indices = []
        @tokenized_sentence = calculate_tokens(@sentence)
        @disambiguator = Disambiguator.new(@tokenized_sentence, @singularised_indices)
        @token_is_unit = @tokenized_sentence.map { |t| unit?(t.index) }
        @n_tokens = @tokenized_sentence.size
        @sentence_structure = SentenceStructureFeatures.new(@tokenized_sentence, @flattened_units, @token_is_unit)
      end

      def inspect
        "PreProcessor(\"#{@input}\")"
      end

      def to_s
        [
          "Pre-processed recipe ingredient sentence",
          "\t  Input: #{@input}",
          "\tCleaned: #{@sentence}",
          "\t Tokens: #{Common.py_repr(@tokenized_sentence.map(&:text))}"
        ].join("\n")
      end

      def sentence_features
        IngredientParser.logger&.debug { "Generating features for tokens." }

        pos_tags = @tokenized_sentence.map(&:pos_tag)
        sentence_features = @tokenized_sentence.map { |token| common_features(token) }
        if NATIVE_FEATURE_ASSEMBLER
          NATIVE_FEATURE_ASSEMBLER.assemble(sentence_features, pos_tags, whole_sentence_features)
        else
          assemble_features(sentence_features, pos_tags, whole_sentence_features)
        end
      end

      private

      def assemble_features(sentence_features, pos_tags, whole_sentence_features)
        sentence_pos_tags = Array.new(3, "<BOS>") + pos_tags + Array.new(3, "<EOS>")
        sentence_features.each_with_index do |features, i|
          prev = (i > 0) ? sentence_features[i - 1] : nil
          nxt = (i < @n_tokens - 1) ? sentence_features[i + 1] : nil

          prev_stem = prev ? prev["stem"] : "<BOS>"
          features["prev_stem+stem"] = "#{prev_stem}+#{features["stem"]}"
          features["is_unit+prev_num"] = "#{py_bool(features["is_unit"])}+#{py_bool(!prev.nil? && prev["stem"] == "!num")}"
          features["pos+segment"] = "#{features["pos"]}+#{features["segment"]}"
          if nxt && features["stem"] == "!num"
            features["number_type+next_is_unit"] = "#{features.fetch("number_type")}+#{py_bool(nxt["is_unit"])}"
          end
          features["pos_ngram_centered"] = sentence_pos_tags[i + 2, 3].join("+")
          features.merge!(whole_sentence_features)
        end

        context_features = sentence_features.map do |features|
          features.filter_map { |feature, value| [feature, value] if CONTEXT_FEATURES.include?(feature) }
        end
        limited_context_features = context_features.map do |pairs|
          pairs.reject { |pair| LIMITED_CONTEXT_FEATURES.include?(pair[0]) }
        end

        sentence_features.each_with_index do |features, i|
          CONTEXT_FEATURE_OFFSETS.each do |offset, prefix, context_feature_names|
            context_index = i + offset
            if context_index >= 0 && context_index < @n_tokens
              pairs = (offset.abs > 1) ? limited_context_features[context_index] : context_features[context_index]
              pairs.each { |feature, value| features[context_feature_names[feature]] = value }
            end

            pos_ngram = pos_ngram(sentence_pos_tags, i, offset)
            if pos_ngram.count("<BOS>") < 2 && pos_ngram.count("<EOS>") < 2
              features[POS_NGRAM_FEATURES[prefix]] = pos_ngram.join("+")
            end
          end
        end

        sentence_features
      end

      def normalise(sentence)
        funcs = [
          method(:unescape_html), method(:remove_price_annotations), method(:replace_en_em_dash),
          method(:noramlize_quote_marks), method(:replace_unicode_fractions),
          Utils.method(:combine_quantities_split_by_and), method(:identify_fractions),
          method(:split_quantity_and_units), method(:remove_unit_trailing_period), Utils.method(:replace_string_range),
          method(:replace_dupe_units_ranges), method(:merge_quantity_x), method(:collapse_ranges),
          method(:expand_hyphen_split_names)
        ]
        funcs.each do |func|
          sentence = func.call(sentence)
          IngredientParser.logger&.debug { "#{func.name}: #{sentence}" }
        end

        Common.py_strip(sentence)
      end

      def remove_price_annotations(sentence)
        sentence.gsub(Regex::CURRENCY_PATTERN, "")
      end

      def replace_en_em_dash(sentence)
        sentence.tr("–", "-").gsub("—", " - ")
      end

      def noramlize_quote_marks(sentence)
        sentence.tr("”“″’′", "\"\"\"''")
      end

      def unescape_html(sentence)
        HTML.unescape(sentence)
      end

      def identify_fractions(sentence)
        sentence = sentence.tr("\u2044", "/")
        matches = sentence.scan(Regex::FRACTION_PARTS_PATTERN).map { |(match)| Common.py_strip(match) }
        return sentence if matches.empty?

        matches = matches.each_with_index.sort_by { |match, i| [-match.length, i] }.map(&:first)
        matches.each do |match|
          next if !match.include?(" ") && percentage_ratio?(match)

          replacement = match.tr("/", "$")
          replacement = replacement.include?(" ") ? replacement.gsub(CONSECUTIVE_SPACES, "#") : "##{replacement}"
          sentence = sentence.gsub(match) { replacement }
        end

        sentence
      end

      # Python skips bare X/Y where int(X) + int(Y) == 100; int() fails, and the
      # fraction is kept, when X holds whitespace other than " ".
      def percentage_ratio?(match)
        numerator, denominator = match.split("/", -1)
        return false unless numerator.match?(/\A\p{Nd}+\z/) && denominator.match?(/\A\p{Nd}+\z/)

        Common.ascii_digits(numerator).to_i + Common.ascii_digits(denominator).to_i == 100
      end

      def replace_unicode_fractions(sentence)
        Constants::UNICODE_FRACTIONS_TO_TEXT.each do |f_unicode, f_ascii|
          sentence = sentence.gsub(f_unicode, f_ascii) if sentence.include?(f_unicode)
        end
        sentence
      end

      def split_quantity_and_units(sentence)
        sentence = sentence.gsub(Regex::QUANTITY_UNITS_PATTERN, '\1 \2')
        # UNITS_QUANTITY_PATTERN can only match where a unit's last letter precedes a
        # digit; checking that first skips its slow scan on most sentences.
        if UNITS_QUANTITY_CANDIDATE.match?(sentence)
          sentence = sentence.gsub(Regex::UNITS_QUANTITY_PATTERN, '\1 \2')
        end
        if sentence.include?("-")
          sentence = sentence.gsub(Regex::UNITS_HYPHEN_QUANTITY_PATTERN, '\1 - \2')
          sentence = sentence.gsub(Regex::STRING_QUANTITY_HYPHEN_PATTERN, '\1 \2')
        end
        sentence
      end

      def remove_unit_trailing_period(sentence)
        sentence.gsub(Regex::UNITS_WITH_TRAILING_PERIOD) { |match| match.delete_suffix(".") }
      end

      def replace_dupe_units_ranges(sentence)
        sentence.scan(Regex::DUPE_UNIT_RANGES_PATTERN).each do |full_match, quantity1, unit1, quantity2, unit2|
          next if unit1 != unit2 && !Utils.unit_synonym?(unit1, unit2)
          next if !@flattened_units.include?(unit1) && !Constants::LENGTH_UNITS.include?(unit1)

          replacement = "#{quantity1}-#{quantity2} #{unit1}"
          sentence = sentence.gsub(full_match) { replacement }
        end
        sentence
      end

      def merge_quantity_x(sentence)
        sentence.gsub(Regex::QUANTITY_X_PATTERN, '\1x ')
      end

      def collapse_ranges(sentence)
        sentence.gsub(Regex::EXPANDED_RANGE, '\1-\2')
      end

      def expand_hyphen_split_names(sentence)
        sentence.to_enum(:scan, Regex::HYPHEN_SPLIT_NAME_PATTERN).map { Regexp.last_match }.each do |match|
          split_word = match[1]
          replacement = "#{split_word}#{match[2]} "
          sentence = sentence.gsub(Regex.compile("\\b#{split_word}\\s")) { replacement }
        end
        sentence
      end

      def calculate_tokens(sentence)
        tokens = []
        paren_depth = segment = 0
        Utils.pos_tag(Tokenize.tokenize(sentence)).each_with_index do |(text, pos), i|
          token_is_numeric = Utils.numeric?(text)
          lower_text = Common.py_lower(text)

          singular = @units[text]
          if singular && !singular.empty? && singular != text
            @singularised_indices << i
            feat_text = singular
            text = singular
          elsif token_is_numeric
            feat_text = "!num"
          else
            feat_text = text
          end

          if token_is_numeric
            pos = "CD"
          elsif lower_text == "c" || lower_text == "g"
            pos = "NN"
          elsif lower_text == "and/or" || lower_text == "or" || lower_text == "and"
            pos = "CC"
          elsif lower_text == "e.g."
            pos = "IN"
          elsif lower_text == "/"
            pos = "SYM"
          elsif lower_text == "in" && i > 0 && tokens[i - 1].feat_text == "!num"
            pos = "NN"
          end

          features = TokenFeatures.new(
            stem: Utils.stem(feat_text),
            shape: word_shape(text),
            is_punc: punc?(feat_text),
            is_dimension: dimension?(feat_text),
            ends_with_inch_symbol: ends_with_inch_symbol(feat_text)
          )

          paren_depth += 1 if Constants::OPEN_BRACKET.include?(feat_text)

          tokens << Token.new(index: i, text:, feat_text:, pos_tag: pos, segment:, paren_depth:, features:)

          if Constants::CLOSE_BRACKET.include?(feat_text)
            paren_depth = [paren_depth - 1, 0].max
          elsif Constants::BREAKS.include?(feat_text) && paren_depth == 0
            segment += 1
          end
        end

        IngredientParser.logger&.debug { "Tokenized sentence: #{Common.py_repr(tokens.map(&:text))}." }
        IngredientParser.logger&.debug { "Singularised tokens at indices: #{Common.py_repr(@singularised_indices)}." }
        tokens
      end

      def unit?(index)
        return @disambiguator.does_feature_apply(index, "is_unit") if @disambiguator.ambiguous?(index, "is_unit")

        text = @tokenized_sentence[index].feat_text
        (DEFAULT_SINGULAR_UNITS.include?(text) || @singular_custom_units.include?(text)) &&
          !Constants::LENGTH_UNITS.include?(Common.py_lower(text))
      end

      def size?(index)
        return @disambiguator.does_feature_apply(index, "is_size") if @disambiguator.ambiguous?(index, "is_size")

        Constants::SIZES.include?(Common.py_lower(@tokenized_sentence[index].feat_text))
      end

      def dimension?(token)
        lower = Common.py_lower(token)
        return true if Constants::DIMENSIONS.include?(lower)

        token.include?("-") && Constants::DIMENSIONS.include?(lower.split("-", -1).last)
      end

      def ends_with_inch_symbol(token)
        Regex::INCH_SIZE_PATTERN.match?(token)
      end

      def length_unit?(index)
        token = @tokenized_sentence[index].feat_text
        return index > 0 && @tokenized_sentence[index - 1].feat_text == "!num" if token == "in"

        Constants::LENGTH_UNITS.include?(Common.py_lower(token))
      end

      def punc?(token)
        PUNCTUATION.include?(token)
      end

      def follows_plus(index)
        @tokenized_sentence.first(index).any? { |t| t.feat_text == "plus" }
      end

      def follows_colon(index)
        @tokenized_sentence.first(index).any? { |t| t.feat_text == ":" }
      end

      def inside_parentheses?(index)
        @tokenized_sentence[index].paren_depth > 0
      end

      def sentence_length_bucket
        LENGTH_BUCKETS.reverse_each.find { |length_bucket| @n_tokens >= length_bucket } || 1
      end

      def number_type(token)
        token = Common.py_lower(token)
        if Constants::STRING_NUMBERS.key?(token) || token == "dozen"
          "word"
        elsif token.end_with?("x")
          "multiplier"
        elsif token[1..]&.include?("-")
          "range"
        elsif token.include?("#")
          "fraction"
        elsif token.include?(".")
          "decimal"
        else
          "integer"
        end
      end

      def word_shape(token)
        shape = remove_accents(token).tr(SHAPE_FROM, SHAPE_TO)
        shape.gsub(Regex::WORD_SHAPE_RUN_PATTERN) { $1 * 3 }
      end

      def remove_accents(token)
        return token if token.ascii_only?

        token.unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
      end

      def common_features(token)
        token = @tokenized_sentence[token.index]
        features = {
          "bias" => "",
          "pos" => token.pos_tag,
          "stem" => token.features.stem,
          "is_punc" => token.features.punc?,
          "is_dimension" => token.features.dimension?,
          "word_shape" => token.features.shape,
          "ends_with_inch_symbol" => token.features.ends_with_inch_symbol?,
          "is_unit" => @token_is_unit[token.index],
          "is_size" => size?(token.index),
          "is_in_parens" => inside_parentheses?(token.index),
          "is_after_plus" => follows_plus(token.index),
          "is_after_colon" => follows_colon(token.index),
          "is_length_unit" => length_unit?(token.index)
        }

        features["token"] = token.feat_text if token.feat_text != token.features.stem
        features["number_type"] = number_type(token.text) if token.feat_text == "!num"

        features.merge!(ngram_features(token.feat_text))
        features.merge!(@sentence_structure.token_features(token.index))
      end

      def ngram_features(token)
        return {} if token == "!num" || token.length < 4

        {"prefix_3" => Common.py_lower(token[0, 3]), "suffix_3" => Common.py_lower(token[-3..])}
      end

      def pos_ngram(sentence_tags, index, offset)
        if offset < 0
          sentence_tags[(index + offset + 3)..(index + 3)]
        else
          sentence_tags[(index + 3)..(index + offset + 3)]
        end
      end

      def whole_sentence_features
        {
          "sentence_length" => sentence_length_bucket.to_s,
          "starts_with_qty" => @tokenized_sentence.fetch(0).feat_text == "!num",
          "starts_with_unit" => @token_is_unit[0],
          "has_or" => @tokenized_sentence.any? { |t| Constants::OR_TOKENS.include?(Common.py_lower(t.feat_text)) }
        }
      end

      def py_bool(value)
        value ? "True" : "False"
      end
    end
  end
end
