require "rails_helper"

RSpec.describe "Learner notes isolation" do
  let(:guarded) { /Learner(?:Note|Item)\b|learner_(?:notes?|items?)\b/ }

  it "matches the singular and plural names it guards" do
    expect([ "has_one :learner_note", "exercise.learner_note.body", "has_one :learner_item", "user.learner_notes",
             "exercise.forget_learner_note!", "owner.drop_learner_items" ])
      .to all(match(guarded))
    expect("learner_notes_enabled").not_to match(guarded)
  end

  let(:limit_readers) { %w[app/prompts/learner_items_prompt.rb app/models/learner_items_reply.rb] }

  it "keeps learner notes and items to their own models, the user, the set's association, the account deletion list, the sweep, the privacy numbers and the reminders a new set reads" do
    own = %w[app/models/learner_note.rb app/models/learner_item.rb app/models/learner_item/merge.rb app/jobs/extract_learner_items_job.rb app/models/user.rb app/models/account_data.rb
             app/models/daily_exercise.rb app/jobs/sweep_learner_notes_job.rb app/models/privacy_notice.rb
             app/services/practice_generation/reminders.rb] + limit_readers

    readers = (isolation_scope - own - deleters_on_replacement).select do |file|
      File.read(Rails.root.join(file)).gsub(purpose_name, "").match?(guarded)
    end
    expect(readers).to eq([])
  end

  let(:purpose_name) { /\bextract_learner_items\b/ }

  let(:deleters_on_replacement) { %w[app/services/practice_generation.rb] }

  it "lets regeneration only delete the replaced set's note, reading nothing of it" do
    source = File.read(Rails.root.join("app/services/practice_generation.rb"))

    expect(source.scan(guarded)).to eq([ "learner_note" ])
    expect(source).to include("exercise.forget_learner_note!")
  end

  it "lets the extraction prompt and its reply boundary read LearnerItem's limits and nothing else of either table" do
    limit_readers.each do |file|
      source = File.read(Rails.root.join(file))

      expect(source.gsub(/\bLearnerItem::[A-Z][A-Z_]*\b/, "")).not_to match(guarded), "#{file} names more than LearnerItem's constants"
    end
  end

  it "lets the reminders a new set reads take only LearnerItem's open list and its close, and no note" do
    source = File.read(Rails.root.join("app/services/practice_generation/reminders.rb"))

    expect(source.scan(/\bLearnerItem\.\w+!?/)).to contain_exactly("LearnerItem.listed_open", "LearnerItem.close_used!")
    expect(source.scan(guarded)).to all(eq("LearnerItem"))
  end

  let(:reminder_readers) do
    %w[app/models/problem_set_ingest.rb app/models/problem_set_ingest/server_stamps.rb app/models/reminder_offer.rb
       app/models/reminder_offer/readable.rb app/prompts/generation_prompt.rb app/prompts/generation_prompt/reminder_guidance.rb
       app/services/exercise_draft.rb app/services/judged_generation.rb app/services/judged_generation/reminder_claims.rb
       app/services/practice_generation.rb app/services/practice_generation/reminders.rb]
  end

  let(:reminder_pass_throughs) { %w[app/clients/ai_service.rb] }

  it "keeps the offered reminders inside generation, away from planning, review, both judges, mastery and difficulty" do
    named = isolation_scope.select { |file| reminder_source(file).match?(reminder_names) }

    expect(named).to match_array(reminder_readers + reminder_pass_throughs)
  end

  let(:reminder_names) { /\bReminder(?:Offer|Guidance|Claims|s)\b|\breminders(?:_used)?\b/ }

  # User's push-notification enum takes the same word as its method prefix.
  def reminder_source(file)
    source = File.read(Rails.root.join(file))
    file == "app/models/user.rb" ? source.sub(/^  enum :reminder_level, .*\K, prefix: :reminders$/, "") : source
  end

  it "matches every way a reader can name the offered reminders, and not the push-notification names" do
    expect([ "@judged.reminders", "reminders: nil", "context.fetch(:reminders, [])", "context[:reminders]", %("reminders_used"), "ReminderOffer.for" ])
      .to all(match(reminder_names))
    expect([ "user.reminder_level", "reminders_none?", "push_reminders_enabled?", "SendPushReminderJob" ].grep(reminder_names)).to be_empty
    expect(File.read(Rails.root.join("app/models/user.rb"))).to match(reminder_names)
  end

  it "lets AiService only pass the offer to the prompt and the used ones on the judged set" do
    source = File.read(Rails.root.join("app/clients/ai_service.rb"))
    passing = [ /^  JudgedSet = .*?^  end\n/m, /^  def generation_prompt\(.*?^  end\n/m ].map { |part| source[part] }

    expect(passing).to all(match(reminder_names))
    expect(passing.reduce(source) { |rest, part| rest.sub(part) { "" } }).not_to match(reminder_names)
  end

  it "keeps the explanation's reply, the provider's words, out of extraction and generation" do
    readers = %w[app/jobs/extract_learner_items_job.rb app/prompts/learner_items_prompt.rb app/models/learner_items_reply.rb
                 app/models/learner_item.rb app/models/learner_item/merge.rb] + reminder_readers +
              Rails.root.glob("app/**/*generat*.rb").map { |file| file.relative_path_from(Rails.root).to_s }

    expect(readers).to include("app/prompts/generation_prompt.rb", "app/jobs/generate_daily_exercises_job.rb")
    readers.each { |file| expect(File.read(Rails.root.join(file))).not_to match(/explanation_reply|\.reply\b|reply_(?:state|attempts|requested_at|askable)/), file }
  end

  describe "the question pickers" do
    let(:pickers) { %w[app/models/note_question.rb app/models/explain_question.rb app/models/learner_day.rb] }

    it "take values only: no record, table, mastery, rung, track or trial state" do
      Rails.application.eager_load!
      records = ApplicationRecord.descendants.filter_map(&:name)
      forbidden = /\b(?:#{Regexp.union(records).source}|ApplicationRecord|ActiveRecord)\b|\brungs?\b|\btrack|trial|\.(?:where|find_by|pluck)\b/

      pickers.each do |file|
        expect(File.read(Rails.root.join(file))).not_to match(forbidden), "#{file} reads more than values"
      end
    end
  end

  it "keeps ConceptMastery out of every file added for learner notes" do
    added = %w[app/clients/learner_notes.rb app/controllers/concerns/learner_notes_gate.rb
               app/controllers/concerns/learner_note_questions.rb
               app/models/note_question.rb app/views/shared/_learner_note.html.erb
               app/views/accounts/_learner_notes.html.erb
               app/models/explain_question.rb app/controllers/learner_explanations_controller.rb
               app/views/shared/_learner_explanation.html.erb app/javascript/controllers/learner_explanation_controller.js
               app/prompts/learner_items_prompt.rb app/models/learner_items_reply.rb app/models/learner_item/merge.rb
               app/jobs/extract_learner_items_job.rb app/prompts/explanation_reply_prompt.rb app/models/explanation_reply.rb
               app/views/shared/_learner_explanation_reply.html.erb app/controllers/account_learner_items_controller.rb
               app/controllers/account_learner_notes_controller.rb app/helpers/learner_notes_helper.rb
               app/models/learner_day.rb app/models/learner_extraction.rb app/models/reminder_offer.rb
               app/models/reminder_offer/readable.rb app/prompts/generation_prompt/reminder_guidance.rb
               app/services/practice_generation/reminders.rb app/services/judged_generation/reminder_claims.rb]

    added.each { |file| expect(File.read(Rails.root.join(file))).not_to include("ConceptMastery"), file }
  end
end
