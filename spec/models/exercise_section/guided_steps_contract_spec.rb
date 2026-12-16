require "rails_helper"

RSpec.describe ExerciseSection::GuidedSteps::Kind do
  kinds = ExerciseSection.all.select { |kind| kind.singleton_class.include?(described_class) }

  def fixtures(kind) = FakeService.const_get(kind.name.demodulize)

  def ingest(kind, section, mode:, **options)
    ProblemSetIngest.call({ kind.key => section.deep_dup }, language: "ruby_rails", expected_keys: [ kind.key ],
      daily: DailyKinds::DEFAULT, pitched_at: { kind.key => "junior" }, support_modes: { kind.key => mode }, **options)
  end

  def refusal(kind, section, mode:)
    ingest(kind, section, mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    error.code
  end

  def refusal_message(kind, section, mode:)
    kind.reject_unusable!(section, support_mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    error.message
  end

  let(:server_built_key) do
    { "system_design" => %w[reference_design key_decisions], "pattern" => [], "architecture" => [], "code_review" => %w[issue why_it_matters fix] }
  end

  it "is extended by System Design at least" do
    expect(kinds).to include(ExerciseSection::SystemDesign)
  end

  it "names the answer-key entries the server builds for every kind it is extended by" do
    expect(server_built_key.keys).to match_array(kinds.map(&:key))
  end

  kinds.each do |kind|
    describe kind.key do
      let(:guided) { fixtures(kind)::GUIDED.deep_dup }
      let(:independent) { fixtures(kind)::INDEPENDENT.deep_dup }

      it "lists both step refusals among its own codes" do
        expect(kind.refusal_codes).to include("parts_unusable", "parts_unexpected")
      end

      if kind.guided_steps.choices
        it "names the answer key the steps are stored under as one of its answer-key fields" do
          expect(kind.answer_key_fields).to include(ExerciseSection::GuidedSteps::ANSWER_KEY_FIELD)
        end
      else
        it "keys nothing, so it names no answer-key field and stores no answer key" do
          expect(kind.answer_key_fields).to be_empty
          expect(ingest(kind, guided, mode: "guided").problem_set.fetch(kind.key)).not_to include(ExerciseSection::GuidedSteps::ANSWER_KEY_FIELD)
        end
      end

      it "refuses steps through the one shared refusal, naming the failed check and its size but no draft text" do
        limit = kind.guided_steps.short_text_length
        long = guided.merge("synthesis" => "Draft synthesis #{'x' * limit}")
        stepped = independent.merge(guided.slice("parts", "synthesis"))

        expect([ refusal_message(kind, long, mode: "guided"), refusal_message(kind, stepped, mode: "independent") ])
          .to eq([ "Guided #{kind.key} has no usable steps and synthesis: synthesis runs #{limit + 16} characters, past #{limit}",
                   "Independent #{kind.key} must not be broken into steps" ])
        expect(refusal_message(kind, long, mode: "guided")).not_to include("Draft synthesis")
      end

      if kind == ExerciseSection::CodeReview
        it "routes its judge task itself, since files and Bug Hunt have tasks of their own" do
          expect(kind.method(:judge_task_for).owner).to eq(kind.singleton_class)
        end
      else
        it "takes its judge task choice from the shared module" do
          expect(kind.method(:judge_task_for).owner).to eq(described_class)
        end
      end

      it "judges a Guided section on the shared Guided task and an Independent one on its own task" do
        stored = [ ingest(kind, guided, mode: "guided"), ingest(kind, independent, mode: "independent") ]
          .map { |result| result.problem_set.fetch(kind.key) }

        expect(stored.map { |section| kind.judge_task_for(section) }).to eq([ kind.guided_judge_task, kind.judge_task ])
      end

      it "refuses malformed steps on a Guided section as parts_unusable" do
        malformed = guided.merge("parts" => [ {} ], "synthesis" => nil)

        expect(refusal(kind, malformed, mode: "guided")).to eq("#{kind.key}.parts_unusable")
      end

      it "refuses steps on an Independent section as parts_unexpected" do
        stepped = independent.merge(guided.slice("parts", "synthesis"))

        expect(refusal(kind, stepped, mode: "independent")).to eq("#{kind.key}.parts_unexpected")
      end

      %w[guided independent].each do |mode|
        it "stores a #{mode} section in its mode's shape, dropping a stray scaffold and provider answer key" do
          raw = mode == "guided" ? guided : independent
          stray_key = (raw["answer_key"] || {}).merge("stray" => "planted by the provider",
            "parts" => { "part_1" => { "best" => "z", "why" => "planted by the provider" } })
          section = ingest(kind, raw.merge("answer_scaffold" => [ "Planted label:" ], "answer_key" => stray_key), mode: mode)
            .problem_set.fetch(kind.key)
          steps = ExerciseSection::GuidedSteps.read(section)
          keyed_steps = steps.select(&:choice?).to_h { |step| [ step.id, step.options.map { |option| option["id"] } ] }
          built = server_built_key.fetch(kind.key) + (mode == "guided" && kind.guided_steps.choices ? [ "parts" ] : [])

          expect(steps.any?).to eq(mode == "guided")
          expect(section.key?("answer_scaffold")).to eq(mode == "independent" && kind.scaffolded?)
          expect(section.fetch("answer_key", {}).keys).to match_array(built)
          expect(section.dig("answer_key", "parts")&.keys).to eq(built.include?("parts") ? keyed_steps.keys : nil)
          section.dig("answer_key", "parts")&.each do |id, entry|
            expect(keyed_steps.fetch(id)).to include(entry["best"])
            expect(entry["why"]).not_to eq("planted by the provider")
          end
        end
      end

      if kind.planted_key?
        it "reads the planted key apart from the step keys through a full Guided ingest" do
          guided_result, independent_result = ingest(kind, guided, mode: "guided"), ingest(kind, independent, mode: "independent")
          section = guided_result.problem_set.fetch(kind.key)

          expect(section.dig("answer_key", "parts")).to be_present
          expect(PlantedKey.read(section)).to eq(section["answer_key"].except("parts"))
          expect(PlantedKey.read(section)).to eq(PlantedKey.read(independent_result.problem_set.fetch(kind.key)))
          expect(guided_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
            .to eq(independent_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
          expect(guided_result.key_notes.map(&:outcome)).to eq([ "ok" ])
        end
      end

      it "stamps a stored section Guided exactly when it holds steps" do
        stored = [ ingest(kind, guided, mode: "guided"), ingest(kind, independent, mode: "independent") ]
          .map { |result| result.problem_set.fetch(kind.key) }

        expect(stored.map { |section| [ section["support_mode"], ExerciseSection::GuidedSteps.read(section).any? ] })
          .to eq([ [ "guided", true ], [ "independent", false ] ])
      end
    end
  end

  describe "code_review with files" do
    let(:kind) { ExerciseSection::CodeReview }
    let(:guided) { FakeService::GUIDED_MULTI_FILE_CODE_REVIEW.deep_dup }
    let(:independent) { FakeService::MULTI_FILE_CODE_REVIEW.deep_dup }

    def ingest_files(section, mode:) = ingest(kind, section, mode: mode, code_review_files: 2..2)

    it "is what the fake provider sends for a Guided multi-file prompt, and Independent otherwise" do
      user = User.new(email: "guided-multi-file-contract@example.com", skill_level: "mid_level", focus_areas: [])
      reply = ->(mode) { JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call(render_generation_prompt(user, "ruby_rails",
        code_review_files: :multi, support_modes: { "code_review" => mode }, only: kind))).fetch("code_review") }

      expect([ reply.call("guided"), reply.call("independent") ]).to eq([ guided, independent ])
    end

    it "reads the planted key, files and evidence included, apart from the step keys through a full Guided ingest" do
      guided_result, independent_result = ingest_files(guided, mode: "guided"), ingest_files(independent, mode: "independent")
      section = guided_result.problem_set.fetch(kind.key)

      expect(section["answer_key"].keys).to eq(%w[issue why_it_matters fix files evidence parts])
      expect(section.dig("answer_key", "parts").keys).to eq(%w[part_2 part_3])
      expect(kind.files(section).map(&:path)).to eq(guided["answer_key"]["files"])
      expect(PlantedKey.read(section)).to eq(section["answer_key"].except("parts"))
      expect(PlantedKey.read(section)).to eq(PlantedKey.read(independent_result.problem_set.fetch(kind.key)))
      expect(guided_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
        .to eq(independent_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
      expect(guided_result.key_notes.map(&:outcome)).to eq([ "ok" ])
    end

    it "stamps the stored section Guided with its steps, the synthesis last" do
      section = ingest_files(guided, mode: "guided").problem_set.fetch(kind.key)

      expect(section).to include("support_mode" => "guided")
      expect(ExerciseSection::GuidedSteps.read(section).map(&:id)).to eq(%w[part_1 part_2 part_3 synthesis])
      expect(section).not_to include("diagram", "synthesis")
    end
  end

  describe "code_review as a PR Review" do
    let(:kind) { ExerciseSection::CodeReview }

    def ingest_pr(target, mode:)
      ingest(kind, FakeService::PrReview.section(target, guided: mode == "guided"), mode: mode, code_review_mode: :pr_review,
             code_review_files: 2..2, pr_review_target: target)
    end

    it "is what the fake provider sends for a Guided PR Review prompt, and Independent otherwise" do
      user = User.new(email: "guided-pr-review-contract@example.com", skill_level: "mid_level", focus_areas: [])
      reply = ->(mode) { JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call(render_generation_prompt(user, "ruby_rails",
        code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed", support_modes: { "code_review" => mode },
        only: kind))).fetch("code_review") }

      expect([ reply.call("guided"), reply.call("independent") ])
        .to eq([ FakeService::PrReview.section("flawed", guided: true), FakeService::PrReview.section("flawed") ])
    end

    it "reads the PR key apart from the step keys through a full Guided ingest of either case" do
      %w[acceptable flawed].each do |target|
        guided_result, independent_result = ingest_pr(target, mode: "guided"), ingest_pr(target, mode: "independent")
        section = guided_result.problem_set.fetch(kind.key)

        expect(section.dig("answer_key", "parts").keys).to eq(%w[part_2 part_3])
        expect(PlantedKey.read(section)).to eq(section["answer_key"].except("parts"))
        expect(PlantedKey.read(section)).to eq(PlantedKey.read(independent_result.problem_set.fetch(kind.key)))
        expect(guided_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
          .to eq(independent_result.key_notes.map { |note| [ note.key, note.outcome, note.quotes.counts ] })
      end
    end
  end
end
