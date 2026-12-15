# Design notes: docs/code-notes/app/models/user.md
class User < ApplicationRecord
  include SignedInSessions
  include GenerationPause

  has_many :learner_notes, dependent: :delete_all
  has_many :learner_items, dependent: :delete_all
  has_many :daily_recalls, dependent: :delete_all
  has_many :daily_exercises, dependent: :destroy
  has_many :daily_responses, dependent: :destroy, inverse_of: :user
  has_many :finding_practices, through: :daily_responses
  has_many :finding_practice_attempts, through: :finding_practices
  has_many :duck_threads,    dependent: :delete_all
  has_many :api_usages,      dependent: :destroy
  has_many :concept_masteries, dependent: :destroy
  has_many :push_subscriptions, dependent: :destroy
  has_many :featured_concepts, dependent: :destroy
  has_many :level_suggestion_events, dependent: :destroy
  has_many :daily_kind_swap_events, dependent: :destroy
  has_many :concept_references
  has_many :recognition_guides
  has_many :provider_model_catalogs

  serialize :api_keys, coder: JSON
  encrypts :api_keys
  encrypts :otp_secret

  LANGUAGES = %w[ruby_rails javascript mixed].freeze
  SKILL_LEVELS = KindDifficulty::LEVELS

  DEFAULT_TIME_ZONE = "America/New_York".freeze

  DAILY_SECTION_COUNTS = (DailyKinds::FEWEST..ExerciseSection::MAX_SECTIONS)
  AUTOMATIC_SECTION_COUNT = "automatic".freeze
  SKILL_LEVEL_RULE = "must be one of #{SKILL_LEVELS.join(', ')}".freeze
  DAILY_SECTION_COUNT_RULE = "must be #{AUTOMATIC_SECTION_COUNT} or one of #{DAILY_SECTION_COUNTS.to_a.join(', ')}".freeze

  validates :email, presence: true, uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :skill_level, inclusion: { in: SKILL_LEVELS, message: SKILL_LEVEL_RULE }
  validates :provider, inclusion: { in: ->(_) { AiProvider.keys } }, allow_nil: true
  validate :api_keys_name_providers, if: :api_keys_changed?
  validate :provider_has_a_stored_key, if: -> { provider_changed? || api_keys_changed? }
  validates :language, inclusion: { in: LANGUAGES }
  validate :time_zone_must_be_loadable
  validate :section_kind_settings_hold
  validate :display_preferences_name_known_options, if: :display_preferences_changed?
  validates :daily_section_count, numericality: { only_integer: true, in: DAILY_SECTION_COUNTS, message: DAILY_SECTION_COUNT_RULE },
                                  allow_nil: true, if: :daily_section_count_changed?

  normalizes :display_preferences, with: ->(values) { DisplayPreferences.sparse(values) }
  normalizes :api_keys, with: ->(keys) { keys.presence }
  normalizes :email, with: ->(email) { email.strip.downcase }

  before_save :bump_section_kind_preferences_version, if: -> { section_kind_settings.changed? }

  scope :active, -> { where(anonymized_at: nil) }

  GENERATION_STALE_AFTER = CallProfiles::JUDGED_GENERATION_BUDGET.seconds + DailyExercise::WRITE_MARGIN

  include Claimable
  claim :generating, column: :generating_since, stale_after: GENERATION_STALE_AFTER

  enum :reminder_level, { none: 0, ready: 1, ready_and_nudges: 2 }, prefix: :reminders

  def push_reminders_enabled? = !reminders_none?

  LOGIN_CODE_EXPIRY = 10.minutes
  LOGIN_RATE_LIMIT_WINDOW = 15.minutes
  LOGIN_CODE_MAX_ATTEMPTS = 5

  def self.login_code_expiry_in_words
    LOGIN_CODE_EXPIRY.inspect
  end

  # Scoped to `active` so an anonymized user's open session, in another tab, stops resolving.
  def self.signed_in(user_id) = active.find_by(id: user_id)

  def self.login_pending?(email:, requested_at:)
    sent_at = active.find_by(email: email.to_s)&.login_code_sent_at
    [ requested_at, sent_at ].compact.max >= LOGIN_CODE_EXPIRY.ago
  end

  def generate_login_code!
    raw_code = format("%06d", SecureRandom.random_number(1_000_000))
    update!(
      login_code_sent_at:  Time.current,
      login_code_digest:   BCrypt::Password.create(raw_code),
      login_code_attempts: 0
    )
    raw_code
  end

  # Under a row lock: unlocked, parallel posts of one code each redeem it (spec/models/login_code_concurrency_spec.rb).
  def self.authenticate_login_code(email:, code:)
    user = active.find_by(email: email.to_s)
    return nil unless user

    user.with_lock do
      return nil if user.login_code_digest.nil?
      return nil if user.login_code_sent_at.nil? || user.login_code_sent_at < LOGIN_CODE_EXPIRY.ago

      if BCrypt::Password.new(user.login_code_digest) == code.to_s.strip
        user.clear_login_code!
        yield user if block_given?
        return user
      end

      user.increment!(:login_code_attempts)
      user.clear_login_code! if user.login_code_attempts >= LOGIN_CODE_MAX_ATTEMPTS
      nil
    end
  end

  def clear_login_code!
    update!(
      login_code_sent_at:  nil,
      login_code_digest:   nil,
      login_code_attempts: 0
    )
  end

  def authenticator = Authenticator.new(self)

  delegate :sign_in_factor, :emailed_code_signs_in?, :recovery_codes_remaining, :regenerate_recovery_codes!,
           to: :authenticator

  def two_factor_enabled? = authenticator.enabled?

  def authenticator_uri(secret) = authenticator.provisioning_uri(secret)

  def enable_second_factor!(code, secret:) = authenticator.enable!(code, secret: secret)

  def disable_second_factor!(code) = authenticator.disable!(code)

  def issue_second_factor_challenge! = authenticator.issue_challenge!

  def second_factor_challenge_open?(issued_at) = authenticator.challenge_open?(issued_at)

  def answer_second_factor_challenge!(code, issued_at:, &) = authenticator.answer_challenge!(code, issued_at: issued_at, &)

  def anonymized?
    anonymized_at.present?
  end

  def generation_failed_today? = last_generation_error_date == Date.current

  def generation_key_held? = KeyHold.holds?(generation_account_failures) && KeyHold.current?(self)

  def clear_stale_generation_error!
    return unless generation_failed_today?

    clear_generation_failure!
  end

  NO_GENERATION_FAILURE = { last_generation_failure: nil, last_generation_failure_provider: nil,
                            last_generation_failed_at: nil, last_generation_retry_after: nil }.freeze

  def generation_failure_snapshot
    return unless generation_failed_today?

    status = slice(:last_generation_error_date, :last_generation_error, :generation_failure_route, *NO_GENERATION_FAILURE.keys)
    [ status, provider_credential_identity ]
  end

  def record_generation_failure!(error, counts_toward_key_hold: true)
    kind = ProviderFailure.classify(error)
    failed_provider = error.try(:provider) || provider
    route = KeyHold.route_for(self, provider: failed_provider, purpose: error.try(:purpose)) if counts_toward_key_hold && KeyHold.counts?(kind)
    details = { last_generation_error_date: Date.current, last_generation_error: nil, last_generation_failure: kind,
      last_generation_failure_provider: failed_provider, last_generation_failed_at: Time.current,
      last_generation_retry_after: error.try(:retry_after) }
    if route
      details[:generation_failure_route] = route
      if route.key?("responsibility") && route != generation_failure_route
        details[:generation_account_failures] = 0
      end
    end
    write_generation_status!(details)
    increment!(:generation_account_failures) if route
  end

  def record_generation_success!(for_credential: nil)
    return clear_generation_hold! unless for_credential

    with_lock { clear_generation_hold! if provider_credential_identity == for_credential }
  end

  def record_generation_message!(message, provider: nil)
    write_generation_status!(last_generation_error_date: Date.current, last_generation_error: message,
                             **NO_GENERATION_FAILURE, last_generation_failure_provider: provider, last_generation_failed_at: Time.current)
  end

  def provider_credential_identity(name = provider)
    [ name, provider_credential_revision(name), key_saved_times[name], credential_fingerprint(name) ]
      .map { |part| part&.dup&.freeze }.freeze
  end

  def report_call_failure(credential_used, when_key_changed: nil)
    return if credential_used.first.nil?
    return yield if provider_credential_identity == credential_used

    when_key_changed&.call if provider.present? && !generation_failed_today?
  end

  def clear_generation_failure!
    write_generation_status!(last_generation_error_date: nil, last_generation_error: nil, **NO_GENERATION_FAILURE)
  end

  def generation_failure_message(surface:, now: Time.current)
    return last_generation_error if last_generation_failure.blank?

    ProviderFailureText.new(last_generation_failure, provider: last_generation_failure_provider || provider,
                            surface: surface, failed_at: last_generation_failed_at, zone: effective_time_zone,
                            now: now, retry_after: last_generation_retry_after).full
  end

  def resume_generation!
    Time.use_zone(effective_time_zone) do
      with_lock do
        recovered = recover_held_set
        clear_generation_pause!
        recovered
      end
    end
  end

  def carry_held_set_forward!(only: nil)
    Time.use_zone(effective_time_zone) do
      return nil if held_exercise.nil?

      with_lock { recover_held_set(only: only) }
    end
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("Left held exercise in place for user #{id}: #{e.record.errors.full_messages.to_sentence}")
    nil
  end

  def current_exercise!
    current = current_exercise(held: false)
    return current if current

    carry_held_set_forward!
    DailyExercise.uncached { todays_exercise }
  end

  def todays_exercise = daily_exercises.for_date.first

  def anonymize!
    with_lock do
      return false if anonymized?

      push_subscriptions.destroy_all
      duck_threads.delete_all
      learner_notes.delete_all
      learner_items.delete_all

      update!(
        email:                            "deleted-user-#{id}@anonymized.local",
        api_keys:                         nil,
        key_saved_times:                  {},
        provider_credential_revisions:    nil,
        generation_failure_route:         nil,
        login_code_sent_at:               nil,
        login_code_digest:                nil,
        login_code_attempts:              0,
        **User::Authenticator::ERASED_ON_ACCOUNT_DELETION,
        sessions_valid_after:             nil,
        reminder_level:                   :none,
        anonymized_at:                    Time.current
      )
    end
    true
  end

  def write_learner_notes_setting!(wanted, offered:)
    return :own_key_needed if wanted && !offered

    with_lock do
      next :deleted if anonymized?

      update!(learner_notes_enabled: wanted)
      wanted ? :turned_on : :turned_off
    end
  rescue ActiveRecord::RecordNotFound
    :deleted
  end

  def api_key = api_keys&.dig(provider)

  def api_key_present?
    api_key.present?
  end

  def provider_ready? = api_key_present?

  def stored_providers
    AiProvider.keys & api_keys.to_h.keys
  end

  def provider_credential_revision(name)
    provider_credential_revisions&.dig(name) if api_keys&.key?(name)
  end

  def ensure_provider_credential_revision!(name)
    return unless api_keys.to_h.key?(name)

    provider_credential_revision(name) || SecureRandom.uuid.tap do |revision|
      update!(provider_credential_revisions: provider_credential_revisions.to_h.merge(name => revision))
    end
  end

  def store_api_key(key, provider:)
    forget_generation_failure_from(provider, (self.provider if ai_model_preferences.nil?))
    write_keys(api_keys.to_h.merge(provider => key), key_saved_times.merge(provider => Time.current.utc.iso8601(6)),
               provider_credential_revisions.to_h.merge(provider => SecureRandom.uuid))
    put_key_in_use(provider)
    clear_outdated_generation_hold
  end

  KEY_REMOVAL_OUTCOMES = %i[not_stored removed switched last_removed].freeze

  def key_removal_outcome(name)
    return :not_stored unless stored_providers.include?(name)
    return :removed unless name == provider

    stored_providers.one? ? :last_removed : :switched
  end

  def provider_after_removing(name)
    return provider unless name == provider

    remaining = stored_providers - [ name ]
    remaining.each_with_index.min_by { |stored, index| [ -key_saved_time(stored).to_f, index ] }&.first
  end

  def remove_api_key(name)
    outcome = key_removal_outcome(name)
    return outcome if outcome == :not_stored

    successor = provider_after_removing(name)
    write_keys(api_keys.except(name), key_saved_times, provider_credential_revisions.to_h)
    use_provider(successor)
    forget_generation_failure_from(name)
    clear_outdated_generation_hold
    outcome
  end

  def save_ai_model_preferences!(preferences)
    prior_targets = AiModelPreferences.generation_targets(self)
    self.ai_model_preferences = preferences
    clear_superseded_generation_failure(prior_targets)
    clear_outdated_generation_hold
    save!
  end

  def use_provider(name)
    return if name == provider

    forget_generation_failure_from(provider) if ai_model_preferences.nil?
    put_key_in_use(name)
  end

  def suggests_level_moves? = level_suggestions?

  def kind_rungs = KindDifficulty.for(self).rungs(skill_level: skill_level)

  def applies_level_suggestions_in_place? = level_suggestion_answers < LevelSuggestion::IN_PLACE_ANSWERS

  def first_run?
    persisted? && track_chosen_at.nil? && !daily_exercises.exists?
  end

  def choose_track(level)
    self.track_chosen_at = Time.current
    self.skill_level = level
  end

  PERFORMANCE_HISTORY_LIMIT = 10

  def recent_performance(limit: PERFORMANCE_HISTORY_LIMIT)
    AdaptationHistory.recent(self, limit: limit) do |response|
      core = response.adaptation_section_keys
      assessed = response.assessed_adaptation_sections
      next if assessed.empty?

      sections = assessed.map do |section|
        concept = response.concept_tags[section] if response.concept_tags.is_a?(Hash)
        { key: section, concept: history_concept(concept, section, response.daily_exercise.language),
          self_rating: response.planned_self_rating_for(section), ai_rating: response.ai_rating_for(section) }.compact
      end
      completion = if response.completion_evidence?(sections: core)
        { answered: assessed.size, total: core.size, skipped_sections: core - assessed }
      end
      { date: response.date.to_s, sections: sections, completion: completion }
    end
  end

  def recent_delivered_content(limit: PERFORMANCE_HISTORY_LIMIT)
    daily_exercises.order(date: :desc, id: :desc).limit(limit).filter_map do |exercise|
      next unless exercise.problem_set.is_a?(Hash) && exercise.plan_notes.is_a?(Hash)

      sections = exercise.active_section_keys.map do |section|
        data = exercise.problem_set.fetch(section)
        { key: section, concept: history_concept(data["concept"], section, exercise.language),
          scenario: (data["scenario"].presence if data["scenario"].is_a?(String)) }.compact
      end
      { date: exercise.date.to_s, sections: sections }
    end
  end

  def history_concept(concept, section, language)
    bucket = ConceptBucket.for(section, language)
    concept if concept.is_a?(String) && concept != "other" && bucket && still_in_vocabulary?(concept, bucket)
  end
  private :history_concept

  def recent_exercise_history(limit:, before: Date.current, language: nil)
    exercises = language ? daily_exercises.where(language: language) : daily_exercises
    exercises
      .where(date: ...before)
      .order(date: :desc)
      .limit(limit)
      .map do |exercise|
        delivered = exercise.active_section_keys
        ExerciseHistoryEntry.new(
          section_keys:           delivered + exercise.dropped_sections,
          delivered_section_keys: delivered,
          dropped:                exercise.dropped_sections.size,
          planning_host_keys:     delivered.select { |key| ExerciseSection.for(key).mastery_evidence?(exercise.problem_set[key]) },
          schedule_sequence:      exercise.practice_schedule["sequence"]
        )
      end
  end

  def concepts_needing_reinforcement(limit: 10, bucket: nil, exclude_buckets: [], hostable: nil)
    result   = drilled_reinforcement(bucket, exclude_buckets, hostable)
    resolved = result.to_h { |h| [ [ h[:concept], h[:bucket] ], true ] }
    entries = AdaptationHistory.recent(self, limit: limit) do |response|
      reinforcement_entries(response, bucket, exclude_buckets, hostable)
    end.flatten
    tiers = concept_masteries.where(concept: entries.pluck(:concept), language: entries.pluck(:bucket))
                             .pluck(:concept, :language, :tier).to_h { |concept, language, tier| [ [ concept, language ], tier ] }
    entries.each do |entry|
      key = entry.values_at(:concept, :bucket)
      next if resolved.key?(key)
      resolved[key] = true
      next if entry[:favorable]

      tier = tiers[key] || "standard"
      result << entry.slice(:concept, :bucket).merge(tier: tier) unless tier == "paused"
    end
    result
  end

  def reinforcement_entries(response, bucket, exclude_buckets, hostable)
    return [] unless response.concept_tags.is_a?(Hash)

    response.assessed_sections.filter_map do |section|
      concept = response.concept_tags[section]
      tag_bucket = ConceptBucket.for(section, response.daily_exercise.language)
      next if concept.blank? || concept == "other" || !response.mastery_evidence?(section)
      next unless still_in_vocabulary?(concept, tag_bucket)
      next if bucket && tag_bucket != bucket
      next if exclude_buckets.include?(tag_bucket) || (hostable && !hostable.call(concept, tag_bucket))

      { concept: concept, bucket: tag_bucket,
        favorable: DailyResponse::SELF_RATING_FAVORABLE.include?(response.planned_self_rating_for(section)) && response.ai_rating_favorable?(section) }
    end
  end
  private :reinforcement_entries

  def drilled_reinforcement(bucket, exclude_buckets, hostable)
    buckets = bucket ? [ bucket ] : ConceptBucket.slice_for(language) - exclude_buckets
    rows    = concept_masteries.drilling.in_buckets(buckets).where.not(tier: :paused)

    rows.select { |cm| hostable.nil? || hostable.call(cm.concept, cm.language) }
        .sort_by { |cm| drill_order(cm) }
        .map { |cm| { concept: cm.concept, bucket: cm.language, tier: cm.tier, drilled: true } }
  end
  private :drilled_reinforcement

  def drill_order(cm)
    seen = concept_exposures.last_seen(cm.concept, cm.language)
    [ seen ? 1 : 0, seen || Date.new, cm.drilled_at ]
  end
  private :drill_order

  def concepts_due_for_retention_check_in(buckets)
    concept_masteries.in_buckets(buckets).due_for_retention_check.to_a
  end

  def concepts_overdue_for_retention_check(bucket:)
    concept_masteries
      .in_bucket(bucket)
      .where.not(next_retention_check_on: nil)
      .where.not(retention_interval_days: nil)
      .where(
        "next_retention_check_on + (retention_interval_days * ?) <= ?",
        ConceptMastery::RETENTION_OVERDUE_THRESHOLD_MULTIPLIER, Date.current
      )
  end

  def concept_exposures = @concept_exposures ||= ConceptExposureIndex.for(self)

  def language_for_today
    return language unless language == "mixed"

    last = daily_exercises.where.not(date: Date.current).order(date: :desc).first
    return "ruby_rails" unless last

    last.language == "ruby_rails" ? "javascript" : "ruby_rails"
  end

  def current_streak
    submitted = daily_responses.where.not(submitted_at: nil).pluck(:date).to_set
    return 0 if submitted.empty?

    exercised = daily_exercises.pluck(:date).to_set
    earliest = submitted.min
    streak = 0
    day = Date.current
    while day >= earliest
      if day.on_weekend?
        # Weekends neither break nor count; folding this empty branch into the elsif would end streaks every Saturday.
      elsif submitted.include?(day)
        streak += 1
      elsif exercised.include?(day) && day != Date.current
        break
      end
      day -= 1
    end
    streak
  end

  def effective_time_zone
    time_zone.presence || DEFAULT_TIME_ZONE
  end

  def provider_label = AiProvider.label(provider)

  def section_kind_settings = SectionKindSettings.for(self)

  def current_exercise(todays = todays_exercise, held: true) = todays || overrun_exercise || (held_exercise if held)

  def missing_set_state(manual_trigger:)
    MissingSetState.for(provider_ready: provider_ready?, manual_trigger: manual_trigger,
      failed_today: generation_failed_today?, weekend: Date.current.on_weekend?, paused: paused_generation_at?)
  end

  def out_of_date_notice(scope)
    shown = shown_exercise(scope)
    StaleSetNotice.out_of_date(
      held_is_shown: shown.present? && held_exercise&.id == shown.id,
      shown_submitted: shown&.daily_response&.submitted? || false,
      paused: paused_generation_at?, missing_set: missing_set_state(manual_trigger: false)
    )
  end

  def shown_exercise(scope)
    id = DailyExercise.set_id_from_scope(scope)
    id && daily_exercises.find_by(id: id)
  end

  def shown_exercise_at(scope)
    shown = shown_exercise(scope)
    shown if shown&.draft_scope == scope.to_s
  end

  def held_exercise
    return nil unless paused_generation_at?

    paused_on = paused_generation_at.in_time_zone(Time.zone).to_date
    daily_exercises
      .left_joins(:daily_response)
      .where(date: paused_on...Date.current)
      .where(daily_responses: { submitted_at: nil })
      .order(date: :desc)
      .first
  end

  private

  def overrun_exercise
    return nil if paused_generation_at?

    latest = daily_exercises.includes(:daily_response).order(date: :desc).first
    return nil unless latest&.dated_before_today?

    submitted_at = latest.daily_response&.submitted_at
    latest if submitted_at.nil? || submitted_at >= Date.current.beginning_of_day
  end

  def credential_fingerprint(name)
    key = api_keys&.dig(name)
    return if key.blank?

    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, [ "provider credential", id, name, key ].to_json)
  end

  def clear_generation_hold!
    clear_generation_failure! if last_generation_error_date.present?
    empty_hold = { generation_account_failures: 0, generation_failure_route: nil }
    self.class.where(id: id).where.not(empty_hold).update_all(empty_hold)
    assign_attributes(empty_hold)
    clear_attribute_changes(empty_hold.keys)
  end

  def clear_superseded_generation_failure(prior_targets)
    targets = AiModelPreferences.generation_targets(self)
    return if prior_targets == targets

    if KeyHold.counts?(last_generation_failure) && generation_failure_route.present? && !KeyHold.current?(self)
      forget_generation_failure_from(generation_failure_route["provider"])
    elsif last_generation_failure == "setup"
      changed_providers = prior_targets ? (prior_targets.to_a - targets.to_a).filter_map { |_role, target| target&.fetch("provider") } : [ provider ]
      forget_generation_failure_from(*changed_providers)
    end
  end

  def clear_outdated_generation_hold
    return if KeyHold.current?(self)

    self.generation_account_failures = 0
    self.generation_failure_route = nil
  end

  def put_key_in_use(name)
    self.provider = name
    return unless ai_model_preferences.nil?

    self.generation_account_failures = 0
    self.generation_failure_route = nil
  end

  def forget_generation_failure_from(*providers)
    return unless last_generation_failure_provider.present? && providers.include?(last_generation_failure_provider)

    assign_attributes(last_generation_error_date: nil, last_generation_error: nil, **NO_GENERATION_FAILURE)
  end

  def write_keys(keys, saved_times, revisions)
    assign_attributes(api_keys: keys, key_saved_times: saved_times.slice(*keys.keys),
                      provider_credential_revisions: revisions.slice(*keys.keys).presence)
  end

  def key_saved_time(name)
    Time.iso8601(key_saved_times[name].to_s)
  rescue ArgumentError
    nil
  end

  def write_generation_status!(columns)
    update_columns(columns.merge(updated_at: Time.current))
  end

  def carry_forward(held)
    transaction(requires_new: true) do
      held.with_response_locked do |response|
        # Re-checked under the lock, since a submit can commit after #held_exercise read it.
        next nil if response&.submitted?

        held.update!(date: Date.current, regenerated_at: nil, regenerating_since: nil)
        response&.update!(date: Date.current)
        held.exercise_additions.active.update_all(date: Date.current, updated_at: Time.current)
        clear_stale_generation_error!
        held
      end
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.errors[:date].present?
    nil
  end

  def recover_held_set(only: nil)
    held = held_exercise
    return nil if held.nil? || daily_exercises.for_date.exists?
    return nil if only && held.id != only

    carry_forward(held)
  end

  def still_in_vocabulary?(concept, bucket)
    return true if bucket.nil?
    ConceptBucket.vocabulary_for(bucket).include?(concept)
  end

  def time_zone_must_be_loadable
    return if time_zone.blank?
    errors.add(:time_zone, "is not a valid time zone") if Time.find_zone(time_zone).nil?
  end

  def bump_section_kind_preferences_version
    self.section_kind_preferences_version += 1
  end

  def api_keys_name_providers
    return if api_keys.nil?
    return errors.add(:api_keys, "must be a map of provider to key") unless api_keys.is_a?(Hash)

    api_keys.each do |provider, key|
      errors.add(:api_keys, "names an unknown provider: #{provider}") unless AiProvider.keys.include?(provider)
      errors.add(:api_keys, "has a blank key for #{provider}") unless key.is_a?(String) && key.present?
    end
  end

  def provider_has_a_stored_key
    return unless api_keys.is_a?(Hash) && provider.present?

    errors.add(:provider, "has no stored key") unless api_keys.key?(provider)
  end

  def section_kind_settings_hold
    section_kind_settings.problems.each { |attribute, problem| errors.add(attribute, problem) }
  end

  def display_preferences_name_known_options
    DisplayPreferences.problems_with(display_preferences).each { |problem| errors.add(:display_preferences, problem) }
  end
end
