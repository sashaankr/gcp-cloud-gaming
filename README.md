# GCP Cloud Gaming

A local React dashboard for disposable Windows gaming PCs. Simulation is the default. The optional live provider uses the existing PowerShell and Terraform workflows.

## Launch the offline dashboard

On Windows with Node.js 24 LTS and npm, run these commands from the repository root.

```powershell
npm install
npm run dev
```

Open [Cloud Gaming](http://127.0.0.1:4173). The app binds to that loopback address. Select **Start Gaming PC**, review the simulated plan and its SHA-256 hash, then approve it. Use **Settings → Simulation settings** to try capacity fallback or cleanup failures. Browser reloads and server restarts recover the session from local simulator data.

The default launch simulates the entire lifecycle, including RDP and Moonlight. Prices use the same versioned estimate inputs as the CLI. Session estimates exclude tax and unverified credits, and show potential network egress separately.

Live mode requires a live-enabled launch, explicit mode selection, and separate approval of the exact saved batch. See the [first live test proposal](docs/live-review.md) and [runtime storage and recovery](docs/runtime.md).

## Stable local dashboard checkpoint

The [Phase 7.8 acceptance record](docs/phase-7.8-result.md) covers the tested local baseline and proposes annotated tag 0.7.8. Phase 7.7 verified terminal-free deployment, IAP RDP, refresh and restart recovery, and complete teardown. Natural expiry with the backend offline needs a [separately approved live test](docs/phase-7.8-safety.md). The PhotonRig identity and hosted architecture are future work.

## Repository layout

| Directory | Contents |
| --- | --- |
| `frontend/` | React, Chakra UI, Vite and browser tests |
| `backend/` | Fastify live and simulation providers, typed contracts, lifecycle and tests |
| `terraform/` | VM Terraform configuration and independent opt-in game disk module |
| `powershell/` | CLI entry points, orchestration and Windows guest scripts |
| `tests/` | PowerShell and local Terraform regression fixtures |
| `docs/` | Architecture, live CLI operations and historical findings |
| `legacy/wpf-dashboard/` | Tested offline WPF prototype |

The [architecture guide](docs/architecture.md) covers the API boundary, state recovery and future live integration. The [operations guide](docs/operations.md) preserves CLI usage and the Phase 6 results. The [WPF guide](legacy/wpf-dashboard/README.md) documents the reference prototype.

## Tests

```powershell
npm test
npm run build
```

Browser tests use Microsoft Edge and a separate in-memory simulator. Terraform verification requires the locked Google provider and consists of local validation. The PowerShell regression fixtures include Windows PowerShell 5.1 execution tests.

```powershell
foreach ($test in Get-ChildItem tests/Test-*.ps1) {
    pwsh -NoProfile -File $test.FullName
    if ($LASTEXITCODE) { throw "Failed: $($test.Name)" }
}
pwsh -NoProfile -STA -File legacy/wpf-dashboard/Start-Dashboard.ps1 -SmokeTest
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
terraform -chdir=terraform/game-disk init -backend=false
terraform -chdir=terraform/game-disk validate
```

## Project continuity

Start with [AGENTS.md](AGENTS.md) for the repository handoff, safety requirements and milestone update convention.
