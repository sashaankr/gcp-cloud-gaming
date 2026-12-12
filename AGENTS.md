# Working on GCP Cloud Gaming

Start with [project status](docs/project-status.md) for the handoff and approval state. Use the [roadmap](docs/roadmap.md) for milestone scope, [decisions](docs/decisions.md) for rationale, and the [changelog](CHANGELOG.md) for changes by milestone.

## Architecture and conventions

- Follow the [architecture guide](docs/architecture.md). The local React dashboard calls a loopback Fastify API. The live provider uses a structured PowerShell bridge and the existing Terraform runner. Keep simulation isolated from live commands.
- Keep API actions typed, narrowly scoped and validated. Use structured responses and redacted events, and route changes through the existing entry points. Preserve Windows PowerShell 5.1 compatibility for guest scripts and use PowerShell 7 on the controller.
- Follow the existing UI, TypeScript and PowerShell conventions. Keep documentation with the code it describes and reference existing procedures.

## Deployment and recovery

- Simulation is the default. Live applies require separate explicit approval of the exact saved batch after reviewing scope, expiry and costs. A changed manifest or candidate hash requires fresh review. Preserve the approved fallback order and continue only after confirmed capacity failure and verified cleanup.
- Preserve the single-controller lock, IAP-only RDP, private streaming, cloud-enforced deletion deadline and independent cleanup monitor. Verify Terraform state and cloud cleanup before permitting another deployment. Treat interrupted or ambiguous runs as unresolved.
- Keep credentials, passwords, auth keys, private state, saved plans and sensitive logs outside Git and project documentation. Follow the [runtime and recovery guide](docs/runtime.md). Use the [live review procedure](docs/live-review.md) before any dashboard deployment and the [operations guide](docs/operations.md) for CLI recovery.

## Stable checkpoint and next-phase proposals

Read the [Phase 7.8 acceptance record](docs/phase-7.8-result.md) and [live closeout](docs/phase-7.8-live-result.md) for the verified baseline tagged `v0.7.8`. The PhotonRig project and hosted architecture are future scope.

Use the [Phase 7.8 safety checklist](docs/phase-7.8-safety.md) and [Phase 8 golden image strategy](docs/phase-8-golden-image.md) as design handoffs. Each new live batch, builder VM, image, snapshot or persistent disk needs separate explicit approval.

## Validation and milestone handoff

Run the relevant checks under [Tests in the README](README.md#tests). Use offline fixtures for provider failures and lifecycle tests. Live verification requires separate authorization. Record the method, outcome and evidence boundary for each material result. Call out checks that did not run and any outstanding cleanup.

For every completed major milestone, update [project status](docs/project-status.md), the [roadmap](docs/roadmap.md) and [changelog](CHANGELOG.md). Update [decisions](docs/decisions.md) when a durable choice changes. Record regression results and any deviations from scope, then commit the relevant docs alongside the implementation. For a docs-only milestone, commit the handoff and its review together.

## PhotonRig planning handoff

Read the [Phase 8.1 proposal](docs/photonrig-phase-8.1.md) before hosted work. The GitHub Actions delivery direction is approved. Review remaining hosted design decisions and the Phase 8.2 configuration gate before any cloud changes. Keep v0.7.8 runnable and preserve project and state separation. Cloud enablement, IAM, quota requests and deployment need separate approval.
