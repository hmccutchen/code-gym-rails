require "rails_helper"

RSpec.describe "Readiness snapshot integrity", type: :request do
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review") }, section_order: %w[code_review])
  end
  let!(:draft) do
    exercise.create_daily_response!(user: user, date: exercise.date,
      answers: { "code_review" => "Load the records together." }, section_ratings: { "code_review" => "right_level" })
  end

  before { login_as(user) }
  after { AccountDeletion.call(user) if User.exists?(user.id) }

  def check(answers: draft.answers, ratings: draft.section_ratings, scope: exercise.draft_scope)
    post readiness_responses_path, params: { response: { answers: answers, section_ratings: ratings,
      draft_scope: scope, manifest_revision: exercise.manifest_revision } }, as: :json
  end

  it "reads one locked response while another connection waits to change its rating" do
    writer = nil
    allow_any_instance_of(DailyResponse).to receive(:matches_visible_draft?).and_wrap_original do |original, *args|
      ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
        writer = Thread.new do
          Thread.current.report_on_exception = false
          ActiveRecord::Base.connection_pool.with_connection do |connection|
            connection.execute("SET lock_timeout = '10s'")
            row = DailyResponse.find(draft.id)
            row.with_lock { row.update!(section_ratings: {}) }
          ensure
            connection.execute("RESET lock_timeout")
          end
        end
        Timeout.timeout(10) do
          loop do
            blocked = ActiveRecord::Base.uncached do
              ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE NOT granted")
            end
            break if blocked.positive?
            raise "writer did not wait for the snapshot" unless writer.alive?

            Thread.pass
          end
        end
      end
      original.call(*args)
    end

    check

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("matches_draft" => true, "submit_blocker" => nil)
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { writer.value }
    expect(draft.reload.section_ratings).to eq({})
  ensure
    writer&.join
  end

  it "rechecks a reset that happened after locating the current exercise" do
    original_scope = exercise.draft_scope
    allow_any_instance_of(ResponsesController).to receive(:readiness_under_lock).and_wrap_original do |original, *args|
      exercise.start_over!(response_id: draft.id)
      original.call(*args)
    end

    check(scope: original_scope)

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).not_to have_key("answered_sections")
    expect(DailyResponse.where(daily_exercise_id: exercise.id)).to be_empty
  end

  it "does not treat a malformed answer as agreement" do
    before = draft.attributes
    check(answers: { "code_review" => { "nested" => "Load the records together." } })
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
    expect(draft.reload.attributes).to eq(before)
  end

  it "compares a scaffold-only visible field to its persisted empty answer" do
    exercise.update!(problem_set: { "pattern" => FakeService::EXERCISE_PROBLEM_SET.fetch("pattern") }, section_order: %w[pattern])
    draft.update!(answers: { "pattern" => "" }, section_ratings: {})
    scaffold = ExerciseSection.for("pattern").scaffold_template(exercise.problem_set.fetch("pattern"))

    check(answers: { "pattern" => scaffold })

    expect(response.parsed_body).to include("matches_draft" => true, "submit_blocker" => "unanswered")
  end

  it "compares Parsons tokens without returning a decoded answer or answer key" do
    data = FakeService::EXERCISE_PROBLEM_SET.fetch("parsons_problem")
    exercise.update!(problem_set: { "parsons_problem" => data }, section_order: %w[parsons_problem])
    answer = "order:#{(0...data.fetch("blocks").length).to_a.join(",")}"
    draft.update!(answers: { "parsons_problem" => answer }, section_ratings: { "parsons_problem" => "right_level" })
    tokenized = ExerciseSection::ParsonsProblem.token_answer(answer: draft.answers.fetch("parsons_problem"),
      exercise: exercise, key: "parsons_problem", section_data: data)

    check(answers: { "parsons_problem" => tokenized })

    expect(response.parsed_body).to include("matches_draft" => true, "submit_blocker" => nil)
    expect(response.parsed_body.keys).to match_array(%w[draft_scope manifest_revision answered_sections submit_blocker section_statuses submitted matches_draft draft_token])
    expect(response.body).not_to include(answer, "correct_order", "blocks")
    check(answers: { "parsons_problem" => "order:0,1,2" })
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
  end
end
