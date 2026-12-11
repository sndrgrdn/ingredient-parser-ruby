# frozen_string_literal: true

require "json"

module IngredientParser
  # Python's html.unescape: HTML5 named and numeric character references, resolved
  # as the HTML5 standard specifies. html5_entities.json is html.entities.html5.
  module HTML
    CHARREF = /&(\#[0-9]+;?|\#[xX][0-9a-fA-F]+;?|[^\t\n\f <&\#;]{1,32};?)/
    ENTITIES_FILE = File.expand_path("html/html5_entities.json", __dir__)
    INVALID_CHARREFS = {
      0x00 => "\ufffd", 0x0d => "\r", 0x80 => "\u20ac", 0x81 => "\u0081", 0x82 => "\u201a",
      0x83 => "\u0192", 0x84 => "\u201e", 0x85 => "\u2026", 0x86 => "\u2020", 0x87 => "\u2021",
      0x88 => "\u02c6", 0x89 => "\u2030", 0x8a => "\u0160", 0x8b => "\u2039", 0x8c => "\u0152",
      0x8d => "\u008d", 0x8e => "\u017d", 0x8f => "\u008f", 0x90 => "\u0090", 0x91 => "\u2018",
      0x92 => "\u2019", 0x93 => "\u201c", 0x94 => "\u201d", 0x95 => "\u2022", 0x96 => "\u2013",
      0x97 => "\u2014", 0x98 => "\u02dc", 0x99 => "\u2122", 0x9a => "\u0161", 0x9b => "\u203a",
      0x9c => "\u0153", 0x9d => "\u009d", 0x9e => "\u017e", 0x9f => "\u0178"
    }.freeze
    MUTEX = Mutex.new
    private_constant :CHARREF, :ENTITIES_FILE, :INVALID_CHARREFS, :MUTEX

    module_function

    def unescape(text)
      return text unless text.include?("&")

      text.gsub(CHARREF) { replace_charref($1) }
    end

    def replace_charref(ref)
      return numeric_charref(ref) if ref.start_with?("#")

      entities = html5_entities
      return entities[ref] if entities.key?(ref)

      (ref.length - 1).downto(2) do |length|
        prefix = ref[0, length]
        return entities[prefix] + ref[length..] if entities.key?(prefix)
      end
      "&#{ref}"
    end

    def numeric_charref(ref)
      num = ref.match?(/\A\#[xX]/) ? ref[2..].delete_suffix(";").to_i(16) : ref[1..].delete_suffix(";").to_i
      return INVALID_CHARREFS[num] if INVALID_CHARREFS.key?(num)
      return "\ufffd" if num.between?(0xd800, 0xdfff) || num > 0x10ffff
      return "" if invalid_codepoint?(num)

      num.chr(Encoding::UTF_8)
    end

    def invalid_codepoint?(num)
      num.between?(0x1, 0x8) || num == 0xb || num.between?(0xe, 0x1f) || num.between?(0x7f, 0x9f) ||
        num.between?(0xfdd0, 0xfdef) || (num & 0xfffe) == 0xfffe
    end

    def html5_entities
      MUTEX.synchronize do
        @html5_entities ||= JSON.parse(File.read(ENTITIES_FILE, encoding: Encoding::UTF_8)).freeze
      end
    end

    private_class_method :replace_charref, :numeric_charref, :invalid_codepoint?, :html5_entities
  end
end
