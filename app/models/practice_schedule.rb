class PracticeSchedule
  Selection = Data.define(:kinds, :rotation, :assignments, :notes, :continuation)

  def self.single_turn(**options) = SingleSlot.plan(**options)

  def self.single_plan(context:, daily:, preferences:, evidence:, hosts:, rotation_history:, due:, drills:, replacing: false, turn: nil, finding: nil)
    turn ||= single_turn(context: context, daily: daily, preferences: preferences, evidence: evidence, hosts: hosts,
      rotation_history: rotation_history, due: due, drills: drills, replacing: replacing)
    assignments, service = Assignments.plan(kinds: turn.kinds, hosts: hosts, pending: evidence.fetch(:pending),
      reinforcement: evidence.fetch(:reinforcement, []), due: due, drills: drills, finding: finding,
      service: turn.note.fetch("continuation").fetch("service").fetch(hosts.language, {}), sequence: turn.note.fetch("sequence"))
    assignments = SharedConcept.on_spare_hosts(assignments, evidence.fetch(:reinforcement, []), hosts, kinds: turn.kinds, daily: daily)
    note = turn.note.deep_dup
    note["assignments"] = assignments.transform_values do |entry|
      { "concept" => entry.fetch(:concept), "bucket" => entry.fetch(:bucket),
        "reason" => entry.fetch(:reason), "adjustment" => entry.fetch(:mode, "normal") }
    end
    note["continuation"]["service"][hosts.language] = service unless replacing
    Selection.new(kinds: turn.kinds, rotation: turn.rotation, assignments: assignments,
      notes: Note.decode(note), continuation: note.fetch("continuation"))
  end

  def self.context_for(user, replacing: nil)
    return replacing.practice_schedule if replacing

    row = user.daily_exercises.where("plan_notes ? 'practice_schedule'").order(id: :desc).first
    row&.practice_schedule || {}
  end
end
