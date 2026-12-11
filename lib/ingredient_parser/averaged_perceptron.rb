# frozen_string_literal: true

module IngredientParser
  # Inference-only averaged perceptron for part of speech tagging, using NLTK's tagger
  # weights. Port of Python's NumpyAveragedPerceptron with sparse weight rows.
  class AveragedPerceptron
    attr_reader :tags, :n_tags, :weights, :native_model

    # tags: tags in column order.
    # weights: {feature => [column, weight, column, weight, ...]} holding the
    # non-zero weights of each feature.
    def initialize(tags, weights)
      @tags = tags
      @n_tags = tags.size
      @weights = weights
      @native_model = Native::PerceptronModel.new(tags, weights) if defined?(Native::PerceptronModel)
    end

    def inspect
      "AveragedPerceptronNumpy()"
    end

    # Scores are summed feature by feature in the order given, which reproduces
    # NumPy's row-wise sum over the dense weight matrix exactly. Ties go to the lowest
    # column, like numpy.argmax.
    def predict(features)
      return @tags[@native_model.predict(features)] if @native_model && features.all?(&:valid_encoding?)

      scores = Array.new(@n_tags, 0.0)
      features.each do |feature|
        row = @weights[feature] or next
        i = 0
        while i < row.size
          scores[row[i]] += row[i + 1]
          i += 2
        end
      end

      @tags[scores.index(scores.max)]
    end
  end
end
