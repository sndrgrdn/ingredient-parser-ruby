# frozen_string_literal: true

require "zlib"

module IngredientParser
  module En
    module FoundationFoods
      module Utils
        FDC_PHRASE_SUBSTITUTIONS = {
          ["coriand", "seed"] => ["coriand", "seed"],
          ["doubl", "cream"] => ["heavi", "cream"],
          ["garlic", "granul"] => ["garlic", "powder"],
          ["onion", "granul"] => ["onion", "powder"],
          ["glac", "cherri"] => ["maraschino", "cherri"],
          ["ice", "sugar"] => ["powder", "sugar"],
          ["mang", "tout"] => ["snow", "pea"],
          ["plain", "flour"] => ["all", "purpos", "flour"],
          ["singl", "cream"] => ["light", "cream"],
          ["haa", "avocado"] => ["hass", "avocado"],
          ["broad", "bean"] => ["fava", "bean"],
          ["self", "rais"] => ["self", "rise"],
          ["appl", "sauc"] => ["applesauc"]
        }.freeze

        FDC_TOKEN_SUBSTITUTIONS = {
          "aubergin" => "eggplant",
          "beetroot" => "beet",
          "capsicum" => "bell",
          "chile" => "chili",
          "chilli" => "chili",
          "coriand" => "cilantro",
          "cornflour" => "cornstarch",
          "courgett" => "zucchini",
          "filo" => "phyllo",
          "gherkin" => "pickl",
          "mangetout" => "snowpea",
          "mint" => "spearmint",
          "prawn" => "shrimp",
          "puré" => "pure",
          "rocket" => "arugula",
          "swede" => "rutabaga",
          "yoghurt" => "yogurt",
          "demerara" => "turbinado",
          "gruyèr" => "gruyer"
        }.freeze

        PASTA_TYPES = [
          "bucatini", "conchigli", "ditalini", "farfall", "fettuccin", "fusilli", "gemelli", "lasagn", "lasagna",
          "linguin", "macaroni", "orecchiett", "orzo", "paccheri", "pappardell", "penn", "rigatoni", "rotini",
          "stellin", "tagliatell"
        ].freeze

        FDC_TOKEN_TO_PHRASE_SUBSTITUTIONS = {
          "lemongrass" => ["lemon", "grass"],
          "low-sodium" => ["low", "sodium"],
          "long-grain" => ["long", "grain"],
          "medium-grain" => ["medium", "grain"],
          "short-grain" => ["short", "grain"],
          "bone-in" => ["bone", "in"],
          "water" => ["tap", "water"],
          "beansprout" => ["bean", "sprout"],
          "breadcrumb" => ["bread", "crumb"],
          **PASTA_TYPES.to_h { |type| [type, ["pasta", "dri"]] }
        }.freeze

        SUBSTITUTION_TRIGGERS = Set.new(
          FDC_PHRASE_SUBSTITUTIONS.keys.map(&:first) + FDC_TOKEN_SUBSTITUTIONS.keys +
            FDC_TOKEN_TO_PHRASE_SUBSTITUTIONS.keys
        ).freeze

        PUNCTUATION = "!\"\#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"

        # Python str.isnumeric: the characters with a Unicode numeric value (Unicode 16.0).
        PYTHON_NUMERIC_CHARS = "\u{30}-\u{39}\u{b2}-\u{b3}\u{b9}\u{bc}-\u{be}\u{660}-\u{669}\u{6f0}-\u{6f9}\u{7c0}-\u{7c9}" \
          "\u{966}-\u{96f}\u{9e6}-\u{9ef}\u{9f4}-\u{9f9}\u{a66}-\u{a6f}\u{ae6}-\u{aef}\u{b66}-\u{b6f}" \
          "\u{b72}-\u{b77}\u{be6}-\u{bf2}\u{c66}-\u{c6f}\u{c78}-\u{c7e}\u{ce6}-\u{cef}\u{d58}-\u{d5e}" \
          "\u{d66}-\u{d78}\u{de6}-\u{def}\u{e50}-\u{e59}\u{ed0}-\u{ed9}\u{f20}-\u{f33}\u{1040}-\u{1049}" \
          "\u{1090}-\u{1099}\u{1369}-\u{137c}\u{16ee}-\u{16f0}\u{17e0}-\u{17e9}\u{17f0}-\u{17f9}" \
          "\u{1810}-\u{1819}\u{1946}-\u{194f}\u{19d0}-\u{19da}\u{1a80}-\u{1a89}\u{1a90}-\u{1a99}" \
          "\u{1b50}-\u{1b59}\u{1bb0}-\u{1bb9}\u{1c40}-\u{1c49}\u{1c50}-\u{1c59}\u{2070}\u{2074}-\u{2079}" \
          "\u{2080}-\u{2089}\u{2150}-\u{2182}\u{2185}-\u{2189}\u{2460}-\u{249b}\u{24ea}-\u{24ff}" \
          "\u{2776}-\u{2793}\u{2cfd}\u{3007}\u{3021}-\u{3029}\u{3038}-\u{303a}\u{3192}-\u{3195}" \
          "\u{3220}-\u{3229}\u{3248}-\u{324f}\u{3251}-\u{325f}\u{3280}-\u{3289}\u{32b1}-\u{32bf}\u{3405}" \
          "\u{3483}\u{382a}\u{3b4d}\u{4e00}\u{4e03}\u{4e07}\u{4e09}\u{4e24}\u{4e5d}\u{4e8c}\u{4e94}\u{4e96}" \
          "\u{4eac}\u{4ebf}-\u{4ec0}\u{4edf}\u{4ee8}\u{4f0d}\u{4f70}\u{4fe9}\u{5006}\u{5104}\u{5146}" \
          "\u{5169}\u{516b}\u{516d}\u{5341}\u{5343}-\u{5345}\u{534c}\u{53c1}-\u{53c4}\u{56db}\u{58f1}" \
          "\u{58f9}\u{5e7a}\u{5efe}-\u{5eff}\u{5f0c}-\u{5f0e}\u{5f10}\u{62d0}\u{62fe}\u{634c}\u{67d2}" \
          "\u{6d1e}\u{6f06}\u{7396}\u{767e}\u{7695}\u{79ed}\u{8086}\u{842c}\u{8cae}\u{8cb3}\u{8d30}\u{920e}" \
          "\u{94a9}\u{9621}\u{9646}\u{964c}\u{9678}\u{96f6}\u{a620}-\u{a629}\u{a6e6}-\u{a6ef}" \
          "\u{a830}-\u{a835}\u{a8d0}-\u{a8d9}\u{a900}-\u{a909}\u{a9d0}-\u{a9d9}\u{a9f0}-\u{a9f9}" \
          "\u{aa50}-\u{aa59}\u{abf0}-\u{abf9}\u{f96b}\u{f973}\u{f978}\u{f9b2}\u{f9d1}\u{f9d3}\u{f9fd}" \
          "\u{ff10}-\u{ff19}\u{10107}-\u{10133}\u{10140}-\u{10178}\u{1018a}-\u{1018b}\u{102e1}-\u{102fb}" \
          "\u{10320}-\u{10323}\u{10341}\u{1034a}\u{103d1}-\u{103d5}\u{104a0}-\u{104a9}\u{10858}-\u{1085f}" \
          "\u{10879}-\u{1087f}\u{108a7}-\u{108af}\u{108fb}-\u{108ff}\u{10916}-\u{1091b}\u{109bc}-\u{109bd}" \
          "\u{109c0}-\u{109cf}\u{109d2}-\u{109ff}\u{10a40}-\u{10a48}\u{10a7d}-\u{10a7e}\u{10a9d}-\u{10a9f}" \
          "\u{10aeb}-\u{10aef}\u{10b58}-\u{10b5f}\u{10b78}-\u{10b7f}\u{10ba9}-\u{10baf}\u{10cfa}-\u{10cff}" \
          "\u{10d30}-\u{10d39}\u{10d40}-\u{10d49}\u{10e60}-\u{10e7e}\u{10f1d}-\u{10f26}\u{10f51}-\u{10f54}" \
          "\u{10fc5}-\u{10fcb}\u{11052}-\u{1106f}\u{110f0}-\u{110f9}\u{11136}-\u{1113f}\u{111d0}-\u{111d9}" \
          "\u{111e1}-\u{111f4}\u{112f0}-\u{112f9}\u{11450}-\u{11459}\u{114d0}-\u{114d9}\u{11650}-\u{11659}" \
          "\u{116c0}-\u{116c9}\u{116d0}-\u{116e3}\u{11730}-\u{1173b}\u{118e0}-\u{118f2}\u{11950}-\u{11959}" \
          "\u{11bf0}-\u{11bf9}\u{11c50}-\u{11c6c}\u{11d50}-\u{11d59}\u{11da0}-\u{11da9}\u{11f50}-\u{11f59}" \
          "\u{11fc0}-\u{11fd4}\u{12400}-\u{1246e}\u{16130}-\u{16139}\u{16a60}-\u{16a69}\u{16ac0}-\u{16ac9}" \
          "\u{16b50}-\u{16b59}\u{16b5b}-\u{16b61}\u{16d70}-\u{16d79}\u{16e80}-\u{16e96}\u{1ccf0}-\u{1ccf9}" \
          "\u{1d2c0}-\u{1d2d3}\u{1d2e0}-\u{1d2f3}\u{1d360}-\u{1d378}\u{1d7ce}-\u{1d7ff}\u{1e140}-\u{1e149}" \
          "\u{1e2f0}-\u{1e2f9}\u{1e4f0}-\u{1e4f9}\u{1e5f1}-\u{1e5fa}\u{1e8c7}-\u{1e8cf}\u{1e950}-\u{1e959}" \
          "\u{1ec71}-\u{1ecab}\u{1ecad}-\u{1ecaf}\u{1ecb1}-\u{1ecb4}\u{1ed01}-\u{1ed2d}\u{1ed2f}-\u{1ed3d}" \
          "\u{1f100}-\u{1f10c}\u{1fbf0}-\u{1fbf9}\u{20001}\u{20064}\u{200e2}\u{20121}\u{2092a}\u{20983}" \
          "\u{2098c}\u{2099c}\u{20aea}\u{20afd}\u{20b19}\u{22390}\u{22998}\u{23b1b}\u{2626d}\u{2f890}"
        PYTHON_NUMERIC = /\A[#{PYTHON_NUMERIC_CHARS}]+\z/
        PYTHON_SPACE = /\A[#{Common::PY_WHITESPACE}]+\z/
        FDC_INGREDIENTS_FILE = File.join(DATA_DIR, "fdc_ingredients.csv.gz").freeze
        MUTEX = Mutex.new
        private_constant :SUBSTITUTION_TRIGGERS, :PUNCTUATION, :PYTHON_NUMERIC_CHARS, :PYTHON_NUMERIC,
          :PYTHON_SPACE, :FDC_INGREDIENTS_FILE, :MUTEX

        module_function

        def normalise_spelling(tokens)
          normalised_tokens = []
          idx = 0
          n_tokens = tokens.size

          while idx < n_tokens
            ing_token = tokens[idx]
            token = clean_token(Common.py_lower(ing_token.token))

            unless SUBSTITUTION_TRIGGERS.include?(token)
              normalised_tokens << if ing_token.token.ascii_only?
                ing_token
              else
                IngredientToken.new(token: clean_token(ing_token.token), pos_tag: ing_token.pos_tag)
              end
              idx += 1
              next
            end

            next_token = (idx < n_tokens - 1) ? clean_token(Common.py_lower(tokens[idx + 1].token)) : ""
            if (phrase = FDC_PHRASE_SUBSTITUTIONS[[token, next_token]])
              normalised_tokens.concat(phrase.map { |t| IngredientToken.new(token: t, pos_tag: ing_token.pos_tag) })
              idx += 2
            elsif (phrase = FDC_TOKEN_TO_PHRASE_SUBSTITUTIONS[token])
              normalised_tokens.concat(phrase.map { |t| IngredientToken.new(token: t, pos_tag: ing_token.pos_tag) })
              idx += 1
            elsif (substitute = FDC_TOKEN_SUBSTITUTIONS[token])
              normalised_tokens << IngredientToken.new(token: substitute, pos_tag: ing_token.pos_tag)
              idx += 1
            else
              normalised_tokens << IngredientToken.new(token: clean_token(ing_token.token), pos_tag: ing_token.pos_tag)
              idx += 1
            end
          end

          if normalised_tokens != tokens
            IngredientParser.logger&.debug do
              "Normalised #{Common.py_repr(tokens.map(&:token))} to #{Common.py_repr(normalised_tokens.map(&:token))}."
            end
          end

          normalised_tokens
        end

        def prepare_tokens(tokens)
          normalise_spelling(tokens.flat_map { |t| prepare_token(t.token, t.pos_tag) })
        end

        def load_fdc_ingredients
          MUTEX.synchronize { @fdc_ingredients ||= read_fdc_ingredients }
        end

        def tokenize_fdc_description(description, tagger)
          embeddings = Loaders.load_embeddings_model
          tagged_tokens = tagger.call(Tokenize.tokenize(Common.py_lower(description)))

          phrases = []
          current_phrase = []
          tagged_tokens.each do |tok, tag|
            if tok == ","
              unless current_phrase.empty?
                phrases << current_phrase
                current_phrase = []
              end
            else
              current_phrase << IngredientToken.new(token: tok, pos_tag: tag)
            end
          end
          phrases << current_phrase unless current_phrase.empty?

          prepared_tokens = []
          embedding_weights = []
          prepared_embedding_tokens = []
          prepared_embedding_pos_tags = []
          phrases.each_with_index do |phrase, phrase_count|
            prepared_phrase = prepare_tokens(phrase)
            prepared_tokens.concat(prepared_phrase)

            in_vocab = prepared_phrase.select { |t| embeddings.include?(t.token) }
            phrase_toks = in_vocab.map(&:token)
            phrase_tags = in_vocab.map(&:pos_tag)
            phrase_weights = [1.0 - phrase_count * 1e-3] * phrase_toks.size

            Constants::NEGATION_TOKENS.each do |neg|
              next unless (start = phrase_toks.index(neg))

              (start...phrase_toks.size).each { |neg_idx| phrase_weights[neg_idx] = 0 }
            end

            Constants::REDUCED_RELEVANCE_TOKENS.each do |rr|
              next unless (start = phrase_toks.index(rr))

              (start...phrase_toks.size).each do |rr_idx|
                phrase_weights[rr_idx] = python_max(phrase_weights[rr_idx] - 0.5, 0)
              end
            end

            prepared_embedding_tokens.concat(phrase_toks)
            prepared_embedding_pos_tags.concat(phrase_tags)
            embedding_weights.concat(phrase_weights)
          end

          TokenizedFDCDescription.new(
            tokens: prepared_tokens.map(&:token),
            pos_tags: prepared_tokens.map(&:pos_tag),
            embedding_tokens: prepared_embedding_tokens,
            embedding_pos_tags: prepared_embedding_pos_tags,
            embedding_weights: embedding_weights
          )
        end

        def strip_ambiguous_leading_adjectives(tokens)
          original_tokens = tokens
          while tokens[0].pos_tag.start_with?("J") && Constants::AMBIGUOUS_ADJECTIVES.include?(tokens[0].token)
            tokens = tokens.drop(1)
            break if tokens.empty?
          end

          tokens.empty? ? original_tokens : tokens
        end

        # Indices of the top_k best values, best first, ties in index order. Every value
        # equal to the top_kth is included, so the result can be longer than top_k.
        def top_k_indices(array, top_k, bigger_is_better:)
          return [] if array.empty?

          top_k = [top_k, array.size].min
          array = array.map(&:-@) if bigger_is_better
          cutoff = array.min(top_k).last
          top_indices = array.each_index.select { |i| array[i] <= cutoff }
          top_indices.sort_by { |i| [array[i], i] }
        end

        def strip_accents(token)
          token.unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
        end

        def clean_token(token)
          return token if token.ascii_only?

          strip_accents(token).delete("®©™")
        end

        def prepare_token(token, pos_tag)
          if token.include?("-")
            token_parts = token.split("-").reject(&:empty?)
            if !token_parts.empty? && token_parts[-1].end_with?("%")
              (0...(token_parts.size - 1)).each do |i|
                token_parts[i] += "%" if numeric?(token_parts[i])
              end
            end
          else
            token_parts = [token]
          end

          token_parts.filter_map do |part|
            next if numeric?(part) || space?(part) || PUNCTUATION.include?(part) || part.length <= 1

            IngredientToken.new(token: En::Utils.stem(Common.py_lower(part)), pos_tag: pos_tag)
          end
        end

        def read_fdc_ingredients
          tagger = En::Utils.get_pos_tagger
          foundation_foods = []
          IngredientParser.logger&.debug { "Loading FDC ingredients: 'fdc_ingredients.csv.gz'." }
          text = Zlib::GzipReader.open(FDC_INGREDIENTS_FILE, encoding: Encoding::UTF_8, &:read)
          tagger.cache_context do |t|
            tag_with_cache = t.method(:tag_with_cache)
            csv_dict_rows(text).each do |row|
              tokenized_description = tokenize_fdc_description(row.fetch("description"), tag_with_cache)
              if tokenized_description.embedding_tokens.empty?
                IngredientParser.logger&.debug do
                  "#{Common.py_repr(row.fetch("description"))} has no tokens in embedding vocabulary."
                end
                next
              end
              foundation_foods << FDCIngredient.new(
                fdc_id: Integer(row.fetch("fdc_id"), 10),
                data_type: row.fetch("data_type"),
                description: row.fetch("description"),
                category: row.fetch("category"),
                tokens: tokenized_description.tokens,
                pos_tags: tokenized_description.pos_tags,
                embedding_tokens: tokenized_description.embedding_tokens,
                embedding_pos_tags: tokenized_description.embedding_pos_tags,
                embedding_weights: tokenized_description.embedding_weights
              )
            end
          end
          IngredientParser.logger&.debug { "Loaded #{foundation_foods.size} FDC ingredients." }
          foundation_foods.freeze
        end

        # Python csv.DictReader with the excel dialect, over text read with universal
        # newlines.
        def csv_dict_rows(text)
          rows = csv_rows(text.gsub(/\r\n?/, "\n"))
          header = rows.shift
          rows.map { |row| header.zip(row).to_h }
        end

        def csv_rows(text)
          rows = []
          row = []
          field = +""
          quoted = false
          in_quotes = false
          i = 0
          while i < text.length
            char = text[i]
            if in_quotes
              if char == '"'
                if text[i + 1] == '"'
                  field << '"'
                  i += 1
                else
                  in_quotes = false
                end
              else
                field << char
              end
            elsif char == '"' && field.empty? && !quoted
              in_quotes = quoted = true
            elsif char == ","
              row << field
              field = +""
              quoted = false
            elsif char == "\n"
              row << field
              rows << row
              row = []
              field = +""
              quoted = false
            else
              field << char
            end
            i += 1
          end
          unless field.empty? && row.empty? && !quoted
            row << field
            rows << row
          end
          rows
        end

        def numeric?(text) = PYTHON_NUMERIC.match?(text)

        def space?(text) = PYTHON_SPACE.match?(text)

        # Python's max(a, b): the first argument unless the second is greater.
        def python_max(a, b) = (b > a) ? b : a

        private_class_method :strip_accents, :clean_token, :prepare_token, :read_fdc_ingredients, :csv_dict_rows,
          :csv_rows, :numeric?, :space?, :python_max
      end
    end
  end
end
