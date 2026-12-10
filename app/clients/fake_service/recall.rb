module FakeService::Recall
  QUESTION = {
    "stem" => "A page lists 50 posts with each author's name, and the log shows 51 queries. What causes the extra 50?",
    "correct_answer" => "Each post loads its author with a separate query",
    "distractors" => [ "The posts are sorted in Ruby instead of SQL", "The page renders each name through a partial" ],
    "explanation" => "Reading an association that was not loaded runs one query per record, so 50 posts add 50 author queries."
  }.freeze

  def self.verdict(prompt)
    choice_id = prompt[/^(\w)\) #{Regexp.escape(QUESTION.fetch("correct_answer"))}$/, 1] || "a"
    { "choice_id" => choice_id, "ambiguous" => false, "hints_at_exercise" => false }
  end
end
