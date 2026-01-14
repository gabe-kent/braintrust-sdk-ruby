# frozen_string_literal: true

require "rack"
require "braintrust"
require "braintrust/remote"
require_relative "lib/braintrust/dev_server"

# Load evaluators
Dir[File.join(__dir__, "evaluators/**/*.rb")].each { |f| require f }

# Build evaluator map (name -> evaluator)
evaluator_map = Braintrust::Remote.evaluators

# Print startup banner (always shown regardless of log level)
puts ""
puts "=" * 60
puts "  Braintrust Dev Server"
puts "=" * 60
puts ""
puts "Loaded #{evaluator_map.size} evaluator(s):"
evaluator_map.each do |name, eval|
  params = eval.parameters_to_json_schema.keys
  scores = eval.scorer_info.map { |s| s[:name] }
  puts "  - #{name}"
  puts "    Parameters: #{params.any? ? params.join(", ") : "(none)"}"
  puts "    Scorers: #{scores.any? ? scores.join(", ") : "(none)"}"
end
puts ""
puts "Endpoints:"
puts "  GET  /       - Health check"
puts "  GET  /list   - List evaluators"
puts "  POST /eval   - Run evaluation"
puts ""
puts "Connect from Braintrust Playground to start evaluating!"
puts "=" * 60
puts ""

# Build Rack app using the DevServer builder
app = Braintrust::DevServer.build_app(evaluator_map)

run app
