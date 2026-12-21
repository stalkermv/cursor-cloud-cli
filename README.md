# cursor-cloud & CursorCloudKit

[![Tests](https://github.com/stalkermv/cursor-cloud-cli/actions/workflows/tests.yml/badge.svg)](https://github.com/stalkermv/cursor-cloud-cli/actions/workflows/tests.yml)
[![Swift 6.0+](https://img.shields.io/badge/Swift-6.0+-orange.svg)](https://swift.org)
[![Platform macOS 15+ | Linux](https://img.shields.io/badge/Platform-macOS%2015+%20%7C%20Linux-blue.svg)](https://www.swift.org/platform-support/)
[![Cursor Cloud Agents API v1](https://img.shields.io/badge/Cursor%20API-v1-purple.svg)](https://cursor.com/docs/cloud-agent/api/endpoints)

A Swift client library (**CursorCloudKit**) and a command-line tool (**cursor-cloud**) for the
[Cursor Cloud Agents API v1](https://cursor.com/docs/cloud-agent/api/endpoints). The package has no
third-party dependencies.

This is an unofficial tool, not affiliated with or endorsed by Cursor or Anysphere.

- **CursorCloudKit** provides typed models, async requests, Server-Sent Events (SSE) decoding,
  retries, and credential lookup. It can be embedded in other Swift tools.
- **cursor-cloud** exposes the same API from the terminal. With `--json` it writes JSON (or
  line-delimited JSON for streams) to `stdout`, which makes it easy to call from scripts.

## Requirements

- macOS 15 or later, or Linux on x86_64 or arm64
- To build from source: Swift 6.0 or later (Xcode 16 or later on macOS)

## Installation

### Download a release for macOS

Download `cursor-cloud-<version>-macos-universal.tar.gz` from
[GitHub Releases](https://github.com/stalkermv/cursor-cloud-cli/releases). The archive contains a universal binary for
Apple silicon and Intel Macs, together with the license and this README.

Each release also has a `.sha256` file. In the download directory, check the archive before
extracting it:

```bash
shasum -a 256 -c cursor-cloud-0.1.0-macos-universal.tar.gz.sha256
```

Then extract the archive and install the binary:

```bash
tar -xzf cursor-cloud-0.1.0-macos-universal.tar.gz
cd cursor-cloud-0.1.0-macos-universal
xattr -d com.apple.quarantine cursor-cloud
install -m 755 cursor-cloud /usr/local/bin/cursor-cloud
```

The binary is not signed or notarized. If you downloaded the archive with a browser, macOS
quarantines it, and `install` keeps the quarantine attribute on the installed copy, so remove
it before installing. If the binary is not quarantined, `xattr` reports
`No such xattr: com.apple.quarantine`; you can ignore that message. If you installed the
binary without removing the attribute first, run
`xattr -d com.apple.quarantine /usr/local/bin/cursor-cloud`.

### Download a release for Linux

Releases also include static Linux binaries, which run on any distribution without extra
libraries: `cursor-cloud-<version>-linux-x86_64.tar.gz` and
`cursor-cloud-<version>-linux-arm64.tar.gz`, each with a `.sha256` file. In the download
directory:

```bash
sha256sum -c cursor-cloud-<version>-linux-x86_64.tar.gz.sha256
tar -xzf cursor-cloud-<version>-linux-x86_64.tar.gz
sudo install -m 755 cursor-cloud-<version>-linux-x86_64/cursor-cloud /usr/local/bin/cursor-cloud
```

### Build from source

```bash
git clone https://github.com/stalkermv/cursor-cloud-cli
cd cursor-cloud-cli
swift build -c release
install -m 755 .build/release/cursor-cloud /usr/local/bin/cursor-cloud
```

To use the library from another package, add the repository as a dependency and use the
`CursorCloudKit` product:

```swift
dependencies: [
    .package(url: "https://github.com/stalkermv/cursor-cloud-cli", branch: "main")
],
targets: [
    .target(
        name: "YourTool",
        dependencies: [
            .product(name: "CursorCloudKit", package: "cursor-cloud-cli")
        ]
    )
]
```

## Authentication

The API needs a Cursor API key. The key is resolved in this order:

1. The `--api-key <key>` option.
2. The `CURSOR_API_KEY` environment variable.
3. The credentials file: `$XDG_CONFIG_HOME/cursor-cloud/credentials.json`, or
   `~/.config/cursor-cloud/credentials.json` when `XDG_CONFIG_HOME` is not set.

```bash
# Interactive login; the key is entered at the prompt
cursor-cloud auth login

# Non-interactive login
echo "$CURSOR_API_KEY" | cursor-cloud auth login -
echo "$CURSOR_API_KEY" | cursor-cloud auth login --stdin

# Check the stored key with GET /v1/me
cursor-cloud auth status

# Remove the credentials file
cursor-cloud auth logout
```

The credentials file is written with `0600` permissions. Requests use
`Authorization: Bearer <API_KEY>` by default; pass `--auth-scheme basic` to send
`Authorization: Basic <base64(API_KEY:)>` instead.

## Commands

Run `cursor-cloud help` for the list of commands and global options, or
`cursor-cloud <command> --help` (also `cursor-cloud help <command>`) for the usage and options
of one command. Most commands accept `--json` (or `-j`).

### Agents

```bash
cursor-cloud agents                          # list agents
cursor-cloud agents list --repo owner/repo   # filter by repository
cursor-cloud agents list --status ACTIVE     # filter by status
cursor-cloud agents list --limit 20          # show at most 20 agents
cursor-cloud agents list --no-archived       # exclude archived agents
cursor-cloud agents show <agent-id>
cursor-cloud agents search "refactor-auth"
cursor-cloud agents archive <agent-id>
cursor-cloud agents unarchive <agent-id>
cursor-cloud agents delete <agent-id>
```

`agents list` includes archived agents by default; `--no-archived` excludes them. `--all` is
kept for compatibility and does the same as the default.

### Create an agent

```bash
cursor-cloud new [options] "<prompt>"
```

- `--repo <repo>`: `owner/repo`, an HTTPS URL, or an SSH URL. Can be repeated.
- `--branch <name>` (or `--ref <name>`): starting branch or ref.
- `--model <id>`: model to run, for example `composer-2.5`.
- `--env <name>`: custom environment name.
- `--name <name>`: label for the agent.
- `--auto-pr`: open a pull request when the run finishes.
- `--current-branch`: commit and push to the target branch instead of a new branch.
- `--image <url>`: attach an image.
- `--watch` (or `--stream`): stream live events until the run finishes.
- `--wait`: block until the first run finishes, fails, or is cancelled (`--timeout`, `--interval`).

```bash
cursor-cloud new \
  --repo octocat/Hello-World \
  --branch main \
  --model composer-2.5 \
  --auto-pr \
  --watch \
  "Fix the race condition in the database pool and add regression tests"
```

### Follow-up runs

```bash
cursor-cloud send <agent-id> "Run the unit tests"
cursor-cloud send <agent-id> "Run the unit tests" --wait-idle
cursor-cloud send <agent-id> "Run the unit tests" --wait --timeout 300 --json
cursor-cloud send <agent-id> "Add documentation comments" --watch
cursor-cloud send <agent-id> "Focus on the tokenizer" --steer-if-busy
cursor-cloud send <agent-id> "Apply the review comments" --steer

cursor-cloud steer <agent-id> "Stop refactoring the parser; focus on the tokenizer"
cursor-cloud cancel <agent-id>
cursor-cloud cancel <agent-id> --run <run-id>
```

- `--wait-idle`: wait until the agent is idle before sending the prompt.
- `--steer`: deliver the prompt to the active run instead of starting a new run.
- `--steer-if-busy`: if the agent is busy, deliver the prompt to the active run.
- `--watch` (or `--stream`), `--wait`: follow the run as with `new`.
- `--model <id>`, `--image <url>`: as with `new`.
- `steer` accepts `--watch` (or `--stream`) and `--wait`.

### Runs, streams, and chat

```bash
cursor-cloud runs <agent-id>
cursor-cloud runs <agent-id> --latest --json
cursor-cloud runs <agent-id> --limit 10
cursor-cloud runs <agent-id> --full --json    # include details for every listed run
cursor-cloud runs <agent-id> <run-id>

# Poll until the latest (or a specific) run reaches FINISHED, ERROR, or CANCELLED.
# Exits 0 on FINISHED and 1 on ERROR or CANCELLED.
cursor-cloud wait <agent-id> --json
cursor-cloud wait <agent-id> <run-id> --timeout 600 --interval 2

# Stream Server-Sent Events for the latest or a specific run.
# --last-event-id resumes the stream after that event.
cursor-cloud watch <agent-id>
cursor-cloud watch <agent-id> --run <run-id> --last-event-id evt_481023

# Line-oriented interactive session (:steer, :cancel, :runs, :status, :quit)
cursor-cloud chat <agent-id>
```

### Pull requests, usage, artifacts, and discovery

```bash
cursor-cloud pr <agent-id>        # branches and pull requests created by the agent's runs
cursor-cloud usage <agent-id>     # runs, duration, tokens, estimated cost

cursor-cloud artifacts <agent-id>
cursor-cloud artifacts <agent-id> download changes.patch --output ./changes.patch  # without --output, writes to stdout

cursor-cloud models
cursor-cloud repos
cursor-cloud envs list
cursor-cloud envs show <env-id>
cursor-cloud envs create --name "node-22-swift-6" --owner default
cursor-cloud envs delete <env-id>
```

## Scripting

- `--json` writes JSON to `stdout`. `watch --json`, and `new`/`send` with `--watch --json`,
  write one JSON event per line (JSONL).
- Pass `-` as the prompt to read it from `stdin`:
  `cat prompt.txt | cursor-cloud send <agent-id> -`.
- Errors and diagnostics go to `stderr`. In `--json` mode an error is written to `stderr` as
  `{"error": {"code": ..., "message": ..., "exitCode": ...}}`.
- `NO_COLOR=1` disables ANSI colors.

| Exit code | Meaning |
|:---:|---|
| `0` | Success |
| `1` | General error |
| `2` | Invalid arguments |
| `3` | Missing or rejected API key (401) |
| `4` | Agent, run, environment, or artifact not found (404) |
| `5` | Conflict (409) |
| `6` | Rate limited (429) |
| `7` | Network failure or server error (5xx) |

The client retries only idempotent requests (GET, DELETE, PUT) automatically; `new` and `send`
are retried only after a 429 response. Before retrying `new` or `send` by hand, check whether
the agent or run was already created.

## Library usage

```swift
import CursorCloudKit

let credentials = try CursorCloudCredentialStore().resolve()
let client = CursorCloudClient(credentials: credentials)

let identity = try await client.verifyIdentity()
print("Signed in as: \(identity.userEmail ?? "unknown")")

let result = try await client.createAgent(CreateAgentRequest(
    prompt: PromptInput(text: "Implement the OAuth2 PKCE flow"),
    repos: [RepositorySpec(url: "https://github.com/example/repo", startingRef: "main")],
    model: AgentModelSpec(id: "composer-2.5"),
    autoCreatePR: true
))

if let runId = result.agent.latestRunId {
    for try await event in client.streamRun(agentId: result.agent.id, runId: runId) {
        switch event.payload {
        case .assistant(let delta, _):
            print(delta, terminator: "")
        case .toolCall(_, let name, let status, _, _):
            print("\n[tool: \(name)] \(status ?? "")")
        case .done:
            print("\nStream closed.")
        default:
            break
        }
    }
}
```

## Tests

```bash
swift test
```

The tests use a mock transport and do not call the Cursor API.

## License

MIT. See [LICENSE](LICENSE).
