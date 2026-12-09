require "rails_helper"

RSpec.describe "Revising a learner's training focus", type: :model do
  let(:owner) { User.create!(email: "focus-owner@example.com") }

  def revise(topic, baseline: TrainingFocus.baseline(owner.reload))
    TrainingFocus.update(user_id: owner.id, topic: topic, baseline: baseline)
  end

  it "stores one catalog topic, revises it and returns to general practice" do
    expect(TrainingFocus.selected(owner)).to be_nil
    TrainingFocus::TOPICS.each do |topic|
      expect(revise(topic)).to eq(:saved)
      expect(owner.reload.focus_areas).to eq([ topic ])
      expect(TrainingFocus.selected(owner)).to eq(topic)
    end
    expect { expect(revise(TrainingFocus.selected(owner))).to eq(:unchanged) }.not_to change { owner.reload.updated_at }
    expect(revise("")).to eq(:saved)
    expect(owner.reload.focus_areas).to eq([])
  end

  it "keeps legacy lists until deliberately replaced or cleared" do
    [ [ "older topic" ], %w[testing performance] ].each do |legacy|
      owner.update!(focus_areas: legacy)
      expect(TrainingFocus.selected(owner)).to be_nil
      expect(TrainingFocus.baseline(owner)).not_to include(legacy.first)
      [ nil, "free text", [ "testing" ], { "topic" => "testing" } ].each do |input|
        expect(revise(input)).to eq(:invalid)
        expect(owner.reload.focus_areas).to eq(legacy)
      end
      expect(revise("testing")).to eq(:saved)
      expect(owner.reload.focus_areas).to eq([ "testing" ])
      owner.update!(focus_areas: legacy)
      expect(revise("")).to eq(:saved)
      expect(owner.reload.focus_areas).to eq([])
    end
  end

  it "rejects stale settings and tokens from other accounts without touching the accepted focus" do
    original = TrainingFocus.baseline(owner)
    expect(revise("reliability", baseline: original)).to eq(:saved)
    expect(revise("", baseline: original)).to eq(:stale)
    another = User.create!(email: "another-focus@example.com", focus_areas: [ "reliability" ])
    expect(revise("testing", baseline: TrainingFocus.baseline(another))).to eq(:stale)
    expect(owner.reload.focus_areas).to eq([ "reliability" ])
  end

  it "keeps a fresh explicit clear when the stored value matches an older tab again" do
    first_tab = TrainingFocus.baseline(owner)
    expect { revise("testing") }.to change { owner.reload.training_focus_revision }.by(1)
    expect { revise("testing") }.not_to change { owner.reload.training_focus_revision }
    expect { revise("") }.to change { owner.reload.training_focus_revision }.by(1)
    expect(revise("performance", baseline: first_tab)).to eq(:stale)
    expect(owner.reload.focus_areas).to eq([])
  end

  it "accepts an unchanged focus baseline after unrelated preferences change" do
    original = TrainingFocus.baseline(owner)
    owner.update!(section_kind_weights: { "pattern" => 2.0 })
    expect(revise("testing", baseline: original)).to eq(:saved)
    expect(owner.reload.section_kind_weights).to eq("pattern" => 2.0)
  end

  it "does not accept writes from a deleted or anonymized owner's stale session" do
    original = TrainingFocus.baseline(owner)
    owner.anonymize!
    expect(revise("testing", baseline: original)).to eq(:deleted)
    expect(owner.reload.focus_areas).to eq([])
    owner.destroy!
    expect(revise("testing", baseline: original)).to eq(:deleted)
  end
end

RSpec.describe "Concurrent training focus settings", type: :model do
  self.use_transactional_tests = false
  let(:owner) { User.create!(email: "focus-race-#{SecureRandom.hex(8)}@example.com") }

  after { AccountDeletion.call(owner) }

  it "compares the second tab's baseline under the account lock" do
    id = owner.id
    baseline = TrainingFocus.baseline(owner)
    started = Queue.new
    waiting = nil
    owner.with_lock do
      waiting = CallerZoneThread.start do
        User.connection_pool.with_connection do |other|
          started << other.select_value("SELECT pg_backend_pid()")
          TrainingFocus.update(user_id: id, topic: "performance", baseline: baseline)
        end
      end
      pid = Integer(Timeout.timeout(10) { started.pop })
      User.uncached do
        User.connection_pool.with_connection do |connection|
          Timeout.timeout(10) do
            until connection.select_value("SELECT pg_backend_pid() = ANY(pg_blocking_pids(#{pid}))")
              raise "second tab bypassed the account lock" unless waiting.alive?
              Thread.pass
            end
          end
        end
      end
      expect(TrainingFocus.update(user_id: id, topic: "testing", baseline: baseline)).to eq(:saved)
    end
    expect(waiting.value).to eq(:stale)
    expect(owner.reload.focus_areas).to eq([ "testing" ])
  ensure
    waiting&.join
  end
end
