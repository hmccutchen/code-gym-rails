require "rails_helper"

RSpec.describe "Revising a learner's difficulty rating", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:day) { finding_source_response(user) }

  before { login_as(user) }

  def revise(record = day, **fields)
    post "/responses/#{record.id}/section_rating_revisions",
      params: { section: "code_review", rating: "too_hard", expected_revision_id: "0", return_to: "today" }.merge(fields)
  end

  def form_on(path)
    get path
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).at_css("form[action='/responses/#{day.id}/section_rating_revisions']")
  end

  it "offers the same optional rating control on Today and History and shows both values after a correction" do
    day
    [ root_path, history_path ].each do |path|
      form = form_on(path)
      expect(form).to be_present
      expect(form.text).to include("This helps plan future practice. Your submitted rating and grade stay on record.")
      expect(form.at_css("select[name='rating'] option[selected]")["value"]).to eq("right_level")
      expect(form.at_css("input[name='expected_revision_id']")["value"]).to eq("0")
      expect(form.ancestors("form")).to be_empty
    end

    revise
    expect(response).to redirect_to(root_path(anchor: "rating-#{day.id}-code_review"))
    [ root_path, history_path ].each do |path|
      form = form_on(path)
      expect(form.at_css("select[name='rating'] option[selected]")["value"]).to eq("too_hard")
      expect(form.at_css("input[name='expected_revision_id']")["value"].to_i).to be_positive
      expect(response.body).to include("At submission: just right", "After review: too hard")
    end
  end

  it "locates the review again after another submission moves the last entry to the next History page" do
    oldest = finding_source_response(user, date: DailyResponse::HISTORY_PAGE_SIZE.days.ago.to_date)
    (1...DailyResponse::HISTORY_PAGE_SIZE).each { |n| finding_source_response(user, date: n.days.ago.to_date) }
    get history_path
    expect(Nokogiri::HTML(response.body).at_css("#rating-#{oldest.id}-code_review form")).to be_present

    day
    revise(oldest, return_to: "history", page: "1", rating: "too_easy")
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(history_path(page: 2, anchor: "rating-#{oldest.id}-code_review"))
    follow_redirect!
    expect(Nokogiri::HTML(response.body).at_css("#rating-#{oldest.id}-code_review option[selected]")["value"]).to eq("too_easy")

    revise(oldest, return_to: "history", page: "1")
    expect(response).to redirect_to(history_path(page: 2, anchor: "rating-#{oldest.id}-code_review"))
    follow_redirect!
    expect(response.body).to include(I18n.t("section_rating_revisions.actions.stale"))
    expect(Nokogiri::HTML(response.body).at_css("#rating-#{oldest.id}-code_review option[selected]")["value"]).to eq("too_easy")
  end

  it "returns an overnight Today edit to its own review when Today has moved on" do
    day
    expect(form_on(root_path)).to be_present
    travel 1.day do
      finding_source_response(user)
      revise(rating: "too_easy")
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(history_path(anchor: "rating-#{day.id}-code_review"))
      follow_redirect!
      expect(Nokogiri::HTML(response.body).at_css("#rating-#{day.id}-code_review option[selected]")["value"]).to eq("too_easy")

      revise
      expect(response).to redirect_to(history_path(anchor: "rating-#{day.id}-code_review"))
      follow_redirect!
      expect(response.body).to include(I18n.t("section_rating_revisions.actions.stale"))
      expect(Nokogiri::HTML(response.body).at_css("#rating-#{day.id}-code_review option[selected]")["value"]).to eq("too_easy")
    end
  end

  it "omits the control for unanswered, ungraded, unreviewed or originally unrated work" do
    original_review = day.ai_review
    original_answers = day.answers
    [ { answers: {} }, { ai_review: {} },
      { ai_review: original_review.deep_merge("code_review" => { "ungradable" => true }) },
      { section_ratings: {} } ].each do |attributes|
      day.update_columns({ answers: original_answers, ai_review: original_review, section_ratings: { "code_review" => "right_level" } }.merge(attributes))
      expect(form_on(history_path)).to be_nil
    end
  end

  it "rejects another learner's correction and malformed form values" do
    foreign = finding_source_response(create_fake_provider_user)
    revise(foreign)
    expect(response).to have_http_status(:not_found)
    revise(rating: { value: "too_easy" })
    expect(response).to redirect_to(root_path(anchor: "rating-#{day.id}-code_review"))
    expect(flash[:alert]).to be_present
    expect(form_on(root_path).at_css("input[name='expected_revision_id']")["value"]).to eq("0")
  end
end
