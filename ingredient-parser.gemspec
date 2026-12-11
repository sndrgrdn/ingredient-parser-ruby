# frozen_string_literal: true

require_relative "lib/ingredient_parser/version"

Gem::Specification.new do |spec|
  spec.name = "ingredient-parser"
  spec.version = IngredientParser::VERSION
  spec.authors = ["Sander Tuin"]
  spec.email = ["git@sander.garden"]

  spec.summary = "Parse recipe ingredient sentences into names, amounts, units, preparation and comments."
  spec.description = <<~DESC
    A Ruby port of the Python library ingredient-parser 2.10.0 by Tom Strange.
    It ships the original trained model and returns the same results.
  DESC
  spec.homepage = "https://github.com/sndrgrdn/ingredient-parser-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3.0"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob([
      "lib/**/*",
      "ext/ingredient_parser_native/{Cargo.toml,extconf.rb,src/**/*.rs}",
      "ext/ingredient_parser_core/{Cargo.toml,src/**/*.rs}",
      "{LICENSE,README.md,CHANGELOG.md,Cargo.toml,Cargo.lock}"
    ]).select { |f| File.file?(f) }.grep_v(/\.(bundle|so|dll)\z/)
  end
  spec.require_paths = ["lib"]
  spec.extensions = ["ext/ingredient_parser_native/extconf.rb"]
  spec.add_dependency "rb_sys", "~> 0.9"
end
