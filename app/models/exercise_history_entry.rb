# section_keys includes dropped keys so a delivery failure never counts a kind as unseen in the lookback window.
ExerciseHistoryEntry = Data.define(:section_keys, :delivered_section_keys, :dropped, :planning_host_keys, :schedule_sequence) do
  def initialize(planning_host_keys: nil, schedule_sequence: nil, **attributes) = super
end
