require "rails_helper"

RSpec.describe PracticeGeneration::Findings do
  include FindingSourceFixtures

  let(:owner) { User.create!(email: "finding-capture@example.com") }
  let(:today) { Date.current }

  def schedule(kind, offset)
    response = finding_source_response(owner, kind: kind, date: today - offset)
    source = FindingSource.for(response, kind)
    response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS),
      status: "scheduled", scheduled_at: offset.days.ago)
  end

  def history(practice, days_ago:, maintenance: false, acceptance: practice.acceptance_identity, effect: nil, section: practice.section_key, account: owner)
    marker = { "finding_key" => practice.finding_key }
    notes = maintenance ? { "finding_maintenance" => acceptance.merge(marker) } : { "finding_acceptance" => acceptance, "finding_target" => marker }
    exercise = account.daily_exercises.create!(date: today - days_ago, generated_at: Time.current, plan_notes: notes,
      section_order: [ practice.section_key ], problem_set: { practice.section_key => { "concept" => practice.concept } })
    return unless effect

    account.daily_responses.create!(date: exercise.date, submitted_at: Time.current, daily_exercise: exercise,
      ai_review: { section => { FindingReviewEvidence::EFFECT => effect } })
  end

  it "captures a scheduled finding without a follow-up section query, since nothing reads one" do
    practice = schedule("code_review", 3)
    sections = []
    collect = ->(*, payload) { sections << payload[:sql] if payload[:sql].match?(/SELECT DISTINCT .*FROM "review_follow_ups"/) }
    captured = ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { described_class.capture(owner, date: today) }
    expect(captured.fetch(:scheduled_findings).map(&:finding_key)).to eq([ practice.finding_key ])
    expect(sections).to eq([])
  end

  it "reads maintenance and retry history in a bounded number of queries for three exact scheduled acceptances" do
    first = schedule("challenge", 30)
    second = schedule("code_review", 29)
    third = schedule("plan_review", 28)
    history(first, days_ago: 20, maintenance: true)
    history(first, days_ago: 18, effect: "normal_retry")
    history(first, days_ago: 15, effect: "pending")
    history(second, days_ago: 17)
    history(second, days_ago: 14, maintenance: true)
    history(second, days_ago: 9, effect: "normal_retry", acceptance: second.acceptance_identity.merge("scheduled_at" => 1.year.ago.utc.iso8601(6)))
    history(third, days_ago: 32, effect: "normal_retry")
    history(third, days_ago: 13, effect: "normal_retry", section: "challenge")
    history(first, days_ago: 0, maintenance: true)
    other = User.create!(email: "other-capture@example.com")
    history(third, days_ago: 6, effect: "normal_retry", account: other)
    history(third, days_ago: 5, maintenance: true, account: other)

    sql = []
    record = ->(*, payload) { sql << payload[:sql] if payload[:sql].start_with?("SELECT") }
    captured = ActiveSupport::Notifications.subscribed(record, "sql.active_record") { described_class.capture(owner, date: today) }
    expect(captured.fetch(:scheduled_findings).map(&:finding_key)).to eq([ first, second, third ].map(&:finding_key))
    expect(captured.fetch(:served_finding_maintenance)).to eq([ second.finding_key ])
    expect(captured.fetch(:normal_retry_findings)).to eq([ first.finding_key ])
    aggregate_failures do
      expect(sql.count { |query| query.include?("plan_notes") }).to be <= 2
      expect(sql.count { |query| query.include?('FROM "users"') }).to eq(0)
    end
  end
end
