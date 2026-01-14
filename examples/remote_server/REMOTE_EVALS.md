# Remote Evaluations Guide

This guide explains how to create evaluators that integrate with the Braintrust Playground for interactive testing and debugging.

## Table of Contents

1. [Overview](#overview)
2. [Defining Evaluators](#defining-evaluators)
3. [Parameters DSL](#parameters-dsl)
4. [Server Requirements](#server-requirements)
5. [Minimal Rack Server](#minimal-rack-server)
6. [Rails Integration](#rails-integration)
7. [CORS Configuration](#cors-configuration)
8. [Authentication](#authentication)
9. [Security](#security)
10. [SSE Streaming](#sse-streaming)
11. [Connecting to Braintrust](#connecting-to-braintrust)
12. [Troubleshooting](#troubleshooting)

---

## Overview

Remote evaluations let you run your Ruby evaluation code directly from the Braintrust Playground. This enables:

- **Interactive testing**: Run evaluations with different inputs without redeploying
- **Parameter tuning**: Adjust model parameters and see results in real-time
- **Debugging**: Inspect outputs and scores as evaluations run

### Architecture

```
┌──────────────────────────────────────────────────────────┐
│               Braintrust Playground                      │
│                   (Browser UI)                           │
└─────────────────────────┬────────────────────────────────┘
                          │  HTTP (CORS)
                          │  Headers: x-bt-auth-token, x-bt-org-name
                          ▼
┌──────────────────────────────────────────────────────────┐
│                 Your Ruby Server                         │
│  ┌─────────────────────────────────────────────────────┐ │
│  │  GET /list                                          │ │
│  │  Returns: evaluator names, parameters, scorers      │ │
│  └─────────────────────────────────────────────────────┘ │
│  ┌─────────────────────────────────────────────────────┐ │
│  │  POST /eval                                         │ │
│  │  Runs evaluator, streams results via SSE            │ │
│  └─────────────────────────────────────────────────────┘ │
└─────────────────────────┬────────────────────────────────┘
                          │
                          ▼
┌──────────────────────────────────────────────────────────┐
│              Braintrust::Remote POROs                    │
│  ┌────────────────┐ ┌────────────────┐ ┌──────────────┐  │
│  │   Evaluator    │ │   EvalRunner   │ │     SSE      │  │
│  │   (DSL)        │ │   (Executor)   │ │  (Streaming) │  │
│  └────────────────┘ └────────────────┘ └──────────────┘  │
└──────────────────────────────────────────────────────────┘
```

### What's in the Gem

The `braintrust` gem provides PORO (Plain Old Ruby Object) classes for:

| Class | Purpose |
|-------|---------|
| `Braintrust::Remote::Evaluator` | DSL for defining evaluators |
| `Braintrust::Remote::EvalRunner` | Executes evaluations |
| `Braintrust::Remote::EvalCase` | Data structure for input/expected/metadata |
| `Braintrust::Remote::EvalHooks` | Hooks passed to task functions |
| `Braintrust::Remote::Parameters` | Parameter validation and schemas |
| `Braintrust::Remote::SSE` | SSE event serialization |

You provide the HTTP server (Rack, Rails, etc.) and wire up the endpoints.

---

## Defining Evaluators

Evaluators are defined using a simple DSL:

```ruby
require "braintrust"
require "braintrust/remote"

Braintrust::Remote.evaluator("Sentiment Classifier") do
  # Define the task function (required)
  # This is called for each evaluation case
  task do |input, hooks|
    model = hooks.parameters[:model]
    temperature = hooks.parameters[:temperature]
    
    # Your AI/LLM call here
    response = OpenAI::Client.new.chat(
      model: model,
      temperature: temperature,
      messages: [
        { role: "user", content: "Classify sentiment: #{input}" }
      ]
    )
    
    response.dig("choices", 0, "message", "content")
  end

  # Define scorers (optional but recommended)
  scores [
    # Lambda scorer
    ->(input:, output:, expected:, **) {
      output&.downcase&.include?(expected&.downcase) ? 1.0 : 0.0
    },
    
    # Or use a scorer class
    MyCustomScorer.new
  ]

  # Define configurable parameters (optional)
  parameters do
    string :model, default: "gpt-4", description: "Model to use"
    number :temperature, default: 0.7, min: 0, max: 2
  end

  # Project configuration (optional)
  project_name "my-project"
  experiment_name "sentiment-experiments"
end
```

### Accessing Registered Evaluators

```ruby
# Get all registered evaluators
Braintrust::Remote.evaluators
# => {"Sentiment Classifier" => #<Evaluator>, ...}

# Clear registry (useful for testing)
Braintrust::Remote.clear_evaluators!
```

### Evaluator Methods for Server Integration

```ruby
evaluator = Braintrust::Remote.evaluators["Sentiment Classifier"]

# For /list endpoint - JSON schema for parameters
evaluator.parameters_to_json_schema
# => {
#      model: { type: "data", schema: { type: "string" }, default: "gpt-4" },
#      temperature: { type: "data", schema: { type: "number", minimum: 0, maximum: 2 }, default: 0.7 }
#    }

# For /list endpoint - scorer info
evaluator.scorer_info
# => [{ name: "scorer_0" }, { name: "MyCustomScorer" }]

# For /eval endpoint - run evaluation
runner = Braintrust::Remote::EvalRunner.new(evaluator, state: braintrust_state, parameters: params)
summary = runner.run(data: eval_cases)
```

---

## Parameters DSL

The parameters DSL lets you define configurable values that users can adjust in the playground.

### Available Parameter Types

```ruby
parameters do
  # String parameter
  string :model, 
    default: "gpt-4",
    description: "Model to use for inference"
  
  # Number (float) parameter
  number :temperature,
    default: 0.7,
    min: 0.0,
    max: 2.0,
    description: "Sampling temperature"
  
  # Integer parameter
  integer :max_tokens,
    default: 100,
    min: 1,
    max: 4096
  
  # Boolean parameter
  boolean :verbose,
    default: false,
    description: "Enable verbose output"
  
  # Enum (dropdown) parameter
  enum :style,
    values: ["concise", "detailed", "technical"],
    default: "concise"
  
  # Array parameter
  array :stop_sequences,
    items: "string",
    default: ["\n", "END"]
  
  # Prompt parameter (special - links to Braintrust prompts)
  prompt :system_prompt,
    description: "System prompt to use"
end
```

### Accessing Parameters in Tasks

```ruby
task do |input, hooks|
  model = hooks.parameters[:model]
  temp = hooks.parameters[:temperature]
  verbose = hooks.parameters[:verbose]
  
  puts "Using model: #{model}" if verbose
  # ...
end
```

---

## Server Requirements

Your server needs to implement two endpoints:

### GET /list

Returns available evaluators and their schemas.

**Response:**
```json
{
  "Sentiment Classifier": {
    "parameters": {
      "model": {
        "type": "data",
        "schema": { "type": "string" },
        "default": "gpt-4"
      }
    },
    "scores": [
      { "name": "accuracy" }
    ]
  }
}
```

### POST /eval

Runs an evaluation and returns results (optionally via SSE streaming).

**Request:**
```json
{
  "name": "Sentiment Classifier",
  "data": [
    { "input": "I love this!", "expected": "positive" },
    { "input": "This is terrible", "expected": "negative" }
  ],
  "parameters": {
    "model": "gpt-4",
    "temperature": 0.5
  },
  "stream": true,
  "parent": "optional-span-id",
  "project_id": "optional-project-id"
}
```

**Response (non-streaming):**
```json
{
  "experimentName": "sentiment-experiments-2024-01-15",
  "results": [...],
  "scores": { "accuracy": { "score": 0.85 } }
}
```

**Response (streaming):** SSE events (see [SSE Streaming](#sse-streaming))

---

## Minimal Rack Server

Here's a minimal server implementation (~150 lines):

```ruby
# config.ru
require "json"
require "braintrust"
require "braintrust/remote"

# Load your evaluators
Dir["./evaluators/**/*.rb"].each { |f| require f }

class BraintrustServer
  def call(env)
    request = Rack::Request.new(env)
    
    case [request.request_method, request.path]
    when ["GET", "/"]
      health_check
    when ["GET", "/list"]
      list_evaluators(request)
    when ["POST", "/eval"]
      run_evaluation(request, env)
    else
      not_found
    end
  rescue => e
    error_response(e)
  end

  private

  def health_check
    [200, { "Content-Type" => "text/plain" }, ["Braintrust Dev Server"]]
  end

  def list_evaluators(request)
    return unauthorized unless authorized?(request)
    
    list = Braintrust::Remote.evaluators.transform_values do |eval|
      {
        parameters: eval.parameters_to_json_schema,
        scores: eval.scorer_info
      }
    end
    
    json_response(list)
  end

  def run_evaluation(request, env)
    return unauthorized unless authorized?(request)
    
    body = JSON.parse(request.body.read)
    evaluator = Braintrust::Remote.evaluators[body["name"]]
    
    return not_found("Evaluator not found") unless evaluator
    
    data = parse_eval_data(body["data"])
    params = body["parameters"] || {}
    stream = body["stream"] == true
    parent = body["parent"]
    
    state = create_state(request)
    
    runner = Braintrust::Remote::EvalRunner.new(
      evaluator,
      state: state,
      parameters: params,
      no_send_logs: !parent.nil?,
      parent: parent,
      dataset_id: body.dig("data", "dataset_id")
    )
    
    if stream && env["rack.hijack"]
      stream_evaluation(runner, data, body, env)
    else
      sync_evaluation(runner, data, body)
    end
  end

  def sync_evaluation(runner, data, body)
    summary = runner.run(
      data: data,
      experiment_name: body["experiment_name"],
      project_id: body["project_id"]
    )
    json_response(summary)
  end

  def stream_evaluation(runner, data, body, env)
    env["rack.hijack"].call
    io = env["rack.hijack_io"]
    
    write_sse_headers(io)
    
    begin
      # Create runner with streaming callback
      streaming_runner = Braintrust::Remote::EvalRunner.new(
        runner.evaluator,
        state: runner.state,
        parameters: runner.parameters,
        stream_callback: ->(event) {
          if event[:object_type] == "task"
            io.write(Braintrust::Remote::SSE.serialize_event("progress", event))
            io.flush
          end
        },
        no_send_logs: !body["parent"].nil?,
        parent: body["parent"],
        dataset_id: body.dig("data", "dataset_id")
      )
      
      summary = streaming_runner.run(
        data: data,
        experiment_name: body["experiment_name"],
        project_id: body["project_id"]
      )
      
      io.write(Braintrust::Remote::SSE.serialize_event("summary", summary))
    rescue => e
      io.write(Braintrust::Remote::SSE.serialize_event("error", { error: e.message }))
    ensure
      io.write(Braintrust::Remote::SSE.serialize_event("done", nil))
      io.flush
      io.close
    end
    
    [-1, {}, []] # Rack hijack sentinel
  end

  def write_sse_headers(io)
    io.write([
      "HTTP/1.1 200 OK",
      "Content-Type: text/event-stream; charset=utf-8",
      "Cache-Control: no-cache",
      "Connection: keep-alive",
      "", ""
    ].join("\r\n"))
    io.flush
  end

  def parse_eval_data(data_spec)
    return [] unless data_spec
    items = data_spec.is_a?(Array) ? data_spec : data_spec["data"]
    items&.map { |item| Braintrust::Remote::EvalCase.from_hash(item) } || []
  end

  def create_state(request)
    Braintrust::State.new(
      api_key: request.get_header("HTTP_X_BT_AUTH_TOKEN"),
      org_name: request.get_header("HTTP_X_BT_ORG_NAME"),
      enable_tracing: false
    )
  end

  def authorized?(request)
    request.get_header("HTTP_X_BT_AUTH_TOKEN")&.length&.positive?
  end

  def json_response(data, status: 200)
    [status, { "Content-Type" => "application/json" }, [data.to_json]]
  end

  def unauthorized
    [401, { "Content-Type" => "application/json" }, ['{"error":"Unauthorized"}']]
  end

  def not_found(msg = "Not found")
    [404, { "Content-Type" => "application/json" }, [{ error: msg }.to_json]]
  end

  def error_response(e)
    [500, { "Content-Type" => "application/json" }, [{ error: e.message }.to_json]]
  end
end

# CORS middleware (see CORS Configuration section)
class CorsMiddleware
  ALLOWED_HEADERS = %w[
    Content-Type Authorization x-bt-auth-token x-bt-org-name x-bt-project-id x-bt-parent
  ].join(", ")

  def initialize(app)
    @app = app
  end

  def call(env)
    origin = env["HTTP_ORIGIN"]
    
    if env["REQUEST_METHOD"] == "OPTIONS"
      [200, cors_headers(origin), [""]]
    else
      status, headers, body = @app.call(env)
      [status, headers.merge(cors_headers(origin)), body]
    end
  end

  private

  def cors_headers(origin)
    {
      "Access-Control-Allow-Origin" => allowed_origin?(origin) ? origin : "*",
      "Access-Control-Allow-Methods" => "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers" => ALLOWED_HEADERS,
      "Access-Control-Allow-Credentials" => "true",
      "Access-Control-Max-Age" => "86400"
    }
  end

  def allowed_origin?(origin)
    return false unless origin
    origin.include?("braintrust.dev") ||
      origin.start_with?("http://localhost:") ||
      origin.start_with?("http://127.0.0.1:")
  end
end

use CorsMiddleware
run BraintrustServer.new
```

### Running with Puma

```bash
# Gemfile
gem "rack", ">= 3.0"
gem "puma", ">= 6.0"
gem "braintrust"

# Start server
bundle exec puma config.ru -p 8300 -t 1:5
```

---

## Rails Integration

### 1. Create an Initializer

```ruby
# config/initializers/braintrust_evaluators.rb
require "braintrust/remote"

Rails.application.config.after_initialize do
  # Load evaluators from a dedicated directory
  Dir[Rails.root.join("app/evaluators/**/*.rb")].sort.each { |f| require f }
  
  Rails.logger.info "Loaded #{Braintrust::Remote.evaluators.size} Braintrust evaluator(s)"
end
```

### 2. Create a Controller

```ruby
# app/controllers/braintrust/evaluators_controller.rb
module Braintrust
  class EvaluatorsController < ActionController::API
    before_action :authenticate_braintrust!
    
    # GET /braintrust/list
    def index
      render json: evaluator_list
    end

    # POST /braintrust/eval
    def run
      evaluator = Remote.evaluators[params[:name]]
      return render json: { error: "Evaluator not found" }, status: :not_found unless evaluator

      if params[:stream]
        stream_response(evaluator)
      else
        sync_response(evaluator)
      end
    end

    private

    def evaluator_list
      Remote.evaluators.transform_values do |eval|
        {
          parameters: eval.parameters_to_json_schema,
          scores: eval.scorer_info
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
      response.stream.write(Remote::SSE.serialize_event("error", { error: e.message }))
    ensure
      response.stream.write(Remote::SSE.serialize_event("done", nil))
      response.stream.close
    end

    def write_progress_event(event)
      if event[:object_type] == "task"
        response.stream.write(Remote::SSE.serialize_event("progress", event))
      end
    end
  end
end
```

### 3. Add Routes

```ruby
# config/routes.rb
Rails.application.routes.draw do
  namespace :braintrust do
    get "list", to: "evaluators#index"
    post "eval", to: "evaluators#run"
  end
end
```

### 4. Configure CORS

```ruby
# config/initializers/cors.rb
# Using rack-cors gem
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
      expose: %w[x-bt-cursor x-bt-span-id x-bt-span-export],
      credentials: true
  end
end
```

### 5. Define Evaluators

```ruby
# app/evaluators/sentiment_evaluator.rb
Braintrust::Remote.evaluator("Sentiment Analysis") do
  task do |input, hooks|
    SentimentService.classify(input, model: hooks.parameters[:model])
  end

  scores [SentimentScorer.new]

  parameters do
    string :model, default: "gpt-4"
    number :temperature, default: 0.7, min: 0, max: 2
  end
end
```

---

## CORS Configuration

The Braintrust Playground runs in a browser and needs CORS headers to communicate with your server.

### Required Headers

| Header | Value |
|--------|-------|
| `Access-Control-Allow-Origin` | The requesting origin (or `*`) |
| `Access-Control-Allow-Methods` | `GET, POST, OPTIONS` |
| `Access-Control-Allow-Headers` | `Content-Type, x-bt-auth-token, x-bt-org-name, x-bt-project-id` |
| `Access-Control-Allow-Credentials` | `true` |
| `Access-Control-Expose-Headers` | `x-bt-cursor, x-bt-span-id, x-bt-span-export` |

### Allowed Origins

For security, validate that the origin is from Braintrust:

```ruby
def allowed_origin?(origin)
  return false unless origin
  
  # Production
  origin.end_with?(".braintrust.dev") ||
  origin == "https://www.braintrust.dev" ||
  # Development
  origin.start_with?("http://localhost:") ||
  origin.start_with?("http://127.0.0.1:")
end
```

### Preflight Requests

Handle `OPTIONS` requests separately:

```ruby
if request.method == "OPTIONS"
  [200, cors_headers, [""]]
end
```

---

## Authentication

The Braintrust Playground sends authentication via headers:

| Header | Description |
|--------|-------------|
| `X-BT-Auth-Token` | Braintrust API key |
| `X-BT-Org-Name` | Organization name |
| `X-BT-Project-ID` | Project ID (optional) |

### Basic Validation

```ruby
def authorized?(request)
  token = request.headers["X-BT-Auth-Token"]
  token.present? && token.length > 10
end
```

### Org Restriction

To restrict access to a specific organization:

```ruby
ALLOWED_ORG = ENV["BRAINTRUST_ALLOWED_ORG"]

def authorized?(request)
  return false unless token_valid?(request)
  
  if ALLOWED_ORG
    request.headers["X-BT-Org-Name"] == ALLOWED_ORG
  else
    true
  end
end
```

### Token Validation via API

For production, you may want to validate tokens:

```ruby
def validate_token(token, org_name)
  state = Braintrust::State.new(
    api_key: token,
    org_name: org_name,
    blocking_login: true
  )
  state.logged_in
rescue
  false
end
```

---

## Security

This section covers the security model for remote eval servers and how to properly protect your endpoint. For a detailed explanation of how Braintrust's security layers work, see [REMOTE_EVALS_ARCHITECTURE.md](./REMOTE_EVALS_ARCHITECTURE.md#security-considerations).

### Security Model Overview

Remote eval authentication has multiple security layers:

| Security Layer | What It Protects Against | Enforced By |
|----------------|-------------------------|-------------|
| **Token-to-org binding** | Someone with a different org's token trying to access your org | Braintrust API |
| **Org restriction** (optional) | Defense-in-depth for multi-org tokens or internal access control | Your server |
| **CORS** | Browser-based cross-origin attacks | Browser |
| **HTTPS** | Token interception in transit | TLS |

### Primary Protection: Token-to-Org Binding

The Braintrust API validates that a token has access to the specified organization during login. **You cannot spoof the `x-bt-org-name` header** because the Braintrust API only returns organizations the token actually has access to.

When you call `Braintrust::State.new` with `blocking_login: true`, the SDK:
1. Calls the Braintrust login API with the provided token
2. Receives a list of organizations the token has access to
3. Looks for the specified `org_name` in that list
4. **Raises an error if the org is not found**

```ruby
# This will fail if the token doesn't have access to "your-org"
state = Braintrust::State.new(
  api_key: attacker_token,
  org_name: "your-org",  # Attacker can't access this org
  blocking_login: true
)
# => Braintrust::Error: "Organization 'your-org' not found. Available: attacker-org"
```

### Defense-in-Depth: Server-Side Org Restriction

While token-to-org binding provides primary security, you should also implement server-side org restriction. This is built into the Ruby SDK:

```ruby
# Using DevServer.run
Braintrust::DevServer.run(
  evaluators: evaluators,
  host: "0.0.0.0",
  port: 8300,
  org_name: "your-org-name"  # 👈 Restricts to your org only
)

# Using DevServer.build_app (for Puma config or Rails mounting)
app = Braintrust::DevServer.build_app(
  evaluators,
  org_name: "your-org-name"  # 👈 Restricts to your org only
)
```

### Production Configuration

For production deployments, use environment variables:

```ruby
# config.ru
require_relative "lib/evaluators"

# Load org name from environment
allowed_org = ENV.fetch("BRAINTRUST_ALLOWED_ORG") do
  raise "BRAINTRUST_ALLOWED_ORG environment variable is required"
end

app = Braintrust::DevServer.build_app(
  load_evaluators,
  org_name: allowed_org
)

run app
```

```bash
# Start with org restriction
BRAINTRUST_ALLOWED_ORG="your-org-name" bundle exec puma -C puma.rb
```

### Custom Authorization Middleware

If you need custom authorization logic, you can implement your own middleware:

```ruby
class OrgRestrictionMiddleware
  ALLOWED_ORG = ENV["BRAINTRUST_ALLOWED_ORG"]

  def initialize(app)
    @app = app
  end

  def call(env)
    request = Rack::Request.new(env)
    
    # Skip auth for non-protected paths
    unless ["/list", "/eval"].include?(request.path)
      return @app.call(env)
    end

    org_name = request.get_header("HTTP_X_BT_ORG_NAME")
    
    if ALLOWED_ORG && org_name != ALLOWED_ORG
      return [
        403,
        { "Content-Type" => "application/json" },
        [{ error: "Organization '#{org_name}' is not allowed" }.to_json]
      ]
    end

    @app.call(env)
  end
end
```

### Security Best Practices

| Practice | Implementation |
|----------|----------------|
| **Enable org restriction** | Pass `org_name:` to `DevServer.run` or `DevServer.build_app` |
| **Use HTTPS in production** | Configure your reverse proxy (nginx, etc.) with TLS |
| **Bind to localhost for dev** | Use `host: "127.0.0.1"` (the default) |
| **Environment variables** | Use `ENV.fetch("BRAINTRUST_ALLOWED_ORG")` |
| **Network restrictions** | Use firewall rules, VPN, or IP allowlists |

---

## SSE Streaming

Server-Sent Events (SSE) enable real-time streaming of evaluation progress.

### Event Types

| Event | Description | Data |
|-------|-------------|------|
| `progress` | Per-case result | `{ output, scores, metadata, ... }` |
| `summary` | Final summary | `{ experimentName, results, scores }` |
| `error` | Error occurred | `{ error: "message" }` |
| `done` | Stream complete | `null` |

### Event Format

```
event: progress
data: {"output":"positive","scores":{"accuracy":1.0}}

event: summary
data: {"experimentName":"test","scores":{"accuracy":{"score":0.85}}}

event: done
data: 

```

### Using the SSE Helper

```ruby
require "braintrust/remote"

# Serialize an event
event_str = Braintrust::Remote::SSE.serialize_event("progress", {
  output: "positive",
  scores: { accuracy: 1.0 }
})
# => "event: progress\ndata: {\"output\":\"positive\",\"scores\":{\"accuracy\":1.0}}\n\n"

# SSE headers
headers = Braintrust::Remote::SSE::HEADERS
# => {"Content-Type"=>"text/event-stream; charset=utf-8", ...}
```

### Rack Hijack for True Streaming

For immediate event delivery, use Rack hijack:

```ruby
def stream_with_hijack(env)
  env["rack.hijack"].call
  io = env["rack.hijack_io"]
  
  # Write HTTP headers manually
  io.write("HTTP/1.1 200 OK\r\n")
  io.write("Content-Type: text/event-stream\r\n")
  io.write("Cache-Control: no-cache\r\n")
  io.write("\r\n")
  io.flush
  
  # Stream events
  yield ->(event_type, data) {
    io.write(Braintrust::Remote::SSE.serialize_event(event_type, data))
    io.flush
  }
ensure
  io.close
end
```

### Puma Configuration for SSE

```ruby
# config/puma.rb
workers 0            # Single process for SSE
threads 1, 5         # Multiple threads for concurrency
first_data_timeout -1  # Disable timeout for long-running SSE
environment "development"
```

---

## Connecting to Braintrust

### From the Playground

1. Go to [braintrust.dev](https://www.braintrust.dev)
2. Open the Playground
3. Click "Connect to dev server"
4. Enter your server URL (e.g., `http://localhost:8300`)
5. Your evaluators will appear in the dropdown

### Via CLI (if you build one)

```bash
# Example CLI implementation
ruby -r./evaluators -e '
  require "braintrust/remote"
  puts "Available evaluators:"
  Braintrust::Remote.evaluators.each { |name, _| puts "  - #{name}" }
'
```

---

## Troubleshooting

### "No evaluators found"

Ensure your evaluator files are loaded before the server starts:

```ruby
# Debug: print registered evaluators
puts "Registered evaluators: #{Braintrust::Remote.evaluators.keys}"
```

### CORS Errors

Check browser console. Common issues:
- Missing `Access-Control-Allow-Origin` header
- Missing `x-bt-auth-token` in `Access-Control-Allow-Headers`
- Preflight `OPTIONS` request returning non-200 status

### Streaming Not Working

SSE requires:
- `Content-Type: text/event-stream` header
- No response buffering (`X-Accel-Buffering: no` for nginx)
- Puma or another server that supports `rack.hijack`

### Connection Refused

Bind to all interfaces for external access:

```bash
puma config.ru -p 8300 -b tcp://0.0.0.0:8300
```

### Evaluator Errors

Enable debug logging:

```ruby
# In your server
begin
  result = runner.run(data: data)
rescue => e
  puts "Evaluation error: #{e.message}"
  puts e.backtrace.first(10).join("\n")
  raise
end
```

---

## Examples

See the `examples/` directory for complete implementations:

- `examples/remote_server/` - Standalone Rack server with evaluator examples
- `examples/remote_server/evaluators/` - Sample evaluator definitions

---

## API Reference

### Braintrust::Remote::Evaluator

```ruby
evaluator = Braintrust::Remote.evaluator("Name") do
  task { |input, hooks| ... }      # Required
  scores [...]                      # Optional
  parameters { ... }               # Optional
  project_name "name"              # Optional
  experiment_name "name"           # Optional
end

evaluator.name                     # => "Name"
evaluator.parameters_to_json_schema # => { param: { type: "data", ... } }
evaluator.scorer_info              # => [{ name: "scorer_0" }]
```

### Braintrust::Remote::EvalRunner

```ruby
runner = Braintrust::Remote::EvalRunner.new(
  evaluator,
  state: braintrust_state,         # Braintrust::State
  parameters: { model: "gpt-4" },  # Parameter values
  stream_callback: ->(e) { ... },  # Called for each result
  no_send_logs: false,             # Skip span logging
  parent: nil,                     # Parent span ID
  dataset_id: nil                  # Dataset ID
)

summary = runner.run(
  data: [EvalCase.new(input: "test")],
  experiment_name: "my-experiment",
  project_id: "project-uuid"
)
```

### Braintrust::Remote::EvalCase

```ruby
eval_case = Braintrust::Remote::EvalCase.new(
  input: "Hello",
  expected: "Hi",
  metadata: { source: "test" }
)

# From hash (e.g., from JSON)
eval_case = Braintrust::Remote::EvalCase.from_hash({
  "input" => "Hello",
  "expected" => "Hi"
})
```

### Braintrust::Remote::SSE

```ruby
# Serialize event
str = Braintrust::Remote::SSE.serialize_event("progress", { output: "result" })

# Headers
headers = Braintrust::Remote::SSE::HEADERS
```

