require "rails_helper"

RSpec.describe ProgressStandingEvidence do
  let(:user) { User.create!(email: "standing-source@example.com", language: "ruby_rails") }

  def reviewed(date, rung: "junior", rating: "solid", owner: user, aids: {})
    exercise = owner.daily_exercises.create!(date: date, generated_at: Time.current,
      problem_set: { "code_review" => { "question" => "Explain the query cost", "pitched_at" => rung, "support_mode" => "independent" } })
    owner.daily_responses.create!(date: date, daily_exercise: exercise, submitted_at: Time.current,
      answers: { "code_review" => "Load the records before entering the loop." },
      concept_tags: { "code_review" => "n_plus_one" }, section_ratings: { "code_review" => "right_level" },
      section_aids: aids, ai_review: { "code_review" => { "rating" => rating, "missed" => [ "Reframed feedback" ],
        "graded_prose" => { "missed" => [ "Original query claim" ] } } })
  end

  def projection(owner = user)
    described_class.for(owner, ledger: RungLedger.for(owner), identities: [ [ "n_plus_one", "ruby_rails" ] ])
  end

  it "hydrates original claims and recorded assistance omitted by the ledger query" do
    response = reviewed(Date.current, aids: { "recorded" => true, "sections" => { "code_review" => { "hint" => true } } })
    response.review_objections.create!(section_key: "code_review", missed_index: 0, graded_rating: "solid",
      graded_claim: "Original query claim", body: "My answer describes this query.")
    before = response.attributes
    ledger = RungLedger.for(user)
    expect(ledger.held("n_plus_one", "ruby_rails")).to eq("junior")
    entry = projection.entries_for("n_plus_one", "ruby_rails").sole
    expect(entry).to have_attributes(response_id: response.id, section_key: "code_review", date: Date.current,
      rung: "junior", support_mode: "independent", contested: true)
    expect(entry.aids).to have_attributes(recorded: true, hint: true)
    expect(response.reload.attributes).to eq(before)
  end

  it "retains actual higher failures rather than inventing a synthetic developing source" do
    lower = reviewed(Date.current - 2)
    higher = reviewed(Date.current, rung: "senior", rating: "developing")
    entries = projection.entries_for("n_plus_one", "ruby_rails")
    expect(entries.map(&:response_id)).to eq([ lower.id, higher.id ])
    expect(entries.map(&:rung)).to eq(%w[junior senior])
    expect(entries.map { |entry| entry.aids.recorded }).to eq([ false, false ])
    expect(RungLedger.for(user).developing_toward("n_plus_one", "ruby_rails")).to eq("mid_level")
  end

  it "uses newer deciding evidence without adjudicating an earlier objection" do
    old = reviewed(Date.current - 2)
    objection = old.review_objections.create!(section_key: "code_review", missed_index: 0, graded_rating: "solid",
      graded_claim: "Original query claim", body: "The answer includes this.")
    newer = reviewed(Date.current)
    expect(projection.entries_for("n_plus_one", "ruby_rails").sole).to have_attributes(response_id: newer.id, contested: false)
    expect(objection.reload.graded_claim).to eq("Original query claim")
  end

  it "ignores objections that no longer match the original section, grade or claim" do
    response = reviewed(Date.current)
    [ [ "pattern", "solid", "Original query claim" ], [ "code_review", "developing", "Original query claim" ],
      [ "code_review", "solid", "Different claim" ] ].each do |section, rating, claim|
      response.review_objections.create!(section_key: section, missed_index: 0, graded_rating: rating,
        graded_claim: claim, body: "This assessment is disputed.")
    end
    expect(projection.entries_for("n_plus_one", "ruby_rails").sole.contested).to be(false)
  end

  it "batch-loads only selected responses and preloads qualification associations" do
    4.times { |days| reviewed(Date.current - days - 1) }
    newest = reviewed(Date.current)
    captured = nil
    allow(described_class).to receive(:new).and_wrap_original do |original, sources, responses|
      captured = responses
      original.call(sources, responses)
    end
    ledger = RungLedger.for(user)
    queries = []
    listener = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].start_with?("SELECT") }
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record") do
      projection = described_class.for(user, ledger: ledger, identities: [ [ "n_plus_one", "ruby_rails" ] ])
      projection.entries_for("n_plus_one", "ruby_rails").each(&:contested)
    end
    expect(captured.keys).to eq([ newest.id ])
    expect(captured.values.sole.ai_review.fetch("code_review")).to have_key("graded_prose")
    expect(captured.values.sole.association(:review_objections)).to be_loaded
    expect(captured.values.sole.association(:daily_exercise)).to be_loaded
    expect(queries.size).to eq(3)
  end

  it "does not hydrate sources outside the owner's association or the requested identities" do
    foreign = User.create!(email: "other-standing@example.com", language: "ruby_rails")
    response = reviewed(Date.current, owner: foreign)
    ledger = RungLedger.for(foreign)
    expect(described_class.for(user, ledger: ledger, identities: [ [ "n_plus_one", "ruby_rails" ] ]).entries_for("n_plus_one", "ruby_rails")).to be_empty
    expect(described_class.for(foreign, ledger: ledger, identities: []).entries_for("n_plus_one", "ruby_rails")).to be_empty
    expect(response.reload.ai_review.fetch("code_review").fetch("rating")).to eq("solid")
  end
end
