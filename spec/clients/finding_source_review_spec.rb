require "rails_helper"

RSpec.describe "A source-aware ordinary review" do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "source-route@example.test") }
  let(:response) { finding_source_response(user) }
  let(:exercise) { response.daily_exercise }
  let(:key) { "code_review" }
  let(:service) { AiService.allocate }
  let(:review) { response.ai_review.fetch(key) }

  def grade(requested, raw)
    allow(service).to receive(:call_and_read) do |_user, request, &parse|
      @requests << request
      parse.call({ text: raw.to_json })
    end
    service.review_grading_provider(finding_source: requested).grade.call(user, exercise, response, key, "ordinary context")
  end

  before do
    @requests = []
    allow(service).to receive(:provider_for).and_return(double(provider_key: "fake"))
    allow(service).to receive(:judges_review_prose?).and_return(false)
  end

  it "adds the citation request to the same sensitive grading call only when opted in" do
    ordinary = grade(false, review)
    explicit = grade(true, review)
    expect(ordinary).not_to have_key("finding_source")
    expect(explicit.fetch("finding_source")).to eq(review.fetch("finding_source"))
    expect(@requests.map(&:purpose)).to eq(%w[review_response review_response])
    expect(@requests[0].prompt).not_to include("finding_source")
    expect(@requests[1].prompt).to start_with(@requests[0].prompt)
    expect(@requests[1].prompt).to include("finding_source", "per_parent_association_query")
    expect(@requests[1]).to be_sensitive
  end

  it "keeps the original grade when the source evidence cannot be used" do
    malformed = review.merge("finding_source" => review.fetch("finding_source").merge("artifact_quote" => "hidden key only"))
    expect(grade(true, malformed)).to include("rating" => "developing", "finding_source" => nil)
  end
end
