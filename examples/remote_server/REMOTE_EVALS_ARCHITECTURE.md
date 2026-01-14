# Remote Evaluations Architecture

This document provides a detailed technical explanation of how Remote Evaluations work in Braintrust, including the complete request/response flow and authentication mechanisms.

## Table of Contents

1. [Overview](#overview)
2. [Architecture Diagram](#architecture-diagram)
3. [Component Responsibilities](#component-responsibilities)
4. [Authentication Flow](#authentication-flow)
5. [Request/Response Sequence](#requestresponse-sequence)
6. [SSE Streaming Events](#sse-streaming-events)
7. [Data Flow Details](#data-flow-details)
8. [Error Handling](#error-handling)
9. [Setup and Configuration](#setup-and-configuration)
10. [Implementation Checklist](#implementation-checklist)

---

## Overview

Remote Evaluations allow you to run Ruby (or Python) evaluation code directly from the Braintrust Playground. The architecture consists of three main components:

1. **Braintrust Playground** (Browser UI) - The client that initiates evaluations
2. **Your Evaluation Server** (Ruby/Python) - Hosts your evaluator definitions
3. **Braintrust API** (Cloud) - Provides authentication, logging, and data storage

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         REMOTE EVAL ARCHITECTURE                            │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌──────────────────────┐                    ┌──────────────────────┐       │
│  │  Braintrust          │                    │  Braintrust API      │       │
│  │  Playground          │◄──────────────────►│  (Cloud)             │       │
│  │  (Browser)           │   User Auth        │                      │       │
│  │                      │   Data Storage     │  - Authentication    │       │
│  │  - Eval UI           │   Experiment Logs  │  - Datasets          │       │
│  │  - Parameter Editor  │                    │  - Experiments       │       │
│  │  - Results Viewer    │                    │  - Functions         │       │
│  └──────────┬───────────┘                    └──────────▲───────────┘       │
│             │                                           │                   │
│             │ CORS + Auth Headers                       │                   │
│             │ (x-bt-auth-token)                         │                   │
│             │ (x-bt-org-name)                           │                   │
│             ▼                                           │                   │
│  ┌──────────────────────┐                               │                   │
│  │  Your Eval Server    │───────────────────────────────┘                   │
│  │  (Ruby/Python)       │   API calls for:                                  │
│  │                      │   - Login validation                              │
│  │  - /list endpoint    │   - Dataset fetching                              │
│  │  - /eval endpoint    │   - Experiment logging                            │
│  │  - Evaluator defs    │   - Remote scorer invocation                      │
│  └──────────────────────┘                                                   │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Architecture Diagram

### Complete Request Flow

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        COMPLETE REQUEST FLOW                                │
└─────────────────────────────────────────────────────────────────────────────┘

  User Action                     Playground                Dev Server              Braintrust API
      │                              │                          │                        │
      │  1. Open Playground          │                          │                        │
      │─────────────────────────────►│                          │                        │
      │                              │                          │                        │
      │  2. Connect to Dev Server    │                          │                        │
      │─────────────────────────────►│                          │                        │
      │                              │                          │                        │
      │                              │  3. OPTIONS /list        │                        │
      │                              │─────────────────────────►│                        │
      │                              │  ◄─ CORS Headers ────────│                        │
      │                              │                          │                        │
      │                              │  4. GET /list            │                        │
      │                              │  Headers:                │                        │
      │                              │    x-bt-auth-token       │                        │
      │                              │    x-bt-org-name         │                        │
      │                              │─────────────────────────►│                        │
      │                              │                          │                        │
      │                              │                          │  5. Validate Token     │
      │                              │                          │─────────────────────────►
      │                              │                          │  ◄─ Auth Response ─────│
      │                              │                          │                        │
      │                              │  ◄─ Evaluator List ──────│                        │
      │                              │                          │                        │
      │  ◄─ Show Available Evals ─── │                          │                        │
      │                              │                          │                        │
      │  6. Select Eval + Params     │                          │                        │
      │─────────────────────────────►│                          │                        │
      │                              │                          │                        │
      │  7. Click "Run"              │                          │                        │
      │─────────────────────────────►│                          │                        │
      │                              │                          │                        │
      │                              │  8. OPTIONS /eval        │                        │
      │                              │─────────────────────────►│                        │
      │                              │  ◄─ CORS Headers ────────│                        │
      │                              │                          │                        │
      │                              │  9. POST /eval           │                        │
      │                              │  Headers:                │                        │
      │                              │    x-bt-auth-token       │                        │
      │                              │    x-bt-org-name         │                        │
      │                              │    x-bt-project-id       │                        │
      │                              │  Body:                   │                        │
      │                              │    name, data, params    │                        │
      │                              │    stream: true          │                        │
      │                              │    parent: {...}         │                        │
      │                              │─────────────────────────►│                        │
      │                              │                          │                        │
      │                              │                          │ 10. Login + Create     │
      │                              │                          │     State              │
      │                              │                          │─────────────────────────►
      │                              │                          │  ◄─ Session Created ───│
      │                              │                          │                        │
      │                              │                          │ 11. Fetch Dataset      │
      │                              │                          │     (if referenced)    │
      │                              │                          │─────────────────────────►
      │                              │                          │  ◄─ Dataset Items ─────│
      │                              │                          │                        │
      │                              │  ◄─ SSE: progress ───────│ 12. Run Task           │
      │  ◄─ Show Progress ────────── │                          │                        │
      │                              │                          │                        │
      │                              │  ◄─ SSE: progress ───────│ 13. Run Scorers        │
      │  ◄─ Show Scores ──────────── │                          │                        │
      │                              │                          │                        │
      │                              │                          │ 14. Log Spans          │
      │                              │                          │     (to parent)        │
      │                              │                          │─────────────────────────►
      │                              │                          │  ◄─ Logged ────────────│
      │                              │                          │                        │
      │                              │  ◄─ SSE: summary ────────│                        │
      │  ◄─ Show Final Results ───── │                          │                        │
      │                              │                          │                        │
      │                              │  ◄─ SSE: done ───────────│                        │
      │                              │                          │                        │
      ▼                              ▼                          ▼                        ▼
```

---

## Component Responsibilities

### 1. Braintrust Playground (Client)

| Responsibility | Details |
|----------------|---------|
| User Authentication | Obtains API key and org name from logged-in user |
| CORS Preflight | Sends OPTIONS requests before actual requests |
| Request Headers | Includes `x-bt-auth-token`, `x-bt-org-name`, `x-bt-project-id` |
| SSE Parsing | Parses Server-Sent Events stream |
| Progress Display | Shows real-time results as events arrive |
| Parent Context | Sends `parent` object for span correlation |

### 2. Your Evaluation Server

| Responsibility | Details |
|----------------|---------|
| CORS Handling | Validates origins, responds to OPTIONS |
| Auth Extraction | Extracts tokens from headers |
| Login Delegation | Uses token to authenticate with Braintrust API |
| Evaluator Registry | Maintains map of name → evaluator |
| Task Execution | Runs evaluator task function |
| Scoring | Runs local and remote scorers |
| SSE Streaming | Sends progress events in real-time |
| Span Logging | Logs evaluation spans to parent context |

### 3. Braintrust API

| Responsibility | Details |
|----------------|---------|
| Token Validation | Validates API keys and creates sessions |
| Dataset Access | Provides dataset items when requested |
| Experiment Management | Creates and manages experiments |
| Span Storage | Stores evaluation spans for viewing |
| Remote Scorers | Executes remote scoring functions |

---

## Authentication Flow

Authentication happens in multiple stages with token forwarding:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         AUTHENTICATION FLOW                                 │
└─────────────────────────────────────────────────────────────────────────────┘

 Stage 1: User → Playground (Already authenticated in Braintrust UI)
 ════════════════════════════════════════════════════════════════════

    User logs into Braintrust UI
         │
         ▼
    Playground has access to:
    • API Key (x-bt-auth-token)
    • Org Name (x-bt-org-name)
    • Project ID (x-bt-project-id)


 Stage 2: Playground → Dev Server (Token Forwarding via Headers)
 ════════════════════════════════════════════════════════════════════

    ┌─────────────────┐                      ┌─────────────────┐
    │   Playground    │                      │   Dev Server    │
    │                 │                      │                 │
    │  Request:       │                      │  Middleware:    │
    │  ┌───────────┐  │    HTTP Request      │  ┌───────────┐  │
    │  │ Headers:  │  │═══════════════════►  │  │ Extract:  │  │
    │  │ x-bt-auth │  │                      │  │ • token   │  │
    │  │ x-bt-org  │  │                      │  │ • org     │  │
    │  │ x-bt-proj │  │                      │  │ • proj_id │  │
    │  │ Origin    │  │                      │  └───────────┘  │
    │  └───────────┘  │                      │                 │
    └─────────────────┘                      └─────────────────┘


 Stage 3: Dev Server → Braintrust API (Credential Delegation)
 ════════════════════════════════════════════════════════════════════

    ┌─────────────────┐                      ┌─────────────────┐
    │   Dev Server    │                      │  Braintrust API │
    │                 │                      │                 │
    │  RequestContext │    Login Request     │  Validates:     │
    │  ┌───────────┐  │═══════════════════►  │  ┌───────────┐  │
    │  │ token     │  │  POST /login         │  │ API Key   │  │
    │  │ org_name  │  │  Headers:            │  │ Org Access│  │
    │  │ app_url   │  │  • Authorization     │  │ Permissions│ │
    │  └───────────┘  │  • x-bt-org-name     │  └───────────┘  │
    │                 │                      │                 │
    │  Creates:       │  ◄══════════════════ │  Returns:       │
    │  • State        │    Session Info      │  • User Info    │
    │  • API Client   │                      │  • Org Info     │
    └─────────────────┘                      └─────────────────┘
```

### Header Reference

| Header | Purpose | Source |
|--------|---------|--------|
| `x-bt-auth-token` | API Key for authentication | Playground (from logged-in user) |
| `x-bt-org-name` | Organization identifier | Playground (from user context) |
| `x-bt-project-id` | Project scope for operations | Playground (optional) |
| `Origin` | CORS origin for validation | Browser |
| `Authorization` | Alternative to x-bt-auth-token | Bearer token format |

### CORS Origin Validation

The dev server validates that requests come from allowed origins:

```ruby
# Allowed Origins (Ruby)
ALLOWED_ORIGINS = [
  "https://www.braintrust.dev",
  "https://www.braintrustdata.com"
]

ALLOWED_PATTERNS = [
  /\Ahttps:\/\/.*\.preview\.braintrust\.dev\z/,
  /\Ahttps:\/\/.*\.vercel\.app\z/
]

# Also allows localhost for development
# http://localhost:* and http://127.0.0.1:*
```

---

## Request/Response Sequence

### Step 1: List Evaluators (`GET /list`)

**Request:**
```http
OPTIONS /list HTTP/1.1
Host: localhost:8300
Origin: https://www.braintrust.dev
Access-Control-Request-Method: GET
Access-Control-Request-Headers: x-bt-auth-token, x-bt-org-name

HTTP/1.1 200 OK
Access-Control-Allow-Origin: https://www.braintrust.dev
Access-Control-Allow-Methods: GET, POST, OPTIONS
Access-Control-Allow-Headers: x-bt-auth-token, x-bt-org-name, ...
Access-Control-Allow-Credentials: true
```

```http
GET /list HTTP/1.1
Host: localhost:8300
Origin: https://www.braintrust.dev
x-bt-auth-token: sk-xxxxxxxxxxxxx
x-bt-org-name: my-organization
```

**Response:**
```json
{
  "Customer Support Quality": {
    "parameters": {
      "model": {
        "type": "data",
        "schema": { "type": "string" },
        "default": "gpt-4o"
      },
      "temperature": {
        "type": "data",
        "schema": { "type": "number", "minimum": 0, "maximum": 2 },
        "default": 0.7
      }
    },
    "scores": [
      { "name": "accuracy" },
      { "name": "relevance" }
    ]
  }
}
```

### Step 2: Run Evaluation (`POST /eval`)

**Request:**
```http
POST /eval HTTP/1.1
Host: localhost:8300
Origin: https://www.braintrust.dev
Content-Type: application/json
x-bt-auth-token: sk-xxxxxxxxxxxxx
x-bt-org-name: my-organization
x-bt-project-id: proj-xxxxx

{
  "name": "Customer Support Quality",
  "data": [
    { "input": "How do I reset my password?", "expected": "Go to settings..." },
    { "input": "What's your refund policy?", "expected": "We offer 30-day..." }
  ],
  "parameters": {
    "model": "gpt-4o",
    "temperature": 0.5
  },
  "scores": [
    {
      "name": "Factuality",
      "function_id": { "function_id": "func-xxxxx" }
    }
  ],
  "stream": true,
  "parent": {
    "object_type": "playground_logs",
    "object_id": "ps-xxxxx",
    "row_ids": {
      "span_id": "span-xxxxx",
      "root_span_id": "root-xxxxx"
    },
    "propagated_event": {
      "span_attributes": { "name": "playground" }
    }
  }
}
```

---

## SSE Streaming Events

When `stream: true`, the server returns Server-Sent Events:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           SSE EVENT TIMELINE                                │
└─────────────────────────────────────────────────────────────────────────────┘

Time ─────────────────────────────────────────────────────────────────────────►

  │ Connection Established
  │
  ├─► event: start (optional, when experiment created)
  │   data: {"experimentName":"...", "projectName":"...", "experimentId":"..."}
  │
  ├─► event: progress (task result for case 1)
  │   data: {"id":"row-1","object_type":"task","output":"...","name":"..."}
  │
  ├─► event: progress (scorer result for case 1)
  │   data: {"id":"row-1","object_type":"scorer","name":"accuracy","data":"..."}
  │
  ├─► event: progress (task result for case 2)
  │   data: {"id":"row-2","object_type":"task","output":"...","name":"..."}
  │
  ├─► event: progress (scorer result for case 2)
  │   data: {"id":"row-2","object_type":"scorer","name":"accuracy","data":"..."}
  │
  ├─► event: summary
  │   data: {"experimentName":"...","scores":{"accuracy":{"score":0.85}}}
  │
  └─► event: done
      data:
```

### Event Types

| Event | When Sent | Data |
|-------|-----------|------|
| `start` | After experiment created (non-playground mode) | Experiment summary |
| `progress` | After each task/scorer completes | Result with `object_type` |
| `summary` | After all cases complete | Aggregated scores |
| `error` | On error | Error message |
| `done` | Always last | Empty |

### Progress Event Structure

```json
{
  "id": "row-uuid",
  "name": "Customer Support Quality",
  "object_type": "task",
  "format": "code",
  "output_type": "completion",
  "event": "json_delta",
  "data": "\"Your password can be reset by...\""
}
```

```json
{
  "id": "row-uuid",
  "object_type": "scorer",
  "name": "accuracy",
  "format": "code",
  "output_type": "score",
  "event": "json_delta",
  "data": "{\"score\":1.0}"
}
```

---

## Data Flow Details

### Parent Object (Playground Mode)

When running from the playground, a `parent` object is included that enables:
- Span correlation (linking eval results to playground session)
- Log routing (knowing where to store spans)
- Context propagation (inheriting span attributes)

```json
{
  "parent": {
    "object_type": "playground_logs",
    "object_id": "ps-xxxxx",
    "row_ids": {
      "span_id": "span-xxxxx",
      "root_span_id": "root-xxxxx"
    },
    "propagated_event": {
      "span_attributes": {
        "name": "playground"
      }
    }
  }
}
```

### Span Logging Flow

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          SPAN LOGGING FLOW                                  │
└─────────────────────────────────────────────────────────────────────────────┘

  Dev Server                                          Braintrust API
      │                                                    │
      │  For each eval case:                               │
      │  ┌──────────────────────────────────────────────┐  │
      │  │ Build span event:                            │  │
      │  │ • id, span_id, root_span_id                  │  │
      │  │ • span_parents (from parent.row_ids)         │  │
      │  │ • input, output, expected, scores            │  │
      │  │ • origin (dataset reference)                 │  │
      │  │ • log_id ("x" for playground)                │  │
      │  │ • prompt_session_id (from parent)            │  │
      │  └──────────────────────────────────────────────┘  │
      │                                                    │
      │  After all cases complete:                         │
      │                                                    │
      │  POST /logs3                                       │
      │  ───────────────────────────────────────────────►  │
      │  {                                                 │
      │    "rows": [ ... span events ... ],                │
      │    "api_version": 2                                │
      │  }                                                 │
      │                                                    │
      │  ◄───────────────────────────────────────────────  │
      │  200 OK                                            │
      │                                                    │
```

### Remote Scorer Invocation

When the playground specifies additional scorers via `scores` array:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                       REMOTE SCORER INVOCATION                              │
└─────────────────────────────────────────────────────────────────────────────┘

  Dev Server                                          Braintrust API
      │                                                    │
      │  POST /function/invoke                             │
      │  ───────────────────────────────────────────────►  │
      │  {                                                 │
      │    "function_id": "func-xxxxx",                    │
      │    "input": {                                      │
      │      "input": "...",                               │
      │      "output": "...",                              │
      │      "expected": "...",                            │
      │      "metadata": {...}                             │
      │    },                                              │
      │    "stream": false,                                │
      │    "mode": "auto"                                  │
      │  }                                                 │
      │                                                    │
      │  ◄───────────────────────────────────────────────  │
      │  { "score": 0.85, "name": "Factuality" }           │
      │                                                    │
```

---

## Error Handling

### HTTP Status Codes

| Code | Meaning | When |
|------|---------|------|
| 200 | Success | Request completed |
| 400 | Bad Request | Invalid JSON, missing required fields |
| 401 | Unauthorized | Missing/invalid token, failed login |
| 403 | Forbidden | Org mismatch (when restricted) |
| 404 | Not Found | Evaluator not found |
| 500 | Internal Error | Task/scorer error, API error |

### SSE Error Events

Errors during streaming are sent as events:

```
event: error
data: {"error":"Task function raised: Connection refused"}

event: done
data:
```

---

## Setup and Configuration

This section explains how to expose your evaluation server and configure it in Braintrust. For the complete official guide, see the [Braintrust Remote Evaluations Documentation](https://www.braintrust.dev/docs/evaluate/remote-evals).

### Step 1: Expose Your Eval Server

To make your evaluation accessible to Braintrust, run it with the `--dev` flag to start a local HTTP server:

```bash
# TypeScript
npx braintrust eval path/to/eval.ts --dev

# Python
braintrust eval path/to/eval.py --dev

# Ruby (using this SDK's remote server)
bundle exec puma -C puma.rb
```

By default, the server starts at `http://localhost:8300`. You can customize the host and port:

| Option | Description | Default |
|--------|-------------|---------|
| `--dev-host` | Host to bind the server to | `localhost` |
| `--dev-port` | Port to bind the server to | `8300` |

> **Security Note**: Set `--dev-host` to `0.0.0.0` to bind to all interfaces, but be cautious about exposing beyond localhost in production environments.

### Step 2: Configure Remote Eval Sources in Braintrust

To add remote eval endpoints beyond localhost, configure them at the project level:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    CONFIGURING REMOTE EVAL SOURCES                          │
└─────────────────────────────────────────────────────────────────────────────┘

  Braintrust Dashboard
       │
       ├─► Navigate to your Project
       │
       ├─► Go to ⚙️ Configuration > 🔌 Remote evals
       │
       ├─► Click ➕ Remote eval source
       │
       ├─► Enter:
       │     • Name: "My Eval Server"
       │     • URL: "https://your-server.example.com" or "http://localhost:8300"
       │
       └─► Click "Create remote eval source"

  All team members with project access can now use this remote eval.
```

### Step 3: Run a Remote Eval from the Playground

Once your eval server is exposed and configured, use it from the Braintrust Playground:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    RUNNING FROM THE PLAYGROUND                              │
└─────────────────────────────────────────────────────────────────────────────┘

  1. Open a Playground in your project
       │
       ▼
  2. Select 📋 Task from the left panel
       │
       ▼
  3. Choose 🔌 Remote eval from the task type dropdown
       │
       ▼
  4. Select your eval source:
     • localhost:8300 (for local development)
     • Your configured remote URL
       │
       ▼
  5. Configure parameters using the UI controls
     (These are defined in your evaluator's `parameters` field)
       │
       ▼
  6. Click ▶️ Run to execute the evaluation
       │
       ▼
  7. View real-time results as SSE events stream back
```

### Important Notes

| Topic | Details |
|-------|---------|
| **Dataset Handling** | The dataset defined in your remote eval is ignored. Datasets are managed through the playground UI. |
| **Scorer Concatenation** | Scorers defined in remote evals are concatenated with any scorers configured in the playground. |
| **Keep Server Running** | Your eval server must remain running while using the remote eval in the playground. |
| **CORS Requirements** | Your server must handle CORS preflight requests from Braintrust origins (see [Authentication Flow](#authentication-flow)). |

---

## Implementation Checklist

When building a remote eval server, ensure:

- [ ] **CORS**: Handle OPTIONS preflight, validate origins
- [ ] **Auth Extraction**: Extract `x-bt-auth-token` and `x-bt-org-name`
- [ ] **Login Delegation**: Create Braintrust State with forwarded credentials
- [ ] **Parameter Validation**: Validate against evaluator's parameter schema
- [ ] **SSE Headers**: Set `Content-Type: text/event-stream`
- [ ] **Progress Events**: Send events with correct `object_type`
- [ ] **Parent Handling**: Extract and use parent context for spans
- [ ] **Span Logging**: POST to `/logs3` with correct format
- [ ] **Error Handling**: Return appropriate status codes and SSE errors

---

## See Also

- [Braintrust Remote Evaluations Documentation](https://www.braintrust.dev/docs/evaluate/remote-evals) - Official guide for setting up and running remote evals
- [REMOTE_EVALS.md](./REMOTE_EVALS.md) - Implementation guide with code examples
- [examples/remote_server/](../examples/remote_server/) - Working server implementation

