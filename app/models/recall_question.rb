module RecallQuestion
  def public_payload = { id: id, version: version, stem: stem, choices: choices }
  def choice?(id) = choices.any? { |choice| choice.fetch("id") == id }
  def correct?(id) = correct_choice_id == id
end
