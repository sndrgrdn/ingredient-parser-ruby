# Benchmark

The gem against the Python library on 33,230 distinct ingredient lines from a corpus of allrecipes recipes (not included in the repository), one process, one pass over the lines, default options unless stated.

Machine: Apple M4 Pro, 14 cores, 48 GB, macOS (load average 2 to 5 during the runs). Python 3.14.11 with ingredient-parser 2.10.0 (commit `fdc314e`), NumPy 2.5.5, NLTK 3.10.4, pint 0.26.2. Gem at commit `1ecedd5`, with the native extension unless stated.

## Results

Median of three runs. *Load* is the first parse, which loads the model files; *parse* is the other 33,229 lines.

| Implementation | Load | Parse | Lines/s | vs Python |
| --- | ---: | ---: | ---: | ---: |
| Python 3.14.11 | 0.12 s | 12.9 s | 2,580 | 1.00× |
| Ruby 4.0.10 + YJIT | 0.20 s | 6.5 s | 5,100 | 1.98× |
| Ruby 4.0.10, no JIT | 0.19 s | 7.9 s | 4,180 | 1.62× |
| Ruby 3.4.13 + YJIT | | 6.8 s | 4,860 | 1.89× |
| Ruby 3.3.14 + YJIT | | 6.8 s | 4,900 | 1.90× |
| Ruby 4.0.10 + YJIT, pure Ruby | 0.26 s | 16.5 s | 2,010 | 0.78× |

With `foundation_foods: true`:

| Implementation | Parse | Lines/s | vs Python |
| --- | ---: | ---: | ---: |
| Python 3.14.11 | 25.9 s | 1,280 | 1.00× |
| Ruby 4.0.10 + YJIT | 9.3 s | 3,560 | 2.78× |
| Ruby 4.0.10 + YJIT, pure Ruby (one run) | 73.2 s | 454 | 0.35× |

Memory at the end of a run, resident (`ps`): about 165 MB for Ruby 4.0 with default options and 200 MB with foundation foods; Python peaks at 167 MB and 205 MB (`ru_maxrss`).

With the extension, YJIT gains about 20%. In pure Ruby it makes the gem 1.6 times faster, so enable it (`RUBY_YJIT_ENABLE=1` or `ruby --yjit`) when parsing in bulk either way.

## Where the time goes

`stackprof` in wall mode, Ruby 4.0.10 + YJIT with the extension, over the first 12,000 lines (6,000 with foundation foods). Self time.

Default options:

| Frame | Share |
| --- | ---: |
| `Native::CRFModel#predict` (feature lookup, Viterbi, marginals) | 18.6% |
| `String#gsub` (normalisation and token features, Ruby regexes) | 12.4% |
| `Native::SentenceFeatureAssembler#assemble` | 9.0% |
| garbage collection | 9.6% |
| `Native::PerceptronModel#tag` | 2.1% |

About 55% of `CRFModel#predict` is the C library's `exp` and `log1p`, which parity requires.

With foundation foods:

| Frame | Share |
| --- | ---: |
| `Native::CRFModel#predict` | 9.9% |
| `Native::FoundationFoodMatcher#best_match` | 9.1% |
| garbage collection | 12.4% |
| `String#gsub`, `String#scan` | 14.2% |

The rest is spread over the Ruby preprocessing and postprocessing, which stay in Ruby because they reproduce Python's regex and string semantics (see [native.md](native.md)).

## Reproduce

```sh
L=path/to/recipes.json   # JSON array of recipes with an "ingredients" array
RUBY_YJIT_ENABLE=1 bundle exec script/benchmark $L [--foundation-foods]
INGREDIENT_PARSER_PURE_RUBY=1 RUBY_YJIT_ENABLE=1 bundle exec script/benchmark $L   # without the extension
(cd path/to/strangetom/ingredient-parser && \
  python $OLDPWD/script/benchmark.py $L [--foundation-foods])
```
