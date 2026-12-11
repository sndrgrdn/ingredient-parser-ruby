# frozen_string_literal: true

require "mkmf"

if !ENV["INGREDIENT_PARSER_PURE_RUBY"] && find_executable("cargo")
  require "rb_sys/mkmf"
  create_rust_makefile("ingredient_parser/ingredient_parser_native") do |r|
    r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :release).to_sym
  end
else
  File.write("Makefile", "all install clean:\n\t@:\n")
end
