# frozen_string_literal: true

require "json"
require "zlib"

module IngredientParser
  class CRFInference
    NAME_LABELS = %w[B_NAME_TOK I_NAME_TOK NAME_VAR NAME_MOD NAME_SEP].freeze

    attr_reader :model, :model_file, :combined_name_labels

    def initialize(model_file, combined_name_labels: false)
      @model_file = model_file
      @mutex = Mutex.new
      load(model_file)
      @combined_name_labels = combined_name_labels
    end

    def inspect
      "CRFInference(model_file='#{@model_file}', combined_name_labels=#{@combined_name_labels})"
    end

    # The model keeps the marginals of the last sequence, so concurrent calls are serialised.
    def tag_from_features(sentence_features, expect_name_in_output: true, constrain_transitions: true)
      if @model.n_features.zero? || @model.n_labels.zero?
        raise ArgumentError, "NumpyViterbiInference model does not have any weights."
      end

      if @combined_name_labels && constrain_transitions
        IngredientParser.logger&.debug { "Ignoring constrain_transitions=True because combine_name_labels=True." }
        constrain_transitions = false
      end

      @mutex.synchronize do
        labels, scores = @model.predict_sequence(sentence_features, constrain_transitions: constrain_transitions)

        if expect_name_in_output && labels.none? { |label| label.include?("NAME") } &&
            !trained_with_combined_name_labels
          IngredientParser.logger&.debug { "No tokens labelled as NAME by model: #{labels}" }
          labels, scores = guess_ingredient_name(labels, scores)
        end

        labels, scores = detect_invalid_label_sequence(labels, scores) if constrain_transitions

        labels.zip(scores)
      end
    end

    def marginal(label, position)
      if @model.marginals.empty?
        raise ArgumentError, "Cannot return marginals until tag_from_features() has been called."
      end

      @model.marginals[position][@model.label_to_idx.fetch(label)]
    end

    def marginal_with_exclusions(position, excluded_labels)
      if @model.marginals.empty?
        raise ArgumentError, "Cannot return marginals until tag_from_features() has been called."
      end

      if excluded_labels.size == @model.n_labels
        raise ArgumentError, "Cannot return marginal if all labels have been excluded."
      end

      row = @model.marginals[position]
      # NumPy argsort on a row this short is stable; np.flip then puts ties in descending index order.
      sorted_idx = (0...row.size).sort_by { |idx| [row[idx], idx] }.reverse
      sorted_idx.each do |idx|
        label = @model.idx_to_label[idx]
        next if excluded_labels.include?(label)

        return [label, row[idx]]
      end

      raise ArgumentError, "Could not find highest marginal at position #{position}."
    end

    def load(path)
      raise ArgumentError, "Model must be a .json.gz file." unless path.to_s.end_with?(".json.gz")

      data = JSON.parse(Zlib.gunzip(File.binread(path)))
      @model = ViterbiInference.new(
        data["attributes"],
        data["labels"],
        data["state_features"],
        data["transitions"],
        data["quantization_scale"],
        data["quantization_zero_offset"]
      )
    end

    private

    def trained_with_combined_name_labels
      @model.label_to_idx.key?("NAME") && !@model.label_to_idx.key?("B_NAME_TOK")
    end

    def guess_ingredient_name(labels, scores, min_score: 0.15)
      candidate_score_labels = {}
      labels.each_index do |i|
        alt_label_scores = NAME_LABELS.map { |label| [marginal(label, i), label] }
        max_score = alt_label_scores.max_by(&:first)
        candidate_score_labels[i] = max_score if max_score[0] > min_score
      end

      if candidate_score_labels.empty?
        IngredientParser.logger&.debug { "No viable name tokens identified." }
        return [labels, scores]
      end

      groups = Common.group_consecutive_idx(candidate_score_labels.keys)
      indices = groups.max_by(&:size)
      indices.each do |token_index|
        new_score, new_label = candidate_score_labels[token_index]
        labels[token_index] = new_label
        scores[token_index] = new_score
      end

      IngredientParser.logger&.debug { "Found alternative name at token indices: #{indices}" }
      [labels, scores]
    end

    def detect_invalid_label_sequence(labels, scores)
      name_var_groups = Common.group_consecutive_idx(label_indices(labels, "NAME_VAR"))
      if name_var_groups.size == 1
        IngredientParser.logger&.debug { "Invalid label sequence for NAME_VAR label: single NAME_VAR group." }
        labels, scores = fix_single_name_var_group(labels, scores)
      elsif name_var_groups.size > 1
        name_var_groups.each_cons(2) do |group1, group2|
          inbetween_labels = ((group1[-1] + 1)...group2[0]).map { |i| labels[i] }
          unless inbetween_labels.any? { |label| label == "NAME_SEP" || label == "PUNC" }
            IngredientParser.logger&.debug do
              "Invalid label sequence for NAME_VAR label: NAME_VAR groups not separated by NAME_SEP or PUNC. " \
                "Parsed names may be incorrect."
            end
          end

          # Python checks the trailing group once per pair of groups, not once overall.
          last_name_var_idx = name_var_groups[-1][-1]
          unless labels[last_name_var_idx..].include?("B_NAME_TOK")
            IngredientParser.logger&.debug do
              "Invalid label sequence for NAME_VAR label: NAME_VAR not followed by B_NAME_TOK."
            end
            labels, scores = fix_trailing_name_var_group(labels, scores)
          end
        end
      end

      name_mod_idx = label_indices(labels, "NAME_MOD").max
      if name_mod_idx
        name_var_count = labels[name_mod_idx..].count("NAME_VAR")
        b_name_tok_count = labels[name_mod_idx..].count("B_NAME_TOK")
        if b_name_tok_count < 2 && (name_var_count < 2 || b_name_tok_count < 1)
          IngredientParser.logger&.debug do
            "Invalid label sequence for NAME_MOD label: NAME_MOD is not followed by at least 2 NAME_VAR " \
              "or 2 B_NAME_TOK. Parsed names may be incorrect."
          end
        end
      end

      [labels, scores]
    end

    def fix_single_name_var_group(labels, scores)
      alternative_sequences = []

      Common.group_consecutive_idx(label_indices(labels, "NAME_VAR")).each do |name_var_group|
        alt_labels = labels.dup
        alt_scores = scores.dup
        name_var_group.each_with_index do |idx, i|
          label = i.zero? ? "B_NAME_TOK" : "I_NAME_TOK"
          alt_labels[idx] = label
          alt_scores[idx] = marginal(label, idx)
        end

        next_idx = name_var_group[-1] + 1
        if next_idx < labels.size && labels[next_idx] == "B_NAME_TOK"
          alt_labels[next_idx] = "I_NAME_TOK"
          alt_scores[next_idx] = marginal("I_NAME_TOK", next_idx)
        end

        alternative_sequences << AlternativeSequence.new(labels: alt_labels, scores: alt_scores)
      end

      name_tok_idx = labels.each_index.select { |i| labels[i].include?("NAME_TOK") }
      name_tok_groups = Common.group_consecutive_idx(name_tok_idx)
      name_tok_groups.each_with_index do |name_tok_group, group_number|
        last_group = group_number == name_tok_groups.size - 1
        if last_group && name_tok_group.size == 1
          next
        elsif last_group
          Common.incremental_sublists(name_tok_group[0...-1]).each do |sublist_idx|
            alt_labels = labels.dup
            alt_scores = scores.dup
            sublist_idx.each do |idx|
              alt_labels[idx] = "NAME_VAR"
              alt_scores[idx] = marginal("NAME_VAR", idx)
            end

            end_idx = sublist_idx[-1] + 1
            alt_labels[end_idx] = "B_NAME_TOK"
            alt_scores[end_idx] = marginal("B_NAME_TOK", end_idx)

            alternative_sequences << AlternativeSequence.new(labels: alt_labels, scores: alt_scores)
          end
        else
          alt_labels = labels.dup
          alt_scores = scores.dup
          name_tok_group.each do |idx|
            alt_labels[idx] = "NAME_VAR"
            alt_scores[idx] = marginal("NAME_VAR", idx)
          end

          alternative_sequences << AlternativeSequence.new(labels: alt_labels, scores: alt_scores)
        end
      end

      best = best_alternative_sequence(labels, scores, alternative_sequences)
      [best.labels, best.scores]
    end

    def fix_trailing_name_var_group(labels, scores)
      alternative_sequences = []

      name_var_groups = Common.group_consecutive_idx(label_indices(labels, "NAME_VAR"))
      name_tok_idx = labels.each_index.select { |i| labels[i].include?("NAME_TOK") }

      if name_tok_idx.empty?
        Common.incremental_sublists(name_var_groups[-1], reverse: true).each do |sublist_idx|
          alt_labels = labels.dup
          alt_scores = scores.dup
          sublist_idx.reverse.each_with_index do |idx, i|
            label = i.zero? ? "B_NAME_TOK" : "I_NAME_TOK"
            alt_labels[idx] = label
            alt_scores[idx] = marginal(label, idx)
          end

          alternative_sequences << AlternativeSequence.new(labels: alt_labels, scores: alt_scores)
        end
      else
        last_name_tok_idx = name_tok_idx.max
        name_var_sep_idx_after_name_tok = labels.each_index.select do |i|
          (labels[i] == "NAME_VAR" || labels[i] == "NAME_SEP") && i > last_name_tok_idx
        end
        unless name_var_sep_idx_after_name_tok.empty?
          alt_labels = labels.dup
          alt_scores = scores.dup
          name_var_sep_idx_after_name_tok.each do |idx|
            alt_labels[idx], alt_scores[idx] = marginal_with_exclusions(idx, Set["NAME_VAR", "NAME_SEP", "NAME_MOD"])
          end

          alternative_sequences << AlternativeSequence.new(labels: alt_labels, scores: alt_scores)
        end
      end

      return [labels, scores] if alternative_sequences.empty?

      best = best_alternative_sequence(labels, scores, alternative_sequences)
      [best.labels, best.scores]
    end

    # Python sorts by sum(scores) descending with a stable sort and takes the first; Array#sum
    # uses the same compensated summation as Python's sum of floats.
    def best_alternative_sequence(labels, scores, alternative_sequences)
      sorted = alternative_sequences.each_with_index.sort_by { |alt, i| [-alt.scores.sum, i] }.map(&:first)
      IngredientParser.logger&.debug { format("Original sequence: %s had total score %.4f", labels, scores.sum) }
      sorted.each do |alt|
        IngredientParser.logger&.debug do
          format("Alternative sequence: %s has total score %.4f", alt.labels, alt.scores.sum)
        end
      end
      sorted[0]
    end

    def label_indices(labels, label)
      labels.each_index.select { |i| labels[i] == label }
    end
  end
end
