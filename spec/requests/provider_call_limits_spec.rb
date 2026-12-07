require "rails_helper"

# :null_store never trips limits, so these swap in a real store.
RSpec.describe "Per-user request limits", type: :request do
  let(:user) { create_user_with_key }
  let(:keyless_stand_in) { true }

  # Every account that reaches these endpoints now has its own key, so the limited case is stubbed in.
  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow_any_instance_of(ApplicationController).to receive(:own_key?).and_return(false) if keyless_stand_in
    login_as(user)
  end

  def critique = post(pseudocode_critique_responses_path, params: {}, as: :json)

  describe "provider-calling endpoints" do
    it "refuses the request past the hourly limit with a JSON error the page can show" do
      ProviderCallLimits::HOURLY.times { critique }
      expect(response).not_to have_http_status(:too_many_requests)

      critique

      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body["error"]).to match(/limit on AI requests/)
    end

    it "shares the count across controllers" do
      ProviderCallLimits::HOURLY.times { critique }

      post explain_differently_concept_reference_path(0), as: :json

      expect(response).to have_http_status(:too_many_requests)
    end

    # Each request is refused by its own checks after the limit counts it, so no provider is called.
    {
      "duck_thread" => -> { post duck_thread_responses_path, params: {}, as: :json },
      "follow_ups" => -> { post follow_ups_response_path(0), params: {}, as: :json },
      "explain_differently on a review" => -> { post explain_differently_response_path(0), params: {}, as: :json },
      "explain_differently on a concept reference" => -> { post explain_differently_concept_reference_path(0), as: :json },
      "the reply to an explanation" => -> { post reply_learner_explanation_path, as: :json }
    }.each do |label, request|
      it "counts #{label} toward the shared limit" do
        (ProviderCallLimits::HOURLY - 1).times { critique }
        instance_exec(&request)
        expect(response).not_to have_http_status(:too_many_requests)

        critique

        expect(response).to have_http_status(:too_many_requests)
      end
    end

    it "keeps counting across hours toward the daily limit" do
      ProviderCallLimits::DAILY.times do |n|
        travel(61.minutes) if (n % ProviderCallLimits::HOURLY).zero? && n.positive?
        critique
      end
      travel(61.minutes)

      critique

      expect(response).to have_http_status(:too_many_requests)
    end

    it "counts each user separately" do
      ProviderCallLimits::HOURLY.times { critique }

      login_as(create_user_with_key(email: "other@example.com"))
      critique

      expect(response).not_to have_http_status(:too_many_requests)
    end

    context "with the account's own key" do
      let(:keyless_stand_in) { false }

      it "never limits it" do
        (ProviderCallLimits::DAILY + 1).times { critique }

        expect(response).not_to have_http_status(:too_many_requests)
      end
    end
  end

  describe "POST /generate" do
    it "refuses a press past the hourly limit without queueing a generation" do
      DailyExercisesController::GENERATE_PER_HOUR.times { post generate_path }

      expect { post generate_path }.not_to have_enqueued_job(GenerateDailyExercisesJob)
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/several times in the last hour/)
    end

    context "with the account's own key" do
      let(:keyless_stand_in) { false }

      it "never limits it" do
        (DailyExercisesController::GENERATE_PER_HOUR + 1).times { post generate_path }

        expect(flash[:alert]).to be_nil
      end
    end
  end
end
