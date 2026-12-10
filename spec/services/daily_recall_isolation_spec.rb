require "rails_helper"

RSpec.describe "Daily recall isolation" do
  let(:guarded) { /DailyRecall(?:Session)?\b|daily_recalls?\b|(?:RecallSelection|RecallObjectives|RecallHistory)\b/ }
  let(:owners) do
    %w[app/models/daily_recall.rb app/models/recall_selection.rb app/models/recall_objectives.rb app/models/recall_history.rb app/services/daily_recall_session.rb
       app/models/user.rb app/models/account_data.rb app/services/daily_recall_preparation.rb
       app/jobs/prepare_daily_recall_job.rb]
  end

  def forbidden_readers(sources)
    (sources.keys - owners).select { |file| sources.fetch(file).match?(guarded) }
  end

  it "keeps recall rows and selection out of planning, generation, grading, mastery and difficulty" do
    sources = isolation_scope.to_h { |file| [ file, File.read(Rails.root.join(file)) ] }

    expect(forbidden_readers(sources)).to eq([])
  end

  it "lets the daily generation job only hand the new set to the recall job, never read recall rows or objectives" do
    source = File.read(Rails.root.join("app/jobs/generate_daily_exercises_job.rb"))

    expect(source.scan(/\w*Recall\w*/).uniq).to eq([ "PrepareDailyRecallJob" ])
    expect(forbidden_readers("app/jobs/generate_daily_exercises_job.rb" => source)).to eq([])
  end

  it "catches a planted recall dependency in a new planning collaborator" do
    file = "app/models/practice_schedule/recall_dependency.rb"
    [ "DailyRecall.where(result: 'incorrect')", "user.daily_recalls.pluck(:result)",
      "exercise.daily_recall.result", "DailyRecallSession.offer(user: user, draft_scope: scope)",
      "RecallSelection.pick(questions: questions, encounters: encounters, history: history)", "RecallObjectives.for(user)",
      "RecallHistory.for(user)" ].each do |source|
      expect(forbidden_readers(file => source)).to eq([ file ])
    end
  end
end
