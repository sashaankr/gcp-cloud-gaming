# Local dashboard architecture

The app uses React and TypeScript with Vite, Chakra UI, Framer Motion and React Icons. Inspired by Gamepedia, it separates reusable components, hooks, API services and the theme. npm workspaces share one lockfile and one local launch command. Vite builds the frontend and Fastify serves the bundle and API together at `127.0.0.1:4173`. Fastify provides schema validation, fixed routes and an in-process HTTP test interface.

## API and trust boundary

The single-user API accepts only the exact loopback host. It rejects foreign origins and cross-site browser requests. Same-origin bootstrap requires a custom header and issues a process-scoped, random HttpOnly SameSite cookie plus a CSRF token. Mutations require the cookie, exact origin and matching CSRF header. The server does not enable CORS, accept commands, or expose the repository as static content. This boundary is for the local browser. A program already running as the same OS user can access the local simulator. Google Cloud account credentials stay in the SDK. The Windows guest password is available only through the protected credential route for the approved run and remains in modal memory while displayed.

| Operation | Contract |
| --- | --- |
| `GET /api/bootstrap` | Establish local browser authentication |
| `GET /api/state` | Read current configuration, plan, activity and history |
| `GET /api/events` | Stream authoritative snapshots over SSE |
| `PUT /api/configuration` | Validate the next configuration and invalidate pending approval if changed |
| `POST /api/plan` | Generate a simulated or saved Terraform plan for the current configuration revision |
| `POST /api/approve` | Require the current plan ID and its exact SHA-256 |
| `POST /api/connect/credentials` | Read the approved Windows credential or retry a safe preparation failure. Requires the run ID, authentication, exact origin and CSRF. |
| `POST /api/connect/rdp`, `/api/connect/moonlight` | Connect through the fixed, readiness-gated live or simulated paths |
| `POST /api/streaming/setup` | Simulate interactive setup completion |
| `POST /api/stop` | Start scoped teardown or retry verification |

The backend persists transitions before publishing them. It serializes approval and cleanup on the event loop, keeps one active run and rejects conflicting operations. Timed transitions are replayed against their original timestamps after restart. This preserves a simulated VM’s deadline across process downtime. Fallback happens only for the simulated capacity error, after successful verification of the failed attempt. An unexpected error or incomplete teardown blocks planning until cleanup is verified. Simulator data lives in `%LOCALAPPDATA%\CloudGaming\dashboard`.

## Infrastructure continuity

The CLI and dashboard share a private Windows runtime outside the checkout. Closed-session state, old plans and previous backups are in the checksum-verified historical archive. New candidates copy Terraform sources from `terraform/` and bootstrap files from `powershell/guest/`. See [runtime paths and recovery](runtime.md) for the migration and rollback procedure.

## Live provider

Simulation and live mode have separate persisted state and share the authenticated API. A live-enabled launch makes mode selection available. Mode changes require a confirmation and are rejected while a session or unresolved operation is active. The simulator never calls the PowerShell bridge.

The controller uses a fixed PowerShell bridge with structured JSON. Read-only requests use standard input. Apply, stop and RDP use restricted per-run worker request files and durable receipts. It invokes approved CLI entry points with validated arguments, returns allowlisted status data, and keeps raw plan text and subprocess streams in trusted local files or windows. Fastify queues operations asynchronously and sends authoritative snapshots over SSE. The runner retains the shared execution lock, binary plan and manifest checks, and verified regional fallback. Recovery consults the local run journal and cloud status. It never automatically reapplies an interrupted plan.

The live countdown reads Compute Engine's effective termination timestamp when available. The controller starts a separate cleanup monitor for a verified winner. The VM retains its independent maximum duration and DELETE action. RDP uses a loopback IAP tunnel whose listener is checked against the child process tree. Moonlight uses the existing private tailnet and guest readiness checks.

The [live runbook](live-review.md) describes the separate approval gate. Phase 7.7 verified terminal-free deployment, RDP recovery, credential removal and complete teardown. The [Phase 7.8 safety proposal](phase-7.8-safety.md) records outstanding checks. The public Windows image and disposable session state remain the defaults. [Phase 8 image design](phase-8-golden-image.md). [Compute Engine instance fields](https://docs.cloud.google.com/compute/docs/reference/rest/v1/instances)

### Windows worker lifetime

The read-only bridge uses an attached PowerShell process. Apply, stop and RDP are launched by an attached bootstrap process using Windows PowerShell 7 `Start-Process` to start an independent hidden worker. This avoids the Windows launch combination that exited without running the PowerShell command or producing its JSON. Each worker takes a per-run lease and writes a process identity and an atomic receipt to the restricted runtime. Receipts retain the bridge exit code, JSON envelope classification, and whether stderr was present. Raw untrusted output is omitted. The Terraform runner still holds its shared execution lock around mutation, and the separate cleanup monitor retains its existing lifecycle. On backend restart, the controller reconciles the worker lease and execution journal without replaying the operation. [PowerShell process lifetime](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/start-process#example-8-create-a-detached-process-on-linux)


## Stable release boundary

Phase 7.8 preserves the loopback dashboard, PowerShell runner and Terraform boundaries. Compute Engine independently deleted the VM at its runtime limit while Fastify was offline. The separate local monitor removed the remaining infrastructure. The controller remained online throughout. [Phase 7.8 live result](phase-7.8-live-result.md)
