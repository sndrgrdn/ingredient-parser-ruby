# frozen_string_literal: true

require "zlib"

module IngredientParser
  module En
    class GloVeModel
      attr_reader :vec_file, :index, :vectors, :vocab_size, :dimension, :binarized_vectors

      def initialize(vec_file)
        @vec_file = vec_file
        @index, @vectors = load_vectors_from_file(vec_file)
      end

      def inspect = "GloVeModel(vec_file=#{vec_file})"

      def to_s = "GloVeModel(vocab_size=#{vocab_size}, dimensions=#{dimension})"

      def size = vocab_size

      def include?(token) = index.key?(token)

      def [](token) = vectors.fetch(index.fetch(token))

      def get(token, default)
        row = index[token]
        row.nil? ? default : vectors[row]
      end

      private

      def load_vectors_from_file(file)
        index = {}
        vectors = []
        Zlib::GzipReader.open(file, encoding: Encoding::UTF_8) do |gz|
          @vocab_size, @dimension = gz.readline.scan(Tokenize::WHITESPACE_TOKENISER).map { |v| Integer(v) }
          gz.each_line.with_index do |line, row_number|
            parts = line.scan(Tokenize::WHITESPACE_TOKENISER)
            index[parts[0]] = row_number
            vectors << parts.drop(1).map { |v| Float(v) }.pack("f*").unpack("f*").freeze
          end
        end
        [index.freeze, vectors.freeze]
      end

      # Reproduces NumPy float32 arithmetic: np.mean of the selected elements is a
      # float32 pairwise sum divided by the count, and an empty selection is NaN.
      def binarize_vectors
        @binarized_vectors = index.to_h do |word, row|
          vec = vectors[row]
          positive_avg = float32_mean(vec.select(&:positive?))
          negative_avg = float32_mean(vec.select(&:negative?))
          binarized = vec.map do |value|
            if value < negative_avg
              "VNEG"
            elsif value > positive_avg
              "VPOS"
            else
              "V0"
            end
          end
          [word, binarized]
        end
      end

      def float32_mean(values)
        return Float::NAN if values.empty?

        float32(float32_pairwise_sum(values) / values.size)
      end

      def float32_pairwise_sum(values)
        if values.size < 8
          values.reduce(-0.0) { |sum, value| float32(sum + value) }
        elsif values.size <= 128
          r = values.first(8)
          unrolled = values.size - (values.size % 8)
          (8...unrolled).step(8) do |i|
            8.times { |j| r[j] = float32(r[j] + values[i + j]) }
          end
          sum = float32(float32(float32(r[0] + r[1]) + float32(r[2] + r[3])) +
            float32(float32(r[4] + r[5]) + float32(r[6] + r[7])))
          values[unrolled..].reduce(sum) { |acc, value| float32(acc + value) }
        else
          half = values.size / 2
          half -= half % 8
          float32(float32_pairwise_sum(values[0...half]) + float32_pairwise_sum(values[half..]))
        end
      end

      def float32(value) = [value].pack("f").unpack1("f")
    end
  end
end
