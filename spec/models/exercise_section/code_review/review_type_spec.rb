require "rails_helper"

RSpec.describe ExerciseSection::CodeReview::ReviewType do
  code_review = ExerciseSection::CodeReview
  plan = Data.define(:code_review_mode, :code_review_files)
  single = { "snippet" => "orders.map { |order| order.customer.name }" }
  multi = { "file_1_path" => "app/models/order.rb", "file_1_code" => "class Order; end",
            "file_2_path" => "app/models/customer.rb", "file_2_code" => "class Customer; end" }
  pr_review = multi.merge(code_review::PrReview::FIELD => code_review::PrReview::VALUE)
  bug_hunt = single.merge(code_review::BugHunt::PURPOSE_FIELD => "Cache the flag.")

  {
    code_review::APPLICATION_CODE => [ :application_code, :single, single ],
    code_review::TEST_FILE => [ :test_file, :single, single ],
    code_review::SCHEMA_REVIEW => [ :schema_review, :single, single ],
    code_review::MULTI_FILE => [ :schema_review, :multi, multi ]
  }.each do |type, (mode, files, section)|
    describe "#{type.key}#delivered?" do
      it "accepts a matching plan and section" do
        expect(type.delivered?(section, plan: plan.new(mode, files))).to be(true)
      end

      it "refuses a plan of another mode" do
        other = type.equal?(code_review::MULTI_FILE) ? :pr_review : (DailyPlan::CODE_REVIEW_MODE_WEIGHTS.keys - [ mode ]).first
        expect(type.delivered?(section, plan: plan.new(other, files))).to be(false)
        expect(type.delivered?(section, plan: plan.new(code_review::BugHunt::MODE, files))).to be(false)
      end

      it "refuses a plan with the other file setting" do
        expect(type.delivered?(section, plan: plan.new(mode, files == :single ? :multi : :single))).to be(false)
      end

      it "refuses a PR Review or Bug Hunt section, a section of the other shape, and a missing plan" do
        expect(type.delivered?(pr_review, plan: plan.new(mode, files))).to be(false)
        expect(type.delivered?(bug_hunt, plan: plan.new(mode, files))).to be(false)
        expect(type.delivered?(files == :single ? multi : single, plan: plan.new(mode, files))).to be(false)
        expect(type.delivered?(section, plan: nil)).to be(false)
      end
    end
  end
end
