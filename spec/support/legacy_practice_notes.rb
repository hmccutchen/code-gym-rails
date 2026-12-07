module LegacyPracticeNotes
  def format_one_note(regular: DailyKinds::DEFAULT.map(&:key), selected: regular, sequence: 1, initial_ready: false,
                      phase: nil, omitted: nil, kind_order: nil)
    pool = ExerciseSection.optional_slots(daily: regular.map { |key| ExerciseSection.for(key) }).values.flatten.map(&:key)
    note = { "version" => 1, "policy" => 2, "sequence" => sequence, "initial_ready" => initial_ready,
      "regular_kinds" => regular, "phase" => phase, "selected_kinds" => selected, "assignments" => {},
      "continuation" => { "next_phase" => phase ? (phase + 1) % PracticeSchedule::Turns::CYCLE : 0,
        "kind_order" => kind_order || pool, "next_kind_index" => omitted ? 1 : 0,
        "last_omitted_kind" => omitted, "service" => {} } }
    note["omitted_kind"] = omitted if omitted
    PracticeSchedule::Note.decode(note)
  end
end
