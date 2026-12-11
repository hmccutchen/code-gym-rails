require "rails_helper"

RSpec.describe "Finding practice isolation" do
  it "limits access to saved findings to their owner, choice, delivery and evidence readers" do
    owners = %w[app/models/finding_practice.rb app/models/daily_response.rb app/models/user.rb app/models/account_data.rb
                app/models/recall_objectives.rb app/models/finding_review_evidence.rb app/services/finding_practice_action.rb
                app/services/practice_generation/findings.rb app/services/immediate_finding_practice.rb]
    readers = isolation_scope.select do |path|
      Rails.root.join(path).read.match?(/\bFindingPractice\b|\bfinding_practices\b/)
    end

    expect(readers - owners).to be_empty
  end

  # The teaching link is page copy, so like SectionKindGuide and ConceptBookSources it must never reach a provider prompt.
  it "keeps the teaching resource choice out of every model, service, job, prompt and client but its own" do
    readers = isolation_scope.select { |path| Rails.root.join(path).read.match?(/\bFindingResource\b/) }
    expect(readers).to eq([ "app/models/finding_resource.rb" ])
  end

  it "keeps immediate attempts out of daily planning, mastery, retention and recall" do
    owners = %w[app/models/account_data.rb app/models/user.rb app/models/finding_practice.rb app/models/finding_practice_attempt.rb
                app/models/immediate_finding_grade.rb app/services/immediate_finding_practice.rb]
    readers = isolation_scope.select { |path| Rails.root.join(path).read.match?(/\bFindingPracticeAttempt\b|\bfinding_practice_attempts?\b/) }
    expect(readers - owners).to be_empty
  end
end
