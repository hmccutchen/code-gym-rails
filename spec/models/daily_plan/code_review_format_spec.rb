require "rails_helper"

RSpec.describe DailyPlan::CodeReviewFormat do
  let(:code_review) { ExerciseSection::CodeReview }
  let(:challenge) { ExerciseSection::Challenge }
  let(:rolls) { [] }
  let(:automatic_calls) { [] }

  def format_for(stored: {}, language: "ruby_rails", **extra)
    context = { settings: { "section_kind_variants" => stored }, kind_rungs: { "code_review" => "senior" } }.merge(extra)
    described_class.new(context, language,
      choose: ->(variant) { variant.plan_fields(roll_mode: -> { :schema_review }, source_for: ->(_mode) { }) },
      roll_mode: -> { rolls << :test_file; :test_file },
      automatic: ->(mode) { automatic_calls << mode; { code_review_mode: mode, code_review_source: nil, code_review_files: :single } })
  end

  it "is the format of the one kind whose standing types are not support modes" do
    expect(ExerciseSection.all.select { |kind| (kind.standing_variants - kind.support_variants).any? }).to eq([ described_class::KIND ])
  end

  it "gives an automatic learner the one roll for every kind, and gives way to a planted Code Review finding" do
    format = format_for

    expect(format.mode).to eq(:test_file)
    expect(format.mode(finding_kind: "challenge")).to eq(:test_file)
    expect(format.mode(finding_kind: "code_review")).to eq(:application_code)
    expect(format.gives_way?("code_review")).to be(true)
    expect(format.gives_way?("challenge")).to be(false)
    expect(format.gives_way?(nil)).to be(false)
    automatic = { code_review_mode: :test_file, code_review_source: nil, code_review_files: :single, pr_review_target: nil,
      variant_resolved: false, requested_support_modes: {} }
    expect(format.for([ code_review ])).to eq(automatic)
    expect(format.for([ code_review ], finding_kind: "challenge")).to eq(automatic)
    expect(format.for([ challenge ], finding_kind: "code_review")).to eq(automatic)
    expect(format.for([ code_review ], finding_kind: "code_review")).to eq(described_class::UNSET.merge(code_review.finding_host_fields))
    expect([ rolls, automatic_calls ]).to eq([ [ :test_file ], [ :test_file ] ])
    expect(format.requested?).to be(false)
  end

  it "gives a type requested through Add only to its own kind" do
    format = format_for(stored: { "code_review" => "test_file" }, requested_kind: "code_review", requested_variant: "schema_review")

    expect(format.requested?).to be(true)
    expect(format.gives_way?("code_review")).to be(false)
    expect(format.for([ code_review ], finding_kind: "code_review")).to include(code_review_mode: :schema_review, variant_resolved: true)
    expect(format.for([ code_review ])).to include(code_review_mode: :schema_review, variant_resolved: true)
    expect(format.for([ challenge ])).to include(code_review_mode: :test_file, variant_resolved: false)
  end

  it "keeps the standing type on Code Review days unless a Code Review finding is planted" do
    format = format_for(stored: { "code_review" => "pr_review" })

    expect(format.mode).to eq(:pr_review)
    expect(format.for([ code_review ])).to include(code_review_mode: :pr_review, code_review_files: :multi, variant_resolved: true)
    expect(format.for([ code_review ], finding_kind: "challenge")).to include(code_review_mode: :pr_review)
    expect(format.for([ challenge ])).to include(code_review_mode: :test_file, pr_review_target: nil, variant_resolved: false)
    expect(format.for([ challenge ], finding_kind: "challenge")).to include(code_review_mode: :test_file)

    host = format.for([ code_review ], finding_kind: "code_review")
    expect(host).to eq(code_review_mode: :application_code, code_review_source: nil, code_review_files: :single,
      pr_review_target: nil, variant_resolved: true, requested_support_modes: {})
    expect(format.mode(finding_kind: "code_review")).to eq(:application_code)
    expect(code_review.finding_host?(DailyPlan::Result.new(daily_kinds: [], rotation: nil, reinforcement: [], due_checks: [],
      established: [], **DailyPlan::NO_FOURTH_TRACK, code_review_gotcha: nil, featured_concept: nil, scenario_flavor: nil,
      shared_concept: nil, waiting_checks: [], size: nil, **host), files: 1..1)).to be(true)
  end

  it "falls back to the automatic roll when the standing type does not fit the day" do
    expect(format_for(stored: { "code_review" => "pr_review" }, language: "javascript").for([ code_review ]))
      .to include(code_review_mode: :test_file, variant_resolved: false)
    expect(format_for(stored: { "code_review" => "bug_hunt" }).for([ code_review ])).to include(code_review_mode: :test_file)
  end

  describe "a variant requested for another kind" do
    let(:system_design) { ExerciseSection::SystemDesign }

    before do
      allow(system_design).to receive(:addition_variants).and_return(system_design.support_variants)
    end

    it "never asks that variant for a Code Review mode" do
      format = format_for(requested_kind: "system_design", requested_variant: "system_design_guided")

      expect(format.mode).to eq(:test_file)
      expect(format.requested?).to be(false)
    end

    it "merges its fields into the planned format instead of replacing it" do
      format = format_for(requested_kind: "system_design", requested_variant: "system_design_guided")

      expect(format.for([ system_design ])).to eq(code_review_mode: :test_file, code_review_source: nil, code_review_files: :single,
        pr_review_target: nil, variant_resolved: false, requested_support_modes: { "system_design" => "guided" })
      expect(format.for([ code_review ])).to include(requested_support_modes: {})
    end
  end
end
