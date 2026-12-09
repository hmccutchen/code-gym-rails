require "rails_helper"

RSpec.describe "Training focus revision migration" do
  def migrate(direction)
    require Rails.root.join("db/migrate/20261209150000_add_training_focus_revision_to_users").to_s
    ActiveRecord::Migration.suppress_messages { AddTrainingFocusRevisionToUsers.new.migrate(direction) }
    User.reset_column_information
  end

  it "preserves a legacy learner's choices and defaults the revision for old writers" do
    migrate(:down)
    owner = User.create!(email: "legacy-focus@example.com", focus_areas: %w[hooks caching])
    migrate(:up)
    expect(owner.reload).to have_attributes(focus_areas: %w[hooks caching], training_focus_revision: 0)
    expect(User.create!(email: "default-focus@example.com").training_focus_revision).to eq(0)
    expect(User.columns_hash.fetch("training_focus_revision").null).to be(false)
    migrate(:down)
    expect(owner.reload.focus_areas).to eq(%w[hooks caching])
  ensure
    User.reset_column_information
  end

  it "keeps a revision that an older application cannot rebuild after the learner clears a focus" do
    owner = User.create!(email: "cleared-focus@example.com", focus_areas: [], training_focus_revision: 2)
    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /training focus/)
    expect(owner.reload.training_focus_revision).to eq(2)
  end
end
