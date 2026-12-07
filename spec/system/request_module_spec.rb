require "rails_helper"

RSpec.describe "The shared request module", type: :system do
  let(:user) { create_fake_provider_user }

  before do
    visit_as(user)
    visit setup_path
    wait_for_js
  end

  def run(script)
    page.driver.with_playwright_page { |browser| browser.evaluate("async () => { #{script} }") }
  end

  it "sends a request on a page without a CSRF meta tag instead of throwing" do
    result = run(<<~JS)
      document.querySelectorAll('meta[name="csrf-token"]').forEach((tag) => tag.remove());
      const result = await CodeGymRequest.send("PATCH", "#{profile_path}", { user: { time_zone: "Asia/Tokyo" } });
      return result.ok;
    JS

    expect(result).to be(true)
    expect(user.reload.time_zone).to eq("Asia/Tokyo")
  end

  it "shows the app's sentence and not Rails' own error reply" do
    messages = run(<<~JS)
      const reply = (body) => () => Promise.resolve(new Response(JSON.stringify(body), { status: 422, headers: { "Content-Type": "application/json" } }));
      const original = window.fetch;
      window.fetch = reply({ status: "error", error: "The app's sentence." });
      const ours = await CodeGymRequest.send("POST", "/anything", {}, { fallback: "Fallback." });
      window.fetch = reply({ status: 500, error: "Internal Server Error" });
      const rails = await CodeGymRequest.send("POST", "/anything", {}, { fallback: "Fallback." });
      window.fetch = original;
      return [ours.message, rails.message];
    JS

    expect(messages).to eq([ "The app's sentence.", "Fallback." ])
  end

  it "reveals the Settings link when a request reports an explicit model setup error" do
    user.update!(ai_model_preferences: { "default" => { "provider" => "openai", "model" => "fixture-retired-model" } })
    visit setup_path
    wait_for_js
    expect(page).to have_no_css('[data-controller="model-settings-notice"]', visible: true)

    run(<<~JS)
      const original = window.fetch;
      window.fetch = () => Promise.resolve(new Response(JSON.stringify({
        status: "error", error: "Check your configured model.", repair_model_settings: true
      }), { status: 503 }));
      await CodeGymRequest.send("POST", "/anything", {});
      window.fetch = original;
    JS

    within('[data-controller="model-settings-notice"]') do
      expect(page).to have_link(I18n.t("provider_failures.setup.model_settings_link"), href: setup_path(anchor: "ai-models"))
    end
  end

  it "sends a key's queued saves one at a time, in order, and counts the waiting ones as pending" do
    result = run(<<~JS)
      const original = window.fetch;
      const sent = [];
      let release;
      window.fetch = (url, options) => {
        sent.push(JSON.parse(options.body).user.time_zone);
        if (sent.length === 1) return new Promise((resolve) => { release = () => resolve(original(url, options)); });
        return original(url, options);
      };
      const first = CodeGymSaveStatus.queue("zone_probe", "PATCH", "#{profile_path}", { user: { time_zone: "Europe/Paris" } });
      const second = CodeGymSaveStatus.queue("zone_probe", "PATCH", "#{profile_path}", { user: { time_zone: "Europe/Berlin" } });
      await new Promise((resolve) => setTimeout(resolve, 50));
      const whileHeld = { sent: sent.slice(), pending: CodeGymSaveStatus.pending(), queued: CodeGymSaveStatus.queued("zone_probe") };
      release();
      await Promise.all([first, second]);
      await new Promise((resolve) => setTimeout(resolve, 50));
      window.fetch = original;
      return { whileHeld: whileHeld, sent: sent, pending: CodeGymSaveStatus.pending() };
    JS

    expect(result["whileHeld"]).to eq("sent" => [ "Europe/Paris" ], "pending" => true, "queued" => true)
    expect(result["sent"]).to eq(%w[Europe/Paris Europe/Berlin])
    expect(result["pending"]).to be(false)
    expect(user.reload.time_zone).to eq("Europe/Berlin")
  end

  it "keeps a quiet save's failure out of the banner" do
    hidden = run(<<~JS)
      const original = window.fetch;
      window.fetch = () => Promise.resolve(new Response(JSON.stringify({ status: "error", error: "Refused." }), { status: 422 }));
      await CodeGymSaveStatus.queue("time_zone", "PATCH", "#{profile_path}", { user: { time_zone: "UTC" } }, { quiet: true });
      window.fetch = original;
      return document.getElementById("save-status").hidden;
    JS

    expect(hidden).to be(true)
  end

  it "drops a save whose body throws and still sends the next one" do
    result = run(<<~JS)
      const dropped = await CodeGymSaveStatus.queue("broken", "PATCH", "#{profile_path}", () => { throw new Error("boom"); });
      const next = await CodeGymSaveStatus.queue("broken", "PATCH", "#{profile_path}", { user: { time_zone: "America/Chicago" } });
      while (CodeGymSaveStatus.pending()) await new Promise((resolve) => setTimeout(resolve, 20));
      return { dropped: dropped.skipped === true, next: next.ok, pending: CodeGymSaveStatus.pending() };
    JS

    expect(result).to eq("dropped" => true, "next" => true, "pending" => false)
    expect(user.reload.time_zone).to eq("America/Chicago")
  end
end
