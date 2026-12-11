require "rails_helper"

RSpec.describe "Finding resource links", type: :request do
  let(:source_shape) { Struct.new(:criterion, :bucket, keyword_init: true) }

  def candidate_concepts(criterion)
    FindingResource::CANDIDATES.fetch(criterion).select { |candidate| candidate.type == :concept }.map(&:key)
  end

  def recorded_buckets(criterion)
    (ConceptBucket::SPECIAL_BUCKETS.values + DailyExercise::LANGUAGES).select { |bucket| ConceptBucket.records_into?(criterion.kind, bucket) }
  end

  def write_every_candidate_concept(user)
    FindingCriterion::ALL.each do |criterion|
      candidate_concepts(criterion.id).product(ConceptBucket.slice_for(user.language)).each do |concept, bucket|
        next unless ConceptBucket.vocabulary_for(bucket).include?(concept)

        ConceptReference.find_or_create_by!(user: user, concept: concept, language: bucket) { |reference| reference.tagline = "Written." }
      end
    end
  end

  def picked_hrefs
    get learn_path
    FindingCriterion::ALL.flat_map do |criterion|
      concepts = candidate_concepts(criterion.id)
      recorded_buckets(criterion).flat_map do |bucket|
        (0..concepts.size).map do |count|
          shown = concepts.take(count).map { |concept| [ concept, bucket ] }
          line = controller.view_context.finding_resource_line(source_shape.new(criterion: criterion.id, bucket: bucket), shown_concepts: shown)
          Nokogiri::HTML.fragment(line.to_s).at_css("a")&.[]("href")
        end
      end
    end.compact.uniq
  end

  User::LANGUAGES.each do |language|
    it "opens every link the table picks for a #{language} learner, with its anchor on the page" do
      user = create_fake_provider_user.tap { |owner| owner.update!(language: language) }
      login_as(user)
      hrefs = picked_hrefs
      write_every_candidate_concept(user)
      hrefs |= picked_hrefs

      kinds = hrefs.map { |href| URI(href).path.split("/")[2] == "lessons" ? :lesson : (URI(href).fragment ? :recognition : :concept) }
      expect(kinds.uniq).to match_array(%i[lesson concept recognition])
      hrefs.each do |href|
        uri = URI(href)
        get uri.path
        expect(response).to have_http_status(:ok), href
        expect(Nokogiri::HTML(response.body).at_css("##{uri.fragment}")).to be_present, href if uri.fragment
      end
    end
  end
end
