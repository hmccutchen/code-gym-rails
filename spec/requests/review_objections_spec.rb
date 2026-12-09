require "rails_helper"

RSpec.describe "Objecting to a graded missed point", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:day) { finding_source_response(user) }
  let(:selector) { "#objections-#{day.id}-code_review" }
  let(:explanation) { "I addressed that in <code>my answer</code>." }

  before { login_as(user) }

  def document = Nokogiri::HTML(response.body)

  def submit(record = day, **fields)
    post "/responses/#{record.id}/review_objections",
      params: { section: "code_review", return_to: "today", body: explanation }.merge(fields)
  end

  it "offers the exact original claims, including repeated positions, and keeps the objection with the frozen review" do
    claim = "The <img> was missing."
    review = { "rating" => "solid", "missed" => "Rewritten for display.", "graded_prose" => { "missed" => [ "", claim, claim ] } }
    day.update!(ai_review: { "code_review" => review })
    frozen_answer = day.answers
    [ root_path, history_path ].each do |path|
      get path
      form = document.at_css("#{selector} form")
      expect(form).to be_present
      expect(form.css("label").map(&:text).map(&:squish)).to include("Point 2 #{claim}", "Point 3 #{claim}")
      expect(form.text).not_to include("Rewritten for display.")
      expect(form.text).to include("Your grade stays the same, and we set this point aside when planning new practice and recall.")
      expect(form.css("img")).to be_empty
      expect(form.ancestors("form")).to be_empty
    end
    tokens = document.css("#{selector} input[type=radio]").map { |input| input["value"] }
    expect(tokens.uniq.size).to eq(2)

    submit(claim_token: tokens.last)
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(root_path(anchor: selector.delete_prefix("#")))
    [ root_path, history_path ].each do |path|
      get path
      saved = document.at_css("#{selector} blockquote")
      expect(saved.text).to eq(claim)
      expect(saved.parent.text).to include("Point 3", explanation)
      expect(saved.parent.css("img, code")).to be_empty
    end
    expect(day.reload.answers).to eq(frozen_answer)
    expect(day.ai_review.fetch("code_review")).to eq(review)
  end

  it "preserves the explanation after a stale form, requires a fresh selection, and returns to the right History page" do
    oldest = finding_source_response(user, date: DailyResponse::HISTORY_PAGE_SIZE.days.ago.to_date)
    (1...DailyResponse::HISTORY_PAGE_SIZE).each { |n| finding_source_response(user, date: n.days.ago.to_date) }
    get history_path
    anchor = "objections-#{oldest.id}-code_review"
    stale = document.at_css("##{anchor} input[type=radio]")["value"]
    oldest.update!(ai_review: { "code_review" => { "rating" => "solid", "missed" => "A corrected claim" } })
    day
    submit(oldest, claim_token: stale, return_to: "history")
    expect(response).to have_http_status(:conflict)
    expect(document.at_css("textarea").text.strip).to eq(explanation)
    expect(document.css("input[type=radio][checked]")).to be_empty
    expect(document.at_css(".review-objection-form").text).to include("A corrected claim")
    fresh = document.at_css("input[type=radio]")["value"]
    submit(oldest, claim_token: fresh, return_to: "history")
    expect(response).to redirect_to(history_path(page: 2, anchor: anchor))
  end

  it "saves an overnight Today form and returns to the right historical review" do
    day
    get root_path
    token = document.at_css("#{selector} input[type=radio]")["value"]
    travel 1.day do
      finding_source_response(user)
      submit(claim_token: token)
      expect(response).to redirect_to(history_path(anchor: selector.delete_prefix("#")))
    end
  end

  it "offers a correction for invalid input and rejects another account's response" do
    day
    get history_path
    token = document.at_css("#{selector} input[type=radio]")["value"]
    submit(claim_token: token, body: " ")
    expect(response).to have_http_status(:unprocessable_content)
    expect(document.at_css("input[type=radio][checked]")["value"]).to eq(token)
    expect(document.text).to include("1,000 characters")
    submit(finding_source_response(create_fake_provider_user), claim_token: token)
    expect(response).to have_http_status(:not_found)
  end

  it "keeps the control off reviews with no original graded missed points" do
    day.update!(ai_review: { "code_review" => { "rating" => "solid", "missed" => [] } })
    get root_path
    expect(document.at_css(selector)).to be_nil
  end
end
