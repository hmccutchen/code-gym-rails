# Design notes: docs/code-notes/config/routes.md
Rails.application.routes.draw do
  # Railway's healthcheck target (railway.toml healthcheckPath).
  get "up" => "rails/health#show", as: :rails_health_check

  # format: false, or /manifest.json.html reaches the controller as HTML and 500s on MissingTemplate.
  get "manifest.json" => "rails/pwa#manifest", as: :pwa_manifest, defaults: { format: :json }, format: false

  get "service-worker.js" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: { format: :js }, format: false


  get    "login",        to: "sessions#new"
  post   "login",        to: "sessions#create"
  post   "login/code",   to: "sessions#verify_code", as: :verify_login_code
  get    "login/code",   to: "sessions#enter_code", as: :login_code
  delete "login/code",   to: "sessions#start_over"
  get    "login/second-factor", to: "second_factor_challenges#new", as: :second_factor_challenge
  post   "login/second-factor", to: "second_factor_challenges#create"
  delete "logout",       to: "sessions#destroy", as: :logout

  get "privacy", to: "privacy#show"

  get   "setup", to: "api_keys#edit"
  patch "setup", to: "api_keys#update"
  delete "setup/keys/:provider", to: "api_keys#destroy", as: :setup_key
  patch "setup/training_focus", to: "training_focuses#update", as: :setup_training_focus
  patch "setup/model_preferences", to: "ai_model_preferences#update", as: :setup_model_preferences
  get   "setup/model_catalogs", to: "provider_model_catalogs#index", as: :setup_model_catalogs, defaults: { format: :json }
  post  "setup/model_catalogs/:provider/refresh", to: "provider_model_catalogs#refresh", as: :refresh_setup_model_catalog, defaults: { format: :json }

  get "welcome", to: "welcome#show"

  resource :account, only: [ :show, :destroy ] do
    patch :toggle_generation, on: :member
    patch :learner_notes, on: :member
    resources :learner_items, only: :destroy, controller: "account_learner_items" do
      patch :got_it, on: :member
    end
    resources :learner_notes, only: [], controller: "account_learner_notes" do
      member do
        delete :note, action: :destroy_note
        delete :explanation, action: :destroy_explanation
      end
      delete :all, on: :collection, action: :destroy_all
    end
    resource :authenticator, only: [ :show, :create, :destroy ] do
      delete :sign_in_again
    end
    resources :recovery_codes, only: :create
  end

  resource :push_subscription, only: [ :create, :update, :destroy ]

  root "dashboard#show"

  get "history", to: "history#index"

  get  "learn", to: "learn#index"
  get  "progress", to: "progress#index"
  post "learn/prepare", to: "learn#prepare", as: :prepare_learn
  post "learn/prepare_ladders", to: "learn#prepare_ladders", as: :prepare_learn_ladders
  # Above learn/:bucket/:concept, which would otherwise read "lessons" as a bucket.
  get  "learn/lessons/:lesson", to: "learn_lessons#show", as: :learn_lesson
  get  "learn/:bucket/:concept", to: "learn#show", as: :learn_concept
  post "learn/:bucket/:concept/prepare", to: "learn#prepare_concept", as: :prepare_learn_concept
  get  "learn/:bucket/:concept/status", to: "learn#status", as: :learn_concept_status
  post   "learn/:bucket/:concept/drill",      to: "concept_drills#create",        as: :learn_concept_drill
  delete "learn/:bucket/:concept/drill",      to: "concept_drills#destroy"
  post   "learn/:bucket/groups/:group/drill", to: "concept_drills#create_group",  as: :learn_group_drill
  delete "learn/:bucket/groups/:group/drill", to: "concept_drills#destroy_group"

  patch "profile", to: "profile#update", as: :profile
  post "profile/track_preview", to: "profile#track_preview", as: :profile_track_preview
  patch "daily_kinds/:place", to: "daily_kinds#update", as: :daily_kind
  resources :exercise_additions, only: [ :index, :create ]

  post "level_suggestion/dismissal", to: "level_suggestion_dismissals#create", as: :level_suggestion_dismissal
  post "level_suggestion/answer", to: "level_suggestion_answers#create", as: :level_suggestion_answer

  post "regenerate", to: "daily_exercises#regenerate"

  post "generate", to: "daily_exercises#generate"

  get "dashboard/status", to: "dashboard#status", as: :dashboard_status
  get "dashboard/freshness", to: "dashboard#freshness", as: :dashboard_freshness

  resource :learner_explanation, only: :create do
    post :reply
    get :reply_status
  end

  resource :daily_recall, only: :create do
    post :offer
  end

  resources :finding_practice_attempts, only: %i[show update] do
    post :retry, on: :member
  end

  resources :responses, only: [ :create ] do
    resources :section_rating_revisions, only: :create
    resources :review_objections, only: :create
    resource :finding_practice_attempt, only: :create
    resource :finding_practice, only: :create
    member do
      post :review
      get :review_status
      post :email_review
      post :explain_differently
      post :follow_ups
      delete :start_over
    end
    collection do
      post :readiness
      post :debugging_stage
      post :duck_thread
      delete :duck_thread, action: :clear_duck_thread
      post :pseudocode_critique
    end
  end

  # Takes an :id so the reference's text is read from the server's row, never from the client.
  resources :concept_references, only: [] do
    member do
      post :explain_differently
    end
  end

  namespace :admin do
    resources :suggested_concepts, only: [ :index ] do
      member do
        patch :promote
        patch :dismiss
      end
    end
    resources :judge_solves, only: [ :index, :update ]
  end
end
