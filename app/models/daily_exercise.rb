class DailyExercise < ApplicationRecord
  def practice_schedule
    return {} unless plan_notes.is_a?(Hash) && plan_notes.key?("practice_schedule")

    PracticeSchedule::Note.decode(plan_notes.fetch("practice_schedule"))
  end

  def finding_target
    plan_notes["finding_target"] if plan_notes.is_a?(Hash)
  end

  def finding_acceptance
    plan_notes["finding_acceptance"] if plan_notes.is_a?(Hash)
  end

  belongs_to :user
  has_one    :daily_response, dependent: :destroy
  has_one    :duck_thread, dependent: :delete
  has_one    :learner_note, dependent: :delete
  has_many   :judge_solves, dependent: :destroy
  has_many   :exercise_additions, dependent: :delete_all, inverse_of: :daily_exercise

  # Excludes "mixed": a stored "mixed" would flow back into generation through RegenerateExerciseJob.
  LANGUAGES = %w[ruby_rails javascript].freeze

  JOB_PICKUP_MARGIN = 60.seconds

  # One worst-case judged pass (draft, then judge) plus pickup; GenerationDeadline stops any call that would overrun it.
  REGENERATION_DEADLINE = (CallProfiles.worst_case_seconds_for("generate_exercise") +
                           CallProfiles.worst_case_seconds_for("judge_section")).seconds + JOB_PICKUP_MARGIN

  WRITE_MARGIN = 60.seconds

  DRAFT_SCOPE_FORMAT = /\A(\d+)-(\d+)(?:-r\d+)?\z/

  REGENERATION_STALE_AFTER = REGENERATION_DEADLINE + WRITE_MARGIN

  include Claimable
  claim :regenerating, column: :regenerating_since, stale_after: REGENERATION_STALE_AFTER

  validates :date, :problem_set, :generated_at, presence: true
  validates :date, uniqueness: { scope: :user_id }
  validates :language, inclusion: { in: LANGUAGES }
  validate :section_order_matches_problem_set

  scope :for_date, ->(d = Date.current) { where(date: d) }
  # The same rule as UnopenedSets.unopened?, in SQL; daily_exercise_spec holds the two equal.
  scope :unopened_before, ->(today) { where(opened_at: nil, date: ...today).where.missing(:daily_response) }

  def dated_before_today? = date < Date.current

  def self.acknowledge_unopened!(today:, at: Time.current) = unopened_before(today).update_all(opened_at: at)

  def self.set_id_from_scope(scope) = scope.to_s[DRAFT_SCOPE_FORMAT, 1]

  def self.section_order_available? = column_names.include?("section_order")

  def self.planned_size_before(date)
    where(date: ...date).where("plan_notes ? 'size'").order(date: :desc).pick(Arel.sql("(plan_notes->>'size')::integer"))
  end

  def self.latest_openings(limit = UnopenedSets::PAUSE_AFTER)
    left_joins(:daily_response).order(date: :desc).limit(limit)
      .pluck(:date, :opened_at, "daily_responses.id")
      .map { |date, opened_at, response_id| UnopenedSets::Entry.new(date: date, opened: opened_at.present?, saved: response_id.present?) }
  end

  def forget_learner_note!
    LearnerNote.forget_set!(self)
    LearnerExtraction.clear!(self)
  end

  def coverage_shown
    plan_notes["coverage_reason"] if active_section_keys.include?(plan_notes["coverage"])
  end

  def planned_size
    size = plan_notes["size"] if plan_notes.is_a?(Hash)
    size if size.is_a?(Integer) && User::DAILY_SECTION_COUNTS.cover?(size)
  end

  def draft_scope
    revision = draft_revision
    [ "#{id}-#{written_stamp}", ("r#{revision}" if revision.positive?) ].compact.join("-")
  end

  def self.freshness_against(current:, scope:)
    return current.freshness_against(scope) if current

    scope.present? ? :out_of_date : :current
  end

  def freshness_against(scope)
    return :current if regenerating? || draft_scope == scope.to_s

    rewritten_since?(scope) ? :replaced : :stale
  end

  def planned_by_setting? = plan_notes["size_reason"] == "setting"


  def daily_kinds = DailyKinds.recorded(plan_notes)

  def shared_pair = DailyKinds.shared_pair(daily_kinds)

  def shared_concept_shown?
    ExerciseSection.daily_sections_share?(problem_set, plan_notes["shared_concept"], daily: shared_pair)
  end

  # The single authority for section counts; never problem_set.keys, which can hold unrendered alternates.
  def active_section_keys
    recorded_section_order || ExerciseSection.resolved_keys(problem_set, daily: daily_kinds)
  end

  def manifest_revision = active_section_keys.size

  def visible_section(key)
    ExerciseSection.for(key).visible(problem_set[key.to_s], through: daily_response&.open_debugging_stage(key) || 1,
                                                            answer: daily_response&.answers&.dig(key.to_s))
  end

  def addition_pending? = exercise_additions.active.exists?

  def adaptation_section_keys
    return [] unless problem_set.is_a?(Hash) && plan_notes.is_a?(Hash)

    active_section_keys.select { |key| ExerciseSection.for(key).adaptation_evidence?(problem_set[key]) }
  end

  def section_concepts = active_section_keys.map { |key| [ key, tagged_concept(key) ] }

  def concept_pairs(before_submission: false)
    withheld = before_submission ? concepts_withheld_before_submission : []
    active_section_keys.filter_map do |key|
      concept = tagged_concept(key)
      [ concept, ConceptBucket.for(key, language) ] if concept && withheld.exclude?(concept)
    end.uniq
  end

  def concepts_withheld_before_submission
    active_section_keys.filter_map do |key|
      concept = tagged_concept(key)
      concept if concept && !ExerciseSection.for(key).concept_shown_before_submission?(problem_set[key])
    end
  end

  def regeneration_offered?(response)
    date == Date.current && !(response&.persisted? && response.reviewed?) && regenerated_at.nil?
  end

  def mark_opened!
    return if opened_at.present?

    now = Time.current
    self.class.where(id: id, opened_at: nil).update_all(opened_at: now)
    self.opened_at = now
    clear_attribute_changes([ :opened_at ])
  end

  def start_over!(response_id:)
    transaction do
      User.lock.where(id: user_id).ids
      with_response_locked do |response|
        next :stale unless response && response.id == response_id

        blocker = response.replace_blocker
        next :reviewed if blocker == :reviewed
        next :not_current unless user.current_exercise(held: false)&.id == id
        next :reviewing if blocker == :reviewing
        next :addition_busy if addition_pending?
        next :stages_frozen if response.debugging_stage_frozen?

        validate_reset_notes!
        DuckThread.start_over!(self)
        forget_learner_note!
        response.destroy!
        update!(plan_notes: plan_notes.merge("draft_revision" => draft_revision + 1))
        :cleared
      end
    end
  end

  def claim_regeneration!(shown_scope:)
    with_response_locked do |response|
      next [ nil, :stale ] unless draft_scope == shown_scope.to_s

      blocker = response&.replace_blocker
      next [ nil, blocker ] if blocker
      next [ nil, :addition_busy ] if addition_pending?

      claim = claim_regenerating!(regenerated_at: nil)
      claim ? [ claim, nil ] : [ nil, :already_regenerated ]
    end
  end

  def duck_use_by_section
    thread = DuckThread.uncached { DuckThread.find_by(daily_exercise_id: id) }
    return {} unless thread

    thread.daily_exercise = self
    active_section_keys.index_with { |key| { turns: thread.user_turn_count(key), cleared: thread.cleared_count(key) } }
  end

  # The owner first: inserting a response takes a key-share lock on it, which AccountDeletion holds before the exercise.
  def with_response_locked
    transaction do
      User.lock("FOR SHARE").where(id: user_id).ids
      lock!
      yield DailyResponse.lock.find_by(daily_exercise_id: id)
    end
  end

  private

  def recorded_section_order
    self[:section_order] if self.class.section_order_available?
  end

  def section_order_matches_problem_set
    order = recorded_section_order
    return if order.nil?
    return if order.is_a?(Array) && (1..ExerciseSection::MAX_SECTIONS).cover?(order.size) &&
      order.uniq == order && (order - ExerciseSection.keys).empty? &&
      problem_set.is_a?(Hash) && order.all? { |key| ExerciseSection.present?(problem_set, key) }

    errors.add(:section_order, :invalid)
  end

  def draft_revision
    return plan_notes["draft_revision"].to_i if plan_notes.is_a?(Hash)

    Rails.logger.warn("[draft_scope] exercise_id=#{id} invalid=plan_notes fallback=revision_zero")
    0
  end

  def validate_reset_notes!
    return if plan_notes.is_a?(Hash)

    errors.add(:plan_notes, :invalid)
    raise ActiveRecord::RecordInvalid, self
  end

  def written_stamp = generated_at.strftime("%s%6N")

  def rewritten_since?(scope)
    return false unless self.class.set_id_from_scope(scope) == id.to_s

    scope.to_s[DRAFT_SCOPE_FORMAT, 2].to_i < written_stamp.to_i
  end

  def tagged_concept(key)
    concept = problem_set.dig(key, "concept")
    concept if concept.present? && concept != "other"
  end
end
