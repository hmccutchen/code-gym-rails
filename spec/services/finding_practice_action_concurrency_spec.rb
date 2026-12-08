require "rails_helper"

RSpec.describe FindingPracticeAction do
  include AuthHelpers
  include FindingSourceFixtures
  self.use_transactional_tests = false

  let!(:user) { create_user_with_key(email: "finding-action-race@example.com") }

  after { AccountDeletion.call(user) if User.exists?(user.id) }

  def schedule(response, intent: "schedule")
    source = FindingSource.for(response, "code_review")
    described_class.new(user: user, response_id: response.id, input: {
      intent: intent, section_key: source.section_key, finding_key: source.finding_key, expected_state: FindingPractice.state_token(nil)
    })
  end

  def concurrently(*actions)
    ready = Queue.new
    start = Queue.new
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      threads = actions.map do |action|
        CallerZoneThread.start do
          ActiveRecord::Base.connection_pool.with_connection do
            ready << true
            start.pop
            action.call
          end
        end
      end
      threads.size.times { ready.pop }
      threads.size.times { start << true }
      threads.map(&:value)
    end
  end

  it "gives the single remaining place to one of two simultaneous acceptances" do
    reviews = 4.times.map { |day| finding_source_response(user, date: day.days.ago.to_date) }
    reviews.first(2).each { |response| expect(schedule(response).call).to eq(:scheduled) }
    expect(concurrently(*reviews.last(2).map { |response| schedule(response) })).to contain_exactly(:scheduled, :full)
    expect(user.finding_practices.count).to eq(3)
  end

  it "honours the first decision when the same offer is accepted and dismissed in two tabs" do
    response = finding_source_response(user)
    results = concurrently(schedule(response), schedule(response, intent: "dismiss"))
    final = response.finding_practices.sole.status
    expect(%w[scheduled dismissed]).to include(final)
    expect(results).to contain_exactly(final.to_sym, :stale)
  end
end
