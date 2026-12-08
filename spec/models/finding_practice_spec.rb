require "rails_helper"

RSpec.describe FindingPractice, type: :model do
  include FindingSourceFixtures

  let(:user) { create_user_with_key }
  let(:response) { finding_source_response(user) }
  let(:source) { FindingSource.for(response, "code_review") }
  let(:attributes) do
    source.to_h.slice(*described_class::SOURCE_FIELDS).merge(source_response: response, status: "deferred")
  end

  it "keeps the exact finding for its response owner and can verify the saved snapshot" do
    practice = described_class.create!(attributes)

    expect(user.finding_practices.sole).to eq(practice)
    expect(practice.reload.current_source).to eq(source)
    expect(practice.inspect).not_to include(source.artifact_quote, source.answer_quote, source.finding_text)
  end

  it "rejects a forged or incomplete snapshot even when the finding digest is genuine" do
    %i[section_key finding_key concept bucket criterion finding_text artifact_quote answer_quote].each do |field|
      expect(described_class.new(attributes.merge(field => "forged"))).not_to be_valid
    end
    expect(described_class.new(attributes.merge(essential_index: source.essential_index + 1))).not_to be_valid
    expect(described_class.new(attributes.merge(criterion_version: source.criterion_version + 1))).not_to be_valid
    expect(described_class.new(attributes.merge(source_response: nil))).not_to be_valid
  end

  {
    "answer" => ->(record) { record.answers["code_review"] += " The first call is enough." },
    "review" => ->(record) { record.ai_review["code_review"]["missed"][1] += " This is consequential." },
    "exercise" => ->(record) { record.daily_exercise.problem_set["code_review"]["question"] += " Explain the cost." }
  }.each do |attribute, change|
    it "rejects a source derived from an unsaved change to the #{attribute}" do
      committed = source
      change.call(response)
      dirty = FindingSource.for(response, "code_review")
      expect(dirty.finding_key).not_to eq(committed.finding_key)
      practice = response.finding_practices.build(**dirty.to_h.slice(*described_class::SOURCE_FIELDS), status: "deferred")

      expect(practice.save).to be(false)
      expect(practice.errors[:source_response]).to be_present
      expect(FindingSource.for(response, "code_review")).to eq(dirty)
      expect(FindingSource.for(DailyResponse.find(response.id), "code_review")).to eq(committed)
    end
  end

  it "leaves captured identity and evidence immutable and fails closed when stored data is damaged" do
    practice = described_class.create!(attributes)
    expect(practice.update(answer_quote: "a different answer")).to be(false)
    expect(practice.reload.answer_quote).to eq(source.answer_quote)

    described_class.where(id: practice.id).update_all(answer_quote: "damaged")
    expect(practice.reload.current_source).to be_nil
  end

  it "keeps the first source record when two writes name the same finding" do
    practice = described_class.create!(attributes)
    expect(described_class.new(attributes)).not_to be_valid
    duplicate = practice.attributes.except("id").merge("essential_index" => source.essential_index + 1)
    expect { described_class.transaction(requires_new: true) { described_class.insert_all!([ duplicate ]) } }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "only schedules a finding with a recorded acceptance time" do
    expect(described_class.new(attributes.merge(status: "scheduled"))).not_to be_valid
    expect(described_class.new(attributes.merge(status: "unknown"))).not_to be_valid
    record = described_class.create!(attributes.merge(status: "scheduled", scheduled_at: Time.current))
    expect(user.finding_practices.scheduled).to contain_exactly(record)
  end

  it "removes the leaving learner's finding while keeping another learner's finding" do
    leaving = described_class.create!(attributes)
    other = create_user_with_key(email: "other-finding@example.com")
    other_response = finding_source_response(other)
    other_source = FindingSource.for(other_response, "code_review")
    staying = described_class.create!(other_source.to_h.slice(*described_class::SOURCE_FIELDS)
      .merge(source_response: other_response, status: "deferred"))

    expect(user.finding_practices).not_to include(staying)
    expect(AccountDeletion.call(user).status).to eq(:deleted)
    expect(described_class.exists?(leaving.id)).to be(false)
    expect(other.finding_practices.sole).to eq(staying)
  end
end
