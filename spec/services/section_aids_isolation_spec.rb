require "rails_helper"

RSpec.describe "Section aids isolation" do
  include AuthHelpers

  around { |example| travel_to(Time.utc(2026, 12, 9, 15)) { example.run } }

  let(:aid_readers) { /section_aids|SectionAids|draft_aids|aids_on_submit/ }
  let(:sections) do
    { "code_review" => { "concept" => "n_plus_one", "question" => "Find the repeated query.", "snippet" => "posts.each { |p| p.author }",
                         "pitched_at" => "junior" },
      "pattern" => { "concept" => "memoization", "question" => "Explain when to memoize.", "pitched_at" => "junior" } }
  end

  def twin(email, aids)
    user = create_fake_provider_user(email: email)
    exercise = user.daily_exercises.create!(date: Date.current - 1, generated_at: 1.day.ago, language: "ruby_rails",
      section_order: sections.keys, problem_set: sections.deep_dup)
    response = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, submitted_at: 1.day.ago,
      answers: { "code_review" => "Preload the authors with includes.", "pattern" => "Memoize a pure, repeated lookup." },
      section_ratings: { "code_review" => "right_level", "pattern" => "too_hard" },
      concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" }, section_aids: aids)
    [ user, response ]
  end

  def capture_calls
    calls = Queue.new
    allow_any_instance_of(FakeService).to receive(:call).and_wrap_original do |original, request|
      calls << request.to_h.deep_dup
      original.call(request)
    end
    yield
    # Review and judge threads may finish in any order; the captured values stay untouched.
    Array.new(calls.size) { calls.pop }.sort_by { |call| [ call[:purpose].to_s, call[:system].to_s, call[:prompt].to_s ] }
  end

  def seeded
    random = Random.new(42)
    allow(WeightedRoll).to receive(:rand) { random.rand }
    allow_any_instance_of(Array).to receive(:shuffle).and_wrap_original do |original, **kwargs|
      original.call(**kwargs, random: random)
    end
  end

  def calls_for(user, response)
    review = capture_calls { ResponseReview.new(response, user: user).call }
    seeded
    generation = capture_calls { AiService.for(user).generate_judged_exercise(user, language: "ruby_rails") }
    [ review, generation ]
  end

  it "keeps the help used out of everything below the controllers and views but its owners" do
    own = %w[app/models/section_aids.rb app/models/daily_response.rb app/models/finding_review_evidence.rb app/models/level_suggestion/evidence.rb app/models/progress_standing_evidence.rb]

    readers = (isolation_scope - own).select { |file| File.read(Rails.root.join(file)).match?(aid_readers) }
    expect(readers).to eq([])
  end

  it "would catch a reader of each name it guards" do
    %w[section_aids section_aids_record SectionAids merge_draft_aids record_aids_on_submit].each do |name|
      expect("response.#{name}").to match(aid_readers)
    end
  end

  it "sends byte-identical review, generation and judge requests whatever help was recorded" do
    helped = { "sections" => { "code_review" => { "hint" => true, "reference" => true, "duck_turns" => 3, "duck_cleared" => 1 },
                               "pattern" => { "reference" => true } }, "recorded" => true }
    baseline_review, baseline_generation = calls_for(*twin("unaided@example.com", {}))
    review, generation = calls_for(*twin("aided@example.com", helped))

    expect(baseline_review.map { |call| call[:purpose] }).to include("review_response")
    expect(baseline_generation.map { |call| call[:purpose] }).to include("generate_exercise", "judge_section")
    expect(review).to eq(baseline_review)
    expect(generation).to eq(baseline_generation)
  end
end
