require "rails_helper"

RSpec.describe LearnerNotes do
  let(:user) { User.new(provider: "fake", api_keys: { "fake" => "fake-key" }, learner_notes_enabled: true) }
  let(:setting_off) { user.dup.tap { |copy| copy.learner_notes_enabled = false } }
  let(:keyless) { user.dup.tap { |copy| copy.api_keys = {} } }

  describe ".offered_to?" do
    it "offers the setting to an account with its own key, whatever the setting says" do
      expect(described_class.offered_to?(user)).to be(true)
      expect(described_class.offered_to?(setting_off)).to be(true)
      expect(described_class.offered_to?(keyless)).to be(false)
    end
  end

  describe ".on_for?" do
    it "is on with the account's setting and its own key, and nothing else to turn on" do
      expect(described_class.on_for?(user)).to be(true)
    end

    it "is off with the setting off or no key of the account's own" do
      expect(described_class.on_for?(setting_off)).to be(false)
      expect(described_class.on_for?(keyless)).to be(false)
    end
  end
end
