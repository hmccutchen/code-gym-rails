require "rails_helper"

RSpec.describe "Objections to original review claims", type: :model do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "review-objection@example.com") }
  let(:response) { finding_source_response(user) }
  let(:section) { "code_review" }

  def claims
    ReviewObjection.claims_for(response, section)
  end

  def review!(attributes)
    response.update_columns(ai_review: { section => attributes })
  end

  def record(token, body = "The association is preloaded.", owner: user, key: section)
    ReviewObjection.record(user: owner, response_id: response.id, section: key, claim_token: token, body: body)
  end

  it "preserves the raw positions, full original wording and grader's rating after a prose merge" do
    original = [ "  First claim.  ", "", "First claim.", "First claim." ]
    review!("rating" => "strong", "missed" => [ "Merged claim." ], "graded_prose" => { "missed" => original })
    options = claims
    expect(options.map(&:index)).to eq([ 0, 2, 3 ])
    expect(options.map(&:text)).to eq(original.values_at(0, 2, 3))
    expect(options.map(&:rating).uniq).to eq([ "strong" ])
    expect(options.map(&:token).uniq.size).to eq(3)
    expect(record(options.first.token)).to eq(:saved)
    expect(response.review_objections.sole).to have_attributes(missed_index: 0, graded_claim: original.first, graded_rating: "strong", section_key: section)
  end

  it "reads a historical scalar miss without requiring a self-rating or finding-specific evidence" do
    response.update_columns(section_ratings: {})
    review!("rating" => "solid", "missed" => "Third query is redundant.")
    expect(claims.sole).to have_attributes(index: 0, text: "Third query is redundant.", rating: "solid")
    expect(record(claims.sole.token)).to eq(:saved)
  end

  it "abstains on unreadable or incomplete original prose without substituting the displayed rewrite" do
    [ nil, "text", {}, { "missed" => [ "claim", nil ] }, { "missed" => "claim", "rating" => "beginner" } ].each do |audit|
      review!("rating" => "solid", "missed" => "Displayed claim", "graded_prose" => audit)
      expect(claims).to be_empty
    end
    review!("rating" => "solid", "missed" => [ 2, "valid on its own" ])
    expect(claims).to be_empty
  end

  it "requires the learner's answered, submitted, graded section of their own exercise" do
    token = claims.first.token
    expect(record(token, owner: User.create!(email: "other-objection@example.com"))).to eq(:not_found)
    expect(record(token, key: "challenge")).to eq(:stale)
    original = response.attributes
    [
      { submitted_at: nil }, { answers: { section => " " } },
      { ai_review: { section => { "rating" => "unknown", "missed" => "a claim" } } },
      { ai_review: { section => { "rating" => "solid", "missed" => "a claim", "ungradable" => true } } }
    ].each do |changed|
      response.update_columns(changed)
      expect(claims).to be_empty
      expect(record(token)).to eq(:stale)
      response.update_columns(original.slice(*changed.keys.map(&:to_s)))
    end
    response.daily_exercise.update_column(:user_id, User.create!(email: "exercise-objection@example.com").id)
    expect(claims).to be_empty
    expect(record(token)).to eq(:stale)
    expect(ReviewObjection.count).to eq(0)
  end

  it "binds a displayed choice to its response, section, position, original text and grade" do
    review!("rating" => "developing", "missed" => [ "First claim", "Second claim" ])
    token = claims.first.token
    other = finding_source_response(user, date: Date.yesterday)
    other.update_columns(ai_review: response.ai_review)
    expect(record(ReviewObjection.claims_for(other, section).first.token)).to eq(:stale)
    review!("rating" => "solid", "missed" => [ "First claim", "Second claim" ])
    expect(record(token)).to eq(:stale)
    review!("rating" => "developing", "missed" => [ "Second claim", "First claim" ])
    expect(record(token)).to eq(:stale)
    expect(ReviewObjection.count).to eq(0)
  end

  it "deduplicates the same normalized explanation and retains distinct explanations without editing the submission" do
    token = claims.last.token
    before = response.attributes
    expect(record(token, "  Re\u0301sume\u0301\u200B ")).to eq(:saved)
    expect(record(token, "Additional context")).to eq(:saved)
    expect(record(token, "Résumé")).to eq(:unchanged)
    expect(response.review_objections.order(:id).pluck(:body)).to eq([ "Résumé", "Additional context" ])
    expect(response.reload.attributes).to eq(before)
  end

  it "rejects invalid, empty or oversized explanations and accepts exactly 1,000 characters" do
    token = claims.first.token
    [ nil, {}, [ "x" ], " \u200B ", "é" * 1001 ].each do |body|
      expect(record(token, body)).to eq(:invalid)
    end
    expect(record(token, "é" * 1000)).to eq(:saved)
    expect(response.review_objections.count).to eq(1)
  end
end
