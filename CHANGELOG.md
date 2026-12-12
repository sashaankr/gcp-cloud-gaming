# Changelog

## PhotonRig Phase 8.1 planning

- Documented the hosted architecture, migration boundary and approved GitHub Actions delivery policy. [Architecture](docs/photonrig-phase-8.1.md) · [CI/CD](docs/photonrig-cicd.md)

## Phase 7.8 live closeout

- Verified cloud-enforced VM deletion with Fastify offline, independent teardown and session-history recovery. Recorded the remaining natural-expiry cost reporting gap. [Live result](docs/phase-7.8-live-result.md)

## Phase 7.8 stable checkpoint

- Consolidated Phase 7 live evidence and offline acceptance, documented the natural-expiry approval gate, and proposed the local dashboard release tag. [Acceptance record](docs/phase-7.8-result.md)

## Phase 7.7 checkpoint

- Added the [Phase 7.8 safety acceptance plan](docs/phase-7.8-safety.md) and [Phase 8 golden image strategy](docs/phase-8-golden-image.md). Both retain their separate cloud approval gates.

## Phase 7.7 live closeout

- Verified terminal-free credential generation, RDP, restart recovery, complete dashboard teardown and encrypted credential removal. Confirmed the final estimate uses cloud VM deletion time. [Live results](docs/phase-7.7-result.md)

## Phase 7.7 preparation

- Recorded operator acceptance of the Phase 7.6 simulation and defined the terminal-free live acceptance checks. Deployment still requires separate approval.

## Phase 7.6 offline credentials and session accounting

- Added approval-bound password generation, an encrypted Windows DPAPI vault and a dashboard credential modal. Added verified IAP launch acknowledgement and stopped new live runtime estimates at cloud VM deletion. [Offline validation](docs/phase-7.6-result.md)

## Phase 7.5 live result

- Verified the Singapore dashboard deployment, Windows readiness, IAP RDP login and complete teardown. Fixed receipt collection that blocked credentials while the cleanup monitor was live. [Results and open checks](docs/phase-7.5-result.md)

## Phase 7.5 worker recovery

- Replaced the Windows detached-pipe launch with a PowerShell worker that survives backend exit, holds a per-run lease and produces sanitized exit receipts. Verified launch, restart, error handling and duplicate rejection with real Windows child processes and mocked infrastructure. Closed the initial batch through verified unstarted recovery and preserved the launch evidence.

## Phase 7.5 preparation

- Added safe startup recovery, clearer live and cleanup indicators, and DACL-only runtime initialization. Prepared the first dashboard plans and stopped at the approval checkpoint.

## Project continuity

- Added a repository handoff, milestone roadmap and decision record. Defined the validation and documentation convention for closing milestones.

## Phase 7.4

- Centralized local runtime data and archived historical state and plans with verified checksums. Refined simulation labeling, layout and shared pricing.
- Added the opt-in live PowerShell provider. The first dashboard-driven cloud deployment remains pending.

## Phase 7

- Tested the WPF simulator and preserved it as a legacy reference.
- Built the React simulator and reorganized the existing repository as a monorepo.

## Phases 5–6

- Improved console handoff and documented VB-CABLE and Epic launcher findings.
- Verified optional NVMe game storage across two sessions. Retired the experiment after Epic redownloaded the game and verified deletion of the retained disk.

## Phases 1–4

- Established the Windows gaming Terraform workflow, bounded fallback and one-hour teardown. Proved the Standard L4 profile.
- Automated guest bootstrap and fixed Windows PowerShell 5.1 state replacement and readiness reporting.
- Proved private Moonlight streaming and confirmed audible gameplay after manual VB-CABLE setup.

[Detailed phase history](docs/roadmap.md) · [Current verification status](docs/project-status.md)
