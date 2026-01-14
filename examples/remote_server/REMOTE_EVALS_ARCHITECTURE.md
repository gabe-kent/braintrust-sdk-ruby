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
9. [Security Considerations](#security-considerations)
10. [Setup and Configuration](#setup-and-configuration)
11. [Implementation Checklist](#implementation-checklist)

---

## Overview

Remote Evaluations allow you to run evaluation code on your own infrastructure while using the Braintrust Playground for iteration, comparison, and analysis. The architecture consists of three main components:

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

The dev server must validate that requests come from allowed Braintrust origins:

**Allowed Origins:**
- `https://www.braintrust.dev` (production)
- `https://www.braintrustdata.com` (production)

**Allowed Patterns:**
- `https://*.preview.braintrust.dev` (preview environments)
- `https://*.vercel.app` (Vercel deployments)

**Development:**
- `http://localhost:*` (any port)
- `http://127.0.0.1:*` (any port)

Your server should check the `Origin` header against these values and return appropriate CORS headers for allowed origins.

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

## Security Considerations

When exposing a remote eval server, it's important to understand the security model and how to protect your endpoint.

### Security Layers

Remote eval authentication has multiple security layers:

| Security Layer | What It Protects Against | Enforced By |
|----------------|-------------------------|-------------|
| **Token-to-org binding** | Someone with a different org's token trying to access your org | Braintrust API |
| **Org restriction** (optional) | Defense-in-depth for multi-org tokens or internal access control | Your server |
| **CORS** | Browser-based cross-origin attacks | Browser |
| **HTTPS** | Token interception in transit | TLS |

### Primary Security: Token-to-Org Binding

The most important security layer is enforced by the Braintrust API itself. When your server receives a request and calls the Braintrust login API, **the token is validated against the specified org**:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│            ATTACK SCENARIO: Spoofing x-bt-org-name Header                   │
└─────────────────────────────────────────────────────────────────────────────┘

  Attacker tries to access your server by spoofing the org header:

  Request:
    x-bt-org-name: "your-org"          ← Spoofed to match your org
    x-bt-auth-token: "sk-attacker..."  ← Their own valid token

       │
       ▼
  ┌─────────────────────────────────────────────────────────────────────┐
  │  Your Server: Calls Braintrust login API                            │
  │                                                                     │
  │  POST /api/apikey/login                                             │
  │  Authorization: Bearer sk-attacker...                               │
  └──────────────────────────────┬──────────────────────────────────────┘
                                 │
                                 ▼
  ┌─────────────────────────────────────────────────────────────────────┐
  │  Braintrust API Response:                                           │
  │                                                                     │
  │  {                                                                  │
  │    "org_info": [                                                    │
  │      { "name": "attacker-org", "id": "..." }  ← Only THEIR orgs     │
  │    ]                                                                │
  │  }                                                                  │
  └──────────────────────────────┬──────────────────────────────────────┘
                                 │
                                 ▼
  ┌─────────────────────────────────────────────────────────────────────┐
  │  Your Server: Tries to find "your-org" in org_info list             │
  │                                                                     │
  │  ❌ "Organization 'your-org' not found. Available: attacker-org"    │
  │                                                                     │
  │  → Login fails → 401 Unauthorized                                   │
  └─────────────────────────────────────────────────────────────────────┘
```

**Key insight**: An attacker cannot simply spoof the `x-bt-org-name` header. The Braintrust API returns only the organizations that the token has access to. If the token doesn't have access to the specified org, login fails.

### What About CORS?

CORS is **only enforced by browsers**. A direct HTTP request (curl, Postman, server-to-server) bypasses CORS entirely. However, the token-to-org binding still applies:

| Attack Vector | Protection |
|---------------|------------|
| Browser-based (different origin) | ✅ CORS blocks |
| Browser-based (from Braintrust, different org) | ✅ Token-to-org validation blocks |
| Direct HTTP with spoofed org header | ✅ Token-to-org validation blocks |
| Direct HTTP with their own org (multi-org token) | ⚠️ Only org restriction blocks this |

### Defense-in-Depth: Server-Side Org Restriction

While token-to-org binding provides primary security, you should also implement **server-side org restriction** as defense-in-depth. This protects against edge cases like:

1. **Multi-org API keys**: If someone has an API key with access to multiple orgs (including yours)
2. **Internal access control**: Restrict which users within your org can use the server
3. **Belt and suspenders**: Defense-in-depth is always good practice

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    WITH ORG RESTRICTION ENABLED                             │
└─────────────────────────────────────────────────────────────────────────────┘

  ┌─────────────────┐                         ┌─────────────────┐
  │  Your Org       │                         │  Other Org      │
  └────────┬────────┘                         └────────┬────────┘
           │                                           │
           │  x-bt-org-name: "your-org"                │  x-bt-org-name: "other-org"
           ▼                                           ▼
  ┌─────────────────────────────────────────────────────────────────────┐
  │  Authorization Middleware (allowed_org: "your-org")                 │
  │                                                                     │
  │   "your-org" == "your-org" → ✅ 200 OK                              │
  │   "other-org" != "your-org" → ❌ 403 Forbidden                      │
  └─────────────────────────────────────────────────────────────────────┘
```

**Implementation**: Your server should accept an `allowed_org` configuration option. Before processing requests, compare the `x-bt-org-name` header against this allowed value. Return 403 Forbidden if they don't match.

### Security Best Practices

| Practice | Recommendation |
|----------|----------------|
| **Enable org restriction** | Configure your server with an allowed org when exposing beyond localhost |
| **Use HTTPS in production** | Protects auth tokens in transit |
| **Bind to localhost for development** | Use `127.0.0.1` instead of `0.0.0.0` when developing locally |
| **Consider network-level restrictions** | Firewall rules, VPN, or IP allowlists for additional security |
| **Environment variables for secrets** | Don't hardcode org names; use environment variables |

See your SDK's implementation guide for code examples of enabling org restriction.

---

## Setup and Configuration

This section explains how to expose your evaluation server and configure it in Braintrust. For the complete official guide, see the [Braintrust Remote Evaluations Documentation](https://www.braintrust.dev/docs/evaluate/remote-evals).

### Step 1: Expose Your Eval Server

Your evaluation server must expose two HTTP endpoints:

| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/list` | GET | Returns available evaluators with their parameters and scorers |
| `/eval` | POST | Runs an evaluation and streams results via SSE |

By default, servers should bind to `http://localhost:8300`. See your SDK's documentation for specific commands to start the server.

| Option | Description | Default |
|--------|-------------|---------|
| Host | Network interface to bind to | `localhost` or `127.0.0.1` |
| Port | Port to listen on | `8300` |

> **⚠️ Security Warning**: Binding to `0.0.0.0` exposes your server to all network interfaces. **Always enable org restriction** when exposing beyond localhost. See [Security Considerations](#security-considerations).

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
| **🔒 Security** | **Enable org restriction** when exposing beyond localhost. See [Security Considerations](#security-considerations). |
| **Dataset Handling** | The dataset defined in your remote eval is ignored. Datasets are managed through the playground UI. |
| **Scorer Concatenation** | Scorers defined in remote evals are concatenated with any scorers configured in the playground. |
| **Keep Server Running** | Your eval server must remain running while using the remote eval in the playground. |
| **CORS Requirements** | Your server must handle CORS preflight requests from Braintrust origins (see [Authentication Flow](#authentication-flow)). |

---

## Implementation Checklist

When building a remote eval server, ensure:

- [ ] **🔒 Org Restriction**: Enable org restriction for public deployments (see [Security Considerations](#security-considerations))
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
- [REMOTE_EVALS.md](./REMOTE_EVALS.md) - Ruby SDK implementation guide with code examples

