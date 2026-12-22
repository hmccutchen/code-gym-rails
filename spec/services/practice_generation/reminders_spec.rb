require "rails_helper"

RSpec.describe PracticeGeneration::Reminders do
  include AuthHelpers

  let(:user) { create_fake_provider_user.tap { |account| account.update!(learner_notes_enabled: true) } }
  let(:service) { FakeService.new("fake-key") }
  let(:today) { Date.current }
  let(:prompts) { [] }
  let(:claim) { %w[R1 R3] }

  before do
    stub_env("LEARNER_NOTES" => "1")
    pin_code_review_mode(:application_code)
    recorded, claimed = prompts, claim
    allow_any_instance_of(FakeService).to receive(:generate_problem_set).and_wrap_original do |original, *args, **options, &reader|
      recorded << args.last
      original.call(*args, **options) do |reply|
        reply.each_value do |section|
          next unless section.is_a?(Hash)

          section.merge!("concept" => "n_plus_one", "reminders_used" => claimed.dup)
          section["question"] = "What does each round trip cost here?"
        end
        reader.call(reply)
      end
    end
  end

  def item(kind, term: nil, concept: "n_plus_one", label: "Said the PRIVATELABEL loop runs one query.", **attrs)
    LearnerItem.create!({ user: user, concept: concept, bucket: "ruby_rails", kind: kind, term: term, label: label, came_up_on: [ (today - 1).iso8601 ],
      evidence: [ { "date" => (today - 1).iso8601, "source" => "duck", "section" => "code_review" } ], expires_on: today + 10 }.merge(attrs))
  end

  def capture(**options) = PracticeGeneration.capture(user, date: today, **options)

  def generate(context) = service.generate_judged_exercise(user, language: "ruby_rails", schedule_context: context)

  def commit(context, judged)
    PracticeGeneration.commit_new(user, context: context, judged: judged, language: "ruby_rails", drafted_by: service)
  end

  describe ".capture" do
    it "freezes the open, unexpired reminders as plain values" do
      kept = item("term", term: "round trip")
      item("concept", expires_on: today - 1)
      item("misconception", status: "dismissed", closed_on: today)

      captured = capture.fetch(:reminders)

      expect(captured).to eq([ { id: kept.id, kind: "term", concept: "n_plus_one", bucket: "ruby_rails", term: "round trip", label: kept.label, expires_on: today + 10, paused: false } ])
      expect(captured.first.values + [ captured, captured.first ]).to all(be_frozen)
    end

    it "marks a reminder whose concept is resting in its own bucket" do
      %w[n_plus_one memoization caching].each { |concept| item("concept", concept: concept) }
      user.concept_masteries.create!(concept: "n_plus_one", language: "ruby_rails", tier: :paused, cooldown_remaining: 2)
      user.concept_masteries.create!(concept: "memoization", language: "javascript", tier: :paused, cooldown_remaining: 2)
      user.concept_masteries.create!(concept: "caching", language: "ruby_rails", tier: :reduced)

      expect(capture.fetch(:reminders).to_h { |saved| saved.values_at(:concept, :paused) })
        .to eq("n_plus_one" => true, "memoization" => false, "caching" => false)
    end

    it "reads which concepts are resting only when a reminder is open" do
      expect(PracticeGeneration).not_to receive(:paused_concepts)
      item("concept", status: "dismissed", closed_on: today)

      expect(capture.fetch(:reminders)).to eq([])
    end

    it "captures none with the setting or the switch off" do
      item("concept")
      user.update!(learner_notes_enabled: false)
      expect(capture.fetch(:reminders)).to eq([])

      user.update!(learner_notes_enabled: true)
      stub_env("LEARNER_NOTES" => nil)
      expect(capture.fetch(:reminders)).to eq([])
    end

    it "captures none for Add or a regeneration" do
      item("concept")
      exercise = user.daily_exercises.create!(date: today, generated_at: Time.current, problem_set: { "pattern" => { "question" => "Old" } })

      expect(capture(automatic: false)).not_to have_key(:reminders)
      expect(capture(replacing: exercise)).not_to have_key(:reminders)
    end
  end

  it "sends the same prompt with no reminders, with the setting off and for Add, and offers a regeneration none" do
    allow(WeightedRoll).to receive(:pick).and_wrap_original { |_original, weights, **| weights.keys.first }
    contexts = { none: capture }
    item("concept")
    user.update!(learner_notes_enabled: false)
    contexts[:off] = capture
    user.update!(learner_notes_enabled: true)
    contexts[:add] = capture(automatic: false)
    contexts[:offered] = capture

    sent = contexts.transform_values { |context| prompts.clear; generate(context); prompts.first }

    expect(sent.values_at(:off, :add)).to all(eq(sent[:none]))
    expect(sent[:none]).not_to match(/reminders_used|saved reminder/i)
    expect(sent[:offered]).to include("Saved reminders")

    exercise = user.daily_exercises.create!(date: today, generated_at: Time.current, problem_set: { "pattern" => { "question" => "Old" } })
    prompts.clear
    generate(capture(replacing: exercise))
    expect(prompts.first).not_to match(/reminders_used|saved reminder/i)
  end

  describe "committing the set" do
    let!(:misconception) { item("misconception") }
    let!(:term) { item("term", term: "round trip", label: "Asked what a PRIVATELABEL round trip is.") }
    let!(:unoffered) { item("concept", concept: "memoization") }

    it "closes the used reminders on the set's date, keeps the rest open and notes counts only" do
      context = capture
      outcome = commit(context, generate(context))

      expect(outcome.status).to eq(:saved)
      expect([ misconception, term ].map(&:reload)).to all(have_attributes(status: "used", used_on: today, closed_on: today))
      expect(unoffered.reload.status).to eq("open")
      expect(outcome.exercise.reload.plan_notes.fetch("reminders")).to eq("offered" => 3, "used" => { "misconception" => 1, "term" => 1 })
      expect(outcome.exercise.attributes.to_json).not_to match(/PRIVATELABEL|reminders_used/)
    end

    it "keeps an unclaimed set's reminders open" do
      claim.clear
      context = capture
      exercise = commit(context, generate(context)).exercise

      expect(user.learner_items.pluck(:status).uniq).to eq(%w[open])
      expect(exercise.plan_notes.fetch("reminders")).to eq("offered" => 3, "used" => {})
    end

    it "saves the set and leaves alone a reminder dismissed or deleted during the call" do
      context = capture
      judged = generate(context)
      LearnerItem.dismiss!(user, misconception.id)
      LearnerItem.remove!(user, term.id)

      outcome = commit(context, judged)

      expect(outcome.status).to eq(:saved)
      expect(misconception.reload).to have_attributes(status: "dismissed", used_on: nil)
      expect(outcome.exercise.plan_notes.fetch("reminders")).to eq("offered" => 3, "used" => {})
    end

    it "closes nothing for a superseded or a duplicate set" do
      context = capture
      judged = generate(context)
      user.update!(skill_level: "junior", section_kind_levels: { "pattern" => "junior" })
      expect(commit(context, judged).status).to eq(:superseded)
      expect(user.learner_items.pluck(:status).uniq).to eq(%w[open])

      user.daily_exercises.create!(date: today, generated_at: Time.current, problem_set: { "pattern" => { "question" => "Old" } })
      expect(commit(context, judged).status).to eq(:duplicate)
      expect(user.learner_items.pluck(:status).uniq).to eq(%w[open])
    end

    it "closes nothing when saving the set fails" do
      context = capture
      judged = generate(context)
      allow_any_instance_of(DailyExercise).to receive(:save!).and_raise(ActiveRecord::RecordNotUnique, "same date")

      expect { commit(context, judged) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect(user.learner_items.pluck(:status).uniq).to eq(%w[open])
    end

    it "logs no label" do
      lines = []
      %i[info warn error].each { |level| allow(Rails.logger).to receive(level) { |line = nil, &block| lines << (line || block&.call) } }
      GenerateDailyExercisesJob.perform_now(user_id: user.id)

      expect(user.daily_exercises.sole.plan_notes.dig("reminders", "used")).to eq("misconception" => 1, "term" => 1)
      expect(lines.join("\n")).to include("[difficulty_diagnostics]")
      expect(lines.join("\n")).not_to match(/PRIVATELABEL|reminders_used/)
    end
  end

  it "leaves a resting concept's reminder open and unread, and gives the plan none of what was captured" do
    resting = item("misconception")
    user.concept_masteries.create!(concept: "n_plus_one", language: "ruby_rails", tier: :paused, cooldown_remaining: 2)
    expect(DailyPlan).to receive(:for).and_wrap_original do |original, *args, **options|
      expect(options.fetch(:schedule_context).keys.grep(/remind|paused/)).to be_empty
      original.call(*args, **options)
    end
    context = capture
    exercise = commit(context, generate(context)).exercise

    expect(prompts).to all(satisfy { |prompt| prompt.exclude?("PRIVATELABEL") })
    expect(exercise.plan_notes).not_to have_key("reminders")
    expect(resting.reload.status).to eq("open")
  end

  it "omits the note when nothing was offered" do
    context = capture

    expect(commit(context, generate(context)).exercise.plan_notes).not_to have_key("reminders")
  end
end
