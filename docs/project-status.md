# Project status

**Phase 7.5 live run completed and teardown was verified. Some acceptance checks remain open.** The React dashboard provisioned Singapore, reached Ready and supported Windows login through IAP RDP. [Live results and remaining checks](phase-7.5-result.md)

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

Phase 7.7 is closed. The live dashboard provisioned the Singapore VM, generated one Windows credential without a terminal prompt, preserved the credential and RDP connection across backend restart, and verified teardown and credential removal. Session history agreed with the VM-deletion-based US$0.32 infrastructure estimate. No new deployment is approved. [Phase 7.7 evidence](phase-7.7-result.md)

The next work is a proposed [Phase 7.8 safety acceptance pass](phase-7.8-safety.md). Natural deadline expiry with the backend offline still needs live evidence. Taiwan fallback retains offline coverage. [Phase 8 golden image strategy](phase-8-golden-image.md) is design only. No cloud operations are authorized at this checkpoint.
