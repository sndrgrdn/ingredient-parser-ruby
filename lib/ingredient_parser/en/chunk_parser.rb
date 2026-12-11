# frozen_string_literal: true

module IngredientParser
  module En
    # The subset of NLTK's RegexpParser used by SentenceStructureFeatures: a grammar of
    # stages whose rules are all chunk rules ("{tag pattern}"), applied in order to a
    # list of [text, pos] pairs. Each stage chunks on the output of the previous one.
    class ChunkParser
      autoload :Tree, "ingredient_parser/en/chunk_parser/tree"

      ROOT_LABEL = "S"
      CHUNK_TAG_CHAR = "[^\\{\\}<>]"
      IN_STRIP_PATTERN = "(?=[^\\}]*(\\{|\\z))"
      STAGE_PATTERN = /\A(?<nonterminal>(?:\.|[^:])*)(?::(?<rule>.*))/
      RULE_PATTERN = /\A(?<rule>(?:\\.|[^#])*)(?<comment>#.*)?/
      CHUNK_TAG_PATTERN = /\A(?:(?:[^{}<>]|\{[[:digit:]]+,?\}|\{[[:digit:]]*,[[:digit:]]+\})|<[^{}<>]+>)*\z/
      UNESCAPED_DOT = /(?<!\\)((?:\\\\)*)\./

      Stage = Data.define(:label, :rules)

      def initialize(grammar)
        @stages = read_grammar(grammar).freeze
      end

      def parse(tagged_tokens)
        return Tree.new(ROOT_LABEL, []) if tagged_tokens.empty?

        @stages.reduce(tagged_tokens) { |pieces, stage| chunk(pieces.to_a, stage) }
      end

      private

      def read_grammar(grammar)
        stages = []
        rules = []
        label = nil
        grammar.split("\n").each do |line|
          line = line.strip
          if (match = STAGE_PATTERN.match(line))
            add_stage(stages, label, rules)
            label = match[:nonterminal].strip
            rules = []
            line = match[:rule].strip
          end
          next if line.empty? || line.start_with?("#")

          rules << chunk_rule(line)
        end
        add_stage(stages, label, rules)
        stages
      end

      def add_stage(stages, label, rules)
        return if rules.empty?
        raise ArgumentError, "Expected stage marker (eg NP:)" if label.nil? || label.empty?

        stages << Stage.new(label, rules.freeze)
      end

      def chunk_rule(line)
        rule = RULE_PATTERN.match(line)[:rule].strip
        unless rule.length >= 2 && rule.start_with?("{") && rule.end_with?("}")
          raise ArgumentError, "Unsupported chunk pattern: #{rule}"
        end

        re_pattern = tag_pattern2re_pattern(rule[1...-1])
        Regexp.new("(?<chunk>#{re_pattern})#{IN_STRIP_PATTERN}")
      end

      def tag_pattern2re_pattern(tag_pattern)
        pattern = tag_pattern.gsub(/[[:space:]]/, "").gsub("<", "(<(").gsub(">", ")>)")
        raise ArgumentError, "Bad tag pattern: #{tag_pattern.inspect}" unless CHUNK_TAG_PATTERN.match?(pattern)

        pattern.gsub(UNESCAPED_DOT) { "#{$1}#{CHUNK_TAG_CHAR}" }
      end

      def chunk(pieces, stage)
        string = "<#{pieces.map { |piece| tag(piece) }.join("><")}>"
        stage.rules.each do |rule|
          string = string.gsub(rule) { "{#{$~[:chunk]}}" }.gsub("{}", "")
        end
        to_tree(string, pieces, stage.label)
      end

      def tag(piece)
        piece.is_a?(Tree) ? piece.label : piece[1]
      end

      def to_tree(string, pieces, chunk_label)
        children = []
        index = 0
        in_chunk = false
        string.split(/[{}]/, -1).each do |part|
          length = part.count("<")
          subsequence = pieces[index, length] || []
          in_chunk ? children << Tree.new(chunk_label, subsequence) : children.concat(subsequence)
          index += length
          in_chunk = !in_chunk
        end
        Tree.new(ROOT_LABEL, children)
      end
    end
  end
end
