require "rails_helper"

RSpec.describe "Exercise mix settings Setup does not render", type: :request do
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:user) { create_fake_provider_user }

  before { login_as(user) }

  def swap(place, kind)
    patch daily_kind_path(place), params: { kind: kind, section_kind_preferences_version: user.reload.section_kind_preferences_version }.to_json,
                                  headers: json
  end

  def save_mix(user_params, layout: DailyKinds.for(user.reload).map(&:key),
               frequency_kinds: ExerciseSection.rotatable(daily: DailyKinds.for(user)).map(&:key))
    patch profile_path, params: { user: user_params.merge(section_kind_preferences_version: user.reload.section_kind_preferences_version),
                                  layout: layout, frequency_kinds: frequency_kinds }.to_json, headers: json
  end

  def change_track
    post profile_track_preview_path, params: { user: { skill_level: "senior" } }.to_json, headers: json
    confirmation = response.parsed_body.fetch("track_change")
    patch profile_path, params: { user: { skill_level: "senior" }, track_change: confirmation }.to_json, headers: json
    expect(response).to have_http_status(:ok)
  end

  it "merges a save that carries only weights, exclusions or locks under the user-row lock" do
    user.update!(section_kind_levels: { "architecture" => "senior" })
    outside = User.connection.open_transactions
    merged_inside = []
    allow_any_instance_of(SectionKindSettings).to receive(:keep_unrendered).and_wrap_original do |original, *args|
      merged_inside << (User.connection.open_transactions > outside)
      original.call(*args)
    end

    { section_kind_weights: { "architecture" => 0.5 }, excluded_section_kinds: %w[security_review],
      locked_section_kinds: %w[architecture] }.each do |field, value|
      patch profile_path, params: { user: { field => value } }.to_json, headers: json

      expect(response).to have_http_status(:ok), field.to_s
    end
    expect(merged_inside).to eq([ true, true, true ])
  end

  it "saves singleton preferences, preserves them when the kind becomes regular, and clears them from the current form" do
    save_mix({ section_kind_weights: { "pattern" => 2.0 }, excluded_section_kinds: %w[pattern] })
    expect(response).to have_http_status(:ok)
    expect(KindPreferences.offered_to(user.reload)).not_to include(ExerciseSection::Pattern)
    swap(1, "pattern")
    expect(response).to have_http_status(:ok)
    expect(KindPreferences.offered_to(user.reload)).to include(ExerciseSection::Pattern)
    save_mix({ section_kind_weights: {}, excluded_section_kinds: [] }, frequency_kinds: ExerciseSection.keys)
    expect(response).to have_http_status(:ok)
    expect(user.reload).to have_attributes(section_kind_weights: { "pattern" => 2.0 }, excluded_section_kinds: %w[pattern])
    swap(1, "design_comparison")
    expect(response).to have_http_status(:ok)
    save_mix({ section_kind_weights: {}, excluded_section_kinds: [] })
    expect(response).to have_http_status(:ok)
    expect(user.reload).to have_attributes(section_kind_weights: {}, excluded_section_kinds: [])
  end

  it "preserves preferences missing from an old Setup tab even after its track reply refreshed the version" do
    user.update!(section_kind_weights: { "pattern" => 2.0 }, excluded_section_kinds: %w[pattern])
    change_track
    version = response.parsed_body.fetch("section_kind_preferences_version")
    patch profile_path, params: { user: { section_kind_weights: { "challenge" => 0.5 }, excluded_section_kinds: [],
                                         section_kind_levels: {}, locked_section_kinds: [], section_kind_preferences_version: version },
                                 layout: DailyKinds.for(user).map(&:key) }.to_json, headers: json
    expect(response).to have_http_status(:ok)
    expect(user.reload).to have_attributes(section_kind_weights: { "pattern" => 2.0, "challenge" => 0.5 }, excluded_section_kinds: %w[pattern])
  end

  it "renders weights for exactly the rotatable kinds and difficulty for exactly the pickable kinds" do
    [ [], %w[code_review plan_review], %w[architecture code_review] ].each do |pair|
      user.update!(daily_section_kinds: pair)
      daily = DailyKinds.for(user)

      get setup_path
      page = Nokogiri::HTML(response.body)

      expect(page.css(".mix-row[data-kind]").map { |row| row["data-kind"] })
        .to match_array(ExerciseSection.rotatable(daily: daily).map(&:key)), pair.inspect
      expect(page.css("fieldset.mix-difficulty[data-kind]").map { |box| box["data-kind"] })
        .to match_array(ExerciseSection.pickable(daily: daily).map(&:key)), pair.inspect
    end
  end

  it "shows the other fourths' rows, with their stored weight and Skip, while the pair holds a fourth" do
    user.update!(section_kind_weights: { "ambiguity_hunt" => 2.0 }, excluded_section_kinds: %w[pseudocode_to_code])
    swap(1, "plan_review")
    expect(response).to have_http_status(:ok)

    get setup_path
    page = Nokogiri::HTML(response.body)

    expect(page.css(".mix-row[data-kind]").map { |row| row["data-kind"] }).to include("ambiguity_hunt", "pseudocode_to_code")
    expect(page.at_css("#weight-ambiguity_hunt")["value"]).to eq(KindPreferences::MULTIPLIERS.index(2.0).to_s)
    expect(page.at_css("#exclude-pseudocode_to_code")["checked"]).not_to be_nil
  end

  { %w[code_review plan_review] => "ambiguity_hunt", %w[plan_review ambiguity_hunt] => "pseudocode_to_code" }.each do |pair, sibling|
    it "saves a weight and Skip for #{sibling} while the pair #{pair.join(' and ')} holds a fourth" do
      user.update!(daily_section_kinds: pair)

      save_mix({ section_kind_weights: { sibling => 2.0 }, excluded_section_kinds: [ sibling ] })

      expect(response).to have_http_status(:ok)
      expect(user.reload).to have_attributes(section_kind_weights: { sibling => 2.0 }, excluded_section_kinds: [ sibling ])
    end
  end

  it "refuses a mix save from a page rendered for an old pair even after a track reply gave it the current version" do
    user.update!(section_kind_weights: { "ambiguity_hunt" => 2.0 })
    user.update!(daily_section_kinds: %w[code_review plan_review])
    rendered = DailyKinds.for(user.reload).map(&:key)
    swap(1, "design_comparison")
    change_track
    version = JSON.parse(response.body).fetch("section_kind_preferences_version")

    patch profile_path, params: { user: { section_kind_weights: {}, excluded_section_kinds: [], section_kind_levels: {},
                                          locked_section_kinds: [], section_kind_preferences_version: version },
                                  layout: rendered }.to_json, headers: json

    expect(response).to have_http_status(:conflict)
    expect(JSON.parse(response.body)).to include("layout_changed" => true)
    expect(user.reload.section_kind_weights).to eq("ambiguity_hunt" => 2.0)
  end

  it "syncs only the exclusions Setup shows, so a daily kind's dormant exclusion never disables its difficulty controls" do
    user.update!(excluded_section_kinds: %w[challenge])
    swap(1, "challenge")
    stale = user.reload.section_kind_preferences_version - 1

    patch profile_path, params: { user: { section_kind_weights: {}, section_kind_preferences_version: stale },
                                  layout: DailyKinds.for(user).map(&:key) }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(JSON.parse(response.body)).to include("layout_changed" => false)
    expect(JSON.parse(response.body).dig("current", "excluded_section_kinds")).to eq([])

    change_track
    expect(JSON.parse(response.body).dig("preferences", "excluded_section_kinds")).to eq([])
    expect(user.reload.excluded_section_kinds).to eq(%w[challenge])
  end

  it "tells a stale page whether it was rendered for another pair, so it reloads instead of saving with missing controls" do
    rendered = DailyKinds.for(user).map(&:key)
    stale = user.section_kind_preferences_version
    swap(1, "challenge")

    patch profile_path, params: { user: { section_kind_weights: {}, section_kind_preferences_version: stale },
                                  layout: rendered }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(JSON.parse(response.body)).to include("layout_changed" => true, "daily_kinds" => %w[code_review challenge])

    patch profile_path, params: { user: { section_kind_weights: {}, section_kind_preferences_version: stale },
                                  layout: %w[code_review challenge] }.to_json, headers: json
    expect(JSON.parse(response.body)).to include("layout_changed" => false)
  end

  it "saves a standing Code Review type, keeps it through other saves, and returns it to a stale page" do
    save_mix({ section_kind_variants: { "code_review" => "schema_review" } })
    expect(response).to have_http_status(:ok)
    expect(user.reload.section_kind_variants).to eq("code_review" => "schema_review")

    patch profile_path, params: { user: { section_kind_weights: { "pattern" => 2.0 } } }.to_json, headers: json
    expect(response).to have_http_status(:ok)
    expect(user.reload.section_kind_variants).to eq("code_review" => "schema_review")

    patch profile_path, params: { user: { section_kind_weights: {}, section_kind_preferences_version: user.section_kind_preferences_version - 1 },
                                  layout: DailyKinds.for(user).map(&:key) }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body.dig("current", "section_kind_variants")).to eq("code_review" => "schema_review")

    save_mix({ section_kind_variants: {} })
    expect(response).to have_http_status(:ok)
    expect(user.reload.section_kind_variants).to eq({})
  end

  it "accepts a Guided mode for Code Review apart from its type while Setup shows no control, and refuses a mode for another kind or a malformed value" do
    save_mix({ section_kind_variants: { "code_review" => "test_file" }, section_kind_support_modes: { "code_review" => "guided" } })
    expect(response).to have_http_status(:ok)
    expect(user.reload).to have_attributes(section_kind_variants: { "code_review" => "test_file" },
                                           section_kind_support_modes: { "code_review" => "guided" })

    patch profile_path, params: { user: { section_kind_weights: { "pattern" => 2.0 } } }.to_json, headers: json
    expect(user.reload.section_kind_support_modes).to eq("code_review" => "guided")

    [ { "code_review" => "code_review_guided" }, { "pattern" => "guided" }, [ "guided" ] ].each do |modes|
      save_mix({ section_kind_support_modes: modes })
      expect(response).to have_http_status(:unprocessable_content), modes.inspect
    end
    expect(user.reload.section_kind_support_modes).to eq("code_review" => "guided")

    save_mix({ section_kind_support_modes: {} })
    expect(user.reload.section_kind_support_modes).to eq({})
  end

  it "refuses a Code Review type Setup does not offer, or one that is not an object" do
    [ { "code_review" => "bug_hunt" }, { "pattern" => "test_file" }, { "code_review" => "retired" } ].each do |variants|
      save_mix({ section_kind_variants: variants })
      expect(response).to have_http_status(:unprocessable_content), variants.inspect
    end
    save_mix({ section_kind_variants: [ "test_file" ] })
    expect(response).to have_http_status(:unprocessable_content)
    expect(user.reload.section_kind_variants).to eq({})
  end

  it "renders the Code Review type choice with Automatic first and the stored type selected" do
    user.update!(section_kind_variants: { "code_review" => "multi_file" })

    get setup_path
    select = Nokogiri::HTML(response.body).at_css("select[data-exercise-mix-target='variant'][data-kind='code_review']")

    expect(select.css("option").map { |option| option["value"] })
      .to eq([ "", *ExerciseSection::CodeReview.standing_variants.map(&:key) ])
    expect(select.at_css("option[selected]")["value"]).to eq("multi_file")
  end

  it "saves a standing Debugging support mode and renders the choice with Automatic first" do
    save_mix({ section_kind_variants: { "debugging" => "debugging_independent" } })
    expect(response).to have_http_status(:ok)
    expect(user.reload.section_kind_variants).to eq("debugging" => "debugging_independent")

    get setup_path
    page = Nokogiri::HTML(response.body)
    select = page.at_css("select[data-exercise-mix-target='variant'][data-kind='debugging']")
    expect(select.css("option").map { |option| option["value"] }).to eq([ "", "debugging_guided", "debugging_independent" ])
    expect(select.at_css("option[selected]")["value"]).to eq("debugging_independent")
    expect(page.at_css("#variant-note-debugging").text).to include("#{ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT} passing guided cases")
  end

  it "saves a standing Pattern or Architecture support mode and renders each choice with Automatic first and its note" do
    save_mix({ section_kind_variants: { "pattern" => "pattern_guided", "architecture" => "architecture_independent" } })
    expect(response).to have_http_status(:ok)
    expect(user.reload.section_kind_variants).to eq("pattern" => "pattern_guided", "architecture" => "architecture_independent")

    get setup_path
    page = Nokogiri::HTML(response.body)
    { "pattern" => "pattern_guided", "architecture" => "architecture_independent" }.each do |key, stored|
      select = page.at_css("select[data-exercise-mix-target='variant'][data-kind='#{key}']")
      expect(select.css("option").map { |option| option["value"] }).to eq([ "", "#{key}_guided", "#{key}_independent" ])
      expect(select.at_css("option[selected]")["value"]).to eq(stored)
      expect(page.at_css("#variant-note-#{key}").text).to include("After #{ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT} passing")
    end
  end
end
