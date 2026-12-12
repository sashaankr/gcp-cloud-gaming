# Project status

**Phase 7.7 is closed, and Phase 7.8 preserves the stable local baseline.** The operator completed terminal-free credentials, IAP RDP and teardown. [Live results](phase-7.7-result.md) · [Acceptance matrix](phase-7.8-result.md)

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

Review proposed tag v0.7.8 and the Phase 7.8 acceptance record. Natural cloud expiry with the dashboard backend offline is proposed and requires separate approval of a saved batch. Taiwan failover has offline coverage. Phase 8 golden images and the PhotonRig transition are design-only. No project changes or cloud deployment are approved. [Safety test plan](phase-7.8-safety.md) · [Golden image strategy](phase-8-golden-image.md)
