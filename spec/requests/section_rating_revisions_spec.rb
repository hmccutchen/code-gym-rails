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

  it "keeps a stale tab on the same History page and section with the latest correction" do
    revise(rating: "too_easy")
    revise(return_to: "history", page: "2")
    expect(response).to redirect_to(history_path(page: 2, anchor: "rating-#{day.id}-code_review"))
    expect(flash[:alert]).to include("changed")
    expect(form_on(history_path).at_css("option[selected]")["value"]).to eq("too_easy")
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
