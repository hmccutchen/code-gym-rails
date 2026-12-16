require "rails_helper"

RSpec.describe "The settings columns Setup's exercise mix saves", type: :request do
  # Each column with a stored entry for a kind the page shows no control for, and whether keep_unrendered merges it back into a save.
  COLUMNS = {
    "section_kind_weights" => [ { "challenge" => 2.0 }, {}, true ],
    "excluded_section_kinds" => [ %w[challenge], [], true ],
    "section_kind_levels" => [ { "challenge" => "senior" }, {}, false ],
    "locked_section_kinds" => [ %w[challenge], [], false ],
    "section_kind_variants" => [ { "challenge" => "kept" }, {}, true ],
    "section_kind_support_modes" => [ { "challenge" => "guided" }, {}, true ]
  }.freeze

  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:user) { create_fake_provider_user }

  def mix_fields
    source = Rails.root.join("app/javascript/controllers/exercise_mix_controller.js").read
    source[/const MIX_FIELDS = \[(.*?)\]/m, 1].scan(/"(\w+)"/).flatten
  end

  it "names the same columns in MIX_FIELDS, ProfileUpdate's permitted fields, the captured settings and SectionKindSettings" do
    expect(mix_fields).to eq(COLUMNS.keys)
    expect(ProfileUpdate::PREFERENCE_KEYS.map(&:to_s)).to eq(COLUMNS.keys)
    expect(PracticeGeneration::SETTINGS).to include(*COLUMNS.keys)
    expect(SectionKindSettings::FIELDS.map(&:to_s)).to include(*COLUMNS.keys)
  end

  it "returns every column in the preference reply a stale page adopts" do
    login_as(user)
    patch profile_path, params: { user: { section_kind_weights: {}, section_kind_preferences_version: user.section_kind_preferences_version - 1 },
                                  layout: DailyKinds.for(user).map(&:key) }.to_json, headers: json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body.fetch("current").keys).to include(*COLUMNS.keys)
  end

  it "treats every column in keep_unrendered, keeping stored entries the page didn't render and passing levels and locks through" do
    stored = COLUMNS.to_h { |column, (entry, _, _)| [ column.to_sym, entry ] }
    settings = SectionKindSettings.new(stored: stored, daily_section_kinds: [], **stored)
    posted = COLUMNS.to_h { |column, (_, empty, _)| [ column.to_sym, empty ] }

    kept = settings.keep_unrendered(posted.deep_dup, [])

    COLUMNS.each do |column, (entry, empty, keeps)|
      expect(kept.fetch(column.to_sym)).to eq(keeps ? entry : empty), column
    end
  end
end
