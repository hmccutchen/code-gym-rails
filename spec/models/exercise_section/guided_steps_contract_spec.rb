require "rails_helper"

RSpec.describe ExerciseSection::GuidedSteps::Kind do
  kinds = ExerciseSection.all.select { |kind| kind.singleton_class.include?(described_class) }

  def fixtures(kind) = FakeService.const_get(kind.name.demodulize)

  def ingest(kind, section, mode:)
    ProblemSetIngest.call({ kind.key => section.deep_dup }, language: "ruby_rails", expected_keys: [ kind.key ],
      daily: DailyKinds::DEFAULT, pitched_at: { kind.key => "junior" }, support_modes: { kind.key => mode })
  end

  def refusal(kind, section, mode:)
    ingest(kind, section, mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    error.code
  end

  it "is extended by System Design at least" do
    expect(kinds).to include(ExerciseSection::SystemDesign)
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

      it "refuses malformed steps on a Guided section as parts_unusable" do
        malformed = guided.merge("parts" => [ {} ], "synthesis" => nil)

        expect(refusal(kind, malformed, mode: "guided")).to eq("#{kind.key}.parts_unusable")
      end

      it "refuses steps on an Independent section as parts_unexpected" do
        stepped = independent.merge(guided.slice("parts", "synthesis"))

        expect(refusal(kind, stepped, mode: "independent")).to eq("#{kind.key}.parts_unexpected")
      end

      it "stamps a stored section Guided exactly when it holds steps" do
        stored = [ ingest(kind, guided, mode: "guided"), ingest(kind, independent, mode: "independent") ]
          .map { |result| result.problem_set.fetch(kind.key) }

        expect(stored.map { |section| [ section["support_mode"], ExerciseSection::GuidedSteps.read(section).any? ] })
          .to eq([ [ "guided", true ], [ "independent", false ] ])
      end
    end
  end
end
