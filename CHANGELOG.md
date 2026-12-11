# Changelog

All notable changes to this gem are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-11

### Added

- Ruby port of ingredient-parser 2.10.0 (commit `fdc314e`) by Tom Strange: `IngredientParser.parse_ingredient`, `parse_multiple_ingredients` and `inspect_parser`, with the same options and results as the Python library, including foundation-food matching.
- The upstream model, part-of-speech tagger weights, GloVe embeddings and FoodData Central data, loaded lazily and thread-safely.
- Pure-Ruby replacements for the Python dependencies: an averaged perceptron POS tagger, the Snowball English stemmer, a regexp chunk parser, a CRF decoder and a small unit system.
- A Rust native extension for CRF tagging, sentence feature assembly, the POS tagger and foundation-food matching, with bit-identical results to the pure-Ruby code, which remains the fallback. Precompiled gems for arm64-darwin, x86_64-darwin, x86_64-linux, aarch64-linux and both musl Linux platforms, for Ruby 3.3, 3.4 and 4.0.
- All 585 upstream test cases, ported to Minitest, and a parity check against recorded Python output (121,390 of 121,390 sentences identical).
