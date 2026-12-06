class ApiUsage < ApplicationRecord
  belongs_to :user

  PURPOSES = %w[generate_exercise retry_section review_response assess_difficulty generate_concept_reference generate_concept_ladder generate_recognition_guide explain_concept_differently explain_differently review_follow_up duck_thread pseudocode_critique pseudocode_translate judge_section judge_review extract_learner_items explanation_reply].freeze

  # A failure with tokens was billed for a reply the app refused; one with zero tokens never got a reply.
  FAILURES = %w[rate_limit authentication out_of_credit timeout network refusal truncated invalid_response provider_error].freeze

  validates :purpose, inclusion: { in: PURPOSES }
  validates :failure, inclusion: { in: FAILURES }, allow_nil: true
  validates :date, :tokens_in, :tokens_out, presence: true

  scope :failed, -> { where.not(failure: nil) }

  def self.max_token_count
    2**(8 * columns_hash.fetch("tokens_in").limit - 1) - 1
  end

  ProviderTotal = Data.define(:provider, :requests, :cost_usd, :unpriced_requests) do
    def priced? = !cost_usd.nil?
  end

  # Rows the removed free trial billed to the shared house key stay out until a migration deletes them.
  def self.own_key_totals(user, since:)
    where(user: user, house_key: false, created_at: since..)
      .group(:provider)
      .order(:provider)
      .pluck(:provider, Arel.sql("COUNT(*)"),
             Arel.sql("SUM(cost_usd)"), Arel.sql("COUNT(*) - COUNT(cost_usd)"))
      .map { |provider, requests, cost_usd, unpriced_requests| ProviderTotal.new(provider:, requests:, cost_usd:, unpriced_requests:) }
  end
end
