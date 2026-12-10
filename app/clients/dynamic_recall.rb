# Off unless DYNAMIC_RECALL is exactly "1"; set it on the worker only once web and worker run the release that reads it.
module DynamicRecall
  ENV_KEY = "DYNAMIC_RECALL"

  def self.enabled? = ENV[ENV_KEY] == "1"
end
