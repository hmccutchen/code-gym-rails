class ProgressStandingEvidence
  Entry = Data.define(:response_id, :section_key, :date, :rung, :support_mode, :aids, :contested)

  def self.for(user, ledger:, identities:)
    sources = identities.uniq.to_h { |concept, bucket| [ [ concept, bucket ], ledger.sources(concept, bucket) ] }
    ids = sources.values.flatten.map(&:response_id).uniq
    responses = user.daily_responses.where(id: ids).preload(:daily_exercise, :review_objections).index_by(&:id)
    new(sources, responses)
  end

  def initialize(sources, responses)
    @entries = sources.transform_values do |selected|
      selected.flat_map do |source|
        response = responses[source.response_id]
        next [] unless response

        source.section_keys.map { |section| entry(response, source, section) }
      end
    end
  end

  def entries_for(concept, bucket)
    @entries.fetch([ concept, bucket ], [])
  end

  private

  def entry(response, source, section)
    data = response.section_data(section)
    Entry.new(response_id: source.response_id, section_key: section, date: source.date, rung: source.rung,
      support_mode: data["support_mode"].presence_in(ExerciseSection::SupportModes::MODES),
      aids: response.section_aids_record.section(section), contested: ReviewObjection.contested_indexes(response, section).any?)
  end
end
