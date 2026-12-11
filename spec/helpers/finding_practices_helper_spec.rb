require "rails_helper"

RSpec.describe FindingPracticesHelper, type: :helper do
  let(:user) { User.new(language: "ruby_rails") }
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

  it "links a concept page by its bucket and concept" do
    fragment = line("committing_partial_writes", "ruby_rails")
    expect(fragment.text).to eq("Learn the approach: Transaction safety")
    expect(fragment.at_css("a")["href"]).to eq(learn_concept_path(bucket: "ruby_rails", concept: "transaction_safety"))
  end

  it "links a named group's recognition guide to its block on the Learn index" do
    shown = [ %w[array_mutation_pitfalls ruby_rails], %w[spotting_unstated_assumptions ruby_rails] ]
    link = line("mutating_caller_input", "ruby_rails", shown: shown).at_css("a")
    expect(link["href"]).to eq(learn_path(anchor: helper.learn_group_anchor("ruby_rails", "silent_correctness")))
    expect(link.text).to eq("how to look for silent correctness problems")
  end

  it "names a language-independent bucket's guide by the bucket and anchors it on the core block" do
    stub_const("FindingResource::CANDIDATES", { "repeat_not_ruled_out" => [ FindingResource.recognition("debugging") ] })
    link = line("repeat_not_ruled_out", "debugging").at_css("a")
    expect(link["href"]).to eq(learn_path(anchor: helper.learn_group_anchor("debugging", ConceptGroup::CORE)))
    expect(link.text).to eq("how to look for symptom-first debugging problems")
  end

  it "renders nothing when no resource qualifies" do
    expect(helper.finding_resource_line(source_shape.new(criterion: "unknown", bucket: "ruby_rails"))).to be_nil
  end
end
