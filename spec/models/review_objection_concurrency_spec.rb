require "rails_helper"

RSpec.describe "Concurrent review objections", type: :model do
  include FindingSourceFixtures
  self.use_transactional_tests = false

  let(:user) { User.create!(email: "objection-race-#{SecureRandom.hex(8)}@example.com") }
  let(:day) { finding_source_response(user) }

  after { AccountDeletion.call(user) }

  it "serializes an identical retry from a second tab behind the owner lock" do
    token = ReviewObjection.claims_for(day, "code_review").first.token
    input = { user: user, response_id: day.id, section: "code_review", claim_token: token, body: "The source handles it." }
    started = Queue.new
    waiting = nil
    User.connection_pool.with_connection do |connection|
      user.with_lock do
        waiting = CallerZoneThread.start do
          User.connection_pool.with_connection do |other|
            started << other.select_value("SELECT pg_backend_pid()")
            ReviewObjection.record(**input)
          end
        end
        pid = Integer(Timeout.timeout(10) { started.pop })
        User.uncached do
          Timeout.timeout(10) do
            until connection.select_value("SELECT pg_backend_pid() = ANY(pg_blocking_pids(#{pid}))")
              raise "second tab bypassed the owner lock" unless waiting.alive?

              Thread.pass
            end
          end
        end
        expect(ReviewObjection.record(**input)).to eq(:saved)
      end
    end
    expect(waiting.value).to eq(:unchanged)
    expect(day.review_objections.count).to eq(1)
  ensure
    waiting&.join
  end
end
