# Project status

**Phase 7.4 is complete. Phase 7.5 is pending separate approval for the first end-to-end live deployment through the React dashboard.** No live dashboard deployment has been performed. The Phase 7.4 implementation is on GitHub at commit `5841102`. This documentation milestone did not create cloud resources.

## Implemented and verified offline

- The React dashboard supports a default simulator and an opt-in live Fastify provider. The live provider uses the existing PowerShell runner for exact saved-plan approval, capacity fallback, status recovery, IAP RDP, and verified cleanup.
- Phase 7.4 passed the production build, the Microsoft Edge lifecycle and keyboard checks, 13 backend tests, the PowerShell and WPF regressions, and validation of both Terraform modules. The runtime migration and rollback fixtures passed, and the historical archive checksums were independently verified.
- Active runtime is outside the checkout under restricted LocalAppData. The migration preflight found no remaining gaming resources and 12 empty current Terraform states. The recovery checkpoint is `checkpoint/phase7-4-before-runtime`. See [runtime storage and recovery](runtime.md).

## Verified on actual VMs through the earlier CLI workflows

- The Standard L4 Windows VM and IAP RDP worked. The corrected Windows PowerShell 5.1 bootstrap resumed on the same VM, installed GRID and the gaming prerequisites, rebooted and reported ready. [Phase 2 evidence](operations.md#phase-2-live-integration-test)
- Moonlight streaming worked over direct Tailscale after a console handoff. Audible gameplay was confirmed after manual VB-CABLE setup. A negotiated 1080p60 stream was observed. Automated audio routing, the guest's actual display mode and automatic ephemeral node removal remain unverified. [Streaming evidence](operations.md#phase-4-live-validation-checklist)
- The opt-in game disk preserved files across two Singapore sessions and restored the G: mount. Epic redownloaded the game. Phase 6 closed after verified deletion of the test disk. [Storage evidence](operations.md#phase-6-closure)

## Next checkpoint

Phase 7.5 preparation reached saved-plan review through the dashboard API. Both candidate binaries and the manifest were independently checked. The dashboard is waiting for separate explicit approval. No execution journal, session Terraform state or deployment was created. Build, Edge lifecycle, 14 backend tests and mocked fallback/monitor regressions passed. The preflight also fixed an ACL initialization error by validating existing private access rules and updating only the Windows DACL if needed. The first live dashboard run should verify deadline telemetry, independent monitoring, interactive credentials and tunnel ownership, browser and backend recovery, and complete teardown. [First live test proposal](live-review.md)
