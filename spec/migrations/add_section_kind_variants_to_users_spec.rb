require "rails_helper"

RSpec.describe "Standing section kind type migration" do
  def migrate(direction)
    require Rails.root.join("db/migrate/20261210120000_add_section_kind_variants_to_users").to_s
    ActiveRecord::Migration.suppress_messages { AddSectionKindVariantsToUsers.new.migrate(direction) }
    User.reset_column_information
  end

  it "gives every existing and new learner Automatic, and keeps their other settings through rollback" do
    migrate(:down)
    owner = User.create!(email: "legacy-types@example.com", section_kind_weights: { "pattern" => 2.0 })
    migrate(:up)
    expect(owner.reload).to have_attributes(section_kind_variants: {}, section_kind_weights: { "pattern" => 2.0 })
    expect(User.create!(email: "new-types@example.com").section_kind_variants).to eq({})
    expect(User.columns_hash.fetch("section_kind_variants").null).to be(false)
    migrate(:down)
    expect(owner.reload.section_kind_weights).to eq("pattern" => 2.0)
  ensure
    User.reset_column_information
  end

  it "refuses rollback while a learner has chosen a type" do
    owner = User.create!(email: "chosen-type@example.com", section_kind_variants: { "code_review" => "test_file" })

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /Code Review type/)
    expect(owner.reload.section_kind_variants).to eq("code_review" => "test_file")
  end
end
