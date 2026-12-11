# frozen_string_literal: true

module IngredientParser
  module En
    class ChunkParser
      # The subset of nltk.Tree used for chunk parser output. Children are either
      # Trees or [text, pos] leaves.
      class Tree
        include Enumerable

        MARGIN = 70

        attr_reader :label, :children

        def initialize(label, children)
          @label = label
          @children = children
        end

        def each(&)
          @children.each(&)
        end

        def size
          @children.size
        end

        def [](index)
          @children[index]
        end

        def leaves
          @children.flat_map { |child| child.is_a?(Tree) ? child.leaves : [child] }
        end

        def ==(other)
          other.is_a?(Tree) && label == other.label && children == other.children
        end

        def to_s
          pformat
        end

        protected

        def pformat(indent = 0)
          flat = pformat_flat
          return flat if flat.length + indent < MARGIN

          indent_str = "\n#{" " * (indent + 2)}"
          lines = @children.map do |child|
            indent_str + (child.is_a?(Tree) ? child.pformat(indent + 2) : child.join("/"))
          end
          "(#{label}#{lines.join})"
        end

        def pformat_flat
          parts = @children.map { |child| child.is_a?(Tree) ? child.pformat_flat : child.join("/") }
          "(#{label} #{parts.join(" ")})"
        end
      end
    end
  end
end
