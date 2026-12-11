# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

module TestEn
  class TestChunkParser < Minitest::Test
    FIXTURE = File.expand_path("../fixtures/nltk/chunks.jsonl.gz", __dir__)
    ChunkParser = IngredientParser::En::ChunkParser
    Tree = ChunkParser::Tree

    # Verbatim copies of the grammars in ingredient_parser/en/_structure_features.py.
    GRAMMARS = {
      "mip_parser" => <<~GRAMMAR,
        # Extended multi-ingredient phrase containing of 3 ingredients
        # w, x or y z
        EMIP: {<NN.*|JJ.*|VB.*>+<,><NN.*|JJ.*|VB.*>+<,>?<CC><DT|NN.*|JJ.*|VB.*>*<NN.*>}
        # Multi-ingredient phrase containing of 2 ingredients
        # x or y z
        MIP: {<NN.*|JJ.*|VB.*>+<CC><DT|NN.*|JJ.*|VB.*>*<NN.*>}
      GRAMMAR
      "compound_parser" => <<~GRAMMAR,
        CS_WU: {<CC><RB>?<CD|DT>+<RB>?<UNIT|SIZE>+} # with unit: quantity with unit/size
        CS_NU: {<CC><CD>+<NN.*|JJ.*>}  # no unit: quantity but no unit or size
        CS_HALF: {<CC><HALF>} # "or half the", "or half that" etc.
      GRAMMAR
      "example_parser" => <<~GRAMMAR,
        NP: {(<NN.*|JJ.*>+<,>?)*<CC|DT>?<NN.*|JJ.*>*<NN.*>}
        EX: {<JJ.*>?<IN><NP>}
      GRAMMAR
      "dimensional_phrase_parser" => <<~'GRAMMAR'
        LENGTH: {<CD><LEN>}
        PLENGTH: {<\(><LENGTH><\)>}  # LENGTH in parentheses
        SLENGTH: {<SYM><LENGTH>}  # LENGTH following forward slash
        DP: {<LENGTH><SLENGTH|PLENGTH>?<IN>?<DIM>*}
      GRAMMAR
    }.freeze

    # Inputs given to each nltk.RegexpParser by the Python pipeline on training
    # sentences, plus random tag sequences, with the resulting tree and str(tree).
    def test_matches_nltk_regexp_parser
      parsers = GRAMMARS.transform_values { |grammar| ChunkParser.new(grammar) }
      Zlib::GzipReader.open(FIXTURE) do |gz|
        gz.each_line do |line|
          row = JSON.parse(line)
          tree = parsers.fetch(row["parser"]).parse(row["input"])
          assert_equal row["tree"], to_nested(tree), "#{row["parser"]}: #{row["input"]}"
          assert_equal row["str"], tree.to_s
        end
      end
    end

    def test_tree_api
      parser = ChunkParser.new(GRAMMARS.fetch("dimensional_phrase_parser"))
      tree = parser.parse([%w[2 CD], %w[inch LEN], %w[thick DIM], %w[piece NN]])

      assert_equal "S", tree.label
      assert_equal 2, tree.size
      chunk = tree[0]
      assert_instance_of Tree, chunk
      assert_equal "DP", chunk.label
      assert_equal [%w[2 CD], %w[inch LEN], %w[thick DIM]], chunk.leaves
      assert_equal %w[piece NN], tree[1]
      assert_equal "(S (DP (LENGTH 2/CD inch/LEN) thick/DIM) piece/NN)", tree.to_s
      assert_equal tree, parser.parse([%w[2 CD], %w[inch LEN], %w[thick DIM], %w[piece NN]])
    end

    def test_empty_input_returns_empty_root
      tree = ChunkParser.new(GRAMMARS.fetch("mip_parser")).parse([])
      assert_equal Tree.new("S", []), tree
    end

    def test_rejects_unsupported_rules
      assert_raises(ArgumentError) { ChunkParser.new("NP: }<DT>{") }
      assert_raises(ArgumentError) { ChunkParser.new("{<DT>}") }
      assert_raises(ArgumentError) { ChunkParser.new("NP: {<DT>>}") }
    end

    private

    def to_nested(node)
      node.is_a?(Tree) ? [node.label, node.map { |child| to_nested(child) }] : node
    end
  end
end
