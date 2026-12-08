require "rails_helper"

RSpec.describe "Finding practice on learner pages", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  before { login_as(user) }

  def stored_finding(date, status: "scheduled")
    day = finding_source_response(user, date: date)
    source = FindingSource.for(day, "code_review")
    day.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: status,
      scheduled_at: (Time.current if status == "scheduled"))
  end

  it "offers the same grounded choice on submitted Today and History without saving it" do
    day = finding_source_response(user)
    [ root_path, history_path ].each do |path|
      expect { get path }.not_to change(FindingPractice, :count)
      card = Nokogiri::HTML(response.body).at_css(".finding-choice")
      expect(card.text).to include(FindingSource.for(day, "code_review").finding_text, "Practice next session", "Not now")
      expect(card.text).not_to include("Practice now")
    end
  end

  it "omits a recommendation when the review cannot ground the finding" do
    day = finding_source_response(user)
    day.update_columns(ai_review: { "code_review" => { "rating" => "solid", "correct" => [ "Good work" ] } })
    get history_path
    expect(Nokogiri::HTML(response.body).css(".finding-choice")).to be_empty
  end

  it "shows explicit replacement choices at capacity without selecting one" do
    resting = (1..FindingPractice::SCHEDULE_LIMIT).map { |offset| stored_finding(offset.days.ago.to_date) }
    day = finding_source_response(user)
    get history_path
    card = Nokogiri::HTML(response.body).at_css("#response-#{day.id} .finding-choice")
    expect(card.css('input[name="replace_id"]').map { |input| input["value"].to_i }).to match_array(resting.map(&:id))
    expect(card.css("button").map(&:text)).not_to include("Practice next session")
  end

  it "shows the specific supported improvement and both linked attempts on Progress" do
    source = finding_source_response(user, date: Date.yesterday)
    later = finding_source_response(user)
    evidence = FindingReviewEvidence::Evidence.new(outcome: "addressed", assistance: "simplified", source_response_id: source.id,
      source_date: source.date, response_id: later.id, work_date: later.date, section_key: "code_review",
      finding_text: "You missed the query per order.", artifact_quote: "order.customer", answer_quote: "Each order loads its customer.",
      effect: "normal_retry")
    allow(FindingReviewEvidence).to receive(:recent_for).with(user).and_return([ evidence ])
    get progress_path
    result = Nokogiri::HTML(response.body).at_css(".finding-result")
    expect(result.text).to include(evidence.finding_text, evidence.answer_quote, evidence.artifact_quote, "simplified exercise", "normal difficulty")
    expect(result.css("a").map { |link| link["href"] }).to contain_exactly(history_path(review: source.id), history_path(review: later.id))
    expect(result.text).not_to include("completed the practice", "mastered", "independently")
  end

  it "opens the original submitted review on its current History page" do
    row = stored_finding(12.days.ago.to_date)
    DailyResponse::HISTORY_PAGE_SIZE.times { |i| finding_source_response(user, date: i.days.ago.to_date) }
    get history_path, params: { review: row.source_response_id }
    expect(response).to redirect_to(history_path(page: 2, anchor: "review-#{row.source_response_id}"))
    follow_redirect!
    expect(Nokogiri::HTML(response.body).at_css("details.review #review-#{row.source_response_id}")).to be_present
    other = finding_source_response(create_fake_provider_user)
    get history_path, params: { review: other.id }
    expect(response).to have_http_status(:not_found)
  end

  it "restores a deferred finding through Progress and leaves it quiet in History" do
    stored_finding(Date.yesterday, status: "deferred")
    get progress_path
    expect(Nokogiri::HTML(response.body).at_css(".finding-choice").text).to include("Deferred", "Restore to schedule")
    get history_path
    saved = Nokogiri::HTML(response.body).at_css("details.finding-saved")
    expect(saved["open"]).to be_nil
    expect(saved.at_css(".finding-choice").text).to include("Restore to schedule")
  end
end
