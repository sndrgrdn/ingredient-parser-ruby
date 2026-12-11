# frozen_string_literal: true

module IngredientParser
  module En
    class SentenceStructureFeatures
      EXAMPLE_PHRASE_START_IN = [%w[AS IN], %w[LIKE IN], %w[E.G. IN]].freeze
      EXAMPLE_PHRASE_START_JJ = [[%w[SUCH JJ], %w[AS IN]]].freeze
      CANDIDATE_IN_WORDS = Set["as", "like", "e.g."].freeze

      MIP_PARSER = ChunkParser.new(<<~GRAMMAR)
        # Extended multi-ingredient phrase containing of 3 ingredients
        # w, x or y z
        EMIP: {<NN.*|JJ.*|VB.*>+<,><NN.*|JJ.*|VB.*>+<,>?<CC><DT|NN.*|JJ.*|VB.*>*<NN.*>}
        # Multi-ingredient phrase containing of 2 ingredients
        # x or y z
        MIP: {<NN.*|JJ.*|VB.*>+<CC><DT|NN.*|JJ.*|VB.*>*<NN.*>}
      GRAMMAR

      COMPOUND_PARSER = ChunkParser.new(<<~GRAMMAR)
        CS_WU: {<CC><RB>?<CD|DT>+<RB>?<UNIT|SIZE>+} # with unit: quantity with unit/size
        CS_NU: {<CC><CD>+<NN.*|JJ.*>}  # no unit: quantity but no unit or size
        CS_HALF: {<CC><HALF>} # "or half the", "or half that" etc.
      GRAMMAR

      EXAMPLE_PARSER = ChunkParser.new(<<~GRAMMAR)
        NP: {(<NN.*|JJ.*>+<,>?)*<CC|DT>?<NN.*|JJ.*>*<NN.*>}
        EX: {<JJ.*>?<IN><NP>}
      GRAMMAR

      DIMENSIONAL_PHRASE_PARSER = ChunkParser.new(<<~'GRAMMAR')
        LENGTH: {<CD><LEN>}
        PLENGTH: {<\(><LENGTH><\)>}  # LENGTH in parentheses
        SLENGTH: {<SYM><LENGTH>}  # LENGTH following forward slash
        DP: {<LENGTH><SLENGTH|PLENGTH>?<IN>?<DIM>*}
      GRAMMAR

      attr_reader :tokenized_sentence, :token_is_unit, :candidate_cc, :candidate_in, :mip_phrases,
        :sentence_splits, :example_phrases, :dimensional_phrases, :mip_features, :sentence_split_features,
        :example_phrase_features, :dimensional_features, :segment_features, :paren_span_features

      def initialize(tokenized_sentence, units, token_is_unit)
        @tokenized_sentence = tokenized_sentence
        @token_is_unit = token_is_unit
        @units = units
        @lower = tokenized_sentence.map { |t| Common.py_lower(t.text) }

        @candidate_cc = tokenized_sentence.each_index.any? do |i|
          tokenized_sentence[i].pos_tag == "CC" && Constants::OR_TOKENS.include?(@lower[i])
        end
        @candidate_in = tokenized_sentence.each_index.any? do |i|
          tokenized_sentence[i].pos_tag == "IN" && CANDIDATE_IN_WORDS.include?(@lower[i])
        end

        @mip_features = determine_mip_features(tokenized_sentence)
        @sentence_split_features = determine_sentence_split_features(tokenized_sentence)
        @example_phrase_features = determine_example_phrase_features(tokenized_sentence)
        @dimensional_features = determine_dimensional_features(tokenized_sentence)
        @segment_features = determine_segment_features(tokenized_sentence)
        @paren_span_features = determine_paren_features(tokenized_sentence)
      end

      # Python's __repr__ omits the closing parenthesis; kept.
      def inspect
        mip = "[#{@mip_phrases.map { |indices, label| "(#{Common.py_repr(indices)}, #{Common.py_repr(label)})" }.join(", ")}]"
        dimensional = "[#{@dimensional_phrases.map { |phrase| tuple_repr(phrase) }.join(", ")}]"
        "SentenceStructureFeatures(mip_phrases: #{mip}, sentence_splits: #{Common.py_repr(@sentence_splits)}, " \
          "example_phrases: #{Common.py_repr(@example_phrases)}, dimensional_phrases: #{dimensional}"
      end

      def determine_mip_features(tokenized_sentence)
        @mip_phrases = []
        mip_features = tokenized_sentence.map { {"mip_start" => false, "mip_end" => false, "within_mip" => false} }
        return mip_features unless @candidate_cc

        text_pos = tokenized_sentence.map { |token| [token.text, token.pos_tag] }
        parsed = MIP_PARSER.parse(text_pos)
        IngredientParser.logger&.debug { "MIP parser: \n#{parsed}" }
        get_subtree_indices(parsed, ["EMIP", "MIP"]).each do |indices, label|
          next if cc_is_not_or(text_pos, indices)

          first = @lower[indices[0]]
          indices = indices[1..] if @units.include?(first) || Constants::SIZES.include?(first)
          next if indices.empty?
          next if tokenized_sentence[indices[0]].pos_tag == "CC"

          @mip_phrases << [indices, label]
          clauses, clause_boundaries = get_mip_clauses(indices, label)
          mip_clause_pattern = clauses.map(&:size).join("-")
          head_stem = tokenized_sentence[indices[-1]].features.stem
          first_stem = tokenized_sentence[indices[0]].features.stem

          clause = 0
          indices.each_with_index.reverse_each do |index, i|
            features = mip_features[index]
            features["mip_clause_pattern"] = mip_clause_pattern
            features["shared_head_stem"] = head_stem
            features["shared_first_stem"] = first_stem
            features["within_mip"] = true
            if i == 0
              features["mip_start"] = true
            elsif i == indices.size - 1
              features["mip_end"] = true
            end

            if clause_boundaries.include?(index)
              clause -= 1
              next
            end

            features["mip_clause"] = clause.to_s
            clause_start_index = clauses.fetch(clause)[0]
            features["clause_first_pos"] = tokenized_sentence[clause_start_index].pos_tag
          end
        end

        mip_features
      end

      def determine_sentence_split_features(tokenized_sentence)
        @sentence_splits = []
        sentence_split_features = tokenized_sentence.map { {"after_sentence_split" => false} }
        return sentence_split_features unless @candidate_cc

        text_pos = tokenized_sentence.map do |t|
          lower = @lower[t.index]
          pos = if @token_is_unit[t.index]
            "UNIT"
          elsif Constants::SIZES.include?(lower)
            "SIZE"
          elsif lower == "half"
            "HALF"
          elsif lower.end_with?("%")
            "VB"
          else
            t.pos_tag
          end
          [t.feat_text, pos]
        end

        parsed = COMPOUND_PARSER.parse(text_pos)
        IngredientParser.logger&.debug { "Sentence split parser: \n#{parsed}" }
        get_subtree_indices(parsed, ["CS_WU", "CS_NU", "CS_HALF"]).each do |indices, _label|
          next if cc_is_not_or(text_pos, indices)

          split_idx = indices[0]
          token_before_split = @lower[split_idx - 1]
          if split_idx > 0 && (@units.include?(token_before_split) || Constants::SIZES.include?(token_before_split))
            next
          end

          @sentence_splits << split_idx
          sentence_split_features[split_idx..].each { |features| features["after_sentence_split"] = true }
        end

        sentence_split_features
      end

      def determine_example_phrase_features(tokenized_sentence)
        @example_phrases = []
        example_phrase_features = tokenized_sentence.map { {"example_phrase" => false} }
        return example_phrase_features unless @candidate_in

        text_pos = tokenized_sentence.map { |token| [token.text, token.pos_tag] }
        parsed = EXAMPLE_PARSER.parse(text_pos)
        IngredientParser.logger&.debug { "Example parser: \n#{parsed}" }
        get_subtree_indices(parsed, ["EX"]).each do |indices, _label|
          phrase_text_pos = indices.map { |i| [tokenized_sentence[i].text.upcase, tokenized_sentence[i].pos_tag] }

          phrase_indices = []
          if EXAMPLE_PHRASE_START_JJ.include?(phrase_text_pos[0, 2])
            phrase_indices = indices
          elsif EXAMPLE_PHRASE_START_IN.include?(phrase_text_pos[0])
            phrase_indices = indices
          elsif phrase_text_pos[0][1] == "JJ" && EXAMPLE_PHRASE_START_IN.include?(phrase_text_pos.fetch(1))
            phrase_indices = indices[1..]
          end

          next if phrase_indices.empty?

          @example_phrases << phrase_indices
          phrase_indices.each { |index| example_phrase_features[index]["example_phrase"] = true }
        end

        example_phrase_features
      end

      def determine_dimensional_features(tokenized_sentence)
        @dimensional_phrases = []
        dimensional_features = tokenized_sentence.map { {} }
        includes_len = false

        text_pos = tokenized_sentence.map do |t|
          lower = @lower[t.index]
          pos = if Constants::LENGTH_UNITS.include?(lower) && t.pos_tag != "IN"
            includes_len = true
            "LEN"
          elsif Constants::DIMENSIONS.include?(lower)
            "DIM"
          else
            t.pos_tag
          end
          [t.feat_text, pos]
        end
        return dimensional_features unless includes_len

        parsed = DIMENSIONAL_PHRASE_PARSER.parse(text_pos)
        IngredientParser.logger&.debug { "Dimensional phrase parser: \n#{parsed}" }
        @dimensional_phrases = get_subtree_indices(parsed, ["DP"]).map(&:first)
        @dimensional_phrases.flatten.each { |index| dimensional_features[index]["dimensional_phrase"] = true }

        dimensional_features
      end

      def determine_segment_features(tokenized_sentence)
        segment_members = Hash.new { |hash, key| hash[key] = [] }
        tokenized_sentence.each do |token|
          segment_members[token.segment] << token.index unless Constants::BREAKS.include?(token.text)
        end
        last_segment = segment_members.keys.max || 0
        segment_has_qty = segment_members.transform_values do |members|
          members.any? { |member| @tokenized_sentence[member].feat_text == "!num" }
        end

        tokenized_sentence.map do |token|
          features = {
            "segment" => [token.segment, 3].min.to_s,
            "segment_from_end" => [last_segment - token.segment, 2].min.to_s
          }
          if Constants::BREAKS.include?(token.text)
            features["segment_position"] = "SEP"
            next features
          end

          members = segment_members[token.segment]
          n_members = members.size
          features["segment_position"] = if n_members == 1
            "ONLY"
          elsif token.index == members[0]
            "FIRST"
          elsif token.index == members[-1]
            "LAST"
          else
            "MID"
          end

          if n_members > 1
            features["segment_length"] = if n_members == 2
              "2"
            else
              ((n_members <= 4) ? "3-4" : "5+")
            end
          end

          features["segment_starts_with_qty"] = tokenized_sentence[members[0]].feat_text == "!num"

          if token.segment > 0
            features["qty_in_earlier_segment"] = (0...token.segment).any? { |segment| segment_has_qty[segment] }
          end

          features
        end
      end

      def determine_paren_features(tokenized_sentence)
        in_paren_tokens = tokenized_sentence.filter_map do |t|
          t.index if t.paren_depth > 0 && !Constants::OPEN_BRACKET.include?(t.text) &&
            !Constants::CLOSE_BRACKET.include?(t.text)
        end
        return Array.new(tokenized_sentence.size, {}.freeze) if in_paren_tokens.empty?

        paren_spans = Common.group_consecutive_idx(in_paren_tokens)
        paren_span_map = paren_spans.each_with_object({}) { |span, map| span.each { |idx| map[idx] = span } }
        IngredientParser.logger&.debug { "Parentheses spans: #{Common.py_repr(paren_spans)}" }

        tokenized_sentence.map do |token|
          members = paren_span_map[token.index]
          members.nil? ? {} : {"paren_first_pos" => tokenized_sentence[members[0]].pos_tag}
        end
      end

      def token_features(index)
        {
          **@mip_features[index],
          **@sentence_split_features[index],
          **@example_phrase_features[index],
          **@dimensional_features[index],
          **@segment_features[index],
          **@paren_span_features[index]
        }
      end

      private

      def get_subtree_indices(parent_tree, labels)
        result = []
        leaf_idx = 0
        parent_tree.each do |child|
          if child.is_a?(ChunkParser::Tree)
            num_leaves = child.leaves.size
            result << [(leaf_idx...leaf_idx + num_leaves).to_a, child.label] if labels.include?(child.label)
            leaf_idx += num_leaves
          else
            leaf_idx += 1
          end
        end
        result
      end

      def cc_is_not_or(text_pos, indices)
        cc_index = indices.index { |i| text_pos[i][1] == "CC" }
        return false if cc_index.nil?

        !Constants::OR_TOKENS.include?(Common.py_lower(text_pos[indices[cc_index]][0]))
      end

      def get_mip_clauses(phrase_indices, type)
        boundary_indices = []
        tags = phrase_indices.map { |i| @tokenized_sentence[i].pos_tag }
        if type == "MIP"
          add_boundary(boundary_indices, phrase_indices, tags, "CC")
        elsif type == "EMIP"
          add_boundary(boundary_indices, phrase_indices, tags, ",")
          add_boundary(boundary_indices, phrase_indices, tags, "CC")
        end

        clauses = phrase_indices.chunk_while { |a, b| boundary_indices.include?(a) == boundary_indices.include?(b) }
          .reject { |group| boundary_indices.include?(group[0]) }
        [clauses, boundary_indices]
      end

      def add_boundary(boundary_indices, phrase_indices, tags, tag)
        index = tags.index(tag)
        if index.nil?
          IngredientParser.logger&.debug { "Did not find #{tag} clause boundary in phrase at indices: #{phrase_indices}" }
        else
          boundary_indices << phrase_indices[index]
        end
      end

      def tuple_repr(values)
        (values.size == 1) ? "(#{Common.py_repr(values[0])},)" : "(#{values.map { |v| Common.py_repr(v) }.join(", ")})"
      end
    end
  end
end
