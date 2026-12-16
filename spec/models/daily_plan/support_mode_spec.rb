require "rails_helper"

RSpec.describe DailyPlan::SupportMode do
  let(:system_design) { ExerciseSection::SystemDesign }
  let(:code_review) { ExerciseSection::CodeReview }
  let(:debugging) { ExerciseSection::Debugging }

  def plan_for(kinds, **attributes)
    DailyPlan::Result.new(daily_kinds: [], rotation: nil, reinforcement: [], due_checks: [], established: [], **DailyPlan::NO_FOURTH_TRACK,
      code_review_mode: :application_code, code_review_source: nil, code_review_files: :single, code_review_gotcha: nil,
      featured_concept: nil, scenario_flavor: nil, shared_concept: nil, waiting_checks: [], size: nil, selected_kinds: kinds, **attributes)
  end

  def resolved(plan, rung: "mid_level")
    plan.select_delivery_variant(language: "ruby_rails",
                                 kind_rungs: { "system_design" => rung, "code_review" => rung, "debugging" => rung,
                                               "pattern" => rung, "architecture" => rung }).support_modes
  end

  describe ".choose" do
    it "takes an Add request first, then a target, then the standing choice, then the rung's default" do
      choose = ->(**inputs) { described_class.choose(system_design, **{ requested: nil, targeted: false, standing: nil, rung: "senior" }.merge(inputs)) }

      expect(choose.call(requested: "guided", targeted: true, standing: "independent")).to eq("guided")
      expect(choose.call(targeted: true, standing: "guided", rung: "junior")).to eq("independent")
      expect(choose.call(standing: "guided")).to eq("guided")
      expect(choose.call(standing: "independent", rung: "junior")).to eq("independent")
      expect(choose.call(rung: "junior")).to eq("guided")
      %w[mid_level senior principal_engineer].each { |rung| expect(choose.call(rung: rung)).to eq("independent") }
      expect(choose.call(rung: nil)).to eq("independent")
    end

    it "switches the junior default to Independent once the last Guided sections in a row all passed" do
      passes = ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT
      choose = ->(**inputs) { described_class.choose(system_design, **{ requested: nil, targeted: false, standing: nil, rung: "junior" }.merge(inputs)) }

      expect(choose.call(guided_passes: passes - 1)).to eq("guided")
      expect(choose.call(guided_passes: passes)).to eq("independent")
      expect(choose.call(guided_passes: passes, standing: "guided")).to eq("guided")
      expect(choose.call(guided_passes: passes, requested: "guided")).to eq("guided")
    end
  end

  describe "a planned format that can't be guided" do
    let(:guidable) { ExerciseSection.all.select { |kind| kind.support_variants.any? } }

    it "can be guided by default, for every kind that offers support modes but Code Review, which stays dormant until slice D" do
      expect(guidable).to include(code_review)
      (guidable - [ code_review ]).each { |kind| expect(kind.guided_format?(plan: plan_for([ kind ]))).to be(true), kind.key }
      expect(code_review.guided_format?(plan: plan_for([ code_review ]))).to be(false)
    end

    it "makes the section Independent, over an Add request, the standing choice and the junior default" do
      allow(system_design).to receive(:guided_format?).and_return(false)

      expect(resolved(plan_for([ system_design ]), rung: "junior")).to eq("system_design" => "independent")
      expect(resolved(plan_for([ system_design ], requested_support_modes: { "system_design" => "guided" }), rung: "junior"))
        .to eq("system_design" => "independent")
      expect(resolved(plan_for([ system_design ], standing_support_modes: { "system_design" => "guided" }), rung: "junior"))
        .to eq("system_design" => "independent")
      expect(system_design).to have_received(:guided_format?).with(plan: an_instance_of(DailyPlan::Result)).at_least(:once)
    end
  end

  describe "the captured Guided passes" do
    it "reach the rung default through the plan" do
      passes = ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT
      plan = plan_for([ system_design ], guided_passes: { "system_design" => passes })

      expect(resolved(plan, rung: "junior")).to eq("system_design" => "independent")
      expect(resolved(plan_for([ system_design ], guided_passes: { "system_design" => passes - 1 }), rung: "junior")).to eq("system_design" => "guided")
    end
  end

  describe ".standing" do
    def settings(variants = {}, support_modes = nil)
      { "section_kind_variants" => variants, "section_kind_support_modes" => support_modes }.compact
    end

    it "reads only support variants from the stored standing choices" do
      stored = { "system_design" => "system_design_guided", "code_review" => "test_file", "debugging" => "nonsense" }

      expect(described_class.standing(settings(stored))).to eq("system_design" => "guided")
      expect(described_class.standing(nil)).to eq({})
      expect(described_class.standing({})).to eq({})
    end

    it "reads a standing Debugging support mode" do
      stored = { "debugging" => "debugging_independent", "system_design" => "debugging_guided" }

      expect(described_class.standing(settings(stored))).to eq("debugging" => "independent")
    end

    it "reads Code Review's support choice from its own column, since its variant slot holds the review type" do
      expect(code_review.support_choice_apart?).to be(true)
      expect(described_class.standing(settings({ "code_review" => "test_file" }, { "code_review" => "guided" })))
        .to eq("code_review" => "guided")
      expect(described_class.standing(settings({ "code_review" => "code_review_guided" }))).to eq({})
    end

    it "reads only an offered mode from the support column, and only for a kind whose choice lives there" do
      stored = { "code_review" => "nonsense", "system_design" => "guided", "pattern" => "independent" }

      expect(described_class.standing(settings({}, stored))).to eq({})
      expect(described_class.standing(settings({}, "guided"))).to eq({})
      expect(ExerciseSection.all.select(&:support_choice_apart?)).to eq([ code_review ])
    end
  end

  describe "through DailyPlan::Result#select_delivery_variant" do
    it "names a mode only for kinds that have support variants" do
      expect(resolved(plan_for([ system_design ]))).to eq("system_design" => "independent")
      expect(resolved(plan_for([ system_design ]), rung: "junior")).to eq("system_design" => "guided")
      expect(resolved(plan_for([ code_review ]))).to eq("code_review" => "independent")
      expect(resolved(plan_for([ ExerciseSection::Challenge ]))).to eq({})
    end

    it "keeps an Add request over a retention target on the same section" do
      plan = plan_for([ system_design ], requested_support_modes: { "system_design" => "guided" },
        assignments: { "system_design" => { concept: "state_ownership", bucket: "system_design", reason: "retention" } })

      expect(resolved(plan, rung: "senior")).to eq("system_design" => "guided")
    end

    it "makes a targeted section Independent at every rung, over the standing choice" do
      targets = [
        { assignments: { "system_design" => { concept: "state_ownership", bucket: "system_design", reason: "reinforcement" } } },
        { reinforcement: [ { concept: "state_ownership", bucket: "system_design", tier: "standard" } ] },
        { due_checks: [ Struct.new(:concept, :language).new("state_ownership", "system_design") ] },
        { finding_source: Struct.new(:section_key).new("system_design") }
      ]

      targets.each do |target|
        plan = plan_for([ system_design ], standing_support_modes: { "system_design" => "guided" }, **target)
        expect(resolved(plan, rung: "junior")).to eq("system_design" => "independent")
      end
    end

    it "makes a Debugging section that hosts a finding Independent, over a junior's Guided default and standing choice" do
      plan = plan_for([ ExerciseSection::Debugging ], standing_support_modes: { "debugging" => "guided" },
        finding_source: Struct.new(:section_key).new("debugging"))

      expect(resolved(plan, rung: "junior")).to eq("debugging" => "independent")
    end

    it "matches a track entry that names its kind to that kind alone" do
      entry = { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard", kind: "code_review" }
      plan = plan_for([ system_design, code_review ], reinforcement: [ entry ])

      expect(plan.targets?(code_review)).to be(true)
      expect(plan.targets?(system_design)).to be(false)
      expect(resolved(plan, rung: "junior")).to eq("system_design" => "guided", "code_review" => "independent")
    end

    it "reads a track entry with no kind as targeting the plan's one kind on that track" do
      plan = plan_for([ system_design ], reinforcement: [ { concept: "state_ownership", bucket: "system_design", tier: "standard" } ])

      expect(plan.targets?(system_design)).to be(true)
      expect(plan.targets?(ExerciseSection::PlanReview)).to be(false)
    end

    it "has an assigned objective exactly when it targets one of its kinds" do
      untargeted = plan_for([ system_design ])
      targeted = plan_for([ system_design ], due_checks: [ Struct.new(:concept, :language).new("state_ownership", "system_design") ])

      expect([ untargeted, targeted ].map(&:assigned_objective?)).to eq([ false, true ])
      expect([ untargeted, targeted ].map { |plan| plan.targets?(system_design) }).to eq([ false, true ])
    end

    it "follows the standing choice when nothing targets the section" do
      plan = plan_for([ system_design ], standing_support_modes: { "system_design" => "guided" })

      expect(resolved(plan, rung: "principal_engineer")).to eq("system_design" => "guided")
    end

    it "still resolves support modes when a Code Review type is already resolved" do
      plan = plan_for([ system_design ], variant_resolved: true)

      expect(resolved(plan, rung: "junior")).to eq("system_design" => "guided")
    end

    it "returns the same plan once its modes are resolved" do
      rungs = { "system_design" => "junior" }
      delivered = plan_for([ system_design ]).select_delivery_variant(language: "ruby_rails", kind_rungs: rungs)

      expect(delivered.select_delivery_variant(language: "ruby_rails", kind_rungs: rungs)).to equal(delivered)
    end
  end

  describe "for a Debugging section" do
    it "is Guided at junior until three passing Guided sections in a row, and Independent at every other rung" do
      passes = ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT

      expect(resolved(plan_for([ debugging ]), rung: "junior")).to eq("debugging" => "guided")
      expect(resolved(plan_for([ debugging ], guided_passes: { "debugging" => passes - 1 }), rung: "junior")).to eq("debugging" => "guided")
      expect(resolved(plan_for([ debugging ], guided_passes: { "debugging" => passes }), rung: "junior")).to eq("debugging" => "independent")
      %w[mid_level senior principal_engineer].each { |rung| expect(resolved(plan_for([ debugging ]), rung: rung)).to eq("debugging" => "independent") }
    end

    it "takes an Add request first, then a target, then the standing choice, then the default" do
      retention = { fourth_due_checks: [ Struct.new(:concept, :language).new(ConceptVocabulary::DEBUGGING_CONCEPTS.first, "debugging") ] }

      expect(resolved(plan_for([ debugging ], requested_support_modes: { "debugging" => "guided" }, **retention), rung: "senior"))
        .to eq("debugging" => "guided")
      expect(resolved(plan_for([ debugging ], standing_support_modes: { "debugging" => "guided" }, **retention), rung: "junior"))
        .to eq("debugging" => "independent")
      expect(resolved(plan_for([ debugging ], standing_support_modes: { "debugging" => "guided" }), rung: "senior"))
        .to eq("debugging" => "guided")
      expect(resolved(plan_for([ debugging ], standing_support_modes: { "debugging" => "independent" }), rung: "junior"))
        .to eq("debugging" => "independent")
    end
  end
  describe "for a Pattern or Architecture section" do
    let(:offered) { [ ExerciseSection::Pattern, ExerciseSection::Architecture ] }
    let(:passes) { ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT }

    it "plans Guided at junior and Independent at every other rung, each kind on its own" do
      expect(resolved(plan_for(offered), rung: "junior")).to eq("pattern" => "guided", "architecture" => "guided")
      %w[mid_level senior principal_engineer].each do |rung|
        expect(resolved(plan_for(offered), rung: rung)).to eq("pattern" => "independent", "architecture" => "independent")
      end
    end

    it "moves a junior to Independent once that kind's last Guided sections in a row all passed" do
      plan = plan_for(offered, guided_passes: { "pattern" => passes, "architecture" => passes - 1 })

      expect(resolved(plan, rung: "junior")).to eq("pattern" => "independent", "architecture" => "guided")
    end

    it "reads a stored standing choice for them, now that Setup offers one" do
      stored = { "pattern" => "pattern_guided", "architecture" => "architecture_independent", "system_design" => "system_design_guided" }

      expect(described_class.standing("section_kind_variants" => stored))
        .to eq("pattern" => "guided", "architecture" => "independent", "system_design" => "guided")
    end

    it "makes a targeted section Independent, and lets an Add request win over the target" do
      assigned = ->(key, concept) { { key => { concept: concept, bucket: "ruby_rails", reason: "reinforcement" } } }
      targeted = plan_for(offered, assignments: assigned.call("pattern", "strategy").merge(assigned.call("architecture", "build_vs_buy")))

      expect(resolved(targeted, rung: "junior")).to eq("pattern" => "independent", "architecture" => "independent")
      expect(resolved(plan_for(offered, assignments: assigned.call("pattern", "strategy"), requested_support_modes: { "pattern" => "guided" }),
                      rung: "senior")).to eq("pattern" => "guided", "architecture" => "independent")
    end
  end
end
