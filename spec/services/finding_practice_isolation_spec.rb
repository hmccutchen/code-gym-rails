require "rails_helper"

RSpec.describe "Finding practice isolation" do
  it "limits access to saved findings to their owner, choice, delivery and evidence readers" do
    owners = %w[app/models/finding_practice.rb app/models/daily_response.rb app/models/user.rb app/models/account_data.rb
                app/models/recall_objectives.rb app/models/finding_review_evidence.rb app/services/finding_practice_action.rb
                app/services/practice_generation/findings.rb]
    readers = isolation_scope.select do |path|
      Rails.root.join(path).read.match?(/\bFindingPractice\b|\bfinding_practices\b/)
    end

    expect(readers - owners).to be_empty
  end
end
