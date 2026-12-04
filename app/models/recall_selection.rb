class RecallSelection
  def self.pick(questions:, encounters:, history:)
    eligible = questions.select { |question| encounters.key?([ question.concept, question.bucket ]) }
    eligible.min_by do |question|
      offers = history.select { |row| row[:question_id] == question.id }
      difficult_dates = history.filter_map do |row|
        next unless [ row[:concept], row[:bucket] ] == [ question.concept, question.bucket ]
        row[:date] if row[:status] == "uncertain" || (row[:status] == "answered" && row[:result] == "incorrect")
      end.uniq
      [ offers.map { |row| row.fetch(:date) }.max || Date.new(1), difficult_dates.size >= 2 ? -difficult_dates.size : 0,
        encounters.fetch([ question.concept, question.bucket ]), question.id, question.version ]
    end
  end
end
