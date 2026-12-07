class DaySize
  Decision = Data.define(:count, :reason, :setting, :gate) do
    def diagnostics
      { count: count, reason: reason, setting: setting, gate: gate&.to_h }
    end
  end

  def self.initial = Decision.new(count: 1, reason: :single, setting: nil, gate: nil)
end
