require "rails_helper"

RSpec.describe "Applying a level offer while its evidence is contested", type: :model do
  self.use_transactional_tests = false

  let(:user) { User.create!(time_zone: "UTC", email: "offer-objection-race-#{SecureRandom.hex(8)}@example.com") }

  after { AccountDeletion.call(user) }

  %i[objection breadth].each do |change|
    it "waits for the owner lock and rejects Apply after #{change} changes" do
      user.update_columns(section_kind_levels: { "code_review" => "junior" }, level_suggestion_cutoffs: {})
      reviewed_level_days(user, "code_review", "junior", LevelSuggestion::WINDOW)
      work = user.daily_responses.order(date: :desc).first
      work.update!(ai_review: work.ai_review.deep_merge("code_review" => { "missed" => [ "The query count was missed." ] }))
      claim = ReviewObjection.claims_for(work, "code_review").sole
      expect(LevelSuggestion.for(user).steps.map(&:kind)).to eq([ "code_review" ])
      before = user.attributes
      params = ActionController::Parameters.new(
        user: { section_kind_levels: { code_review: "mid_level" }, section_kind_preferences_version: user.section_kind_preferences_version },
        level_suggestion_steps: [ { kind: "code_review", from: "junior", to: "mid_level" } ]
      )
      started = Queue.new
      applying = nil
      user.with_lock do
        connection = User.connection
        applying = CallerZoneThread.start do
          User.connection_pool.with_connection do |other|
            other.execute("SET lock_timeout = '8s'")
            started << other.select_value("SELECT pg_backend_pid()")
            ProfileUpdate.new(User.find(user.id), params).save
          ensure
            other.execute("RESET lock_timeout")
          end
        end
        pid = Integer(Timeout.timeout(5) { started.pop })
        User.uncached do
          Timeout.timeout(5) do
            until connection.select_value("SELECT pg_backend_pid() = ANY(pg_blocking_pids(#{pid}))")
              raise "Apply bypassed the owner lock" unless applying.alive?

              Thread.pass
            end
          end
        end
        if change == :objection
          expect(ReviewObjection.record(user: user, response_id: work.id, section: "code_review",
            claim_token: claim.token, body: "The answer already explains the queries.")).to eq(:saved)
        else
          concept = ConceptBucket.vocabulary_for("ruby_rails").first
          user.daily_responses.each { |day| day.update!(concept_tags: { "code_review" => concept }) }
        end
      end
      expect(Timeout.timeout(10) { applying.value }.status).to eq(:stale)
      expect(user.reload.attributes).to eq(before)
      expect(user.level_suggestion_events).to be_empty
      expect(work.review_objections.count).to eq(change == :objection ? 1 : 0)
    ensure
      applying&.join(10)
      applying&.kill if applying&.alive?
    end
  end
end
