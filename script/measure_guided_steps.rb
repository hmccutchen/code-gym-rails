# Measures Guided drafts before a kind offers them; never run it against production (docs/code-notes/script/guided_steps_measure.md).
require "optparse"
require_relative "guided_steps_measure"

USAGE = <<~TEXT.freeze
  bin/rails runner script/measure_guided_steps.rb [--kinds KIND,KIND] [--review-type TYPE] [--support MODE] [--count N] [--language LANGUAGE]
  ANTHROPIC_API_KEY=sk-ant-... bin/rails runner script/measure_guided_steps.rb [--kinds KIND,KIND] [--review-type TYPE] [--support MODE] [--count N] --run --max-cost DOLLARS [--out PATH]
  OPENAI_API_KEY=sk-... bin/rails runner script/measure_guided_steps.rb --model MODEL [...] --run --max-cost DOLLARS

  --kinds     the kinds to measure (default every kind with Guided steps that offers no Guided variant yet;
              since CG-03.4 slice D every such kind offers it, so name them: #{GuidedStepsMeasure.guided.map(&:key).join(', ')})
  --review-type TYPE  with code_review alone: plan every section as that type, as a learner's Add of the type
              does, offered in Guided mode or not: #{ExerciseSection::CodeReview.steps_built_types.join(', ')}. A junior's
              multi_file is one file. Without it, each section keeps the format its plan rolled
  --support MODE  #{GuidedStepsMeasure::SUPPORTS.join(' or ')} (default #{GuidedStepsMeasure::GUIDED}): the support mode every
              section is planned, prompted and stamped in, so --support independent measures the same kinds and types
              without steps, as a baseline for the Guided numbers
  --count N   sections per kind, 1 to #{GuidedStepsMeasure::COUNTS[:most]} (default #{GuidedStepsMeasure::COUNTS[:default]}),
              with rungs in turn, each drafted for a user at that rung, and concepts spread across the kind's vocabulary
  (no --run)  plan only: the most calls and a cost bound at the output cap, with no provider call
  --run       draft each section on the production retry route in the --support mode and run production's judged loop
              (judge, then the judged retries a rejection earns), billed to the key of the provider --model names, or
              without --model to ANTHROPIC_API_KEY. A route the script can't price or the provider can't build is
              refused before any call, so an OpenAI key needs --model. A first draft the
              boundary refuses is its own outcome, left out of the kept rate; its judged retries still run, to count
              how many they would have saved
  --max-cost DOLLARS  required with --run: before each section and each call, stop if its estimated worst case could
              take spending past this amount, and print the running cost after each call
  --out PATH  optional, with --run: a new file outside the repository with every section's kind, rung and outcome,
              each kept section in full, answer keys included, and each boundary refusal with its code, message,
              the failed check it names and the refused draft as the provider sent it. It holds an empty list from
              the start and is rewritten after each section; delete it after the read. The terminal shows counts only
  --model MODEL  draft and judge on MODEL in place of each route's own model, keeping each route's effort. The model picks
              the provider and its key; an OpenAI model is one of #{KeySampleDrafts::OPENAI_MODELS.keys.join(', ')}, whose list
              price and output limit bound the cap and print before the run
  --language  #{LanguagePrompts::ALL.keys.join(' or ')} (default ruby_rails)

  Run it against a local database. It writes no day, history or usage row: writes are refused on this thread,
  and each provider call runs inside a read-only transaction. A reply's own failure (unreadable, cut off, or a
  prompt the provider declined) counts against its section; any other provider failure (a refused key, a rate
  limit, a timeout, the network) stops the run. The report prints on every exit, with what stopped it.
TEXT

options = { language: "ruby_rails", count: GuidedStepsMeasure::COUNTS[:default], run: false }
OptionParser.new do |parser|
  parser.on("--run") { options[:run] = true }
  parser.on("--kinds KINDS", Array) { |keys| options[:kinds] = keys }
  parser.on("--review-type TYPE", String) { |type| options[:review_type] = type }
  parser.on("--support MODE", String) { |mode| options[:support] = mode }
  parser.on("--count N", Integer) { |count| options[:count] = count }
  parser.on("--max-cost DOLLARS", Float) { |dollars| options[:max_cost] = dollars }
  parser.on("--language NAME", String) { |name| options[:language] = name }
  parser.on("--model MODEL", String) { |model| options[:model] = model }
  parser.on("--out PATH", String) { |path| options[:out] = path }
end.parse!(ARGV)

abort(USAGE) if ARGV.any?
abort("Unknown language #{options[:language]}.\n\n#{USAGE}") unless LanguagePrompts::ALL.key?(options[:language])
abort("--out needs --run.\n\n#{USAGE}") if options[:out] && !options[:run]
begin
  key_names = KeySampleDrafts.key_variables(options[:model])
rescue ArgumentError => e
  abort(e.message)
end
api_key = KeySampleDrafts.key_from(ENV, options[:model])
abort("Set #{key_names.join(' or ')} to a key you own before --run.") if options[:run] && api_key.blank?
abort("Pass --max-cost DOLLARS with --run.\n\n#{USAGE}") if options[:run] && options[:max_cost].nil?
begin
  KeySampleDrafts.refuse_production!
  usage    = []
  recorder = GuidedStepsMeasure::Recorder.new
  cap      = SpendCap.new(options[:max_cost], $stdout) if options[:max_cost]
  service  = GuidedStepsMeasure.service(api_key.presence || KeySampleDrafts::PLAN_ONLY_KEY, usage, recorder, cap: cap, model: options[:model])
  kinds    = GuidedStepsMeasure.kinds(options[:kinds])
  measure  = GuidedStepsMeasure.new(kinds: kinds, language: options[:language], count: options[:count], service: service, recorder: recorder,
                                    usage: usage, out: $stdout, review_type: GuidedStepsMeasure.review_type(options[:review_type], kinds),
                                    support: GuidedStepsMeasure.support(options[:support]))
  service.check_routes!(GuidedStepsMeasure::PURPOSES)
  rates    = service.rates_lines(GuidedStepsMeasure::PURPOSES)
  path     = KeySampleDrafts.reserve_out_path!(options[:out]) if options[:out]
  puts rates.map { |line| "rates: #{line}" }
rescue ArgumentError => e
  abort(e.message)
end

if options[:run]
  measure.run(path)
else
  measure.plan
  puts "with --max-cost $#{format('%.2f', options[:max_cost])}, the run stops before any section or call whose estimated worst case could pass it" if options[:max_cost]
end
