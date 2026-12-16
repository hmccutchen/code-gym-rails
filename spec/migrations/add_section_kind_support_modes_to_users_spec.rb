require "rails_helper"

RSpec.describe "Standing section kind support migration" do
  def migrate(direction)
    require Rails.root.join("db/migrate/20261216120000_add_section_kind_support_modes_to_users").to_s
    ActiveRecord::Migration.suppress_messages { AddSectionKindSupportModesToUsers.new.migrate(direction) }
    User.reset_column_information
  end

  it "gives every existing and new learner no support choice, and keeps their Code Review type through rollback" do
    migrate(:down)
    owner = User.create!(email: "legacy-support@example.com", section_kind_variants: { "code_review" => "test_file" })
    migrate(:up)
    expect(owner.reload).to have_attributes(section_kind_support_modes: {}, section_kind_variants: { "code_review" => "test_file" })
    expect(User.create!(email: "new-support@example.com").section_kind_support_modes).to eq({})
    expect(User.columns_hash.fetch("section_kind_support_modes").null).to be(false)
    migrate(:down)
    expect(owner.reload.section_kind_variants).to eq("code_review" => "test_file")
  ensure
    User.reset_column_information
  end

  it "refuses rollback while a learner has chosen a support mode" do
    owner = User.create!(email: "chosen-support@example.com", section_kind_support_modes: { "code_review" => "guided" })

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /chosen support/)
    expect(owner.reload.section_kind_support_modes).to eq("code_review" => "guided")
  end
end
