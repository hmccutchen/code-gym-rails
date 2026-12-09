require "rails_helper"

RSpec.describe "Section rating revisions", type: :model do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "rating-revision@example.com") }
  let(:day) { finding_source_response(user) }
  let(:section) { "code_review" }

  def revise(value, token = 0, owner: user, key: section)
    SectionRatingRevision.revise(user: owner, response_id: day.id, section: key, rating: value, expected_revision_id: token)
  end

  it "preserves submitted evidence while appending corrections, including a return to the original rating" do
    original = day.attributes
    expect(revise("too_hard", "0")).to eq(:saved)
    first = day.latest_rating_revision_for(section)
    expect(first.rating).to eq("too_hard")
    expect(day.planned_self_rating_for(section)).to eq("too_hard")
    expect(day.self_rating_for(section)).to eq("right_level")
    travel_to(first.created_at - 1.minute) do
      expect(revise("right_level", first.id.to_s)).to eq(:saved)
    end
    expect(day.reload.attributes).to eq(original)
    expect(day.planned_self_rating_for(section)).to eq("right_level")
    expect(SectionRatingRevision.order(:created_at, :id).pluck(:rating)).to eq(%w[too_hard right_level])
  end

  it "ignores duplicate saves and rejects a stale edit even when the value has returned to its starting point" do
    expect(revise("right_level")).to eq(:unchanged)
    expect(revise("too_hard")).to eq(:saved)
    expect(revise("too_hard")).to eq(:unchanged)
    expect(revise("too_easy")).to eq(:stale)
    expect(revise("right_level", day.latest_rating_revision_for(section).id)).to eq(:saved)
    expect(revise("too_easy", "0")).to eq(:stale)
    expect(SectionRatingRevision.count).to eq(2)
  end

  it "requires an owned submission, original rating, answered section and usable individual review" do
    original = day.attributes
    expect(revise("too_hard", owner: User.create!(email: "other-rating@example.com"))).to eq(:not_found)
    expect(revise("demanding")).to eq(:invalid)
    expect(revise("too_easy", nil)).to eq(:invalid)
    expect(revise("too_easy", key: "fake")).to eq(:invalid)
    [
      { submitted_at: nil }, { section_ratings: [] }, { section_ratings: { section => "legacy" } },
      { answers: { section => " " } }, { ai_review: { "pattern" => { "rating" => "strong" } } },
      { ai_review: { section => { "rating" => "uncertain" } } },
      { ai_review: { section => { "rating" => "strong", "ungradable" => true } } }
    ].each do |changed|
      day.update_columns(changed)
      expect(revise("too_hard")).to eq(:invalid)
      day.update_columns(original.slice(*changed.keys.map(&:to_s)))
    end
    expect(SectionRatingRevision.count).to eq(0)
  end

  it "accepts a previously graded section without reinterpreting historical feedback" do
    day.update_columns(ai_review: { section => { "rating" => "solid" } })
    expect(revise("too_easy")).to eq(:saved)
    expect(day.reload.ai_review).to eq(section => { "rating" => "solid" })
  end

  it "preloads only the latest row per response and section and falls back to the original rating" do
    other_day = finding_source_response(user, date: Date.yesterday)
    expect(other_day.planned_self_rating_for(section)).to eq("right_level")
    expect(revise("too_easy")).to eq(:saved)
    expect(revise("too_hard", day.latest_rating_revision_for(section).id)).to eq(:saved)
    SectionRatingRevision.create!(daily_response: other_day, section_key: section, rating: "too_easy")
    preloaded = user.daily_responses.preload(:latest_section_rating_revisions).order(:date).to_a
    expect(preloaded.map { |response| response.latest_section_rating_revisions.size }).to eq([ 1, 1 ])
    expect(preloaded.map { |response| response.planned_self_rating_for(section) }).to eq(%w[too_easy too_hard])
  end
end
