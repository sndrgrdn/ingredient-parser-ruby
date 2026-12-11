# frozen_string_literal: true

require "json"
require "ingredient_parser"

sentences_path, predictions_path = ARGV
abort "usage: #{$PROGRAM_NAME} SENTENCES.jsonl PREDICTIONS.jsonl" unless sentences_path && predictions_path

started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
count = 0
File.open(predictions_path, "w") do |target|
  File.foreach(sentences_path) do |line|
    sentence = JSON.parse(line).fetch("sentence")
    names = IngredientParser.parse_ingredient(sentence).name.map(&:text)
    target.puts(JSON.generate({"sentence" => sentence, "names" => names}))
    count += 1
  end
end
warn format("parsed %d sentences in %.1fs", count, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
