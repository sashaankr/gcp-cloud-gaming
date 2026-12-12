# Project status

**Phase 7 is closed at the stable local baseline `v0.7.8`.** The operator completed terminal-free credentials, IAP RDP and dashboard teardown in Phase 7.7. Phase 7.8 verified Compute Engine natural expiry and independent cleanup with Fastify offline. [Phase 7.7 results](phase-7.7-result.md) · [Phase 7.8 live closeout](phase-7.8-live-result.md)

## Implemented and verified offline

- The React dashboard supports a default simulator and an opt-in live Fastify provider. The live provider uses the existing PowerShell runner for exact saved-plan approval, capacity fallback, status recovery, IAP RDP, and verified cleanup.
- Phase 7.4 passed the production build, the Microsoft Edge lifecycle and keyboard checks, 13 backend tests, the PowerShell and WPF regressions, and validation of both Terraform modules. The runtime migration and rollback fixtures passed, and the historical archive checksums were independently verified.
- Active runtime is outside the checkout under restricted LocalAppData. The migration preflight found no remaining gaming resources and 12 empty current Terraform states. The recovery checkpoint is `checkpoint/phase7-4-before-runtime`. See [runtime storage and recovery](runtime.md).

## Verified on actual VMs through the earlier CLI workflows

- The Standard L4 Windows VM and IAP RDP worked. The corrected Windows PowerShell 5.1 bootstrap resumed on the same VM, installed GRID and the gaming prerequisites, rebooted and reported ready. [Phase 2 evidence](operations.md#phase-2-live-integration-test)
- Moonlight streaming worked over direct Tailscale after a console handoff. Audible gameplay was confirmed after manual VB-CABLE setup. A negotiated 1080p60 stream was observed. Automated audio routing, the guest's actual display mode and automatic ephemeral node removal remain unverified. [Streaming evidence](operations.md#phase-4-live-validation-checklist)
- The opt-in game disk preserved files across two Singapore sessions and restored the G: mount. Epic redownloaded the game. Phase 6 closed after verified deletion of the test disk. [Storage evidence](operations.md#phase-6-closure)

## Phase 7.6 offline checkpoint

The dashboard now supports integrated Windows credentials approved per run, an IAP tunnel acknowledgement and a cost estimate that uses cloud VM deletion time. The mock browser and backend suites and actual Windows DPAPI tests passed. [Phase 7.6 review and live checks](phase-7.6-result.md)

## Next checkpoint

The dashboard's cost lookup misses the natural-expiry `compute.instances.deferredDelete` operation. The Phase 7.8 history recovered with verified cleanup and a blank cost. Laptop-off cleanup and live Taiwan fallback remain unverified. Phase 8 golden images and PhotonRig remain design-only. [Live closeout](phase-7.8-live-result.md) · [Golden image strategy](phase-8-golden-image.md)

## PhotonRig Phase 8.1

Phase 8.1 planning is documented and the GitHub Actions delivery direction is approved. Hosted configuration requires independent Phase 8.2 approval. PhotonRig is active and billing linkage matches the experimental project. Compute Engine is disabled, so GPU quota is unverified. The [proposal](photonrig-phase-8.1.md) records the hosted design, cost model, readiness and implementation gates.
