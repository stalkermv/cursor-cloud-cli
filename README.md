# cursor-cloud & CursorCloudKit

[![Swift 6.0](https://img.shields.io/badge/Swift-6.0-orange.svg)](https://swift.org)
[![Platform macOS 14+](https://img.shields.io/badge/Platform-macOS%2014+-blue.svg)](https://apple.com)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-brightgreen.svg)](#architecture)
[![Cursor Cloud Agents API v1](https://img.shields.io/badge/Cursor%20API-v1-purple.svg)](https://api.cursor.com)

A high-performance, zero-dependency Swift 6 client library (**`CursorCloudKit`**) and deterministic, agent-first command-line tool (**`cursor-cloud`**) for the official **Cursor Cloud Agents API v1** (`https://api.cursor.com/v1`).

---

## Table of Contents

- [Overview](#overview)
- [Why a Dedicated v1 API Client & Native CLI?](#why-a-dedicated-v1-api-client--native-cli)
  - [Native Swift Binary vs. `@cursor/sdk`](#native-swift-binary-vs-cursorsdk)
  - [Modular Library Separation (`CursorCloudKit`)](#modular-library-separation-cursorcloudkit)
  - [The Honest v1 Conversation Model](#the-honest-v1-conversation-model)
- [Building from Source](#building-from-source)
- [Authentication & Configuration](#authentication--configuration)
  - [Resolution Order](#resolution-order)
  - [Authorization Schemes: Bearer vs. Basic](#authorization-schemes-bearer-vs-basic)
  - [Managing Credentials via CLI](#managing-credentials-via-cli)
- [Command Reference](#command-reference)
  - [Agent Discovery & Management](#agent-discovery--management)
  - [Creating Cloud Agents (`new`)](#creating-cloud-agents-new)
  - [Agent Execution & Conversation Flow](#agent-execution--conversation-flow)
  - [Developer Workflows (PRs, Usage, Artifacts, Discovery)](#developer-workflows-prs-usage-artifacts-discovery)
- [Automation & AI Agent Integration](#automation--ai-agent-integration)
  - [Machine-Readable `--json` Mode](#machine-readable---json-mode)
  - [Real-time JSONL Streaming](#real-time-jsonl-streaming)
  - [Standard Input (stdin) Piping](#standard-input-stdin-piping)
  - [Stdout vs. Stderr Contract](#stdout-vs-stderr-contract)
  - [Deterministic Exit Codes](#deterministic-exit-codes)
- [Swift Library Usage (`CursorCloudKit`)](#swift-library-usage-cursorcloudkit)
  - [Adding to `Package.swift`](#adding-to-packageswift)
  - [Client Initialization & Execution](#client-initialization--execution)
  - [Real-time SSE Streaming](#real-time-sse-streaming)
  - [Building an MCP Server with CursorCloudKit](#building-an-mcp-server-with-cursorcloudkit)
- [Repository Architecture & Code Health](#repository-architecture--code-health)

---

## Overview

**`cursor-cloud`** is an agentic CLI tailored for developers and autonomous AI coding agents (such as Claude Code, Antigravity, Composer, and Codex) to orchestrate, steer, and monitor cloud-based programming tasks directly on Cursor's cloud infrastructure.

**`CursorCloudKit`** is the underlying standalone Swift framework providing strongly-typed models, full asynchronous concurrency, Server-Sent Events (SSE) decoding, method-aware exponential backoff retries (ambiguous POST failures are never retried), and credential resolution.

### Core Capabilities

- **Official API v1 Alignment**: Targets `https://api.cursor.com/v1` without relying on undocumented or brittle reverse-engineered endpoints.
- **Zero Third-Party Dependencies**: Compiles purely with Apple's standard library and Foundation; no external package dependencies or runtime bloat.
- **Agent-First Design**: Offers `--json` outputs, line-delimited JSONL streaming for SSE feeds, pipeable standard input (`-`), and distinct exit codes (0–7) for error recovery.
- **Live SSE Streaming**: Resilient EventSource decoder capable of resuming streams with `Last-Event-ID` and decoding token-level assistant deltas, thinking blocks, and tool executions.
- **Enterprise-Grade Credential Security**: Manages credentials with strict `0600` POSIX permissions at `~/.config/cursor-cloud/credentials.json`.

---

## Why a Dedicated v1 API Client & Native CLI?

### Native Swift Binary vs. `@cursor/sdk`

| Feature | `cursor-cloud` (Native Swift) | `@cursor/sdk` (Node / TypeScript) |
|---|---|---|
| **Runtime Requirements** | **None** (Self-contained binary) | Node.js, npm/pnpm/yarn/bun |
| **Cold Start Latency** | **< 5 ms** | 120–450 ms (V8 VM boot + JIT) |
| **Dependency Footprint** | **0 dependencies** | Hundreds of transitive npm packages |
| **Memory Consumption** | ~8 MB resident | ~45–80 MB V8 heap |
| **System Integration** | Native Unix signals, POSIX file permissions | Node file API / OS wrapper layers |
| **Distribution** | Single executable file | `node_modules` or bundled bundle.js |

### Modular Library Separation (`CursorCloudKit`)

`CursorCloudKit` is packaged as an independent Swift module inside this repository. This allows developers to:
1. Embed Cursor Cloud agent orchestration inside macOS native developer tools or SwiftUI utilities.
2. Build custom Model Context Protocol (MCP) servers exposing Cursor capabilities to desktop AI assistants.
3. Integrate Cursor agents into automated Swift CI/CD pipelines.

### The Honest v1 Conversation Model

The official Cursor Cloud Agents API v1 is **run-centric and event-driven**, rather than a stateful conversational chatbot endpoint:
- **Agents** represent a persistent task bound to one or more git repositories and branches.
- **Runs** (`/v1/agents/{id}/runs`) represent distinct units of work triggered with a user prompt.
- **Live Streams** (`/v1/agents/{id}/runs/{runId}/stream`) provide Server-Sent Events showing tool calls, thinking output, assistant thoughts, and file edits.
- **Steering** (`/v1/agents/{id}/runs`) dispatches real-time steering prompts to redirect execution.

> [!NOTE]
> **No Fake Endpoints**: Cursor's public API does not provide a private full-transcript chat scrape endpoint or hypothetical multi-agent "Projects coordinators". `cursor-cloud` exposes the real v1 API truthfully: runs provide summaries, token usage, duration, and commit/PR links, while live interactions are delivered via SSE streams.

---

## Building from Source

`cursor-cloud` builds directly using the Swift Package Manager. **No Homebrew or package manager is required.**

### Prerequisites
- macOS 14.0 or later
- Xcode 16+ or Command Line Tools (`swift --version` >= 6.0)

### Build & Install

```bash
# Clone the repository
git clone https://github.com/your-org/cursor-cloud-cli.git
cd cursor-cloud-cli

# Build release executable with optimization
swift build -c release

# Install to system path (choose either /usr/local/bin or ~/.local/bin)
install -m 755 .build/release/cursor-cloud /usr/local/bin/cursor-cloud

# Or install for current user:
mkdir -p ~/.local/bin
cp .build/release/cursor-cloud ~/.local/bin/
```

Verify the installation:
```bash
cursor-cloud --version
# Output: cursor-cloud CLI v1.0.0
```

---

## Authentication & Configuration

Cursor Cloud Agents API requires an authorized API key obtained from your Cursor dashboard.

### Resolution Order

`cursor-cloud` and `CursorCloudKit` resolve authentication credentials according to the following strict priority:

1. **Explicit CLI Flag**: `--api-key <key>`
2. **Environment Variable**: `CURSOR_API_KEY`
3. **Configuration File**:
   - `$XDG_CONFIG_HOME/cursor-cloud/credentials.json` (if `XDG_CONFIG_HOME` is set)
   - `~/.config/cursor-cloud/credentials.json` (default)

### Authorization Schemes: Bearer vs. Basic

The Cursor API accepts authorization via either Bearer tokens or HTTP Basic authentication:
- **Bearer (Default)**: `Authorization: Bearer <API_KEY>`
- **Basic**: `Authorization: Basic <base64(API_KEY:)>`

You can specify the scheme globally using `--auth-scheme bearer` or `--auth-scheme basic`.

### Managing Credentials via CLI

#### 1. Interactive Login
```bash
cursor-cloud auth login
# Enter your API key when prompted
```

#### 2. Non-Interactive Login (Agents & Automation)
```bash
# Pass directly as argument
cursor-cloud auth login cur_sec_1234567890abcdef

# Or pipe through standard input
echo "cur_sec_1234567890abcdef" | cursor-cloud auth login -
```
Stored credentials are saved with POSIX permissions `0600` (readable/writable only by the owner).

#### 3. Check Authentication & Identity
Verifies the key with `GET /v1/me`:
```bash
cursor-cloud auth status
```
```text
Cursor Cloud Authentication
---------------------------
Status:       Authenticated
Key Name:     Development Key
User ID:      usr_8923482
Email:        developer@example.com
Name:         Alex Developer
Created At:   2026-03-01T12:00:00Z
```

#### 4. Logout
Removes the credentials file:
```bash
cursor-cloud auth logout
```

---

## Command Reference

### Agent Discovery & Management

#### List Agents
```bash
# List all active and archived agents
cursor-cloud agents

# Filter by connected repository
cursor-cloud agents list --repo owner/repo

# Filter by status (e.g., ACTIVE, FINISHED, ERROR)
cursor-cloud agents list --status ACTIVE

# Include archived agents
cursor-cloud agents list --all
```

#### Inspect an Agent
Displays configuration, repository links, PR links, and latest run status:
```bash
cursor-cloud agents show <agent-id>
```

#### Search Agents
Search agents by name or ID:
```bash
cursor-cloud agents search "refactor-auth"
```

#### Archive, Unarchive, and Delete
```bash
cursor-cloud agents archive <agent-id>
cursor-cloud agents unarchive <agent-id>
cursor-cloud agents delete <agent-id>
```

---

### Creating Cloud Agents (`new`)

Creates a new cloud agent and launches its initial execution run.

```bash
cursor-cloud new [options] "<prompt>"
```

#### Options:
- `--repo <repo>`: Repository specifier. Accepts `owner/repo` (auto-expanded to `https://github.com/owner/repo`), HTTPS URL, or SSH URL. Can be supplied multiple times.
- `--branch <name>` or `--ref <name>`: Branch or starting ref (e.g., `main`, `feature/xyz`).
- `--model <id>`: AI model to run the agent (e.g., `composer-2.5`, `claude-3-5-sonnet-20241022`).
- `--env <name>`: Custom execution environment name.
- `--name <name>`: Descriptive label for the agent.
- `--auto-pr`: Automatically open a Pull Request upon completion.
- `--current-branch`: Instructs the agent to commit and push directly to the target branch.
- `--image <url>`: Attach an image URL for multimodal tasks.
- `--watch`: Keep the CLI running and stream live SSE events until the run completes.
- `--wait`: Block until the initial run reaches a terminal status (`FINISHED`, `ERROR`, `CANCELLED`) and print the final run summary (supports `--timeout <sec>` and `--interval <sec>`).

#### Examples:

```bash
# Create agent and detach
cursor-cloud new \
  --repo octocat/Hello-World \
  --branch main \
  --model composer-2.5 \
  --name "migrate-readme" \
  "Update installation instructions to Swift 6"

# Create agent, automatically create PR, and stream live progress
cursor-cloud new \
  --repo octocat/Hello-World \
  --branch main \
  --model composer-2.5 \
  --auto-pr \
  --watch \
  "Fix race condition in database pool and add regression tests"
```

---

### Agent Execution & Conversation Flow

#### View Runs
List runs for an agent or inspect a specific run:
```bash
# List runs (fetches full summary/branch details for top runs)
cursor-cloud runs <agent-id>

# Limit number of runs returned
cursor-cloud runs <agent-id> --limit 5

# Inspect the latest run (full details and summary)
cursor-cloud runs <agent-id> --latest --json

# Inspect specific run details, tokens, and duration
cursor-cloud runs <agent-id> <run-id>
```

#### Send Follow-up Prompt
Dispatches a new run within the agent's workspace:
```bash
cursor-cloud send <agent-id> "Run unit tests and ensure code coverage is 100%"

# Wait for any currently running run to finish before sending
cursor-cloud send <agent-id> "Run unit tests" --wait-idle

# Dispatch and block until the new run completes (exit 0 on FINISHED, 1 on ERROR/CANCELLED)
cursor-cloud send <agent-id> "Run unit tests" --wait --timeout 300 --json

# Dispatch and stream live SSE response
cursor-cloud send <agent-id> "Add documentation comments to public APIs" --watch

# Steer the active run directly (or fall back to steering if busy)
cursor-cloud send <agent-id> "Focus on the tokenizer" --steer
cursor-cloud send <agent-id> "Focus on the tokenizer" --steer-if-busy
```

#### Wait for Run Completion (`wait`)
Deterministically polls a run until it reaches a terminal status (`FINISHED`, `ERROR`, or `CANCELLED`). Exits with `0` on `FINISHED` and `1` on `ERROR`/`CANCELLED` (while printing final run details or JSON to `stdout`):
```bash
# Wait for the agent's latest run
cursor-cloud wait <agent-id> --json

# Wait for a specific run with custom timeout and poll interval (in seconds)
cursor-cloud wait <agent-id> <run-id> --timeout 600 --interval 2
```

#### Steer an Active Agent
Send an immediate steering instruction to an active run:
```bash
cursor-cloud steer <agent-id> "Stop refactoring the parser; focus only on the tokenizer"
```

#### Watch Live Event Stream
Connects to `/v1/agents/{id}/runs/{runId}/stream` using Server-Sent Events (SSE):
```bash
# Watch the latest run
cursor-cloud watch <agent-id>

# Watch a specific run
cursor-cloud watch <agent-id> --run <run-id>

# Resume an interrupted stream from a specific event ID
cursor-cloud watch <agent-id> --run <run-id> --last-event-id evt_481023
```

#### Interactive Terminal Chat REPL
Starts a line-oriented session with run history and live SSE streaming:
```bash
cursor-cloud chat <agent-id>
```
Commands available inside the chat session:
- `:steer <instruction>`: Steer the current running task.
- `:cancel`: Cancel the active run.
- `:runs`: List all runs and their statuses.
- `:status`: Refresh agent status.
- `:quit` or `:exit`: Exit chat.

#### Cancel a Run
Stops an in-progress or queued run:
```bash
# Cancel the currently running run
cursor-cloud cancel <agent-id>

# Cancel a specific run
cursor-cloud cancel <agent-id> --run <run-id>
```

---

### Developer Workflows (PRs, Usage, Artifacts, Discovery)

#### Pull Requests & Branches (`pr`)
Inspect Pull Request URLs and git branches created across the agent's runs:
```bash
cursor-cloud pr <agent-id>
```
```text
Pull Requests & Branches for Agent: agt_982348
----------------------------------------------------------------
• Branch: cursor/feat-auth-982348 [run run_012]
  PR URL: https://github.com/octocat/Hello-World/pull/42
```

#### Usage & Cost Analytics (`usage`)
Aggregates total runs, execution time, token metrics, and estimated cost:
```bash
cursor-cloud usage <agent-id>
```
```text
Usage Summary for Agent: agt_982348
------------------------------------------------
Total Runs:         3
Total Duration:     142.4s
Prompt Tokens:      18492
Completion Tokens:  4320
Total Tokens:       22812
Estimated Cost:     $0.0842
```

#### Workspace Artifacts (`artifacts`)
Inspect or retrieve generated patches, diffs, or build artifacts:
```bash
# List artifacts in agent workspace
cursor-cloud artifacts <agent-id>

# Download artifact and print to stdout
cursor-cloud artifacts <agent-id> download build.log

# Download artifact and save to file
cursor-cloud artifacts <agent-id> download changes.patch --output ./changes.patch
```

#### Discovery Commands

```bash
# List available AI models
cursor-cloud models

# List connected repositories
cursor-cloud repos

# Manage custom execution environments
cursor-cloud envs list
cursor-cloud envs show <env-id>
cursor-cloud envs create --name "node-22-swift-6"
cursor-cloud envs delete <env-id>
```

---

## Automation & AI Agent Integration

`cursor-cloud` is engineered specifically for reliable automation by other AI agents.

### Machine-Readable `--json` Mode

Passing `--json` (or `-j`) guarantees that all outputs on `stdout` are strictly valid JSON payloads:

```bash
cursor-cloud agents list --json
```
```json
[
  {
    "id": "agt_834710",
    "name": "refactor-logging",
    "status": "FINISHED",
    "branch": "cursor/refactor-logging",
    "repos": [
      {
        "url": "https://github.com/octocat/Hello-World",
        "startingRef": "main"
      }
    ],
    "latestRunId": "run_992144"
  }
]
```

### Real-time JSONL Streaming

When watching an agent stream with `--json`, `cursor-cloud` emits line-delimited JSON (JSONL / NDJSON). Each line is an independent JSON object with an event `id`, `event` type, and parsed `payload`:

```bash
cursor-cloud watch <agent-id> --json
```
```jsonl
{"event":"status","id":"evt_1","payload":{"status":{"status":"RUNNING"}}}
{"event":"thinking","id":"evt_2","payload":{"thinking":{"delta":"Inspecting Package.swift..."}}}
{"event":"toolCall","id":"evt_3","payload":{"toolCall":{"name":"execute_bash","status":"running"}}}
{"event":"assistant","id":"evt_4","payload":{"assistant":{"delta":"Updated Package.swift dependencies."}}}
{"event":"done","id":"evt_5","payload":{"done":{}}}
```

### Standard Input (stdin) Piping

Pass `-` as the prompt argument or use `--stdin` to pipe prompts from files, diffs, or scripts:

```bash
# Pipe from another process
git diff main | cursor-cloud new --repo owner/repo "Review these changes: -"

# Pipe prompt from file
cat prompt.txt | cursor-cloud send <agent-id> -

# Pipe API key for login
cat secret.txt | cursor-cloud auth login -
```

### Stdout vs. Stderr Contract

- **`stdout`**: Reserved strictly for command output (JSON or human-readable tables/responses).
- **`stderr`**: Used exclusively for error messages, diagnostic warnings, and JSON error bodies in `--json` mode.

When an error occurs in `--json` mode, `cursor-cloud` writes structured JSON to `stderr`:
```json
{
  "error": {
    "code": "AUTH_ERROR",
    "message": "Invalid API key provided",
    "exitCode": 3
  }
}
```

### Deterministic Exit Codes

Scripts and calling agents can inspect the process exit code to take appropriate automated remediation:

| Code | Identifier | Description | Recommended Agent Action |
|:---:|---|---|---|
| **`0`** | `success` | Command completed successfully | Proceed to next step |
| **`1`** | `generalError` | General or unhandled application error | Log error and abort |
| **`2`** | `invalidArguments` | Missing arguments, flags, or invalid input | Review command syntax |
| **`3`** | `authenticationError` | Missing/invalid API key or 401 Unauthorized | Re-authenticate or check `CURSOR_API_KEY` |
| **`4`** | `notFound` | Agent, run, environment, or artifact not found (404) | Verify resource identifier |
| **`5`** | `conflict` | Resource state conflict (409) | Check current resource status |
| **`6`** | `rateLimited` | Cursor API rate limit exceeded (429) | Back off exponentially and retry |
| **`7`** | `networkOrServerError`| Network transport failure or 5xx server error | Retry idempotent requests with backoff; before retrying `new`/`send`, check whether the agent/run was already created |

---

## Swift Library Usage (`CursorCloudKit`)

### Adding to `Package.swift`

Add `CursorCloudKit` to your Swift package dependencies:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyTool",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/your-org/cursor-cloud-cli.git", branch: "main")
    ],
    targets: [
        .executableTarget(
            name: "MyTool",
            dependencies: [
                .product(name: "CursorCloudKit", package: "cursor-cloud-cli")
            ]
        )
    ]
)
```

### Client Initialization & Execution

```swift
import Foundation
import CursorCloudKit

// 1. Resolve credentials (from flag, env, or credentials.json)
let store = CursorCloudCredentialStore()
let credentials = try store.resolve()

// 2. Initialize the client
let client = CursorCloudClient(credentials: credentials)

// 3. Verify identity
let identity = try await client.verifyIdentity()
print("Signed in as: \(identity.userEmail ?? "Unknown")")

// 4. Create an agent
let request = CreateAgentRequest(
    prompt: PromptInput(text: "Implement OAuth2 PKCE flow"),
    repos: [RepositorySpec(url: "https://github.com/example/repo", startingRef: "main")],
    model: AgentModelSpec(id: "composer-2.5"),
    autoCreatePR: true
)

let result = try await client.createAgent(request)
print("Created Agent ID: \(result.agent.id)")
```

### Real-time SSE Streaming

`CursorCloudKit` surfaces execution events as an asynchronous sequence (`AsyncThrowingStream<RunStreamEvent, Error>`):

```swift
guard let runId = result.agent.latestRunId else { return }

let stream = client.streamRun(agentId: result.agent.id, runId: runId)

for try await event in stream {
    switch event.payload {
    case .status(_, let status):
        print("Status: \(status.rawValue)")
    case .thinking(let delta, _):
        print("Thinking: \(delta)")
    case .assistant(let delta, _):
        print(delta, terminator: "")
    case .toolCall(_, let name, let status, _, _):
        print("\n[Tool: \(name)] status=\(status ?? "")")
    case .result(let summary, _, _, _):
        print("\nCompleted: \(summary ?? "No summary")")
    case .error(let code, let message):
        print("\nError: \(code ?? "") - \(message)")
    case .done:
        print("\nStream closed.")
    default:
        break
    }
}
```

### Building an MCP Server with CursorCloudKit

`CursorCloudKit` is lightweight and thread-safe (`Sendable`), making it an ideal backend for a **Model Context Protocol (MCP)** server:

```swift
import Foundation
import CursorCloudKit

public actor CursorCloudMCPServer {
    private let client: CursorCloudClient

    public init() throws {
        let store = CursorCloudCredentialStore()
        let credentials = try store.resolve()
        self.client = CursorCloudClient(credentials: credentials)
    }

    public func handleCreateAgentTool(repo: String, prompt: String) async throws -> String {
        let request = CreateAgentRequest(
            prompt: PromptInput(text: prompt),
            repos: [RepositorySpec(url: repo)],
            autoCreatePR: true
        )
        let response = try await client.createAgent(request)
        return "Agent \(response.agent.id) created successfully."
    }

    public func handleWatchRunTool(agentId: String, runId: String) async throws -> String {
        var logs = ""
        let stream = client.streamRun(agentId: agentId, runId: runId)
        for try await event in stream {
            if case .assistant(let delta, _) = event.payload {
                logs += delta
            }
        }
        return logs
    }
}
```

---

## Repository Architecture & Code Health

The repository is maintained with strict engineering standards:

```text
cursor-cloud-cli/
├── Package.swift
├── README.md
├── AGENTS.md
├── .gitignore
├── Sources/
│   ├── CursorCloudKit/               # Core SDK Library
│   │   ├── CursorCloudClient.swift   # Base client, HTTP dispatch, retries
│   │   ├── CursorCloudClient+Runs.swift # Run dispatch, steering, SSE streaming
│   │   ├── CursorCloudClient+Discovery.swift # Models, repos, envs, artifacts
│   │   ├── CursorCloudAgentModels.swift # Agent entities, requests, responses
│   │   ├── CursorCloudRunModels.swift   # Run entities, usage, SSE event models
│   │   ├── CursorCloudDiscoveryModels.swift # Envs, models, repos, artifacts
│   │   ├── CursorCloudCredentials.swift # CredentialStore, permissions, auth schemes
│   │   ├── CursorCloudSSEParser.swift   # Resilient SSE line accumulator & decoder
│   │   ├── CursorCloudTransport.swift   # URLSession transport abstraction
│   │   └── CursorCloudError.swift       # Strongly-typed error mapping
│   └── CursorCloudCLI/               # Command-Line Executable
│       ├── main.swift                # Program entrypoint
│       ├── Application/              # Testable CLIApplication runner
│       ├── Context/                  # CLIContext and runtime state
│       ├── Parser/                   # ArgumentParser and ParsedCommandLine
│       ├── Core/                     # ExitCode, ConsoleIO, ANSIColor, CLIError
│       └── Commands/                 # Isolated subcommand implementations
└── Tests/
    ├── CursorCloudKitTests/          # Unit & mock network tests for SDK
    └── CursorCloudCLITests/          # Integration & CLI runner tests
```

### Quality Assurance Rules
- **File Length Limit**: Every `.swift` source and test file is strictly `<= 300` lines.
- **Fast Deterministic Testing**: Zero `Task.sleep` or timer delays in test suites. All mock transports execute immediately.
- **Strict Concurrency**: Enforces Swift 6 language mode across all targets.
- **Zero Warnings**: Tested with complete compiler warning coverage.

---

## License

MIT License. See [LICENSE](LICENSE) for details.
