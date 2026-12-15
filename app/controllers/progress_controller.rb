# GET /progress — read-only: standings come from RungLedger and the user's current section preferences.
class ProgressController < ApplicationController
  include LearnScope

  RECENT_FINDING_LIMIT = 10

  Bucket = Data.define(:key, :groups, :families) do
    def shared? = families.many?

    def family = families.sole
  end

  def index
    @level_evidence = PracticeLevelEvidence.for(current_user)
    ledger      = RungLedger.for(current_user)
    hosts       = ConceptHosts.for(current_user)
    offered     = KindPreferences.offered_to(current_user)

    practices = current_user.finding_practices.preload(source_response: %i[daily_exercise review_objections])
    @scheduled_findings = practices.scheduled.order(:scheduled_at, :id).to_a
    @saved_findings = practices.where(status: %w[deferred cancelled dismissed]).order(updated_at: :desc, id: :desc).limit(RECENT_FINDING_LIMIT).filter_map do |practice|
      source = practice.graded_source
      [ practice, (source unless source.contested?(practice.source_response)) ] if source
    end
    @finding_wins = FindingReviewEvidence.recent_for(current_user)
    @immediate_applications = FindingPracticeAttempt.recent_addressed_for(current_user)

    @buckets = learn_buckets.map do |bucket|
      groups = ConceptGroup.grouped(ConceptBucket.vocabulary_for(bucket)).map do |group, concepts|
        standings = concepts.to_h { |concept| [ concept, standing_for(concept, bucket, ledger, hosts, offered) ] }
        { key: group, standings: standings, counts: standings.values.tally }
      end
      Bucket.new(key: bucket, groups: groups, families: ExerciseSection::Families.for_bucket(bucket))
    end
    identities = @buckets.flat_map { |bucket| bucket.groups.flat_map { |group| group[:standings].keys.map { |concept| [ concept, bucket.key ] } } }
    @standing_evidence = ProgressStandingEvidence.for(current_user, ledger: ledger, identities: identities)
    @shared_buckets, owned = @buckets.partition(&:shared?)
    @family_buckets = ExerciseSection::Families.group(owned)
  end

  private

  # :not_offered when no host kind is offered, which is the user's choice rather than a gap.
  def standing_for(concept, bucket, ledger, hosts, offered)
    toward = ledger.developing_toward(concept, bucket)
    return :"#{ProgressHelper::DEVELOPING}#{toward}" if toward

    held = ledger.held(concept, bucket)
    return held if held

    hosts.kinds_for(concept, bucket).intersect?(offered) ? :not_yet : :not_offered
  end
end
