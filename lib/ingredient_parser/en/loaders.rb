# frozen_string_literal: true

require "json"
require "zlib"

module IngredientParser
  module En
    module Loaders
      MUTEX = Mutex.new
      private_constant :MUTEX

      module_function

      def load_parser_model
        MUTEX.synchronize do
          @parser_model ||= begin
            IngredientParser.logger&.debug { "Loading parser model: 'model.en.json.gz'" }
            CRFInference.new(File.join(DATA_DIR, "model.en.json.gz"))
          end
        end
      end

      def load_embeddings_model
        MUTEX.synchronize do
          @embeddings_model ||= begin
            IngredientParser.logger&.debug { "Loading embeddings model: 'ingredient_embeddings.35d.glove.txt.gz'." }
            GloVeModel.new(File.join(DATA_DIR, "ingredient_embeddings.35d.glove.txt.gz"))
          end
        end
      end

      def load_ingredient_tagdict
        MUTEX.synchronize do
          @ingredient_tagdict ||= begin
            IngredientParser.logger&.debug { "Loading ingredient POS tagdict: 'ingredient_tagdict.json.gz'." }
            Zlib::GzipReader.open(File.join(DATA_DIR, "ingredient_tagdict.json.gz"), encoding: Encoding::UTF_8) do |gz|
              JSON.parse(gz.read).freeze
            end
          end
        end
      end
    end
  end
end
