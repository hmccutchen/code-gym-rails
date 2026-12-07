# Design notes: docs/code-notes/app/models/concerns/review_queries.md
module ReviewQueries
  extend ActiveSupport::Concern

  included do
    scope :reviewed, -> { where("#{quoted_table_name}.ai_review IS NOT NULL AND #{quoted_table_name}.ai_review NOT IN ('null', '{}', '[]', '\"\"', 'false')") }

    # A coarse prefilter: #assessed_sections still decides which graded kinds count.
    scope :rated_in, ->(kinds) { where(<<~SQL.squish, kinds: kinds, field: DailyResponse::AI_RATING_FIELD, ratings: ConceptMastery::AI_RATING_RANK.keys) }
      EXISTS (SELECT 1 FROM unnest(ARRAY[:kinds]::text[]) AS kind WHERE #{quoted_table_name}.ai_review -> kind ->> :field IN (:ratings))
    SQL
  end

  class_methods do
    def with_ai_ratings_only(column, *columns)
      names = [ column, *columns ].map(&:to_s)
      unknown = names - column_names
      raise ArgumentError, "Unknown DailyResponse columns: #{unknown.join(", ")}" if unknown.any?

      select(*(names - [ "ai_review" ]).map { |name| arel_table[name] }, ai_ratings_projection).readonly
    end

    def section_reviewed_condition(section)
      review = Arel::Nodes::InfixOperation.new("->", arel_table[:ai_review], section)
      Arel::Nodes::NamedFunction.new("jsonb_typeof", [ review ]).eq("object")
    end

    private

    def ai_ratings_projection
      review = "#{quoted_table_name}.#{connection.quote_column_name("ai_review")}"
      Arel.sql(sanitize_sql_array([ <<~SQL.squish, { field: DailyResponse::AI_RATING_FIELD } ]))
        CASE WHEN jsonb_typeof(#{review}) = 'object' THEN
          COALESCE((SELECT jsonb_object_agg(section.key, CASE
                      WHEN jsonb_typeof(section.value) <> 'object' THEN section.value
                      WHEN section.value ? :field THEN jsonb_build_object(:field, section.value -> :field)
                      ELSE '{}'::jsonb END)
                    FROM jsonb_each(#{review}) AS section), '{}'::jsonb)
        ELSE #{review} END AS #{connection.quote_column_name("ai_review")}
      SQL
    end
  end
end
