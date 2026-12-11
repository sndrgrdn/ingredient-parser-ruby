# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"

module TestEn
  class TestStemmer < Minitest::Test
    FIXTURE = File.expand_path("../fixtures/nltk/stems.jsonl.gz", __dir__)
    Stemmer = IngredientParser::En::Stemmer

    # Words and their nltk EnglishStemmer stems: a sample of the training and FDC
    # tokens plus generated words covering apostrophes, Y marking and final sigma.
    def test_matches_nltk_english_stemmer
      Zlib::GzipReader.open(FIXTURE) do |gz|
        gz.each_line do |line|
          word, stem = JSON.parse(line)
          assert_equal stem, Stemmer.stem(word), "stem of #{word.inspect}"
        end
      end
    end

    def test_special_words
      assert_equal "sky", Stemmer.stem("skies")
      assert_equal "proceed", Stemmer.stem("Proceeding")
    end

    def test_short_words_are_only_lower_cased
      assert_equal "ox", Stemmer.stem("OX")
    end

    def test_final_sigma_is_lower_cased_like_python
      assert_equal "ας", Stemmer.stem("ΑΣ")
    end
  end
end
