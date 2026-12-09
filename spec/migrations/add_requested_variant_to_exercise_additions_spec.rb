require "rails_helper"

RSpec.describe "Requested exercise addition variant migration" do
  let(:user) { User.create!(email: "addition-variant@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end
  let(:attributes) { { daily_exercise_id: exercise.id, request_uuid: SecureRandom.uuid, kind: "code_review", date: exercise.date, draft_scope: exercise.draft_scope } }

  def migrate(direction)
    require Rails.root.join("db/migrate/20261209120000_add_requested_variant_to_exercise_additions").to_s
    ActiveRecord::Migration.suppress_messages { AddRequestedVariantToExerciseAdditions.new.migrate(direction) }
    ExerciseAddition.reset_column_information
  end

  it "preserves an existing request and accepts a legacy writer after the schema changes" do
    migrate(:down)
    expect(ExerciseAddition.column_names).not_to include("requested_variant")
    before = ExerciseAddition.create!(attributes).attributes
    migrate(:up)
    expect(ExerciseAddition.sole.attributes).to include(before.merge("requested_variant" => nil))
    ExerciseAddition.sole.update!(status: "succeeded")
    expect(ExerciseAddition.create!(attributes.merge(request_uuid: SecureRandom.uuid)).requested_variant).to be_nil
  end

  %w[queued succeeded].each do |status|
    it "retains a #{status} PR review request when a rollback is attempted" do
      ExerciseAddition.insert_all!([ attributes.merge(requested_variant: "pr_review", status: status) ])
      expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
      expect(ExerciseAddition.sole).to have_attributes(kind: "code_review", requested_variant: "pr_review", status: status)
    end
  end

  it "rejects an unknown variant or an incompatible base kind at the database" do
    [ [ "code_review", "unknown" ], [ "challenge", "pr_review" ] ].each do |kind, variant|
      expect do
        ExerciseAddition.transaction(requires_new: true) do
          ExerciseAddition.insert_all!([ attributes.merge(kind: kind, requested_variant: variant) ])
        end
      end.to raise_error(ActiveRecord::StatementInvalid, /exercise_additions_requested_variant/)
    end
  end
end
