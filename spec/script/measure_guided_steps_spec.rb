require "rails_helper"
require "open3"

RSpec.describe "script/measure_guided_steps.rb" do
  def run(*args, key: "sk-ant-test", openai_key: nil)
    env = { "ANTHROPIC_API_KEY" => key, "OPENAI_API_KEY" => openai_key, "RAILS_ENV" => "test" }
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
    expect(run("--run", "--max-cost", "1", key: "").first).to include("Set ANTHROPIC_API_KEY or OPENAI_API_KEY")
    expect(run("--out", "/tmp/unused.json").first).to include("--out needs --run.")
  end

  it "refuses a kind with no Guided steps to measure" do
    output, status = run("--kinds", "challenge")

    expect(status).not_to be_success
    expect(output).to include("challenge has no Guided steps to measure: code_review, pattern, architecture, system_design")
  end

  it "refuses a Code Review type with no Guided steps, and a type for any kind but Code Review" do
    output, status = run("--kinds", "code_review", "--review-type", "bug_hunt")

    expect(status).not_to be_success
    expect(output).to include("bug_hunt has no Guided steps to measure: application_code, test_file, schema_review, multi_file, pr_review")
    expect(run("--kinds", "pattern", "--review-type", "test_file").first).to include("--review-type needs code_review alone")
  end

  it "plans Code Review pinned to one review type, named in the header" do
    output, status = run("--kinds", "code_review", "--review-type", "schema_review", "--count", "1")

    expect(status).to be_success
    expect(output).to include("plan: code_review schema_review, ruby_rails", "code_review: 1 sections")
  end

  it "plans Independent PR Review with --support, and refuses a support mode it doesn't know" do
    output, status = run("--kinds", "code_review", "--review-type", "pr_review", "--support", "independent", "--count", "1")

    expect(status).to be_success
    expect(output).to include("plan: code_review pr_review independent, ruby_rails", "1 independent sections each")
    expect(run("--kinds", "code_review", "--support", "solo").first).to include("--support must be guided or independent")
  end

  it "plans on the provider --model names, prints its assumed rates, and refuses a key or model that doesn't fit" do
    args = %w[--kinds code_review --review-type pr_review --count 1 --model gpt-6.2-sol]
    output, status = run(*args, key: "sk-ant-test", openai_key: "sk-proj-test")

    expect(status).to be_success
    expect(output).to include("rates: gpt-6.2-sol: $2.0 in / $10.0 out", "unconfirmed third-party list price")
    expect(output).to match(/total bound: \$\d+\.\d\d/)
    expect(run(*args, key: "", openai_key: "").first).to include("rates: gpt-6.2-sol")
    expect(run(*args, "--run", "--max-cost", "1", key: "sk-ant-test").first).to include("Set OPENAI_API_KEY to a key you own")
    expect(run("--kinds", "code_review", "--count", "1", "--model", "gpt-6.1-sol").first).to include("gpt-6.1-sol has no price")
  end

  it "refuses, before planning, a route it can't price or run" do
    openai_only = run("--kinds", "code_review", "--review-type", "pr_review", "--count", "1", key: "", openai_key: "sk-proj-test")
    opus = run("--kinds", "code_review", "--review-type", "pr_review", "--count", "1", "--model", "claude-opus-5-5")

    expect(openai_only.last).not_to be_success
    expect(openai_only.first).to include("gpt-6.1-sol has no price in this script")
    expect(opus.last).not_to be_success
    expect(opus.first).to include("claude-opus-5-5 can't run judge_section")
  end

  it "refuses a malformed key before any call, naming its variable and never the key" do
    output, status = run("--kinds", "code_review", "--count", "1", "--model", "gpt-6.2-sol", key: "", openai_key: "sk-ant-x ")

    expect(status).not_to be_success
    expect(output).to include("The key in OPENAI_API_KEY isn't a key any provider recognizes")
    expect(output).not_to include("sk-ant-x")
  end

  it "reserves no --out file when the route check refuses the run" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "out.json")
      output, status = run("--kinds", "code_review", "--count", "1", "--model", "claude-opus-5-5", "--run", "--max-cost", "1", "--out", path)

      expect(status).not_to be_success
      expect(output).to include("can't run judge_section")
      expect(File.exist?(path)).to be(false)
    end
  end

  it "plans the kinds --kinds names, offered or not" do
    output, status = run("--kinds", "system_design", "--count", "1")

    expect(status).to be_success
    expect(output).to include("plan: system_design, ruby_rails", "system_design: 1 sections")
  end

  it "refuses to run with no --kinds once every kind with Guided steps offers it" do
    output, status = run

    expect(status).not_to be_success
    expect(output).to include("Every kind with Guided steps already offers it; name kinds with --kinds: code_review, pattern, architecture, system_design")
  end
end
