# frozen_string_literal: true

module IngredientParser
  module En
    # NLTK's Snowball EnglishStemmer (ignore_stopwords=False), including its quirks.
    module Stemmer
      VOWELS = "aeiouy"
      DOUBLE_CONSONANTS = %w[bb dd ff gg mm nn pp rr tt].freeze
      LI_ENDING = "cdeghkmnrt"
      STEP0_SUFFIXES = ["'s'", "'s", "'"].freeze
      STEP1A_SUFFIXES = %w[sses ied ies us ss s].freeze
      STEP1B_SUFFIXES = %w[eedly ingly edly eed ing ed].freeze
      STEP2_SUFFIXES = %w[
        ization ational fulness ousness iveness tional biliti lessli entli ation alism
        aliti ousli iviti fulli enci anci abli izer ator alli bli ogi li
      ].freeze
      STEP3_SUFFIXES = %w[ational tional alize icate iciti ative ical ness ful].freeze
      STEP4_SUFFIXES = %w[
        ement ance ence able ible ment ant ent ism ate iti ous ive ize ion al er ic
      ].freeze
      SPECIAL_WORDS = {
        "skis" => "ski",
        "skies" => "sky",
        "dying" => "die",
        "lying" => "lie",
        "tying" => "tie",
        "idly" => "idl",
        "gently" => "gentl",
        "ugly" => "ugli",
        "early" => "earli",
        "only" => "onli",
        "singly" => "singl",
        "sky" => "sky",
        "news" => "news",
        "howe" => "howe",
        "atlas" => "atlas",
        "cosmos" => "cosmos",
        "bias" => "bias",
        "andes" => "andes",
        "inning" => "inning",
        "innings" => "inning",
        "outing" => "outing",
        "outings" => "outing",
        "canning" => "canning",
        "cannings" => "canning",
        "herring" => "herring",
        "herrings" => "herring",
        "earring" => "earring",
        "earrings" => "earring",
        "proceed" => "proceed",
        "proceeds" => "proceed",
        "proceeded" => "proceed",
        "proceeding" => "proceed",
        "exceed" => "exceed",
        "exceeds" => "exceed",
        "exceeded" => "exceed",
        "exceeding" => "exceed",
        "succeed" => "succeed",
        "succeeds" => "succeed",
        "succeeded" => "succeed",
        "succeeding" => "succeed"
      }.freeze
      MAX_CACHE_SIZE = 2**15

      @cache = {}
      @cache_mutex = Mutex.new

      module_function

      def stem(token)
        cached = @cache_mutex.synchronize { @cache[token] }
        return cached if cached

        result = stem_uncached(token)
        @cache_mutex.synchronize do
          @cache.clear if @cache.size >= MAX_CACHE_SIZE
          @cache[token.dup.freeze] = result
        end
        result
      end

      def stem_uncached(word)
        word = Common.py_lower(word)
        return word if word.length <= 2
        return SPECIAL_WORDS[word] if SPECIAL_WORDS.key?(word)

        word = word.tr("\u2019\u2018\u201b", "'")
        word = word[1..] if word.start_with?("'")
        word = "Y#{word[1..]}" if word.start_with?("y")
        word = mark_consonant_y(word)

        r1, r2 = regions(word)
        word, r1, r2 = step0(word, r1, r2)
        word, r1, r2 = step1a(word, r1, r2)
        word, r1, r2 = step1b(word, r1, r2)
        word, r1, r2 = step1c(word, r1, r2)
        word, r1, r2 = step2(word, r1, r2)
        word, r1, r2 = step3(word, r1, r2)
        word, r1, r2 = step4(word, r1, r2)
        step5(word, r1, r2).tr("Y", "y")
      end

      def mark_consonant_y(word)
        chars = word.chars
        (1...chars.length).each do |i|
          chars[i] = "Y" if vowel?(chars[i - 1]) && chars[i] == "y"
        end
        chars.join
      end

      def regions(word)
        r1 = if word.start_with?("gener", "arsen")
          word[5..]
        elsif word.start_with?("commun")
          word[6..]
        else
          region_after_vc(word)
        end
        [r1, region_after_vc(r1)]
      end

      def region_after_vc(text)
        (1...text.length).each do |i|
          return text[(i + 1)..] if !vowel?(text[i]) && vowel?(text[i - 1])
        end
        ""
      end

      def step0(word, r1, r2)
        suffix = STEP0_SUFFIXES.find { |s| word.end_with?(s) }
        return [word, r1, r2] unless suffix

        n = suffix.length
        [cut(word, n), cut(r1, n), cut(r2, n)]
      end

      def step1a(word, r1, r2)
        suffix = STEP1A_SUFFIXES.find { |s| word.end_with?(s) }
        case suffix
        when "sses"
          [cut(word, 2), cut(r1, 2), cut(r2, 2)]
        when "ied", "ies"
          n = (cut(word, suffix.length).length > 1) ? 2 : 1
          [cut(word, n), cut(r1, n), cut(r2, n)]
        when "s"
          if cut(word, 2).each_char.any? { |c| vowel?(c) }
            [cut(word, 1), cut(r1, 1), cut(r2, 1)]
          else
            [word, r1, r2]
          end
        else
          [word, r1, r2]
        end
      end

      def step1b(word, r1, r2)
        suffix = STEP1B_SUFFIXES.find { |s| word.end_with?(s) }
        return [word, r1, r2] unless suffix

        n = suffix.length
        if suffix == "eed" || suffix == "eedly"
          return [word, r1, r2] unless r1.end_with?(suffix)

          return [
            suffix_replace(word, suffix, "ee"),
            (r1.length >= n) ? suffix_replace(r1, suffix, "ee") : "",
            (r2.length >= n) ? suffix_replace(r2, suffix, "ee") : ""
          ]
        end

        return [word, r1, r2] unless cut(word, n).each_char.any? { |c| vowel?(c) }

        word = cut(word, n)
        r1 = cut(r1, n)
        r2 = cut(r2, n)

        if word.end_with?("at", "bl", "iz")
          word += "e"
          r1 += "e"
          r2 += "e" if word.length > 5 || r1.length >= 3
        elsif word.end_with?(*DOUBLE_CONSONANTS)
          word = cut(word, 1)
          r1 = cut(r1, 1)
          r2 = cut(r2, 1)
        elsif short_syllable_ending?(word, r1)
          word += "e"
          r1 += "e" unless r1.empty?
          r2 += "e" unless r2.empty?
        end
        [word, r1, r2]
      end

      def short_syllable_ending?(word, r1)
        return false unless r1.empty?

        (word.length >= 3 && !vowel?(word[-1]) && !"wxY".include?(word[-1]) &&
          vowel?(word[-2]) && !vowel?(word[-3])) ||
          (word.length == 2 && vowel?(word[0]) && !vowel?(word[1]))
      end

      def step1c(word, r1, r2)
        return [word, r1, r2] unless word.length > 2 && "yY".include?(word[-1]) && !vowel?(word[-2])

        [
          "#{cut(word, 1)}i",
          r1.empty? ? "" : "#{cut(r1, 1)}i",
          r2.empty? ? "" : "#{cut(r2, 1)}i"
        ]
      end

      def step2(word, r1, r2)
        suffix = STEP2_SUFFIXES.find { |s| word.end_with?(s) }
        return [word, r1, r2] unless suffix && r1.end_with?(suffix)

        case suffix
        when "tional", "entli", "fulli", "lessli"
          [cut(word, 2), cut(r1, 2), cut(r2, 2)]
        when "enci", "anci", "abli"
          [
            "#{cut(word, 1)}e",
            r1.empty? ? "" : "#{cut(r1, 1)}e",
            r2.empty? ? "" : "#{cut(r2, 1)}e"
          ]
        when "izer", "ization" then replace_suffix(word, r1, r2, suffix, "ize")
        when "ational", "ation", "ator" then replace_suffix(word, r1, r2, suffix, "ate", short_r2: "e")
        when "alism", "aliti", "alli" then replace_suffix(word, r1, r2, suffix, "al")
        when "fulness" then [cut(word, 4), cut(r1, 4), cut(r2, 4)]
        when "ousli", "ousness" then replace_suffix(word, r1, r2, suffix, "ous")
        when "iveness", "iviti" then replace_suffix(word, r1, r2, suffix, "ive", short_r2: "e")
        when "biliti", "bli" then replace_suffix(word, r1, r2, suffix, "ble")
        when "ogi"
          (word[-4] == "l") ? [cut(word, 1), cut(r1, 1), cut(r2, 1)] : [word, r1, r2]
        when "li"
          LI_ENDING.include?(word[-3]) ? [cut(word, 2), cut(r1, 2), cut(r2, 2)] : [word, r1, r2]
        else
          [word, r1, r2]
        end
      end

      def step3(word, r1, r2)
        suffix = STEP3_SUFFIXES.find { |s| word.end_with?(s) }
        return [word, r1, r2] unless suffix && r1.end_with?(suffix)

        case suffix
        when "tional" then [cut(word, 2), cut(r1, 2), cut(r2, 2)]
        when "ational" then replace_suffix(word, r1, r2, suffix, "ate")
        when "alize" then [cut(word, 3), cut(r1, 3), cut(r2, 3)]
        when "icate", "iciti", "ical" then replace_suffix(word, r1, r2, suffix, "ic")
        when "ful", "ness"
          n = suffix.length
          [cut(word, n), cut(r1, n), cut(r2, n)]
        when "ative"
          r2.end_with?(suffix) ? [cut(word, 5), cut(r1, 5), cut(r2, 5)] : [word, r1, r2]
        else
          [word, r1, r2]
        end
      end

      def step4(word, r1, r2)
        suffix = STEP4_SUFFIXES.find { |s| word.end_with?(s) }
        return [word, r1, r2] unless suffix && r2.end_with?(suffix)

        if suffix == "ion"
          "st".include?(word[-4]) ? [cut(word, 3), cut(r1, 3), cut(r2, 3)] : [word, r1, r2]
        else
          n = suffix.length
          [cut(word, n), cut(r1, n), cut(r2, n)]
        end
      end

      def step5(word, r1, r2)
        if r2.end_with?("l") && word[-2] == "l"
          cut(word, 1)
        elsif r2.end_with?("e")
          cut(word, 1)
        elsif r1.end_with?("e") && word.length >= 4 &&
            (vowel?(word[-2]) || "wxY".include?(word[-2]) || !vowel?(word[-3]) || vowel?(word[-4]))
          cut(word, 1)
        else
          word
        end
      end

      def replace_suffix(word, r1, r2, suffix, replacement, short_r2: "")
        n = suffix.length
        [
          suffix_replace(word, suffix, replacement),
          (r1.length >= n) ? suffix_replace(r1, suffix, replacement) : "",
          (r2.length >= n) ? suffix_replace(r2, suffix, replacement) : short_r2
        ]
      end

      def suffix_replace(original, old, new)
        cut(original, old.length) + new
      end

      # Python's text[:-n] for n > 0: empty when text is not longer than n.
      def cut(text, n)
        (text.length > n) ? text[0, text.length - n] : ""
      end

      def vowel?(char)
        VOWELS.include?(char)
      end

      private_class_method :stem_uncached, :mark_consonant_y,
        :regions, :region_after_vc, :step0, :step1a, :step1b, :step1c, :step2, :step3,
        :step4, :step5, :short_syllable_ending?, :replace_suffix, :suffix_replace, :cut, :vowel?
    end
  end
end
