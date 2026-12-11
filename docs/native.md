# Native extension

The gem's hot paths have a Rust implementation in a native extension. Every one of them also has a pure Ruby implementation, and both return bit-identical results. The extension only makes the gem faster.

## How the code is organised

The extension is a Cargo workspace of two crates. `Cargo.toml` at the repository root defines the workspace, and `Cargo.lock` sits next to it.

- `ext/ingredient_parser_core/` holds the kernels in plain Rust. It has no Ruby types and no dependency on Ruby. Each area is one module: `crf`, `features`, `foundation_foods`, `pos` and `usif`. Each module takes slices or `&str`, returns owned values, and reports invalid input with its own error enum, such as `CrfError` or `MatcherError`.
- `ext/ingredient_parser_native/` is the Ruby extension, a `cdylib` built with [magnus](https://github.com/matsadler/magnus) 0.9 and [rb-sys](https://github.com/oxidize-rb/rb-sys). It has one module per area with the same names as the core. Each module defines the Ruby classes under `IngredientParser::Native`, converts Ruby values to core types, calls the core, and raises the core's errors as Ruby exceptions. `src/error.rs` maps each error variant to its exception class.
- `ext/ingredient_parser_native/extconf.rb` writes the Makefile that `gem install` and `rake compile` run.

For example, `ingredient_parser_core::crf::CrfModel` decodes a sentence, and `src/crf.rs` in the bindings wraps it as `Native::CRFModel` for `ViterbiInference`. In the same way, `UsifIndex` backs `Native::USIFIndex` for `En::FoundationFoods::USIF`. The Rust wrapper types carry an `Rb` prefix, such as `RbCrfModel`, so that they do not clash with the core types.

Ruby code chooses the implementation with `defined?(Native::SomeClass)`. When the class is missing, it runs the pure Ruby code. The Ruby code stays the reference implementation, so keep both paths when you move code to Rust.

Ruby passes the values that both implementations share when it builds a native object. `SentenceFeatureAssembler.new` takes the context feature names, and `FoundationFoodMatcher.new` takes the `FoundationFoods` thresholds, such as `TOP_K`. Do not repeat such a constant in Rust.

### Why two crates

`cargo test` must run without Ruby. A test binary that links the bindings needs the symbols of `libruby`, which only a Ruby process provides. The core crate has no such dependency, so `cargo test` builds and runs it like any Rust library. The bindings crate sets `test = false`, so `cargo test` never builds it. The Ruby test suite tests the bindings.

A Cargo feature that turns the bindings on is the other common layout. We chose the split because the compiler then enforces the boundary: core code cannot use a magnus type. With a feature, `cargo clippy --all-targets` also skips the bindings unless you pass the feature.

### Unsafe code

The workspace denies `unsafe_code`. One module, `ext/ingredient_parser_native/src/ffi.rs`, allows it, and every `unsafe` block there has a `// SAFETY:` comment. The module reads the bytes of Ruby strings without an allocation, and fills the feature Hashes with `rb_hash_bulk_insert` from a private Array without an `rb_protect` per element.

The safe magnus equivalents (`RString::to_bytes`, `RArray::push` and `RHash::aset`) cost too much. On the benchmark corpus, they made parsing 16% slower without foundation foods (7.60 s against 6.56 s) and 11% slower with them (10.27 s against 9.24 s). Each figure is the median of three interleaved runs.

Rust code must not panic across the FFI boundary on any input. Return an error from the core, and raise it in the bindings.

### Loading order

`lib/ingredient_parser.rb` loads the extension when the gem loads. It tries these files in order and uses the first that exists:

1. `ingredient_parser/<major>.<minor>/ingredient_parser_native`: the binary for the running Ruby in a precompiled platform gem, for example `lib/ingredient_parser/3.4/ingredient_parser_native.so`.
2. `ingredient_parser/ingredient_parser_native`: the binary that a source gem install builds.

`rake compile` moves its binary into the versioned directory of the Ruby that ran it, so one checkout can hold a build for each Ruby. A binary built for one Ruby loads in another without complaint and then fails, for example with `TypeError: no implicit conversion of IngredientParser::Native::CRFModel into IngredientParser::Native::CRFModel`.

If neither file exists, the gem runs in pure Ruby. If a file exists but fails to load, for example a binary for another C library, the gem prints a warning on standard error and runs in pure Ruby.

Set `INGREDIENT_PARSER_PURE_RUBY` to any value to skip the extension. `INGREDIENT_PARSER_PURE_RUBY=1` is the convention. An empty value also counts as set.

## Build and test

You need Rust 1.88 or later and libclang, which rb-sys uses to generate the Ruby bindings. Rust 1.88 is the workspace `rust-version`, because the core uses `<[T]>::as_chunks`, which Rust 1.88 stabilised. macOS has libclang with the Xcode command line tools. On Debian and Ubuntu, install `libclang-dev`.

```sh
bundle install
bundle exec rake compile          # release build into lib/ingredient_parser/<major>.<minor>/
bundle exec rake compile:dev      # debug build, faster to compile
bundle exec rake test             # tests with the extension
INGREDIENT_PARSER_PURE_RUBY=1 bundle exec rake test   # tests in pure Ruby
bundle exec standardrb
cargo fmt --check
cargo clippy --all-targets --release -- -D warnings
cargo test                        # unit tests of ingredient_parser_core, without Ruby
```

Run the `cargo` commands from the repository root. `cargo build` alone fails to link the extension, with undefined Ruby symbols. Build the extension with `rake compile`.

The workspace lints are in the root `Cargo.toml`: Clippy's `all` and `pedantic` groups, with a few allows for the casts and exact float comparisons that the bit-exact ports need. Release builds use thin LTO and one codegen unit. On the benchmark corpus, they make parsing with foundation foods about 13% faster, and parsing without them about 1% faster.

Run the tests in both modes after every change to native code or to the Ruby code that it replaces. After a Rust change, run `bundle exec rake compile` again before you test. Without it, the tests run the old binary.

Check which implementation is active:

```sh
bundle exec ruby -e 'require "ingredient_parser"; p defined?(IngredientParser::Native)'
```

## Parity

Parity with the Python library is the hard constraint, in both modes. The golden files are not committed, so the parity check runs only on a machine that has them (see [parity.md](parity.md)). Run it locally before you merge native code:

```sh
export RUBY_YJIT_ENABLE=1
bundle exec script/parity --stage labels --out-dir tmp/parity/native
bundle exec script/parity --stage parsed --out-dir tmp/parity/native
INGREDIENT_PARSER_PURE_RUBY=1 bundle exec script/parity --stage labels --out-dir tmp/parity/pure
INGREDIENT_PARSER_PURE_RUBY=1 bundle exec script/parity --stage parsed --out-dir tmp/parity/pure
```

Add `--stage features` when you change feature code. For foundation foods, run four shards in parallel, once with the extension and once with `INGREDIENT_PARSER_PURE_RUBY=1`:

```sh
for s in allrecipes,tc,ba,manual cookstr,bbc nyt corpus; do
	bundle exec script/parity --golden ff --source $s --out-dir tmp/parity/ff-$s > tmp/ff-$s.log 2>&1 &
done
wait
```

Every stage must match 121,390 of 121,390 sentences in both modes.

To keep floating-point results bit-identical, Rust code follows the Ruby code exactly:

- It performs the operations in the same order. Floating-point addition is not associative, so a reordered sum can change the last bit.
- It rounds to `f32` at the same steps as the Ruby code, which emulates NumPy's float32 arithmetic.
- It calls the same C library functions as Ruby's `Math`. `f64::exp` and `f64::ln_1p` call the platform's `exp` and `log1p`, as `Math.exp` and `Math.log1p` do.
- It does not use fused multiply-add or reassociating optimisations. Rust does not contract `a * b + c` into a fused multiply-add unless the code asks for it.

### Results depend on the platform's C library

The golden files and the test fixtures were recorded on macOS (arm64). On Linux, glibc and musl compute `exp` and `log1p` differently from macOS in the last bit for some inputs, so a few raw CRF scores differ by up to 5.7e-14; labels and the rounded confidences in the parse result are the same. `test/test_crf_inference_parity.rb` compares raw scores exactly only on arm64-darwin with `Math.log1p` and within 1e-12 elsewhere, so CI runs the tests on both Linux and macOS. See [parity.md](parity.md#platform-maths).

## Gems

The gem ships in seven variants.

| Gem | Contents | Dependencies |
| --- | --- | --- |
| `ingredient-parser-<version>.gem` (platform `ruby`) | Ruby code, model data and the Rust source | `rb_sys` (`~> 0.9`), which depends on `rake-compiler-dock` |
| `ingredient-parser-<version>-<platform>.gem` | Ruby code, model data and one binary for each of Ruby 3.3, 3.4 and 4.0 | none |

The platform gems are `arm64-darwin`, `x86_64-darwin`, `aarch64-linux`, `x86_64-linux`, `aarch64-linux-musl` and `x86_64-linux-musl`. The `-linux` gems are for glibc. Each platform gem requires Ruby `>= 3.3, < 4.1.dev`. The musl gems also require RubyGems 3.3.22 or later, the first version that tells musl from glibc. `RbSys::ExtensionTask` removes the `rb_sys` dependency, the Rust source, the Cargo files and `extconf.rb` from the platform gemspecs.

The source gem needs `rb_sys` at install time, because `extconf.rb` requires `rb_sys/mkmf`. Current `rb_sys` releases, including 0.9.130 in `Gemfile.lock`, depend on `rake-compiler-dock`, so a source gem install also installs `rake-compiler-dock`. We keep this dependency: it is the standard setup for rb-sys gems, and the platform gems do not have it. The alternative is an `extconf.rb` that writes its own Makefile for Cargo, which we cannot test on every platform.

`gem install ingredient-parser` picks the platform gem that matches the machine. On any other platform, or with `--platform ruby`, it installs the source gem:

- If `cargo` is on the `PATH`, the install compiles the extension. The compile fails without libclang.
- If `cargo` is missing, the install skips the compile and the gem runs in pure Ruby.
- If `INGREDIENT_PARSER_PURE_RUBY` is set during the install, the install skips the compile even when `cargo` is present.

### Build a platform gem locally

`rb-sys-dock` cross-compiles in the Docker images of rb-sys. It needs Docker (OrbStack works). The images are `linux/amd64`, so on an arm64 Mac they run under emulation.

```sh
bundle exec rb-sys-dock -p x86_64-linux -r 3.3,3.4,4.0 --build   # writes pkg/ingredient-parser-<version>-x86_64-linux.gem
git checkout Gemfile.lock        # the container's Bundler rewrites it
bundle exec rake compile         # the build can leave a foreign binary in lib/ingredient_parser/
```

Use `-p arm64-darwin` for the macOS gem.

To test a Linux gem, install it in a Ruby container and run the suite against the installed gem. `test/test_helper.rb` adds `../lib` to the load path, so copy `test/` and `script/` without `lib/`:

```sh
mkdir -p tmp/suite && cp -R test script tmp/suite/
docker run --rm --platform linux/amd64 -v "$PWD/pkg:/gems:ro" -v "$PWD/tmp/suite:/suite:ro" ruby:3.4 sh -c '
	gem install --local /gems/ingredient-parser-*-x86_64-linux.gem &&
	gem install minitest -v "~> 6.0" &&
	cd /suite &&
	ruby -Itest -e "Dir[%q(test/**/{test_*,*_test}.rb)].sort.each { |f| require %(./#{f}) }"'
```

Use `ruby:3.4-alpine` for a musl gem and `--platform linux/arm64` for an `aarch64` gem.

## Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and on every pull request:

- `test`: Ruby 3.3, 3.4 and 4.0 on macOS, each with the extension and in pure Ruby. It checks that the expected implementation loads, then runs `bundle exec rake test`.
- `lint`: `bundle exec standardrb`.
- `rust`: `cargo fmt --check`, `cargo clippy --all-targets --release -- -D warnings` and `cargo test`, on macOS. The unit tests check the kernels against values recorded from macOS arm64 libm and Accelerate.

## Release

`.github/workflows/release.yml` runs when you push a `v*` tag, or when you start it by hand (**Actions** > **Release gems** > **Run workflow**).

1. `source-gem` builds the source gem with `bundle exec rake build`.
2. `cross-gem` builds the six platform gems with `oxidize-rb/actions/cross-gem`. It checks that each gemspec has no dependencies, no extensions, the Ruby files, and one binary for each of Ruby 3.3, 3.4 and 4.0.
3. `smoke-test-linux` and `smoke-test-darwin` install each platform gem on each Ruby version: the Linux gems in Ruby containers on x86_64 and arm64 runners, the macOS gems on Apple silicon and Intel runners. Each job checks that the extension loads and parses a sentence with foundation foods.
4. `publish` runs only for a tag, after every build and smoke test passes. It checks that the tag is `v` plus `IngredientParser::VERSION`, then pushes the platform gems and, last, the source gem to RubyGems.org. It authenticates with [trusted publishing](https://guides.rubygems.org/trusted-publishing/): GitHub's OIDC token, no API key in the repository.

A manual run builds and tests the gems and uploads them as artifacts named `gem-<platform>`, without publishing.

### One-time setup

1. On RubyGems.org, under **Settings** > **Trusted publishers** (pending trusted publishers, since the gem does not exist yet), add a GitHub Actions publisher: gem `ingredient-parser`, repository owner `sndrgrdn`, repository `ingredient-parser-ruby`, workflow `release.yml`, environment `rubygems`.
2. In the GitHub repository, create the environment `rubygems` (**Settings** > **Environments**). Add yourself as a required reviewer if every publish should wait for your approval.
3. For the first release only, set the repository variable `RUBYGEMS_OWNER_ID` to the account ID shown on the pending trusted publishers page. After the first push the gem exists, the publisher is no longer pending, and the variable can go.

### Releasing a version

1. Describe the changes under `## [Unreleased]` in `CHANGELOG.md`, and commit and push them.
2. Run `script/release X.Y.Z`.

The script stops at the first failure. It:

1. checks that you are on `main`, with a clean tree that matches `origin/main`, and that the changelog has release notes;
2. builds the extension and runs the tests in both modes, Standard, `cargo fmt`, Clippy and `cargo test`;
3. runs the parity check (labels and parsed output natively, parsed output in pure Ruby, and the foundation-foods golden in four parallel shards), which needs the local golden files;
4. sets `IngredientParser::VERSION`, dates the changelog entry, updates `Gemfile.lock`, commits `Release X.Y.Z` and tags `vX.Y.Z`;
5. asks before it pushes `main` and the tag;
6. follows the release workflow and waits until RubyGems.org lists all seven gems.

`--dry-run` runs only the checks of steps 2 and 3, on the current working tree. `--skip-parity` skips step 3, for a machine without golden files. `--yes` pushes without asking.
