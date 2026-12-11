require "rails_helper"

RSpec.describe RecallObjectives, type: :model do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }

  around { |example| Time.use_zone("UTC") { travel_to(Time.zone.local(2026, 12, 9, 14)) { example.run } } }

  def due_for(learner, concept, on: Date.current, bucket: "ruby_rails")
    learner.concept_masteries.create!(concept: concept, language: bucket, mastered_at: 7.days.ago,
      next_retention_check_on: on, retention_interval_days: 7)
  end

  def finding_practice(learner, date: Date.yesterday, status: "scheduled")
    response = finding_source_response(learner, date: date)
    response.update!(submitted_at: date.in_time_zone.noon)
    source = FindingSource.for(response, "code_review")
    attributes = source.to_h.slice(*FindingPractice::SOURCE_FIELDS)
    response.finding_practices.create!(**attributes, status: status, scheduled_at: (Time.current if status == "scheduled"))
  end

  it "projects only the validated criterion and stable source key for an accepted finding" do
    row = finding_practice(user)
    finding_practice(create_fake_provider_user(email: "another@example.com"))
    source = row.current_source
    expected = { concept: source.concept, bucket: source.bucket, purpose: "reinforcement",
      criterion: source.criterion, criterion_version: source.criterion_version, finding_key: source.finding_key }
    expect(described_class.for(user).map(&:to_h)).to eq([ expected ])
  end

  it "keeps the same objective identity across different reviewed answers with the same criterion" do
    first = finding_practice(user)
    second = finding_practice(user, date: 2.days.ago.to_date)
    objectives = described_class.for(user)
    expect(objectives.map(&:finding_key)).to contain_exactly(first.finding_key, second.finding_key)
    expect(first.finding_key).not_to eq(second.finding_key)
    expect(objectives.map(&:identity).uniq).to eq([
      [ "reinforcement", first.bucket, first.concept, first.criterion_version, first.criterion ]
    ])
  end

  it "withholds a contested source without removing the same criterion from separate work or displacing retention" do
    contested = finding_practice(user)
    other = finding_practice(user, date: 2.days.ago.to_date)
    due_for(user, "open_closed")
    contest_missed_claim(contested.source_response)
    objectives = described_class.for(user)
    expect(objectives.map { |objective| [ objective.purpose, objective.finding_key ] }).to contain_exactly(
      [ "reinforcement", other.finding_key ], [ "retention", nil ])
    expect(contested.reload.status).to eq("scheduled")
  end

  it "offers a due Debugging retention check as a recall objective, since Debugging's bucket is in the user's slice" do
    concept = ConceptVocabulary::DEBUGGING_CONCEPTS.first
    due_for(user, concept, bucket: ConceptBucket::DEBUGGING)

    expect(described_class.for(user).map(&:to_h)).to eq([
      { concept: concept, bucket: ConceptBucket::DEBUGGING, purpose: "retention", criterion: nil, criterion_version: nil, finding_key: nil }
    ])
  end

  it "does not treat deferred or dismissed findings as accepted practice" do
    finding_practice(user, status: "deferred")
    finding_practice(user, date: 2.days.ago.to_date, status: "dismissed")
    expect(described_class.for(user)).to be_empty
  end

  it "checks follow-ups for all scheduled findings in one query and withholds only the matching section" do
    eligible = finding_practice(user)
    other_section = finding_practice(user, date: 2.days.ago.to_date)
    withheld = finding_practice(user, date: 3.days.ago.to_date)
    other_section.source_response.review_follow_ups.create!(section: "challenge", role: :user, content: "Why?")
    withheld.source_response.review_follow_ups.create!(section: withheld.section_key, role: :user, content: "Why?")

    queries = []
    record = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('FROM "review_follow_ups"') }
    objectives = ActiveSupport::Notifications.subscribed(record, "sql.active_record") { described_class.for(user) }

    expect(objectives.map(&:finding_key)).to contain_exactly(eligible.finding_key, other_section.finding_key)
    expect(queries.size).to eq(1)
  end

  it "excludes findings from today's submission and invalidated sources" do
    finding_practice(user, date: Date.current)
    older = finding_practice(user)
    older.source_response.update_columns(ai_review: {})
    expect(described_class.for(user)).to be_empty
  end

  it "projects only the owner's due in-slice retention evidence without claiming a specific finding" do
    due_for(user, "open_closed")
    due_for(user, "memoization", on: Date.tomorrow)
    due_for(create_fake_provider_user(email: "other@example.com"), "memoization")
    due_for(user, "open_closed", bucket: "javascript")

    expect(described_class.for(user).map(&:to_h)).to eq([
      { concept: "open_closed", bucket: "ruby_rails", purpose: "retention",
        criterion: nil, criterion_version: nil, finding_key: nil }
    ])
  end

  it "does not create recall offers or practice requests on read" do
    due_for(user, "open_closed")
    expect { described_class.for(user) }.not_to change { [ DailyRecall.count, FindingPractice.count, user.concept_masteries.sole.reload.attributes ] }
  end
end
