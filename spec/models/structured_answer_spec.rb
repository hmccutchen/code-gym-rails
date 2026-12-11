require "rails_helper"

RSpec.describe StructuredAnswer do
  let(:section) do
    { "question" => "q",
      "parts" => [ { "id" => "owner", "prompt" => "Which part owns the order?",
                     "options" => [ { "id" => "a", "text" => "The menu" }, { "id" => "b", "text" => "The order board" } ] },
                   { "id" => "failure", "prompt" => "What happens when the closing job fails?" } ] }
  end

  def encoded(parts) = "parts:#{parts.to_json}"

  describe ".decode" do
    it "reads each part's answer in the section's part order" do
      expect(described_class.decode(encoded("failure" => "Retry it", "owner" => "b"), section))
        .to eq("owner" => "b", "failure" => "Retry it")
    end

    it "refuses a part or option the section does not have" do
      expect(described_class.decode(encoded("unknown" => "x"), section)).to be_nil
      expect(described_class.decode(encoded("owner" => "z"), section)).to be_nil
    end

    it "refuses anything that is not an object of strings" do
      [ "parts:not json", "parts:[]", encoded("owner" => 1), encoded("owner" => nil) ].each do |value|
        expect(described_class.decode(value, section)).to be_nil, value
      end
    end

    it "refuses a structured answer for a section without parts" do
      expect(described_class.decode(encoded("owner" => "b"), { "question" => "q" })).to be_nil
      expect(described_class.decode(encoded("owner" => "b"), nil)).to be_nil
    end

    it "reads a plain answer as not structured" do
      expect(described_class.structured?("A plain answer", section)).to be(false)
      expect(described_class.decode("A plain answer", section)).to be_nil
    end
  end

  describe ".encode" do
    it "writes the same text for the same parts, whatever order they came in" do
      first = described_class.encode({ "failure" => "Retry", "owner" => "a" }, section)
      second = described_class.encode({ "owner" => "a", "failure" => "Retry" }, section)

      expect(first).to eq(second)
      expect(first).to eq('parts:{"owner":"a","failure":"Retry"}')
    end

    it "writes markup characters as the browser's JSON.stringify does, so the page's encoding is already canonical" do
      expect(described_class.encode({ "failure" => "Retry if count < 3 & log it" }, section))
        .to eq('parts:{"failure":"Retry if count < 3 & log it"}')
    end
  end

  describe "answered, through DailyResponse.answered?" do
    it "counts an all-blank encoding as unanswered and a partial one as answered" do
      expect(DailyResponse.answered?("system_design", encoded("owner" => "", "failure" => "  "), section)).to be(false)
      expect(DailyResponse.answered?("system_design", encoded("owner" => "b", "failure" => ""), section)).to be(true)
      expect(DailyResponse.answered?("debugging", encoded("failure" => "Check the logs"), section)).to be(true)
    end

    it "counts an encoding the section cannot read as unanswered" do
      expect(DailyResponse.answered?("system_design", encoded("owner" => "z"), section)).to be(false)
    end

    it "keeps plain written answers working as before" do
      expect(DailyResponse.answered?("system_design", "Split the menu from orders.", section)).to be(true)
      expect(DailyResponse.answered?("debugging", " ", section)).to be(false)
    end

    it "leaves every other kind's answers alone" do
      expect(DailyResponse.answered?("architecture", encoded("owner" => ""), section)).to be(true)
    end
  end

  describe ".structured?" do
    it "needs both a section with parts and the prefix" do
      expect(described_class.structured?(encoded("owner" => "b"), section)).to be(true)
      expect(described_class.structured?(encoded("owner" => "b"), { "question" => "q" })).to be(false)
      expect(described_class.structured?(encoded("owner" => "b"), nil)).to be(false)
      expect(described_class.structured?("A plain answer", section)).to be(false)
    end
  end

  describe "what is saved and whether it counts as answered" do
    plain_section = { "question" => "q" }
    rows = [
      [ :parts, "plain answer", "Split the menu from orders.", "Split the menu from orders.", true ],
      [ :parts, "plain answer starting parts:", "parts: the menu and the order board", nil, false ],
      [ :parts, "valid encoding", 'parts:{"failure":"Retry","owner":"a"}', 'parts:{"owner":"a","failure":"Retry"}', true ],
      [ :parts, "unreadable encoding", 'parts:{"owner":"z"}', nil, false ],
      [ :plain, "plain answer", "Split the menu from orders.", "Split the menu from orders.", true ],
      [ :plain, "plain answer starting parts:", "parts: the menu and the order board", "parts: the menu and the order board", true ],
      [ :plain, "valid encoding", 'parts:{"owner":"a"}', 'parts:{"owner":"a"}', true ],
      [ :plain, "unreadable encoding", 'parts:{"owner":"z"}', 'parts:{"owner":"z"}', true ]
    ]

    rows.each do |shape, label, value, saved, answered|
      it "on a section #{shape == :parts ? 'with' : 'without'} parts, a #{label} saves #{saved.inspect} and is #{answered ? '' : 'not '}answered" do
        data = shape == :parts ? section : plain_section
        exercise = DailyExercise.new(problem_set: { "system_design" => data })

        expect(DailyResponse.normalize_answers({ "system_design" => value }, exercise)["system_design"]).to eq(saved)
        expect(DailyResponse.answered?("system_design", value, data)).to be(answered)
      end
    end
  end

  describe "saving through DailyResponse.normalize_answers" do
    let(:exercise) { DailyExercise.new(problem_set: { "system_design" => section }) }

    it "stores the canonical encoding, blanks an all-blank one and drops one it cannot read" do
      expect(DailyResponse.normalize_answers({ "system_design" => encoded("failure" => "Retry", "owner" => "a") }, exercise))
        .to eq("system_design" => 'parts:{"owner":"a","failure":"Retry"}')
      expect(DailyResponse.normalize_answers({ "system_design" => encoded("owner" => "") }, exercise)).to eq("system_design" => "")
      expect(DailyResponse.normalize_answers({ "system_design" => encoded("owner" => "z") }, exercise)).to eq({})
    end

    it "cleans each part after reading it, so a JSON escape cannot bring back a stripped character" do
      escaped_bidi = 'parts:{"failure":"‮"}'

      expect(DailyResponse.answered?("system_design", escaped_bidi, section)).to be(false)
      expect(DailyResponse.normalize_answers({ "system_design" => escaped_bidi }, exercise)).to eq("system_design" => "")
    end

    it "saves an escaped control character stripped, and saving the saved value again changes nothing" do
      saved = DailyResponse.normalize_answers({ "system_design" => 'parts:{"failure":"Re\u0000try​"}' }, exercise)

      expect(saved).to eq("system_design" => 'parts:{"failure":"Retry"}')
      expect(DailyResponse.normalize_answers(saved, exercise)).to eq(saved)
    end
  end
end
