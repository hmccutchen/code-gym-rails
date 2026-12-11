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
end
