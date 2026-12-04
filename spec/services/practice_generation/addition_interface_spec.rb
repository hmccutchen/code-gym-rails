require "rails_helper"

RSpec.describe PracticeGeneration::Addition do
  it "is not a PracticeGeneration, so a new set or a replacement cannot be committed through it" do
    expect(described_class.ancestors).not_to include(PracticeGeneration)
  end

  it "exposes capture and append, and no new-set or replacement commit" do
    addition = described_class.new(nil, {}, nil, nil)

    expect(described_class).to respond_to(:capture)
    expect(described_class).not_to respond_to(:commit_new)
    expect(described_class).not_to respond_to(:commit_replacement)
    expect(described_class.public_instance_methods - Object.public_instance_methods).to contain_exactly(:commit)
    expect(addition).not_to respond_to(:commit_new)
    expect(addition).not_to respond_to(:commit_replacement)
  end

  it "keeps the shared recheck and judge-solve recording private" do
    addition = described_class.new(nil, {}, nil, nil)

    expect(addition).not_to respond_to(:current?)
    expect(addition).not_to respond_to(:record_judge_solves)
    expect(addition).not_to respond_to(:outcome)
  end
end
