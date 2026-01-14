# Braintrust Remote Eval Server

A standalone Rack server for running Braintrust remote evaluations. Connect to this server from the Braintrust Playground to run evaluations against your local code.

## Quick Start

```bash
cd examples/remote_server
bundle install
bundle exec puma -C puma.rb
```

The server starts on `http://127.0.0.1:8300`.

## Structure

```
examples/remote_server/
├── config.ru                    # Rack config & startup
├── puma.rb                      # Puma server config
├── Gemfile                      # Dependencies
├── evaluators/
│   └── example_eval.rb          # Your evaluators go here
└── lib/braintrust/
    ├── dev_server.rb            # Server entry point
    └── dev_server/
        ├── app.rb               # Main Rack app
        ├── sse.rb               # SSE streaming helpers
        └── middleware/
            ├── cors.rb          # CORS middleware
            └── authorization.rb # Auth middleware
```

## Creating Evaluators

Add evaluator files to the `evaluators/` directory:

```ruby
# evaluators/my_evaluator.rb
Braintrust::Remote.evaluator("My Evaluator") do
  task do |input, hooks|
    # Your evaluation logic here
    result = call_your_llm(input)
    { output: result }
  end

  scores do
    # Define scoring functions
  end

  parameters do
    string :model, default: "gpt-4"
    number :temperature, default: 0.7
  end
end
```

## Endpoints

| Endpoint | Method | Auth | Description |
|----------|--------|------|-------------|
| `/` | GET | No | Health check |
| `/list` | GET | Yes | List available evaluators |
| `/eval` | POST | Yes | Run an evaluation |

## Authentication

The `/list` and `/eval` endpoints require these headers:

- `X-BT-Auth-Token` — Your Braintrust API key
- `X-BT-Org-Name` — Your organization name

## Environment Variables

The following environment variables can be set to configure the server and SDK behavior:

### Core Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `BRAINTRUST_API_KEY` | No* | — | Your Braintrust API key. *Not required for the server itself (passed via headers), but needed if your evaluators use the SDK directly. |
| `BRAINTRUST_ORG_NAME` | No | — | Default organization name. Overridden by `X-BT-Org-Name` header. |
| `BRAINTRUST_DEFAULT_PROJECT` | No | — | Default project name for evaluations. |
| `BRAINTRUST_APP_URL` | No | `https://www.braintrust.dev` | Braintrust web app URL. |
| `BRAINTRUST_API_URL` | No | `https://api.braintrust.dev` | Braintrust API URL. |

### CORS Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `WHITELISTED_ORIGIN` | No | — | Add a custom origin to the CORS whitelist. Useful for custom frontends or proxies. |

### Debugging & Tracing

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `BRAINTRUST_DEBUG` | No | — | Enable debug logging. Set to any value to enable. |
| `BRAINTRUST_ENABLE_TRACE_CONSOLE_LOG` | No | — | Enable OpenTelemetry trace output to console. Useful for debugging spans. |
| `BRAINTRUST_OTEL_FILTER_AI_SPANS` | No | `false` | Set to `true` to filter AI-related spans in OpenTelemetry output. |

### Example

```bash
# Enable debug logging and connect to a custom Braintrust instance
BRAINTRUST_DEBUG=1 \
BRAINTRUST_APP_URL=https://custom.braintrust.dev \
bundle exec puma -C puma.rb
```

## Connecting from Braintrust

