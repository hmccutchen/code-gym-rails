require "rails_helper"

RSpec.describe "An Add queued on a set that a manual pause moves past midnight", type: :job do
  include ActiveSupport::Testing::TimeHelpers
  include AuthHelpers

  let(:user) { create_fake_provider_user }
  let(:monday) { Date.new(2026, 11, 9) }
  let(:before_midnight) { Time.utc(2026, 11, 9, 23, 59, 40) }
  let(:after_midnight) { Time.utc(2026, 11, 10, 0, 0, 10) }

  let!(:open_set) do
    travel_to(before_midnight) do
      user.daily_exercises.create!(date: monday, generated_at: 10.hours.ago, language: "ruby_rails",
        section_order: %w[code_review], problem_set: { "code_review" => { "question" => "Review this" } })
    end
  end

  let!(:addition) do
    travel_to(before_midnight) do
      open_set.create_daily_response!(user: user, date: monday, answers: { "code_review" => "draft" })
      open_set.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "pattern",
        draft_scope: open_set.draft_scope, date: monday)
    end
  end

  it "moves the queued Add with the set, so the Add still runs" do
    travel_to(after_midnight) do
      user.pause_generation!(source: "manual")
      GenerateAdditionalExerciseJob.perform_now(addition_id: addition.id)
    end

    expect(open_set.reload.date).to eq(monday + 1)
    expect(addition.reload).to have_attributes(date: monday + 1, status: "succeeded")
    expect(open_set.active_section_keys).to eq(%w[code_review pattern])
  end

  it "moves a running Add with the set, so its claim still matches when it commits" do
    token = travel_to(before_midnight) { addition.claim_once! }

    travel_to(after_midnight) do
      user.pause_generation!(source: "manual")
      Time.use_zone(user.effective_time_zone) do
        expect(PracticeGeneration::Addition.capture(user.reload, addition: addition.reload, claim: token)).not_to be_nil
      end
    end

    expect(addition.reload).to have_attributes(date: monday + 1, status: "running")
  end

  it "commits an Add that was running when the set moved, onto the moved set" do
    allow_any_instance_of(FakeService).to receive(:generate_judged_exercise).and_wrap_original do |original, *args, **options|
      User.find(user.id).pause_generation!(source: "manual")
      original.call(*args, **options)
    end

    travel_to(after_midnight) { GenerateAdditionalExerciseJob.perform_now(addition_id: addition.id) }

    expect(open_set.reload.date).to eq(monday + 1)
    expect(addition.reload).to have_attributes(date: monday + 1, status: "succeeded", claimed_at: nil)
    expect(open_set.active_section_keys).to eq(%w[code_review pattern])
    expect(open_set.daily_response.answers).to eq("code_review" => "draft")
  end

  it "leaves a finished Add on the day it ran" do
    addition.update!(status: "succeeded")

    travel_to(after_midnight) { user.pause_generation!(source: "manual") }

    expect(open_set.reload.date).to eq(monday + 1)
    expect(addition.reload.date).to eq(monday)
  end
end
