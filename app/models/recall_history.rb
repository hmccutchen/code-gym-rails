class RecallHistory
  LIMIT = 180

  def self.for(user, limit: LIMIT)
    Time.use_zone(user.effective_time_zone) do
      user.daily_recalls.where("date < ?", Date.current).where.not(exposed_at: nil).order(date: :desc).limit(limit)
        .select(:question_id, :question_version, :date, :status, :result, :source, :question_payload).map do |recall|
          question = recall.question
          { question_id: recall.question_id, date: recall.date, status: recall.status, result: recall.result,
            concept: question&.concept, bucket: question&.bucket }
        end
    end
  end
end
