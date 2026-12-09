require "rails_helper"

RSpec.describe "Training focus settings", type: :request do
  let(:owner) { User.create!(email: "focus-request@example.com", track_chosen_at: Time.current) }

  def save(form, **extra)
    patch "/setup/training_focus", params: { training_focus: form }.merge(extra)
  end

  it "requires sign-in and works for a learner who has not configured a provider" do
    baseline = TrainingFocus.baseline(owner)
    save({ topic: "testing", baseline: baseline })
    expect(response).to redirect_to(login_path)
    expect(owner.reload.focus_areas).to eq([])

    other = User.create!(email: "focus-other@example.com")
    login_as(owner)
    expect(AiService).not_to receive(:for)
    save({ topic: "testing", baseline: baseline }, user_id: other.id)
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(setup_path(anchor: "training-focus"))
    expect(owner.reload.focus_areas).to eq([ "testing" ])
    expect(other.reload.focus_areas).to eq([])
  end

  it "keeps the later tab's choice after a stale clear" do
    login_as(owner)
    first_tab = TrainingFocus.baseline(owner)
    save({ topic: "performance", baseline: first_tab })
    save({ topic: "", baseline: first_tab })

    expect(response).to redirect_to(setup_path(anchor: "training-focus"))
    expect(flash[:alert]).to eq(I18n.t!("flash.training_focus.stale"))
    expect(owner.reload.focus_areas).to eq([ "performance" ])
    save({ topic: "", baseline: TrainingFocus.baseline(owner) })
    expect(owner.reload.focus_areas).to eq([])
  end

  it "never treats an absent or malformed topic as a request to clear a legacy setting" do
    owner.update!(focus_areas: %w[old older])
    login_as(owner)
    token = TrainingFocus.baseline(owner)
    [ nil, "bad", [ { topic: "", baseline: token } ], { baseline: token }, { topic: [ "" ], baseline: token },
      { topic: "a new topic", baseline: token }, { topic: "" } ].each do |form|
      save(form)
      expect(response).to redirect_to(setup_path(anchor: "training-focus"))
      expect(flash[:alert]).to be_present
      expect(owner.reload.focus_areas).to eq(%w[old older])
    end
  end
end
