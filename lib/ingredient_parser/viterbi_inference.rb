# frozen_string_literal: true

module IngredientParser
  class ViterbiInference
    PROHIBITED_TRANSITIONS = {
      "B_NAME_TOK" => Set["NAME_MOD", "NAME_VAR"].freeze,
      "I_NAME_TOK" => Set["NAME_MOD"].freeze,
      "NAME_MOD" => Set["PURPOSE", "I_NAME_TOK", "UNIT", "QTY"].freeze,
      "NAME_SEP" => Set["PURPOSE", "I_NAME_TOK", "NAME_SEP"].freeze,
      "NAME_VAR" => Set["COMMENT", "PURPOSE", "I_NAME_TOK", "NAME_MOD", "UNIT", "QTY"].freeze,
      "QTY" => Set["PURPOSE", "NAME_SEP"].freeze,
      "PURPOSE" => Set[
        "SIZE", "I_NAME_TOK", "B_NAME_TOK", "NAME_SEP", "NAME_MOD", "PREP", "UNIT", "NAME_VAR", "QTY"
      ].freeze
    }.freeze

    LOGE2 = 0.6931471805599453
    NEGATIVE_INFINITY = -Float::INFINITY

    attr_reader :label_to_idx, :idx_to_label, :n_labels, :features_to_idx, :n_features,
      :scale_factor, :zero_offset, :transition_weights, :dq_transition_weights,
      :transition_constraint_mask, :transition_constraints_possible,
      :b_name_idx, :i_name_idx, :name_sep_idx, :name_var_idx, :name_mod_idx
    attr_writer :marginals

    def initialize(features, labels, feature_weights, transition_weights, scale_factor, zero_offset)
      @label_to_idx = labels
      @idx_to_label = labels.to_h { |label, idx| [idx, label] }
      @n_labels = labels.size
      @features_to_idx = features
      @n_features = features.size
      @scale_factor = scale_factor
      @zero_offset = zero_offset

      set_constraint_label_idx
      @transition_constraint_mask = precompute_constraint_mask if @transition_constraints_possible

      unless feature_weights.each_value.first.is_a?(Integer)
        raise ArgumentError, "Only models with quantised integer weights are supported."
      end

      @transition_weights = Array.new(@n_labels) { Array.new(@n_labels, 0) }
      transition_weights.each do |feat, weight|
        prev_label, current_label = feat.split("\u001f")
        @transition_weights[@label_to_idx.fetch(prev_label)][@label_to_idx.fetch(current_label)] = weight
      end
      @dq_transition_weights = dequantize_affine(@transition_weights)

      if defined?(Native::CRFModel)
        @native_model = Native::CRFModel.new(
          features, labels, feature_weights, transition_weights, scale_factor.to_f, zero_offset.to_f, @allowed_prev_idx
        )
      else
        load_emission_weights(feature_weights)
        @transition_flat = @transition_weights.flatten.map(&:to_f).freeze
        @dq_transition_flat = @dq_transition_weights.flatten.freeze
      end

      @marginals = []
    end

    def inspect
      labels = @label_to_idx.keys.sort.map { |label| "'#{label}'" }.join(", ")
      "ViterbiInference(labels=[#{labels}])"
    end

    # Tags one sentence from its per-token feature dicts (Python converts them in
    # NumpyCRFInference first) and returns the labels and their marginal probabilities.
    def predict_sequence(features_seq, constrain_transitions: true)
      constrained = constrain_transitions && @transition_constraints_possible

      if @native_model
        label_indices, confidences, @native_marginals = @native_model.predict(features_seq, constrained)
        @marginals = nil
      else
        state_scores = features_seq.map { |features| state_scores_for(convert_features(features)) }
        label_indices = decode(state_scores, constrained)
        @marginals = compute_marginals(state_scores.size, state_scores)
        confidences = label_indices.each_with_index.map { |idx, t| @marginals[t][idx] }
      end

      [label_indices.map { |idx| @idx_to_label[idx] }, confidences]
    end

    # The native model returns the marginals as one Rust object; rows are built on first use.
    def marginals
      @marginals ||= @native_marginals.to_a
    end

    private

    def load_emission_weights(feature_weights)
      emission_weights = Array.new(@n_features) { Array.new(@n_labels, 0) }
      feature_weights.each do |feat, weight|
        feature, label = feat.split("\u001f")
        emission_weights[@features_to_idx.fetch(feature)][@label_to_idx.fetch(label)] = weight
      end

      @sparse_emission_weights = emission_weights.map do |row|
        row.each_with_index.reject { |weight, _| weight.zero? }.flat_map { |weight, label_idx| [label_idx, weight] }.freeze
      end.freeze
    end

    def convert_features(features)
      converted = []
      features.each do |key, value|
        next if value == false

        converted << ((value == true) ? key : key + ":" + value.to_s)
      end
      converted.uniq!
      converted
    end

    def decode(state_scores, constrained)
      seq_len = state_scores.size
      n = @n_labels
      lattice_scores = Array.new(seq_len)
      backpointers = Array.new(seq_len)

      first = state_scores[0].dup
      has_b_name = Array.new(n, false)
      has_name_start = Array.new(n, false)
      if constrained
        first[@i_name_idx] = NEGATIVE_INFINITY
        first[@name_sep_idx] = NEGATIVE_INFINITY
        has_b_name[@b_name_idx] = true
        has_name_start[@b_name_idx] = true
        has_name_start[@name_mod_idx] = true
        has_name_start[@name_var_idx] = true
      end
      lattice_scores[0] = first

      allowed_prev = constrained ? @allowed_prev_idx : @all_prev_idx
      trans = @transition_flat
      (1...seq_len).each do |t|
        prev = lattice_scores[t - 1]
        state = state_scores[t]
        scores = Array.new(n)
        pointers = Array.new(n)
        j = 0
        while j < n
          state_j = state[j]
          best = NEGATIVE_INFINITY
          best_i = 0
          check_b_name = constrained && j == @i_name_idx
          check_name_start = constrained && j == @name_sep_idx
          prev_idx = allowed_prev[j]
          k = 0
          while k < prev_idx.size
            i = prev_idx[k]
            k += 1
            next if check_b_name && !has_b_name[i]
            next if check_name_start && !has_name_start[i]

            candidate = prev[i] + trans[i * n + j] + state_j
            if candidate > best
              best = candidate
              best_i = i
            end
          end
          scores[j] = best
          pointers[j] = best_i
          j += 1
        end
        lattice_scores[t] = scores
        backpointers[t] = pointers

        next unless constrained

        has_b_name = pointers.map { |i| has_b_name[i] }
        has_b_name[@b_name_idx] = true
        has_b_name[@name_sep_idx] = false
        has_name_start = pointers.map { |i| has_name_start[i] }
        has_name_start[@b_name_idx] = true
        has_name_start[@name_mod_idx] = true
        has_name_start[@name_var_idx] = true
      end

      label_indices = Array.new(seq_len, 0)
      label_indices[-1] = argmax(lattice_scores[-1])
      (seq_len - 2).downto(0) do |t|
        label_indices[t] = backpointers[t + 1][label_indices[t + 1]]
      end
      label_indices
    end

    # Reproduces NumPy: the weights are cast to float32 and the arithmetic stays in float32.
    def dequantize_affine(weights)
      zero_offset = float32([@zero_offset.to_f])[0]
      scale = float32([@scale_factor.to_f])[0]
      shifted = float32(float32(weights.flatten.map(&:to_f)).map { |w| w - zero_offset })
      float32(shifted.map { |w| w / scale }).each_slice(weights[0].size).to_a
    end

    def float32(values)
      values.pack("f*").unpack("f*")
    end

    def precompute_constraint_mask
      mask = Array.new(@n_labels) { Array.new(@n_labels, false) }
      PROHIBITED_TRANSITIONS.each do |prev_label, constrained_labels|
        prev_idx = @label_to_idx.fetch(prev_label)
        constrained_labels.each { |label| mask[prev_idx][@label_to_idx.fetch(label)] = true }
      end
      @allowed_prev_idx = Array.new(@n_labels) { |j| (0...@n_labels).reject { |i| mask[i][j] }.freeze }.freeze
      mask
    end

    def set_constraint_label_idx
      @all_prev_idx = Array.new(@n_labels) { (0...@n_labels).to_a.freeze }.freeze
      @transition_constraints_possible = true
      missing_labels = []

      @b_name_idx = @label_to_idx["B_NAME_TOK"]
      @i_name_idx = @label_to_idx["I_NAME_TOK"]
      @name_sep_idx = @label_to_idx["NAME_SEP"]
      @name_var_idx = @label_to_idx["NAME_VAR"]
      @name_mod_idx = @label_to_idx["NAME_MOD"]
      {
        "B_NAME_TOK" => @b_name_idx, "I_NAME_TOK" => @i_name_idx, "NAME_SEP" => @name_sep_idx,
        "NAME_VAR" => @name_var_idx, "NAME_MOD" => @name_mod_idx
      }.each do |label, idx|
        next unless idx.nil?

        @transition_constraints_possible = false
        missing_labels << label
      end

      return if @transition_constraints_possible

      IngredientParser.logger&.debug { "The following labels are missing from the model: #{missing_labels}." }
      IngredientParser.logger&.debug { "Transition constraints during model decoding will not be applied." }
    end

    def state_scores_for(features)
      sums = Array.new(@n_labels, 0)
      features.each do |feature|
        idx = @features_to_idx[feature]
        next if idx.nil?

        row = @sparse_emission_weights[idx]
        k = 0
        while k < row.size
          sums[row[k]] += row[k + 1]
          k += 2
        end
      end
      sums.map(&:to_f)
    end

    def argmax(values)
      best_idx = 0
      values.each_with_index { |value, idx| best_idx = idx if value > values[best_idx] }
      best_idx
    end

    def compute_marginals(seq_len, state_scores)
      n = @n_labels
      dq = @dq_transition_flat
      state_scores = dequantize_affine(state_scores)

      log_alpha = Array.new(seq_len)
      log_alpha[0] = state_scores[0]
      t = 1
      while t < seq_len
        prev = log_alpha[t - 1]
        state = state_scores[t]
        row = Array.new(n)
        j = 0
        while j < n
          acc = prev[0] + dq[j]
          i = 1
          while i < n
            acc = logaddexp(acc, prev[i] + dq[i * n + j])
            i += 1
          end
          row[j] = acc + state[j]
          j += 1
        end
        log_alpha[t] = row
        t += 1
      end

      log_beta = Array.new(seq_len)
      log_beta[-1] = Array.new(n, 0.0)
      t = seq_len - 2
      while t >= 0
        next_beta = log_beta[t + 1]
        transition_state = float32(add_row_to_matrix(dq, state_scores[t + 1]))
        row = Array.new(n)
        i = 0
        while i < n
          offset = i * n
          acc = transition_state[offset] + next_beta[0]
          j = 1
          while j < n
            acc = logaddexp(acc, transition_state[offset + j] + next_beta[j])
            j += 1
          end
          row[i] = acc
          i += 1
        end
        log_beta[t] = row
        t -= 1
      end

      last_alpha = log_alpha[-1]
      log_z = last_alpha[0]
      j = 1
      while j < n
        log_z = logaddexp(log_z, last_alpha[j])
        j += 1
      end

      Array.new(seq_len) do |pos|
        alpha = log_alpha[pos]
        beta = log_beta[pos]
        Array.new(n) { |label_idx| Math.exp((alpha[label_idx] + beta[label_idx]) - log_z) }
      end
    end

    def add_row_to_matrix(matrix, row)
      n = row.size
      result = Array.new(matrix.size)
      k = 0
      while k < matrix.size
        result[k] = matrix[k] + row[k % n]
        k += 1
      end
      result
    end

    if Math.respond_to?(:log1p)
      def logaddexp(x, y)
        return x + LOGE2 if x == y

        tmp = x - y
        if tmp > 0
          x + Math.log1p(Math.exp(-tmp))
        elsif tmp <= 0
          y + Math.log1p(Math.exp(tmp))
        else
          tmp
        end
      end
    else
      # Ruby < 4.0 has no Math.log1p. This fallback is accurate to a few ulp but not
      # bit-identical to the C library log1p that NumPy calls.
      def logaddexp(x, y)
        return x + LOGE2 if x == y

        tmp = x - y
        if tmp > 0
          x + log1p(Math.exp(-tmp))
        elsif tmp <= 0
          y + log1p(Math.exp(tmp))
        else
          tmp
        end
      end

      def log1p(x)
        u = 1.0 + x
        (u - 1.0).zero? ? x : Math.log(u) * x / (u - 1.0)
      end
    end
  end
end
