# ACRev platform guide

[Product vision](#product-vision) · [Inputs](#inputs) · [CLI](#cli) · [MCP](#mcp) · [Deep links](#deep-links) · [Results](#results) · [Monitoring](#monitoring) · [Roadmap](#roadmap)

## Product vision

ACRev is an **agentic pull request review platform for macOS**. Start a review where the change originates, let each agent focus on a specific skill, and bring the findings back to the developer with the relevant lines of code. The person reviewing the change decides what to publish. Operations teams can monitor review activity in their existing observability tools.

The caller, the code being reviewed, the review agent and the monitoring destination are independent choices. For example, a coding assistant can submit a GitHub PR through MCP, a CLI reviewer can examine it, and an OpenTelemetry collector can receive timing and status information. None of those external tools is required to explore the native demo.

```text
Mac app     Editor task     Coding agent     Launcher     Local automation
   │             │               │              │                │
   │          CLI + JSON      MCP stdio    acrev://       CLI + JSON
   └─────────────┴───────────────┴──────────────┴────────────────┘
                                 │
                      Local ACRev engine
                    queue · context · diff · history
                                 │
          Specialist roles, each with a focused review skill
                security · correctness · testing · …
                                 │
                    Findings and source evidence
                       ├── macOS inspection and approval
                       ├── CLI JSON or MCP results to caller
                       └── optional operational signals → OTLP receiver
```

**One example.** A login change needs more than a general code summary. The security reviewer checks who can access the account. The correctness reviewer follows the session state. The testing reviewer looks for a missing regression case. The developer inspects the findings together and decides which comments are useful. Multiple roles can use the same runtime. Twelve available roles do not imply twelve separate models or simultaneous executions.

## Inputs

Rex, T3 and Orca are examples of possible starting points. Use the interface your tool actually exposes. These examples do not claim native plugins, certification or end-to-end testing of any named third-party app.

| Where work starts | What the caller needs | What it can receive |
|---|---|---|
| ACRev on macOS | Open the app and press ⌘N | Review queue, changes, evidence and history |
| Editor, coding assistant, task runner, shell or Git hook | Run a local command and read stdout | Submitted job IDs or a JSON detail object |
| Agent or IDE with MCP support | Launch a local stdio MCP process | Tool results for submission, inspection, recent jobs and service status |
| Launcher, shortcut or browser | Open a macOS URL scheme | Navigation or dispatch in ACRev. No synchronous response |
| External CI or another machine | A trusted runner on the Mac with access to the correct logged-in user session and engine | CLI results through that runner. There is no public HTTP submission endpoint |

### What actually gets reviewed in the development build

| Submitted input | Current behavior |
|---|---|
| GitHub pull request URL | Public PRs can run without GitHub authentication. Private PRs require an authorized account. A live run needs a parsed diff, a checkout at the expected SHA and an available reviewer. |
| GitLab merge request URL | Accepted for intake. The current engine does not fetch a live GitLab MR diff for specialist execution. |
| Local repository, staged, uncommitted or branch request | The CLI accepts these selectors. The engine can prepare a detached HEAD worktree, but does not yet pass the requested local diff to live agents. |
| Demo fixtures | Demo mode and designated development fixtures are simulated. |
| Missing diff or mismatched checkout | Live review stops with an incomplete result. No synthetic findings replace the missing review. |

The [engine](../Sources/ACRevCore/ReviewOrchestrator.swift) creates runs from requested roles. CLI and MCP request security, correctness, reliability and testing. The risk selector analyzes changed paths and records reasons. Auto mode can choose roles based on changed paths. Explicit selection keeps the requested roles. Each specialist gets a detached worktree. The website’s file selector illustrates the intended routing behavior.

**Before submitting private code**, check the configured destinations and your permission to share the change. A review prompt may contain repository and branch names, PR title, author handle, skill instructions and up to 12,000 characters of diff. The default loopback Ollama endpoint can also receive up to 5,200 characters of numbered source context. External CLIs can have wider access. The built-in agent uses a configured gateway before Ollama. An explicit external CLI selection fails if the executable is unavailable. The Codex adapter requests read-only execution and structured output. Reviewer Results displays its actual runtime version and reported token usage when available. Enabling a model is separate from enabling monitoring.

## CLI

Open the app and start its engine first. Run the commands on the same Mac and in the same user session. Homebrew installations already provide the `acrev` command on your PATH. For a DMG installation without the optional CLI symlink, define the shell function below.

```bash
# DMG installation only
acrev() { /Applications/ACRev.app/Contents/Resources/bin/acrev "$@"; }

# Both installation methods
acrev service status --json
```

To test with fixtures, quit the app and launch demo mode with `acrev-app --demo` for Homebrew or the `open` command below for a DMG installation. Pass the matching flag to the CLI.

```bash
# DMG installation only
open -n /Applications/ACRev.app --args --demo
# Both installation methods: wait for the demo workspace to load.
acrev --demo review https://github.com/acme/payments-service/pull/412 --source rex --wait --json
```

For live work, replace OWNER, REPO and the number with an authorized PR. Choose the runtime separately from the source label.

```bash
acrev review https://github.com/OWNER/REPO/pull/42 --source orca --agent codex --json
acrev jobs list --json
acrev jobs get JOB_ID --json
acrev jobs cancel JOB_ID
```

`trigger` is an alias for `review`. Submit multiple URLs in one invocation and retain **every** returned ID. Label the caller with `--source`, for example `rex`, `t3`, `orca`, `hook` or another short tool name. It is caller-provided context, never proof of identity. Do not put secrets, user names, paths or repository names in this field. The local job record retains the label.

```bash
# Intake examples only. These do not yet run live local or GitLab reviews.
acrev review --repo . --staged --source hook --json
acrev review --repo . --uncommitted --source rex --json
acrev review --repo . --branch main..HEAD --source t3 --json
acrev trigger https://gitlab.com/GROUP/PROJECT/-/merge_requests/42 --source orca --json
```

## MCP

You can select custom reviewer folders with the optional `skills` array (for example, `["security", "kubernetes-policy"]`). List installed reviewers with `acrev skills list`. CLI requests accept repeated `--skill <folder-id>` flags. Read the [skill authoring guide](../skills/README.md).

Use this example in a client that supports the mcpServers configuration format. For a Homebrew installation, replace the command path with the absolute path returned by `command -v acrev`. Adapt the enclosing settings to your client. For fixtures, add `--demo` to the arguments and run the demo engine. Only give trusted clients access because the tools can retrieve review details across repositories.

```json
{
  "mcpServers": {
    "acrev": {
      "command": "/Applications/ACRev.app/Contents/Resources/bin/acrev",
      "args": ["mcp-serve"]
    }
  }
}
```

| Tool | Arguments and response |
|---|---|
| `acrev_service_status` | No arguments. Check the engine before dispatch |
| `acrev_trigger_review` | Provide `url` or an absolute `repoPath`. Optional `source`, `profile` and `agent`. Returns a job array |
| `acrev_get_review` | Supply `jobID` from the submitted job’s `id`. Returns job, findings and diff files |
| `acrev_list_reviews` | No arguments. Lists queue and history |

Example tool arguments for `acrev_trigger_review` in demo mode

```json
{"url":"https://github.com/acme/payments-service/pull/412","source":"t3","profile":"Standard"}
```

Check `isError` first. The MCP server returns the encoded JSON in the text content. Poll with `acrev_get_review` until the job leaves its active state. The MCP tools do not publish comments. An agent that receives review details may forward them to its own model provider.

## Deep links

```bash
open 'acrev://review?url=https%3A%2F%2Fgithub.com%2FOWNER%2FREPO%2Fpull%2F42&source=orca'
open 'acrev://open?job=JOB_ID'
```

A launcher can also use `acrev://review?repo=%2Fpath%2Fto%2Frepo&mode=uncommitted&source=rex` for local intake. Percent-encode query values and use each key once. Treat incoming links as actions. They may initiate review work and configured network requests. Never embed credentials. Use CLI or MCP when the caller needs a result.

## Runtime checks and routing

The desktop **Settings → Integrations** screen reports discovered CLI versions and timestamped test results. Test a CLI or gateway using the synthetic two-line review fixture. Run provider connectivity checks separately.

```sh
acrev integrations test-agent codex
acrev integrations test-agent claude
acrev integrations test-agent gemini
acrev integrations test-agent opencode
acrev integrations test-agent native local-ollama
acrev integrations test public-github
```

Each runtime test returns exit 1 and a diagnostic when installation, authorization, inference or structured validation fails. Successful tests are persisted locally. For configured model gateways, use the integration ID as the second argument to test-agent native. The desktop settings can specify a model ID for each CLI and standard or deeper models for a gateway. Default CLI and MCP triggers use the active workspace execution settings; explicit --agent and --skill options take precedence. In Auto mode, changed paths, fork metadata and workspace purpose select relevant enabled starter and custom skills.

## Results

Without `--wait`, JSON submission returns an array of jobs. Use `jobs get` for each ID. With `--wait`, the CLI polls every submitted job until the configured wait deadline (default 600 seconds, bounded to 30–3,600 seconds). It returns one detail object for a single job or an array for a batch. Inspect `job.status`, `job.gateStatus`, `job.agentRuns`, `job.errorMessage`, `findings` and `diffFiles`. Each completed live specialist records its static behavior checks in `reviewChecks`, including input, expected and observed behavior, verdict and a finding reference for mismatches. Repository tests require a separate trusted test run. Do not log raw detail payloads in public CI.

- Continue polling queued, preparing or running jobs. Stop at a caller-defined deadline.
- Surface partial failures, cancellation, stale results, missing diffs and failed reviewers as incomplete. Route findings and awaiting-approval jobs to a person.
- Exit 0 means all submitted live reviews completed validation and reported no findings. Exit 1 indicates a failed, partial, cancelled, stale, simulated or unvalidated review. Exit 2 indicates findings requiring attention (or invalid input), and exit 3 means a review was still active at the wait deadline. Inspect execution mode, specialist completion and evidence before making a merge decision. Use the results for human review.
- Verify the actual diff and reviewer output. A local publication record is not a remote receipt. Confirm posted comments in the Git host.

## Monitoring

Telemetry is **off by default**. CLI and MCP return detailed review results to their caller. The monitoring channel separately sends operational summaries to a receiver you choose.

1. In **Settings → Telemetry**, enable external OpenTelemetry export and leave **Strict Attribute Allowlist & Redaction** on.
2. Enter the full OTLP/HTTP JSON trace endpoint, for example `http://127.0.0.1:4318/v1/traces` for a local collector. For remote receivers use trusted HTTPS. Use a generic service name such as `acrev-engine`. Keep credentials and identifiers out of URLs and labels.
3. Save settings. Choose **Test OTLP Ping** and find the `reviewops.ping` span. The ping only checks the trace path.
4. Run a fixture job against a test receiver. Look for a `reviewops.job.execute` span and a structured completion log. Verify both paths independently. Disable export and save again to stop sending future telemetry.
5. For a production dashboard, filter job records to `reviewops.execution_mode=github_live` and inspect failures separately. This value identifies the live execution path, not successful completion.

| Signal | Destination | What to look for |
|---|---|---|
| Traces | Exact configured URL ending in `/v1/traces` | Job duration, status and gate, retry spans and connectivity pings |
| Structured logs | Same receiver with `/v1/logs` substituted | Completion status, finding count and caller category |
| Metrics | No direct metrics export in this version | Derive counts, rates and percentiles in your collector or backend |

Job attributes retain the `reviewops.` prefix. They include `job_status`, `gate_status`, `execution_mode`, `trigger_source`, `duration_ms`, `findings_count`, `input_tokens`, `output_tokens` and `worktree_isolated`. Attribute values are strings. Convert counts and durations to numbers before aggregating. Token counts may be estimates. Unknown caller labels are exported as `other`. The local job still retains the original input. Retry spans use `agent_role`, `agent_kind`, `attempt` and `duration_ms`. Single-agent retries are limited to the offline demo. Resubmit a live review to retry.

For a useful first dashboard, count completed jobs by source, chart p95 duration and compare failed or partial jobs with total jobs. Exclude simulated jobs from production counts. Track blocked reviews separately from infrastructure errors. Use one signal for counting jobs to avoid double-counting traces and logs.

Route through an OpenTelemetry Collector when a vendor requires its own authentication, protocol conversion or separate destinations. Grafana, Datadog, Honeycomb, Jaeger and Langfuse are examples of possible downstream systems. Check each receiver’s signal support. Direct compatibility with every vendor is not established. ACRev does not export full model conversations or a complete per-agent trace tree.

Delivery is best effort with a five-second request timeout. A successful review does not guarantee delivery. For missing data, check the full trace URL, OTLP/HTTP JSON support, both receiver pipelines, service name, collector response and time range. Turning off exports does not disconnect Git hosts, agents or gateways, or erase data already delivered.

## Roadmap

The goal is one review workflow across local changes and Git providers, with explicit model destinations, evidence tied to a revision and human control of publication. Next priorities are live local and GitLab diffs, explicit incomplete states when evidence is missing, further routing validation, real retry execution and per-agent trace correlation. Longer term, versioned extension contracts can support more hosts, harnesses, requirement sources, skills and monitoring destinations without requiring an ACRev cloud account.

[Source for CLI and MCP](../Sources/ACRevCLI/main.swift) · [URL handling](../Sources/ACRevApp/AppStore.swift) · [Review engine](../Sources/ACRevCore/ReviewOrchestrator.swift) · [Exporter](../Sources/ACRevCore/OTLPExporter.swift)
