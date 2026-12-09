require "rails_helper"

RSpec.describe "Review objection storage" do
  include FindingSourceFixtures

  let(:objections) { Class.new(ApplicationRecord) { self.table_name = "review_objections" } }
  let(:user) { User.create!(email: "review-objection@example.com") }
  let(:response) { finding_source_response(user, historical: true) }
  let(:claim) { response.ai_review.fetch("code_review").fetch("missed").fetch(1) }
  let(:attributes) do
    { daily_response_id: response.id, section_key: "code_review", missed_index: 1, graded_rating: "developing",
      graded_claim: claim, body: "The vendors are preloaded before this loop.", created_at: Time.current }
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261209140000_create_review_objections").to_s
    ActiveRecord::Migration.suppress_messages { CreateReviewObjections.new.migrate(direction) }
  end

  it "retains an existing review and preserves objections to the same original missed claim" do
    migrate(:down)
    expect(ApplicationRecord.connection.table_exists?(:review_objections)).to be(false)
    original = response.attributes
    migrate(:up)
    expect(objections.count).to eq(0)

    objections.insert_all!([ attributes, attributes.merge(body: "The code also supplies the records in memory.") ])
    expect(objections.order(:id).pluck(:graded_rating, :graded_claim, :body)).to eq([
      [ "developing", claim, attributes[:body] ], [ "developing", claim, "The code also supplies the records in memory." ]
    ])
    expect(response.reload.attributes).to eq(original)
    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /review_objections/)
    expect(objections.count).to eq(2)
  end

  it "accepts every canonical grade, the first missed point and a full-length learner objection" do
    ratings = ConceptMastery::AI_RATING_RANK.keys
    objections.insert_all!(ratings.map { |rating| attributes.merge(graded_rating: rating, missed_index: 0, body: "é" * 1000) })
    expect(objections.order(:id).pluck(:graded_rating)).to eq(ratings)
  end

  it "rejects missing or malformed evidence, blank or oversized objections, and unknown responses" do
    invalid = [
      [ { section_key: " \t" }, /review_objections_section/ ],
      [ { missed_index: -1 }, /review_objections_missed_index/ ],
      [ { graded_rating: "too_hard" }, /review_objections_graded_rating/ ],
      [ { graded_claim: " \n" }, /review_objections_graded_claim/ ],
      [ { body: "\t" }, /review_objections_body/ ],
      [ { body: "x" * 1001 }, /review_objections_body/ ],
      [ { daily_response_id: -1 }, /foreign key/ ]
    ]
    attributes.each_key { |key| invalid << [ { key => nil }, /null value in column "#{key}"/ ] }
    invalid.each do |change, message|
      row = attributes.merge(change)
      expect do
        objections.transaction(requires_new: true) { objections.insert_all!([ row ]) }
      end.to raise_error(ActiveRecord::StatementInvalid, message)
    end
  end
end
