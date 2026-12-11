# frozen_string_literal: true

require "bundler/gem_tasks"
require "minitest/test_task"
require "rb_sys/extensiontask"

GEMSPEC = Gem::Specification.load("ingredient-parser.gemspec")

RbSys::ExtensionTask.new("ingredient_parser_native", GEMSPEC) do |ext|
  ext.lib_dir = "lib/ingredient_parser"
  ext.source_pattern = "../ingredient_parser_core/src/**/*.rs"
  ext.cross_compile = true
  ext.cross_platform = %w[arm64-darwin x86_64-darwin aarch64-linux x86_64-linux aarch64-linux-musl x86_64-linux-musl]
end

# A checkout is often tested under several Rubies, and a binary built for one
# Ruby crashes in another. Keep each local build in its Ruby's directory, where
# the loader looks first, as the platform gems do.
task :compile do
  versioned_dir = "lib/ingredient_parser/#{RUBY_VERSION[/\A\d+\.\d+/]}"
  Dir["lib/ingredient_parser/ingredient_parser_native.{bundle,so}"].each do |binary|
    mkdir_p versioned_dir
    mv binary, versioned_dir
  end
end

Minitest::TestTask.create

require "standard/rake"

task default: %i[test standard]
