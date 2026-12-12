require "rails_helper"

RSpec.describe FindingPracticesHelper, type: :helper do
  let(:user) { create_fake_provider_user.tap { |owner| owner.update!(language: "ruby_rails") } }
  let(:source_shape) { Struct.new(:criterion, :bucket, keyword_init: true) }

  before do
    reader = user
    helper.define_singleton_method(:current_user) { reader }
  end

  def line(criterion, bucket, shown: [])
    Nokogiri::HTML.fragment(helper.finding_resource_line(source_shape.new(criterion: criterion, bucket: bucket), shown_concepts: shown).to_s)
  end

  it "links a lesson section by its heading's anchor" do
    link = line("unhandled_stated_failure", "system_design").at_css("p.finding-resource a")
    expect(link["href"]).to eq(learn_lesson_path(lesson: "designing_from_requirements", anchor: "the-mental-model"))
    expect(link.text).to eq("The mental model, in Designing from requirements")
  end

  it "links a concept page by its bucket and concept once the learner has written it" do
    ConceptReference.create!(user: user, concept: "transaction_safety", language: "ruby_rails", tagline: "All or nothing.")
    fragment = line("committing_partial_writes", "ruby_rails")
    expect(fragment.text).to eq("Learn the approach: Transaction safety")
    expect(fragment.at_css("a")["href"]).to eq(learn_concept_path(bucket: "ruby_rails", concept: "transaction_safety"))
  end

  it "links the lesson in place of a concept page the learner has not written" do
    link = line("committing_partial_writes", "ruby_rails").at_css("a")
    expect(link["href"]).to eq(learn_lesson_path(lesson: "reading_unfamiliar_code", anchor: "read-in-passes"))
  end

  it "links a named group's recognition guide to its block on the Learn index" do
    link = line("mutating_caller_input", "ruby_rails").at_css("a")
    expect(link["href"]).to eq(learn_path(anchor: helper.learn_group_anchor("ruby_rails", "silent_correctness")))
    expect(link.text).to eq("how to look for silent correctness problems")
  end

  it "renders nothing when no resource qualifies" do
    expect(helper.finding_resource_line(source_shape.new(criterion: "unknown", bucket: "ruby_rails"))).to be_nil
  end

  describe "#finding_aids_line" do
    let(:evidence_shape) { Struct.new(:aids, keyword_init: true) }

    def aids_line(raw, section: "code_review")
      helper.finding_aids_line(evidence_shape.new(aids: SectionAids.read(raw).section(section)))
    end

    def recorded(entry) = { "sections" => { "code_review" => entry }, "recorded" => true }

    it "names each kind of help used, alone and together, with no count" do
      expect(aids_line(recorded("hint" => true))).to eq("Before submitting, you opened the hint.")
      expect(aids_line(recorded("reference" => true))).to eq("Before submitting, you opened the concept reference.")
      expect(aids_line(recorded("duck_turns" => 3, "duck_cleared" => 0))).to eq("Before submitting, you asked the thinking partner.")
      expect(aids_line(recorded("duck_turns" => 0, "duck_cleared" => 1))).to eq("Before submitting, you asked the thinking partner.")
      expect(aids_line(recorded("hint" => true, "reference" => true, "duck_turns" => 2)))
        .to eq("Before submitting, you opened the hint, opened the concept reference, and asked the thinking partner.")
    end

    it "says a row with no record didn't record the help used" do
      expect(aids_line({})).to eq("Coding Gym didn't record the help used for this answer.")
    end

    it "shows nothing when a recorded row holds no help for the section" do
      expect(aids_line(recorded("hint" => true), section: "pattern")).to be_nil
      expect(aids_line({ "sections" => {}, "recorded" => true })).to be_nil
    end

    it "shows nothing for evidence that carries no aids" do
      expect(helper.finding_aids_line(evidence_shape.new(aids: nil))).to be_nil
    end
  end

  it "never words the finding copy as work done unaided" do
    copy = YAML.load_file(Rails.root.join("config/locales/finding_practices.en.yml")).to_s.downcase
    [ "on your own", "by yourself", "without help", "unaided", "without any help" ].each do |phrase|
      expect(copy).not_to include(phrase)
    end
  end

  it "names the app and the thinking partner in every locale file the way the rest of the copy does" do
    offenders = Rails.root.glob("config/locales/*.yml").flat_map do |path|
      path.each_line.with_index(1).filter_map do |line, number|
        "#{path.basename}:#{number}: #{line.strip}" if line.match?(/\bCode Gym\b|\bthe Duck\b/)
      end
    end

    expect(offenders).to eq([])
  end
end
