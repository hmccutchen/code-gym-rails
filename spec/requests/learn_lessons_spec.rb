require "rails_helper"

RSpec.describe "Learn lessons", type: :request do
  let(:user) { create_user_with_key.tap { |u| u.update!(language: "ruby_rails") } }
  let(:lesson) { "reading_unfamiliar_code" }

  before { login_as(user) }

  describe "GET /learn" do
    it "lists each lesson in the meta-skill group beside its siblings, linked to its page" do
      get learn_path

      page = Nokogiri::HTML(response.body)
      group = page.at_css("##{ApplicationController.helpers.learn_group_anchor('ruby_rails', 'meta_skill')}")
      links = group.css("li.learn-entry a").map { |link| link["href"] }

      LearnLessons.in_group("meta_skill").each { |key| expect(links).to include(learn_lesson_path(lesson: key)) }
      expect(LearnLessons.in_group("meta_skill")).to include(lesson, "designing_from_requirements")
      ConceptVocabulary::META_SKILL_CONCEPTS.each do |sibling|
        expect(links).to include(learn_concept_path(bucket: "ruby_rails", concept: sibling))
      end
    end

    it "lists it once per language bucket for a mixed user, as its siblings are" do
      user.update!(language: "mixed")
      get learn_path

      expect(response.body.scan(learn_lesson_path(lesson: lesson)).size).to eq(DailyExercise::LANGUAGES.size)
    end

    it "does not count it among the concepts the write-up button would generate" do
      get learn_path

      vocabulary_size = ConceptBucket.slice_for("ruby_rails").sum { |bucket| ConceptBucket.vocabulary_for(bucket).size }
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t("learn.prepare_prompt", count: vocabulary_size))
    end
  end

  describe "GET /learn/lessons/:lesson" do
    LearnLessons::LESSONS.each_key do |key|
      it "renders every section, step and code block of #{key}" do
        get learn_lesson_path(lesson: key)

        expect(response).to have_http_status(:ok)
        page = Nokogiri::HTML(response.body)
        body = page.css("main, body").first.text.squish
        code_blocks = page.css("code.highlight").map { |code| code_block_text(code) }
        LearnLessons.find(key)[:sections].each do |section|
          expect(body).to include(section[:heading])
          section[:blocks].each do |type, content|
            next expect(code_blocks).to include(content) if type == :code

            texts = type == :steps ? content.flatten : [ content ]
            texts.each { |text| expect(body).to include(text.squish) }
          end
        end
        expect(body).not_to include("?.")
      end
    end

    LearnLessons::LESSONS.each_key do |key|
      it "gives each section heading of #{key} its own anchor, so a finding can link to one section" do
        get learn_lesson_path(lesson: key)

        headings = Nokogiri::HTML(response.body).css("h2")
        sections = LearnLessons.find(key)[:sections]
        expect(headings.map { |heading| [ heading.text, heading["id"] ] })
          .to eq(sections.map { |section| [ section[:heading], LearnLessons.section_anchor(section[:heading]) ] })
        expect(headings.map { |heading| heading["id"] }).to all(be_present).and(eq(headings.map { |heading| heading["id"] }.uniq))
      end
    end

    it "links back to the Learn index" do
      get learn_lesson_path(lesson: lesson)

      expect(Nokogiri::HTML(response.body).at_css("a.learn-back")["href"]).to eq(learn_path)
    end

    describe "glossary terms" do
      let(:fixture) do
        { group: "meta_skill", summary: "A closure summary",
          sections: [
            { heading: "The closure heading",
              blocks: [ [ :paragraph, "A closure holds a closure." ], [ :steps, [ [ "Closure look", "A closure here" ] ] ], [ :code, "closure = 1" ] ] },
            { heading: "Second", blocks: [ [ :paragraph, "Plain text." ] ] }
          ] }
      end

      before do
        stub_glossary("closure" => "A function that keeps its surroundings.")
        allow(LearnLessons).to receive(:find).with("fixture").and_return(fixture)
      end

      it "wraps paragraphs and step text, never headings, labels, the summary or code" do
        get learn_lesson_path(lesson: "fixture")

        page = Nokogiri::HTML(response.body)
        expect(page.css("p:not(:has(strong)) .gloss-term").size).to eq(1)
        expect(page.css("li .gloss-term").size).to eq(1)
        expect(page.css("li strong .gloss-term")).to be_empty
        expect(page.css("h2 .gloss-term, p strong .gloss-term, pre .gloss-term")).to be_empty
        expect(page.css(".gloss-term")).not_to be_empty
        expect(page.css("a .gloss-term, button .gloss-term, summary .gloss-term, label .gloss-term, :not(body)[data-action*=click] .gloss-term")).to be_empty
      end
    end

    it "is a 404 for a lesson that does not exist" do
      get learn_lesson_path(lesson: "n_plus_one")

      expect(response).to have_http_status(:not_found)
    end

    it "calls no provider and writes nothing" do
      expect(AiService).not_to receive(:for)

      expect { get learn_lesson_path(lesson: lesson) }
        .not_to change { [ ApiUsage.count, ConceptReference.count, ConceptMastery.count ] }
    end
  end

  describe "the link from an exercise" do
    let(:guide) { "designing_from_requirements" }

    def stored_set(sections, submitted: false)
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: sections, section_order: sections.keys)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            submitted_at: (Time.current if submitted), answers: {}, section_ratings: {})
    end

    def system_design_section
      { "system_design" => { "title" => "Ticket queue", "scenario" => "A help desk takes tickets.",
                             "question" => "Design the queue.", "concept" => ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS.first,
                             "pitched_at" => "junior", "support_mode" => "independent" } }
    end

    def guide_links
      Nokogiri::HTML(response.body).css("a[href='#{learn_lesson_path(lesson: guide)}']")
    end

    it "offers the guide on an unsubmitted System Design section, as an optional plain link" do
      stored_set(system_design_section)
      get root_path

      expect(guide_links.size).to eq(1)
      link = guide_links.first
      expect(link.text).to eq(I18n.t("responses.learn_lesson.link", name: guide.humanize))
      expect(link["data-action"]).to be_nil
      expect(link.ancestors("details.section")).not_to be_empty
    end

    it "keeps the guide on the submitted section" do
      stored_set(system_design_section, submitted: true)
      get root_path

      expect(guide_links.size).to eq(1)
    end

    it "offers the Debugging guide on a Debugging section" do
      stored_set({ "debugging" => { "title" => "Missing rows", "support_mode" => "independent" } })
      get root_path

      links = Nokogiri::HTML(response.body).css("a[href='#{learn_lesson_path(lesson: 'debugging_from_symptoms')}']")
      expect(links.size).to eq(1)
    end

    it "renders the Debugging guide page" do
      get learn_lesson_path(lesson: "debugging_from_symptoms")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("The mental model", "Worked example", "The takeaway")
    end

    it "offers no guide on a kind without one" do
      stored_set({ "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" } })
      get root_path

      expect(response.body).not_to include(learn_lessons_prefix)
    end

    def learn_lessons_prefix
      learn_lesson_path(lesson: "x").delete_suffix("x")
    end
  end

  describe "staying out of generation, mastery and drills" do
    it "is in no vocabulary, so no section, mastery row or retention check can carry it" do
      ConceptVocabulary.languages.each do |language|
        expect(ConceptVocabulary.for_language(language)).not_to include(*LearnLessons::LESSONS.keys)
      end
    end

    it "has no concept page and cannot be drilled" do
      get learn_concept_path(bucket: "ruby_rails", concept: lesson)
      expect(response).to have_http_status(:not_found)

      post learn_concept_drill_path(bucket: "ruby_rails", concept: lesson)
      expect(response).to have_http_status(:not_found)
      expect(ConceptMastery.where(concept: lesson)).to be_empty
    end
  end
end
