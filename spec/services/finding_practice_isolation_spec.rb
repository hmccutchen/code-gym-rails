require "rails_helper"

RSpec.describe "Finding practice isolation" do
  it "keeps stored practice out of ordinary evidence, scheduling, generation and grading" do
    owners = %w[app/models/finding_practice.rb app/models/daily_response.rb app/models/user.rb app/models/account_data.rb
                app/models/recall_objectives.rb]
    readers = isolation_scope.select do |path|
      Rails.root.join(path).read.match?(/\bFindingPractice\b|\bfinding_practices\b/)
    end

    expect(readers - owners).to be_empty
  end
end
