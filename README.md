# Braintrust Ruby SDK

[![Gem Version](https://img.shields.io/gem/v/braintrust.svg)](https://rubygems.org/gems/braintrust)
[![Documentation](https://img.shields.io/badge/docs-gemdocs.org-blue.svg)](https://gemdocs.org/gems/braintrust/)
![Beta](https://img.shields.io/badge/status-beta-yellow)

This is the official Ruby SDK for [Braintrust](https://www.braintrust.dev), for tracing and evaluating your AI applications.

*NOTE: This SDK is currently in BETA status and APIs may change between minor versions.*

- [Quick Start](#quick-start)
- [Installation](#installation)
  - [Setup script](#setup-script)
  - [CLI Command](#cli-command)
  - [Braintrust.init](#braintrustinit)
  - [Environment variables](#environment-variables)
- [Tracing](#tracing)
  - [Supported providers](#supported-providers)
  - [Manually applying instrumentation](#manually-applying-instrumentation)
  - [Creating custom spans](#creating-custom-spans)
  - [Attachments](#attachments)
  - [Viewing traces](#viewing-traces)
- [Evals](#evals)
  - [Datasets](#datasets)
  - [Remote scorers](#remote-scorers)
  - [Remote Evaluation / Playground Integration](#remote-evaluation--playground-integration)
  - [Rails Integration](#rails-integration)
- [Documentation](#documentation)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
- [License](#license)

## Quick Start

Add to your Gemfile:

```ruby
gem "braintrust", require: "braintrust/setup"
```

Set your API key and install:

```bash
export BRAINTRUST_API_KEY="your-api-key"
bundle install
```

Your LLM calls are now automatically traced. View them at [braintrust.dev](https://www.braintrust.dev).

## Installation

The SDK also offers additional setup options for a variety of applications.

|                                        | What it looks like                  | When to Use                                                                 |
| -------------------------------------- | ----------------------------------- | --------------------------------------------------------------------------- |
| [**Setup script**](#setup-script)      | `require 'braintrust/setup'`        | You'd like to automatically setup the SDK at load time.                     |
| [**CLI command**](#cli-command)        | `braintrust exec -- ruby app.rb`    | You prefer not to modify the application source code.                       |
| [**Braintrust.init**](#braintrustinit) | Call `Braintrust.init` in your code | You need to control when setup occurs, or require customized configuration. |

See [our examples](./examples/setup/README.md) for more detail.

### Setup script

For most applications, we recommend adding `require: "braintrust/setup"` to your `Gemfile` or an initializer file in your Ruby application to automatically setup the SDK. This will automatically apply instrumentation to all available LLM libraries.

You can use [environment variables](#environment-variables) to configure behavior.

### CLI Command

You can use this CLI command to instrument any Ruby application without modifying the source code.

First, make sure the gem is installed on the system:

```bash
gem install braintrust
```

Then wrap the start up command of any Ruby application to apply:

```bash
braintrust exec -- ruby app.rb
braintrust exec -- bundle exec rails server
braintrust exec --only openai -- ruby app.rb
```

You can use [environment variables](#environment-variables) to configure behavior.

---

*NOTE: Installing a package at the system-level does not guarantee compatibility with all Ruby applications on that system; conflicts with dependencies can arise.*

For stronger assurance of compatibility, we recommend either:

- Installing via the application's `Gemfile` and `bundle install` when possible.
- **OR** for OCI/Docker deployments, `gem install braintrust` when building images in your CI/CD pipeline (and verifying their safe function.)

---

### Braintrust.init

For more control over when auto-instrumentation is applied:

```ruby
require "braintrust"

Braintrust.init
```

**Options:**

| Option            | Default                                  | Description                                                                 |
| ----------------- | ---------------------------------------- | --------------------------------------------------------------------------- |
| `api_key`         | `ENV['BRAINTRUST_API_KEY']`              | API key                                                                     |
| `auto_instrument` | `true`                                   | `true`, `false`, or Hash with `:only`/`:except` keys to filter integrations |
| `blocking_login`  | `false`                                  | Block until login completes (async login when `false`)                      |
| `default_project` | `ENV['BRAINTRUST_DEFAULT_PROJECT']`      | Default project for spans                                                   |
| `enable_tracing`  | `true`                                   | Enable OpenTelemetry tracing                                                |
| `filter_ai_spans` | `ENV['BRAINTRUST_OTEL_FILTER_AI_SPANS']` | Only export AI-related spans                                                |
| `org_name`        | `ENV['BRAINTRUST_ORG_NAME']`             | Organization name                                                           |
| `set_global`      | `true`                                   | Set as global state. Set to `false` for isolated instances                  |

**Example with options:**

```ruby
Braintrust.init(
  default_project: "my-project",
  auto_instrument: { only: [:openai] }
)
```

### Environment variables

| Variable                          | Description                                                               |
| --------------------------------- | ------------------------------------------------------------------------- |
| `BRAINTRUST_API_KEY`              | Required. Your Braintrust API key                                         |
| `BRAINTRUST_API_URL`              | Braintrust API URL (default: `https://api.braintrust.dev`)                |
| `BRAINTRUST_APP_URL`              | Braintrust app URL (default: `https://www.braintrust.dev`)                |
| `BRAINTRUST_AUTO_INSTRUMENT`      | Set to `false` to disable auto-instrumentation                            |
| `BRAINTRUST_DEBUG`                | Set to `true` to enable debug logging                                     |
| `BRAINTRUST_DEFAULT_PROJECT`      | Default project for spans                                                 |
| `BRAINTRUST_INSTRUMENT_EXCEPT`    | Comma-separated list of integrations to skip                              |
| `BRAINTRUST_INSTRUMENT_ONLY`      | Comma-separated list of integrations to enable (e.g., `openai,anthropic`) |
| `BRAINTRUST_ORG_NAME`             | Organization name                                                         |
| `BRAINTRUST_OTEL_FILTER_AI_SPANS` | Set to `true` to only export AI-related spans                             |

## Tracing

### Supported providers

The SDK automatically instruments these LLM libraries:

| Provider  | Gem           | Versions | Integration Name | Examples                                        |
| --------- | ------------- | -------- | ---------------- | ----------------------------------------------- |
| Anthropic | `anthropic`   | >= 0.3.0 | `:anthropic`     | [Link](./examples/contrib/anthropic.rb)   |
| OpenAI    | `openai`      | >= 0.1.0 | `:openai`        | [Link](./examples/contrib/openai.rb)      |
|           | `ruby-openai` | >= 7.0.0 | `:ruby_openai`   | [Link](./examples/contrib/ruby-openai.rb) |
| Multiple  | `ruby_llm`    | >= 1.8.0 | `:ruby_llm`      | [Link](./examples/contrib/ruby_llm.rb)    |

### Manually applying instrumentation

For fine-grained control, disable auto-instrumentation and instrument specific clients:

```ruby
require "braintrust"
require "openai"

Braintrust.init(auto_instrument: false) # Or BRAINTRUST_AUTO_INSTRUMENT=false

# Instrument all OpenAI clients
Braintrust.instrument!(:openai)

# OR instrument a single client
client = OpenAI::Client.new
Braintrust.instrument!(:openai, target: client)
```

### Creating custom spans

Wrap business logic in spans to see it in your traces:

```ruby
tracer = OpenTelemetry.tracer_provider.tracer("my-app")

tracer.in_span("process-request") do |span|
  span.set_attribute("user.id", user_id)

  # LLM calls inside here are automatically nested under this span
  response = client.chat.completions.create(...)
end
```

### Attachments

Log binary data (images, PDFs, audio) in your traces:

```ruby
require "braintrust/trace/attachment"

att = Braintrust::Trace::Attachment.from_file("image/png", "./photo.png")

# Use in messages (OpenAI/Anthropic format)
messages = [
  {
    role: "user",
    content: [
      {type: "text", text: "What's in this image?"},
      att.to_h
    ]
  }
]

# Log to span
span.set_attribute("braintrust.input_json", JSON.generate(messages))
```

Create attachments from various sources:

```ruby
Braintrust::Trace::Attachment.from_bytes("image/jpeg", image_data)
Braintrust::Trace::Attachment.from_file("application/pdf", "./doc.pdf")
Braintrust::Trace::Attachment.from_url("https://example.com/image.png")
```

See example: [trace_attachments.rb](./examples/trace/trace_attachments.rb)

### Viewing traces

Get a permalink to any span:

```ruby
tracer = OpenTelemetry.tracer_provider.tracer("my-app")

tracer.in_span("my-operation") do |span|
  # your code here
  puts "View trace at: #{Braintrust::Trace.permalink(span)}"
end
```

## Evals

Run evaluations against your AI systems:

```ruby
require "braintrust"

Braintrust.init

Braintrust::Eval.run(
  project: "my-project",
  experiment: "classifier-v1",
  cases: [
    {input: "apple", expected: "fruit"},
    {input: "carrot", expected: "vegetable"}
  ],
  task: ->(input) { classify(input) },
  scorers: [
    ->(input, expected, output) { output == expected ? 1.0 : 0.0 }
  ]
)
```

### Datasets

Load test cases from a Braintrust dataset:

```ruby
Braintrust::Eval.run(
  project: "my-project",
  dataset: "my-dataset",
  task: ->(input) { classify(input) },
  scorers: [...]
)
```

### Remote scorers

Use scoring functions defined in Braintrust:

```ruby
Braintrust::Eval.run(
  project: "my-project",
  cases: [...],
  task: ->(input) { ... },
  scorers: [
    Braintrust::Scorer.remote("my-project", "accuracy-scorer")
  ]
)
```

See examples: [eval.rb](./examples/eval.rb), [dataset.rb](./examples/eval/dataset.rb), [remote_functions.rb](./examples/eval/remote_functions.rb)

### Remote Evaluation / Playground Integration

Define evaluators in Ruby and run them from the Braintrust playground. This allows you to use your existing Ruby code, Rails models, and services in evaluations.

#### 1. Define an Evaluator

```ruby
# app/evaluators/my_eval.rb
require "braintrust"
require "braintrust/remote"

Braintrust::Remote.evaluator("Customer Support Quality") do
  # Data source - can be array, lambda, or dataset reference
  data [
    { input: "How do I reset my password?", expected: "Go to settings..." },
    { input: "What's your refund policy?", expected: "We offer 30-day..." }
  ]

  # Task function - runs your AI/logic on each input
  task do |input, hooks|
    # Use hooks.parameters to access playground-configurable params
    model = hooks.parameters[:model]
    prompt = hooks.parameters[:system_prompt]

    # Call your AI service
    response = MyAIService.respond(input, model: model, prompt: prompt)
    response.text
  end

  # Scorers - evaluate the output
  scores [
    ->(input:, output:, expected:, **) { output.include?(expected) ? 1.0 : 0.0 }
  ]

  # Parameters - configurable in Braintrust playground
  parameters do
    prompt :system_prompt,
           default: { messages: [{ role: "system", content: "You are helpful." }] },
           description: "System prompt for the AI"

    string :model,
           default: "gpt-4o",
           description: "Model to use"

    number :temperature,
           default: 0.7,
           min: 0.0,
           max: 2.0,
           description: "Sampling temperature"
  end
end
```

#### 2. Build a Server

The gem provides PORO classes for defining evaluators. You'll need to build a simple HTTP server
that exposes `/list` and `/eval` endpoints. See [docs/REMOTE_EVALS.md](./docs/REMOTE_EVALS.md) for
complete guidance, including:

- Minimal Rack server example
- Rails integration
- CORS configuration
- SSE streaming

Or check out the ready-to-use examples:

```bash
# Standalone Rack server
cd examples/remote_server
bundle install
bundle exec puma -p 8300
```

#### 3. Connect from Braintrust Playground

1. In Braintrust, go to your project → Configuration → Remote evals
2. Add remote eval source: `http://localhost:8300`
3. Open a playground, select "Remote eval" as task type
4. Choose your evaluator and configure parameters

### Rails Integration

See [examples/remote_server/README.md](./examples/remote_server/README.md#rails-integration) for a complete Rails integration guide including:

- Controller for `/braintrust/list` and `/braintrust/eval` endpoints
- SSE streaming support
- CORS configuration
- Evaluator loading from `app/evaluators/`

Your evaluators can use Rails models and services:

```ruby
# app/evaluators/ticket_quality_eval.rb
Braintrust::Remote.evaluator("Ticket Resolution Quality") do
  task do |input, hooks|
    ticket = SupportTicket.new(question: input)
    TicketResolver.new(model: hooks.parameters[:model]).resolve(ticket).response_text
  end

  scores [ResolutionQualityScorer]

  parameters do
    string :model, default: "gpt-4o"
  end
end
```

## Documentation

- [Braintrust Documentation](https://www.braintrust.dev/docs)
- [API Reference](https://gemdocs.org/gems/braintrust/)

## Troubleshooting

#### No traces after adding `require 'braintrust/setup'` to the Gemfile

First verify there are no errors in your logs after running with `BRAINTRUST_DEBUG=true` set.

Your application needs the following for this to work:

```ruby
require 'bundler/setup'
Bundler.require
```

It is present by default in Rails applications, but may not be in Sinatra, Rack, or other applications.

Alternatively, you can add `require 'braintrust/setup'` to your application initialization files.

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md) for development setup and guidelines.

## License

Apache License 2.0 - see [LICENSE](./LICENSE).
