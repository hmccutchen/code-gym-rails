require "rails_helper"

RSpec.describe "Setup exercise recommendations", type: :request do
  let(:user) { create_user_with_key }

  def page_html = Nokogiri::HTML(response.body)

  def name(key) = I18n.t("sections.#{key}.name")

  [ nil, 2 ].each do |count|
    it "names the regular sections without promising every-set delivery at #{count || "Automatic"}" do
      user.update!(daily_section_count: count)
      login_as(user)

      get setup_path

      expect(page_html.at_css("#exercise-mix .mix-group > legend").text).to eq("Your regular sections")
    end
  end

  it "shows the regular preferences without turning historical extras into guaranteed exercises" do
    user.update!(daily_section_count: 3, daily_section_kinds: %w[code_review design_comparison challenge])
    login_as(user)

    get setup_path

    expect(page_html.css("#exercise-mix .mix-group").first.css("span[id^=mix-name-]").map(&:text))
      .to eq([ name("code_review"), name("design_comparison") ])
    expect(page_html.at_css("#weight-challenge")).to be_present
    expect(user.reload.daily_section_kinds).to eq(%w[code_review design_comparison challenge])
  end

  def optional_groups = page_html.css("#exercise-mix .mix-group").drop(1)

  def family_legends = optional_groups.map { |group| group.at_css("> legend").text }

  def grouped_kinds = optional_groups.map { |group| group.css(".mix-row").map { |row| row["data-kind"] } }

  it "gives a displaced regular kind its optional controls while keeping regular Pattern's difficulty editable" do
    user.update!(daily_section_kinds: %w[pattern design_comparison])
    login_as(user)
    get setup_path

    expect(page_html.at_css("#weight-code_review")).to be_present
    expect(page_html.at_css("#exclude-code_review")).to be_present
    expect(page_html.at_css("#weight-pattern, #exclude-pattern")).to be_nil
    expect(page_html.at_css(".mix-difficulty[data-kind='pattern'] input[type=radio]:not([disabled])")).to be_present
  end

  it "groups the optional kinds by capability family, in family order and registry order within each" do
    login_as(user)

    get setup_path

    optional = ExerciseSection.all & ExerciseSection.rotatable(daily: DailyKinds.for(user))
    families = ExerciseSection::Families.group(optional)
    expect(family_legends).to eq(families.map { |family, _| I18n.t("section_families.#{family}") })
    expect(grouped_kinds).to eq(families.map { |_, kinds| kinds.map(&:key) })
    expect(grouped_kinds.flatten).to match_array(optional.map(&:key))
  end

  it "never names a position in the day in a group legend" do
    login_as(user)

    get setup_path

    expect(family_legends.join).not_to match(/third|fourth|also eligible|other eligible/i)
  end

  it "offers a historical extra under its family alongside the other eligible kinds" do
    user.update!(daily_section_count: 3, daily_section_kinds: %w[code_review design_comparison architecture])
    login_as(user)

    get setup_path

    system_design = grouped_kinds[family_legends.index(I18n.t("section_families.system_design"))]
    expect(system_design).to include("architecture", "pattern")
    expect(grouped_kinds.flatten).to include("challenge", "security_review")
  end

  it "names other eligible kinds without a count warning" do
    login_as(user)

    get setup_path

    expect(family_legends).to include(I18n.t("section_families.system_design"))
    expect(page_html.css("#exercise-mix .card-note strong").map(&:text)).to include("How often (optional kinds)")
    expect(page_html.at_css("#exercise-mix .mix-unplaced-note")).to be_nil
  end
end
