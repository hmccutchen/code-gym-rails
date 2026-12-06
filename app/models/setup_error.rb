class SetupError < StandardError
  class ModelRoute < SetupError
    attr_reader :provider, :purpose, :reason

    def initialize(provider:, purpose:, reason:)
      @provider, @purpose, @reason = provider, purpose, reason
      super("Update the configured AI model or credential in Setup.")
    end
  end
end
