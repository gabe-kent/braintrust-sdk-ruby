# frozen_string_literal: true

require "braintrust"
require "braintrust/remote"

# Example evaluator demonstrating the DSL
#
# This evaluator takes text input and returns a simple transformation.
# Replace the task block with your actual AI/LLM logic.
#
Braintrust::Remote.evaluator("Example Evaluator") do
  # Define configurable parameters
  parameters do
    string :model, default: "gpt-4", description: "Model to use"
    number :temperature, default: 0.7, min: 0.0, max: 2.0, description: "Sampling temperature"
    boolean :verbose, default: false, description: "Enable verbose output"
    enum :style, values: %w[concise detailed], default: "concise"
  end

  # The task function - called for each input
  task do |input, hooks|
    model = hooks.parameters[:model]
    verbose = hooks.parameters[:verbose]

    puts "[Example] Processing: #{input.inspect}" if verbose
    puts "[Example] Using model: #{model}" if verbose

    # Replace this with your actual AI call
    # Example with OpenAI:
    #
    # client = OpenAI::Client.new
    # response = client.chat(
    #   model: model,
    #   temperature: hooks.parameters[:temperature],
    #   messages: [{ role: "user", content: input }]
    # )
    # response.dig("choices", 0, "message", "content")

    # For this example, just echo the input
    "Processed: #{input}"
  end

  # Scorers evaluate the output
  scores [
    # Lambda scorer - receives input, output, expected
    ->(input:, output:, expected:, **) {
      # Check if output contains the input
      output.to_s.include?(input.to_s) ? 1.0 : 0.0
    }
  ]

  # Optional: project and experiment names
  project_name "examples"
  experiment_name "example-evaluator"
end

# Second example: a scorer with a name
class AccuracyScorer
  def name
    "accuracy"
  end

  def call(input:, output:, expected:, **)
    return nil unless expected
    (output.to_s.strip == expected.to_s.strip) ? 1.0 : 0.0
  end
end

Braintrust::Remote.evaluator("Sentiment Classifier") do
  parameters do
    string :model, default: "gpt-4"
    number :temperature, default: 0.0, min: 0.0, max: 1.0
  end

  task do |input, hooks|
    # Stub implementation - replace with real sentiment analysis
    case input.to_s.downcase
    when /love|great|amazing|wonderful|excellent/
      "positive"
    when /hate|terrible|awful|bad|horrible/
      "negative"
    else
      "neutral"
    end
  end

  scores [AccuracyScorer.new]

  project_name "examples"
  experiment_name "sentiment"
end
