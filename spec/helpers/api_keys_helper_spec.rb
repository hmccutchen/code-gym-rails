require "rails_helper"

RSpec.describe ApiKeysHelper, type: :helper do
  let(:user) { User.new }

  before do
    owner = user
    helper.define_singleton_method(:current_user) { owner }
  end

  describe "#setup_regular_kinds" do
    it "uses the default pair for an empty stored preference" do
      expect(helper.setup_regular_kinds).to eq(DailyKinds::DEFAULT)
    end

    it "keeps the stored pair's order" do
      user.daily_section_kinds = %w[architecture code_review]

      expect(helper.setup_regular_kinds.map(&:key)).to eq(%w[architecture code_review])
    end
  end

  describe "#setup_optional_kind_groups" do
    [ [], %w[code_review plan_review], %w[plan_review ambiguity_hunt] ].each do |pair|
      it "keeps family and registry order for the regular pair #{pair.inspect}" do
        user.daily_section_kinds = pair
        daily = DailyKinds.for(user)
        optional = ExerciseSection.all & ExerciseSection.rotatable(daily: daily)

        expect(helper.setup_optional_kind_groups).to eq(ExerciseSection::Families.group(optional))
        expect(helper.setup_optional_kind_groups.flat_map(&:last) & daily).to be_empty
      end
    end
  end

  describe "#setup_weight_index" do
    let(:kind) { ExerciseSection.all.find { |section| section.key == "challenge" } }

    KindPreferences::MULTIPLIERS.each_with_index do |weight, index|
      it "shows stop #{index} for stored weight #{weight}" do
        user.section_kind_weights = { "challenge" => weight }

        expect(helper.setup_weight_index(kind)).to eq(index)
      end
    end

    [ nil, 0, -1, "2.0" ].each do |weight|
      it "shows the default stop for #{weight.inspect}" do
        user.section_kind_weights = weight.nil? ? {} : { "challenge" => weight }

        expect(helper.setup_weight_index(kind)).to eq(KindPreferences::MULTIPLIERS.index(KindPreferences::DEFAULT_MULTIPLIER))
      end
    end
  end

  describe "#setup_kind_excluded?" do
    it "reflects the stored exclusion independently of its weight" do
      user.excluded_section_kinds = [ "challenge" ]
      challenge = ExerciseSection.all.find { |kind| kind.key == "challenge" }
      architecture = ExerciseSection.all.find { |kind| kind.key == "architecture" }

      expect(helper.setup_kind_excluded?(challenge)).to be(true)
      expect(helper.setup_kind_excluded?(architecture)).to be(false)
    end
  end
end
