# frozen_string_literal: true

require "json"
require "zlib"

module IngredientParser
  # NLTK's averaged perceptron part of speech tagger (port of Python's
  # perceptron.PerceptronTagger), using the NLTK weights shipped in DATA_DIR/pos.
  class PerceptronTagger
    START = ["-START-", "-START2-"].freeze
    # END is a Ruby keyword, so the constant can only be defined with const_set.
    const_set(:END, ["-END-", "-END2-"].freeze)

    WEIGHT_FILE_PREFIX = File.join(DATA_DIR, "pos", "averaged_perceptron_tagger_eng.").freeze
    DIGIT = "\\p{Nd}\\u{b2}-\\u{b3}\\u{b9}\\u{1369}-\\u{1371}\\u{19da}\\u{2070}\\u{2074}-\\u{2079}" \
      "\\u{2080}-\\u{2089}\\u{2460}-\\u{2468}\\u{2474}-\\u{247c}\\u{2488}-\\u{2490}\\u{24ea}" \
      "\\u{24f5}-\\u{24fd}\\u{24ff}\\u{2776}-\\u{277e}\\u{2780}-\\u{2788}\\u{278a}-\\u{2792}" \
      "\\u{10a40}-\\u{10a43}\\u{10e60}-\\u{10e68}\\u{11052}-\\u{1105a}\\u{1f100}-\\u{1f10a}"
    # Python str.isdigit: Unicode Numeric_Type Decimal or Digit.
    DIGIT_START = /\A[#{DIGIT}]/
    ALL_DIGITS = /\A[#{DIGIT}]+\z/

    @load_mutex = Mutex.new

    class << self
      # The model and NLTK tagdict are read once and shared by all instances.
      def shared_weights
        @load_mutex.synchronize { @shared_weights ||= read_weights }
      end

      private

      def read_weights
        tags = read_json("classes").sort.reverse.freeze
        tagdict = read_json("tagdict").freeze
        weights = load_tag_weights(read_json("weights"), tags.each_with_index.to_h)
        [AveragedPerceptron.new(tags, weights), tagdict].freeze
      end

      def load_tag_weights(features, tag_to_idx)
        features.transform_values do |tag_weights|
          tag_weights.flat_map { |tag, weight| [tag_to_idx.fetch(tag), weight.to_f] }.freeze
        end.freeze
      end

      def read_json(kind)
        JSON.parse(Zlib::GzipReader.open("#{WEIGHT_FILE_PREFIX}#{kind}.json.gz", &:read))
      end
    end

    attr_reader :model, :max_cache_size, :tagdict

    # extra_tagdict entries are merged over the NLTK tagdict, like Python's
    # tagger.tagdict.update(...) in get_pos_tagger.
    def initialize(max_cache_size: 2**15, extra_tagdict: {})
      @max_cache_size = max_cache_size
      @tag_cache = {}
      @cache_mutex = Mutex.new
      load
      @tagdict.update(extra_tagdict)
    end

    def inspect
      "PerceptronTagger()"
    end

    def load
      @model, tagdict = self.class.shared_weights
      @tagdict = tagdict.dup
      IngredientParser.logger&.debug { "Part of speech tagger model loaded." }
    end

    def tag(tokens, use_tagdict: true)
      context = [*START, *tokens.map { |w| normalize(w) }, *self.class::END]
      native_model = @model.native_model
      return tag_natively(native_model, tokens, context, use_tagdict) if native_model && native_strings?(tokens)

      prev, prev2 = START
      tokens.each_with_index.map do |token, idx|
        tag = use_tagdict ? @tagdict[token] : nil
        tag = @model.predict(get_features(idx, token, context, prev, prev2)) if tag.nil? || tag.empty?
        prev2 = prev
        prev = tag
        [token, tag]
      end
    end

    def tag_with_cache(tokens, use_tagdict: true)
      prev, prev2 = START
      context = [*START, *tokens.map { |w| normalize(w) }, *self.class::END]
      offset = START.size
      tokens.each_with_index.map do |token, idx|
        tag = use_tagdict ? @tagdict[token] : nil
        if tag.nil? || tag.empty?
          i = idx + offset
          cache_key = [token, prev, prev2, context[i - 2], context[i - 1], context[i + 1], context[i + 2]].freeze
          tag = @cache_mutex.synchronize { @tag_cache[cache_key] }
          if tag.nil? || tag.empty?
            tag = @model.predict(get_features(idx, token, context, prev, prev2))
            store_in_cache(cache_key, tag) if @max_cache_size > 0
          end
        end
        prev2 = prev
        prev = tag
        [token, tag]
      end
    end

    def clear_cache
      @cache_mutex.synchronize { @tag_cache.clear }
    end

    def cache_context
      yield self
    ensure
      clear_cache
    end

    private

    def tag_natively(native_model, tokens, context, use_tagdict)
      known_tags = use_tagdict ? tokens.map { |token| @tagdict[token] } : Array.new(tokens.size)
      columns = native_model.tag(tokens, context, known_tags)
      tokens.each_with_index.map { |token, i| [token, columns[i] ? @model.tags[columns[i]] : known_tags[i]] }
    end

    # Rust reads tokens as UTF-8, where characters are what Ruby counts in a valid
    # UTF-8 String.
    def native_strings?(tokens)
      tokens.all? { |token| token.encoding == Encoding::UTF_8 && token.valid_encoding? }
    end

    def store_in_cache(cache_key, tag)
      @cache_mutex.synchronize do
        if @tag_cache.size > @max_cache_size
          @tag_cache.clear
          IngredientParser.logger&.debug do
            "PerceptronTagger tag cache exceeded maximum cache size of #{@max_cache_size} and was cleared."
          end
        end
        @tag_cache[cache_key] = tag
      end
    end

    def normalize(token)
      return "!HYPHEN" if token.include?("-") && token[0] != "-"
      return "!YEAR" if token.length == 4 && ALL_DIGITS.match?(token)
      return "!DIGITS" if DIGIT_START.match?(token)

      Common.py_lower(token)
    end

    def get_features(i, token, context, prev, prev2)
      i += START.size
      [
        "bias",
        "i suffix #{last3(token)}",
        token.empty? ? "" : "i pref1 #{token[0]}",
        "i-1 tag #{prev}",
        "i-2 tag #{prev2}",
        "i tag+i-2 tag #{prev} #{prev2}",
        "i word #{context[i]}",
        "i-1 tag+i word #{prev} #{context[i]}",
        "i-1 word #{context[i - 1]}",
        "i-1 suffix #{last3(context[i - 1])}",
        "i-2 word #{context[i - 2]}",
        "i+1 word #{context[i + 1]}",
        "i+1 suffix #{last3(context[i + 1])}",
        "i+2 word #{context[i + 2]}"
      ]
    end

    def last3(text)
      (text.length > 3) ? text[-3..] : text
    end
  end
end
