require "rails_helper"

RSpec.describe "Concurrent post-review rating corrections", type: :model do
  include FindingSourceFixtures
  self.use_transactional_tests = false

  let(:user) { User.create!(email: "rating-race-#{SecureRandom.hex(8)}@example.com") }
  let(:day) { finding_source_response(user) }

  after { AccountDeletion.call(user) }

  def revise(response_id, rating)
    SectionRatingRevision.revise(user: user, response_id: response_id, section: "code_review", rating: rating, expected_revision_id: 0)
  end

  it "locks the owner before a competing change and saves one of the two edits from the same form version" do
    response_id = day.id
    started = Queue.new
    waiting = nil
    User.connection_pool.with_connection do |connection|
      user.with_lock do
        waiting = CallerZoneThread.start do
          User.connection_pool.with_connection do |other|
            started << other.select_value("SELECT pg_backend_pid()")
            revise(response_id, "too_easy")
          end
        end
        pid = Integer(Timeout.timeout(10) { started.pop })
        User.uncached do
          Timeout.timeout(10) do
            until connection.select_value("SELECT pg_backend_pid() = ANY(pg_blocking_pids(#{pid}))")
              raise "competing correction bypassed the owner lock" unless waiting.alive?

              Thread.pass
            end
          end
        end

        expect(revise(response_id, "too_hard")).to eq(:saved)
      end
    end
    expect(waiting.value).to eq(:stale)
    expect(SectionRatingRevision.where(daily_response_id: response_id).pluck(:rating)).to eq([ "too_hard" ])
  ensure
    waiting&.join
  end
end
