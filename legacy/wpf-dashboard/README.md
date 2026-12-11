# Phase 7 · Cloud Gaming Dashboard

Run the offline prototype on Windows with PowerShell 7.

```powershell
pwsh -NoProfile -STA -File .\legacy\wpf-dashboard\Start-Dashboard.ps1
```

Select a configuration and click **Start Gaming PC** to generate a simulated review. **Approve simulated deployment** starts the mock session. Try the capacity and cleanup failure scenarios in the configuration panel. Close and reopen the window during installation or cleanup to exercise recovery. The mock stores configuration, timestamps and fixed activity messages under `%LOCALAPPDATA%\GcpCloudGamingDashboard`. The connection buttons demonstrate the expected flow through dialogs. All prices and deadlines displayed by this build are simulated.

## Windows architecture

Use WPF and a PowerShell controller. WPF is native to Windows and works without a web server or a separate application framework install on the controller. The view consumes a session model. A future live adapter should run scripts outside the UI thread using structured request and response objects and typed local events.

| Dashboard action | Live integration proposed |
| --- | --- |
| Plan and approve | Reuse `Start-GamingPC.ps1` and the fallback runner. Extract a shared plan/apply boundary from the CLI while preserving the prompt for CLI users. Present actual Terraform plan text and estimates for both candidate zones. Bind approval to the reviewed run ID and manifest and verify all saved plan hashes before applying. |
| Recover and monitor | Use the journal and manifest for session discovery and the status script for infrastructure and bootstrap checks. Surface interrupted apply and pending teardown even if an unrelated newer plan exists. Reject conflicting active runs. Read the actual cloud deletion timestamp when available and mark the deadline unavailable otherwise. |
| Estimate accrued cost | Use the existing estimator with elapsed VM lifetime, bounded by the deletion deadline. Label rates and transfer assumptions. Keep historical billing, actual network usage and credits outside this estimate. |
| Connect RDP | Reuse the IAP tunnel on loopback, wait for it to listen, then launch Remote Desktop. Keep password reset interactive and outside captured output. Track and stop only the tunnel started for this session. |
| Connect Moonlight | Use the existing private peer, firewall and guest readiness checks. Keep Tailscale authentication, pairing and console setup interactive. |
| Clean up | Reuse `Stop-GamingPC.ps1`, the runner’s operation lock and verified deletion. Keep the cleanup monitor independent of the window. Retry only through an explicit cleanup action after a failure. |

Live integration should forward allowlisted phases and progress messages. Raw process streams, guest output and secrets should stay out of dashboard logs. For a live deployment the existing 15–480 minute range applies and 60 minutes remains the default. Keep storage disposable in the dashboard and leave the CLI’s opt-in disk capability available.

## Milestones

1. Offline prototype and regression tests.
2. Structured live adapter with fake command executors. Cover plan hash changes, ambiguous recovery, missing deadlines, capacity failures, cleanup verification failures and tunnel ownership before wiring any provider calls.
3. Read-only local preflight and review of the adapter. A live integration test requires separate deployment approval.

## Local checks

```powershell
pwsh -NoProfile -File .\tests\Test-DashboardMock.ps1
pwsh -NoProfile -STA -File .\legacy\wpf-dashboard\Start-Dashboard.ps1 -SmokeTest
```
