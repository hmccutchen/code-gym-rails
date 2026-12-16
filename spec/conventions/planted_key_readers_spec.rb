require "rails_helper"

RSpec.describe "Stored planted key readers" do
  let(:raw_read) { /\[PlantedKey::FIELD\]|(?:fetch|dig)\(PlantedKey::FIELD\b/ }
  let(:cleaning_step) { "normalize_planted_key" }

  def enclosing_method(lines, index)
    lines[0..index].reverse.find { |line| line.match?(/^\s*def\s/) }.to_s[/def\s+(?:self\.)?(\w+[?!]?)/, 1]
  end

  def raw_reads(path)
    lines = File.readlines(path)
    lines.each_index.filter_map do |index|
      next unless lines[index].match?(raw_read)
      next if enclosing_method(lines, index) == cleaning_step

      "#{path.relative_path_from(Rails.root)}:#{index + 1}"
    end
  end

  it "reads a stored planted key only through PlantedKey.read, outside PlantedKey and the ingest cleaning step" do
    files = Rails.root.glob("{app,lib,script}/**/*.{rb,erb}") - [ Rails.root.join("app/models/planted_key.rb") ]

    expect(files.flat_map { |path| raw_reads(path) }).to eq([])
  end

  it "catches a raw read planted in a reader, and passes the cleaning step's own read" do
    reader = Rails.root.join("tmp/planted_key_reader_probe.rb")
    reader.write(<<~RUBY)
      def self.normalize_planted_key(section) = section[PlantedKey::FIELD]

      def self.grade(section)
        section.fetch(PlantedKey::FIELD)
      end
    RUBY

    expect(raw_reads(reader)).to eq([ "tmp/planted_key_reader_probe.rb:4" ])
  ensure
    reader&.delete
  end
end
