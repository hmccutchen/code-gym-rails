Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc
]

# `code` is anchored because entries match as substrings; a bare :code would also hide pseudocode and code_review.
Rails.application.config.filter_parameters += [
  /\Acode\z/, :answers, :message, :question, :pseudocode, :prior_alternates, :thread, :p256dh, :auth,
  :mastery_application, :review_reconciliation, :practice_requests, :ai_model_preferences, :generation_failure_route,
  /\A(?:model|requested_model|draft_model|judge_model|entries)\z/
]

# Anchored like `code`: a bare :name would hide every key that contains it.
Rails.application.config.filter_parameters += [ /\Aname\z/ ]

# Anchored too; `body` and `explanation` also keep a learner note's text out of the SQL log's bound values.
Rails.application.config.filter_parameters += [ /\Alearner_note\z/, /\Aexplanation\z/, /\Abody\z/ ]

# An invite code is a secret, and `_key` does not cover its name.
Rails.application.config.filter_parameters += [ :invite_code ]
