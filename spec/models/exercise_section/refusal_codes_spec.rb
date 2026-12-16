require "rails_helper"

RSpec.describe "Section kind refusal codes" do
  def code_for(kind, section)
    kind.reject_unusable!(section)
    nil
  rescue ProviderError::UnusableSectionError => e
    e.code
  end

  let(:comparison) { FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").deep_dup }

  {
    "code_review.snippet_missing" => -> { [ ExerciseSection::CodeReview, { "snippet" => " " } ] },
    "code_review.snippet_too_long" => lambda {
      [ ExerciseSection::CodeReview, { "snippet" => Array.new(ExerciseSection::CodeReview::MAX_SNIPPET_LINES + 1, "x = 1").join("\n") } ]
    },
    "security_review.snippet_missing" => -> { [ ExerciseSection::SecurityReview, { "snippet" => nil } ] },
    "security_review.snippet_too_long" => lambda {
      [ ExerciseSection::SecurityReview, { "snippet" => Array.new(ExerciseSection::SecurityReview::MAX_SNIPPET_LINES + 1, "x = 1").join("\n") } ]
    },
    "design_comparison.piece_missing" => -> { [ ExerciseSection::DesignComparison, comparison.merge("other_piece" => "") ] },
    "design_comparison.piece_too_long" => lambda {
      [ ExerciseSection::DesignComparison,
        comparison.merge("better_piece" => Array.new(ExerciseSection::DesignComparison::MAX_PIECE_LINES + 1, "x").join("\n")) ]
    },
    "design_comparison.answer_key_incomplete" => lambda {
      [ ExerciseSection::DesignComparison, comparison.merge("answer_key" => comparison["answer_key"].merge("principle" => "")) ]
    },
    "pseudocode_to_code.problem_statement_missing" => -> { [ ExerciseSection::PseudocodeToCode, { "problem_statement" => "" } ] },
    "ambiguity_hunt.planted_ambiguities_missing" => -> { [ ExerciseSection::AmbiguityHunt, { "planted_ambiguities" => [] } ] }
  }.each do |code, setup|
    it "names the #{code} refusal with its code" do
      kind, section = instance_exec(&setup)

      expect(code_for(kind, section)).to eq(code)
    end
  end

  it "refuses only through refuse!, each kind using exactly the codes it lists, its shared guided steps included" do
    ExerciseSection.all.each do |kind|
      folder = Rails.root.join("app/models/exercise_section")
      shared = kind.singleton_class.include?(ExerciseSection::GuidedSteps::Kind) ? [ folder.join("guided_steps/kind.rb") ] : []
      source = [ folder.join("#{kind.key}.rb"), *folder.glob("#{kind.key}/**/*.rb"), *shared ].map(&:read).join("\n")

      expect(source).not_to include("ProviderError::InvalidResponseError"), "#{kind.key} raises a refusal with no code"
      expect(source.scan(/refuse!\("(\w+)"/).flatten.uniq).to match_array(kind.refusal_codes)
    end
  end

  it "won't refuse with a code its kind doesn't list" do
    expect { ExerciseSection::CodeReview.send(:refuse!, "made_up", "message") }.to raise_error(ArgumentError, /made_up/)
  end

  it "names a failure exactly when the code lists failures, and only one the code lists" do
    kind = ExerciseSection::CodeReview

    expect { kind.send(:refuse!, "pr_review_key_invalid", "message") }.to raise_error(ArgumentError, /nil/)
    expect { kind.send(:refuse!, "pr_review_key_invalid", "message", failure: "made_up") }.to raise_error(ArgumentError, /made_up/)
    expect { kind.send(:refuse!, "snippet_missing", "message", failure: "reason_unusable") }.to raise_error(ArgumentError, /reason_unusable/)
    expect { kind.send(:refuse!, "pr_review_key_invalid", "message", failure: "reason_unusable") }
      .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.retry_cause).to eq("code_review.pr_review_key_invalid.reason_unusable") }
    expect(ExerciseSection::Pattern.refusal_failures).to eq({})
  end
end
