require "rails_helper"
require "open3"

RSpec.describe "script/measure_guided_steps.rb" do
  def run(*args, key: "sk-ant-test")
    env = { "ANTHROPIC_API_KEY" => key, "RAILS_ENV" => "test" }
    Open3.capture2e(env, "bin/rails", "runner", "script/measure_guided_steps.rb", *args, chdir: Rails.root.to_s)
  end

  it "refuses --run without --max-cost, before reserving the file or making a call" do
    dir = Dir.mktmpdir
    path = File.join(dir, "guided.json")

    output, status = run("--count", "1", "--run", "--out", path)

    expect(status).not_to be_success
    expect(output).to include("Pass --max-cost DOLLARS with --run.")
    expect(File).not_to exist(path)
  ensure
    FileUtils.rm_rf(dir)
  end

  it "refuses --run without a key, and --out without --run" do
    expect(run("--run", "--max-cost", "1", key: "").first).to include("Set ANTHROPIC_API_KEY")
    expect(run("--out", "/tmp/unused.json").first).to include("--out needs --run.")
  end

  it "refuses a kind with no Guided steps to measure" do
    output, status = run("--kinds", "system_design")

    expect(status).not_to be_success
    expect(output).to include("system_design isn't measured: pattern, architecture")
  end
end