1. Start the server: `bundle exec puma -C puma.rb`
2. Go to [braintrust.dev](https://www.braintrust.dev)
3. Open the Playground
4. Connect to `http://localhost:8300`

---

## Rails Integration

If you'd prefer to add Braintrust eval endpoints to an existing Rails application instead of running a standalone server, follow these steps:

### 1. Add the gem

```ruby
# Gemfile
gem "braintrust"
gem "rack-cors"  # For CORS support
```

### 2. Create the controller

```ruby
# app/controllers/braintrust/evaluators_controller.rb
# frozen_string_literal: true

module Braintrust
  class EvaluatorsController < ActionController::API
    include ActionController::Live # For SSE streaming

    before_action :authenticate_braintrust!

    # GET /braintrust/list
    def index
      render json: evaluator_list
    end

    # POST /braintrust/eval
    def run
      evaluator = Remote.evaluators[params[:name]]

      unless evaluator
        render json: { error: "Evaluator '#{params[:name]}' not found" }, status: :not_found
        return
      end

      if params[:stream]
        stream_response(evaluator)
      else
        sync_response(evaluator)
      end
    end

    private

    def evaluator_list
      Remote.evaluators.transform_values do |evaluator|
        {
          parameters: evaluator.parameters_to_json_schema,
          scores: evaluator.scorer_info
        }
      end
    end

    def authenticate_braintrust!
      token = request.headers["X-BT-Auth-Token"]
      head :unauthorized unless token.present?
    end

    def braintrust_state
      @braintrust_state ||= State.new(
        api_key: request.headers["X-BT-Auth-Token"],
        org_name: request.headers["X-BT-Org-Name"],
        enable_tracing: false
      )
    end

    def build_runner(evaluator, stream_callback: nil)
      Remote::EvalRunner.new(
        evaluator,
        state: braintrust_state,
        parameters: params[:parameters]&.to_unsafe_h || {},
        no_send_logs: params[:parent].present?,
        parent: params[:parent],
        dataset_id: params.dig(:data, :dataset_id),
        stream_callback: stream_callback
      )
    end

    def parsed_data
      return [] unless params[:data]

      items = params[:data].is_a?(Array) ? params[:data] : params[:data][:data]
      items&.map { |item| Remote::EvalCase.from_hash(item.to_unsafe_h) } || []
    end

    def run_options
      {
        experiment_name: params[:experiment_name],
        project_id: params[:project_id]
      }
    end

    def sync_response(evaluator)
      runner = build_runner(evaluator)
      summary = runner.run(data: parsed_data, **run_options)
      render json: summary
    end

    def stream_response(evaluator)
      response.headers["Content-Type"] = "text/event-stream"
      response.headers["Cache-Control"] = "no-cache"
      response.headers["Connection"] = "keep-alive"
      response.headers["X-Accel-Buffering"] = "no"

      runner = build_runner(evaluator, stream_callback: method(:write_progress_event))

      summary = runner.run(data: parsed_data, **run_options)
      response.stream.write(Remote::SSE.serialize_event("summary", summary))
    rescue => e
      Rails.logger.error "Braintrust eval error: #{e.message}"
      response.stream.write(Remote::SSE.serialize_event("error", { error: e.message }))
    ensure
      response.stream.write(Remote::SSE.serialize_event("done", nil))
      response.stream.close
    end

    def write_progress_event(event)
      return unless event[:object_type] == "task"

      response.stream.write(Remote::SSE.serialize_event("progress", event))
    rescue IOError
      # Client disconnected
    end
  end
end
```

### 3. Create the initializer

```ruby
# config/initializers/braintrust_evaluators.rb
require "braintrust/remote"

Rails.application.config.after_initialize do
  evaluator_dir = Rails.root.join("app/evaluators")

  if evaluator_dir.exist?
    Dir[evaluator_dir.join("**/*.rb")].sort.each { |f| require f }
    Rails.logger.info "Loaded #{Braintrust::Remote.evaluators.size} Braintrust evaluator(s)"
  end
end
```

### 4. Add routes

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # ... your existing routes ...

  namespace :braintrust do
    get "list", to: "evaluators#index"
    post "eval", to: "evaluators#run"
  end
end
```

### 5. Configure CORS

```ruby
# config/initializers/cors.rb
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins(
      /\.braintrust\.dev\z/,
      /\Ahttp:\/\/localhost:\d+\z/,
      /\Ahttp:\/\/127\.0\.0\.1:\d+\z/
    )

    resource "/braintrust/*",
      headers: :any,
      methods: [:get, :post, :options],
      expose: %w[x-bt-cursor x-bt-span-id],
      credentials: true
  end
end
```

### 6. Create evaluators

```ruby
# app/evaluators/my_evaluator.rb
Braintrust::Remote.evaluator("My Evaluator") do
  task do |input, hooks|
    # Your evaluation logic
  end

  scores [...]

  parameters do
    string :model, default: "gpt-4"
  end
end
```

### 7. Connect from Braintrust

1. Start your Rails server: `rails server -p 3000`
2. Go to [braintrust.dev](https://www.braintrust.dev)
3. Open the Playground
4. Connect to `http://localhost:3000/braintrust`
