# Local dashboard architecture

The app uses React and TypeScript with Vite, Chakra UI, Framer Motion and React Icons. Inspired by Gamepedia, it separates reusable components, hooks, API services and the theme. npm workspaces share one lockfile and one local launch command. Vite builds the frontend and Fastify serves the bundle and API together at `127.0.0.1:4173`. Fastify provides schema validation, fixed routes and an in-process HTTP test interface.

## API and trust boundary

The single-user API accepts only the exact loopback host. It rejects foreign origins and cross-site browser requests. Same-origin bootstrap requires a custom header and issues a process-scoped, random HttpOnly SameSite cookie plus a CSRF token. Mutations require the cookie, exact origin and matching CSRF header. The server does not enable CORS, accept commands, or expose the repository as static content. This boundary is for the local browser. A program already running as the same OS user can access the local simulator. No account passwords or cloud credentials are used.

| Operation | Contract |
| --- | --- |
| `GET /api/bootstrap` | Establish local browser authentication |
| `GET /api/state` | Read current configuration, plan, activity and history |
| `GET /api/events` | Stream authoritative snapshots over SSE |
| `PUT /api/configuration` | Validate the next configuration and invalidate pending approval if changed |
| `POST /api/plan` | Generate a simulated plan for the requested configuration revision |
| `POST /api/approve` | Require the current plan ID and its exact SHA-256 |
| `POST /api/connect/rdp`, `/api/connect/moonlight` | Simulate fixed, readiness-gated connection operations |
| `POST /api/streaming/setup` | Simulate interactive setup completion |
| `POST /api/stop` | Simulate teardown or retry verification |

The backend persists transitions before publishing them. It serializes approval and cleanup on the event loop, keeps one active run and rejects conflicting operations. Timed transitions are replayed against their original timestamps after restart. This preserves a simulated VM’s deadline across process downtime. Fallback happens only for the simulated capacity error, after successful verification of the failed attempt. An unexpected error or incomplete teardown blocks planning until cleanup is verified. Simulator data lives in `%LOCALAPPDATA%\CloudGaming\dashboard`.

## Infrastructure continuity

The CLI and dashboard share a private Windows runtime outside the checkout. Closed-session state, old plans and previous backups are in the checksum-verified historical archive. New candidates copy Terraform sources from `terraform/` and bootstrap files from `powershell/guest/`. See [runtime paths and recovery](runtime.md) for the migration and rollback procedure.

## Separately reviewed live milestone

Add a fixed-operation PowerShell adapter using typed arguments and redacted structured events. Verify each candidate’s actual Terraform binary plan hash and the manifest before accepting a deployment request. Reuse the CLI’s operation lock, independent cleanup monitor, cloud-side DELETE deadline and verified fallback. Reconcile active and interrupted CLI journals at startup. For live status, read the actual cloud deletion timestamp and distinguish unknown telemetry from confirmed readiness. IAP RDP remains the default. Optional Moonlight uses the verified private tailnet path with interactive enrollment and pairing. Credentials and raw command streams stay outside the API and browser. Keep the retained disk capability opt-in through the CLI.
