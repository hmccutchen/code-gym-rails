require "rails_helper"

RSpec.describe "Section rating revision storage" do
  include FindingSourceFixtures

  let(:revisions) { Class.new(ApplicationRecord) { self.table_name = "section_rating_revisions" } }
  let(:user) { User.create!(email: "revised-rating@example.com") }
  let(:response) { finding_source_response(user, historical: true) }
  let(:attributes) { { daily_response_id: response.id, section_key: "code_review", rating: "too_hard", created_at: Time.current } }

  def migrate(direction)
    require Rails.root.join("db/migrate/20261209130000_create_section_rating_revisions").to_s
    ActiveRecord::Migration.suppress_messages { CreateSectionRatingRevisions.new.migrate(direction) }
  end

  it "adds an empty history alongside an existing submitted rating and keeps each successive revision" do
    migrate(:down)
    expect(ApplicationRecord.connection.table_exists?(:section_rating_revisions)).to be(false)
    original = response.attributes
    migrate(:up)
    expect(revisions.count).to eq(0)
    expect(ApplicationRecord.connection.index_exists?(:section_rating_revisions, %i[daily_response_id section_key created_at id])).to be(true)

    ratings = DailyResponse::SELF_RATINGS
    revisions.insert_all!(ratings.map { |rating| attributes.merge(rating: rating) })
    expect(revisions.order(:created_at, :id).pluck(:rating)).to eq(ratings)
    expect(response.reload.attributes).to eq(original)
    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /section_rating_revisions/)
    expect(revisions.count).to eq(ratings.size)
  end

  it "rejects invalid ratings, blank sections, missing timestamps and unknown responses at the database" do
    invalid = [
      [ { rating: "solid" }, ActiveRecord::StatementInvalid, /section_rating_revisions_rating/ ],
      [ { section_key: " \t" }, ActiveRecord::StatementInvalid, /section_rating_revisions_section/ ],
      [ { rating: nil }, ActiveRecord::NotNullViolation, /rating/ ],
      [ { section_key: nil }, ActiveRecord::NotNullViolation, /section_key/ ],
      [ { created_at: nil }, ActiveRecord::NotNullViolation, /created_at/ ],
      [ { daily_response_id: -1 }, ActiveRecord::InvalidForeignKey, /daily_response_id/ ]
    ]
    invalid.each do |change, error, message|
      row = attributes.merge(change)
      expect do
        revisions.transaction(requires_new: true) { revisions.insert_all!([ row ]) }
      end.to raise_error(error, message)
    end
  end

  it "deletes revision history with the owner while preserving another learner's history" do
    other = finding_source_response(User.create!(email: "other-rating@example.com"))
    revisions.insert_all!([ attributes, attributes.merge(daily_response_id: other.id) ])
    user.destroy!
    expect(revisions.pluck(:daily_response_id)).to eq([ other.id ])
  end
end
