# GCP Cloud Gaming

A local React dashboard for configuring, reviewing and simulating disposable Windows gaming PCs. The existing PowerShell and Terraform tooling remains available for separately approved infrastructure operations.

## Launch the offline dashboard

On Windows with Node.js 24 LTS and npm, run these commands from the repository root.

```powershell
npm install
npm run dev
```

Open [Cloud Gaming](http://127.0.0.1:4173). The app binds to that loopback address. Select **Start Gaming PC**, review the simulated plan and its SHA-256 hash, then approve it. Use **Settings → Simulation settings** to try capacity fallback or cleanup failures. Browser reloads and server restarts recover the session from local simulator data.

This build simulates the whole lifecycle, including RDP and Moonlight. All displayed costs and deadlines are illustrative. The API has no cloud, Terraform or PowerShell integration.

## Repository layout

| Directory | Contents |
| --- | --- |
| `frontend/` | React, Chakra UI, Vite and browser tests |
| `backend/` | Fastify mock API, typed contracts, lifecycle and tests |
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
