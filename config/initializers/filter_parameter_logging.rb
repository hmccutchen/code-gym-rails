Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc
]

# `code` is anchored because entries match as substrings; a bare :code would also hide pseudocode and code_review.
Rails.application.config.filter_parameters += [
  /\Acode\z/, /\Aanswer\z/, :answers, :message, :question, :pseudocode, :prior_alternates, :thread, :p256dh, :auth,
  :finding_text, :artifact_quote, :answer_quote, /\Agraded_claim\z/, /\Acriterion\z/, :mastery_application, :review_reconciliation, :practice_requests, :debugging_stages, :model_preferences, :generation_failure_route,
  /\A(?:artifact|target|result)\z/,
  /\A(?:model|requested_model|draft_model|judge_model|entries)\z/
]

# Anchored like `code`: a bare :name would hide every key that contains it.
Rails.application.config.filter_parameters += [ /\Aname\z/ ]

# Anchored too; `body` and `explanation` also keep a learner note's text out of the SQL log's bound values.
Rails.application.config.filter_parameters += [ /\Alearner_note\z/, /\Aexplanation\z/, /\Abody\z/ ]
