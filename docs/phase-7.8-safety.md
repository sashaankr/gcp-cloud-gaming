# Phase 7.8 proposed final safety acceptance

Phase 7.7 verified terminal-free Windows provisioning and credentials, browser and backend recovery, IAP RDP login, manual dashboard teardown, removal of the encrypted credential, and the deletion-time infrastructure estimate. Its duplicate test called the real controller guards on a copied snapshot with the bridge disabled. Natural cloud expiry and Taiwan fallback were outside that run. [Phase 7.7 evidence](phase-7.7-result.md)

## Offline checks first

| Scenario | Pass condition |
| --- | --- |
| Concurrent approval and stale or modified plans | Exactly one worker can own an approved run. An incorrect manifest or changed candidate binary fails before any provider mutation. |
| Backend loss during deployment and teardown | Restart consumes the existing receipts and journals. No plan is replayed. Unresolved work blocks planning until cleanup is verified. |
| Capacity fallback | Mock a provider-confirmed capacity failure. Taiwan starts only after independent checks find the failed Singapore candidate clean, and only if both candidates were reviewed and approved. An ambiguous error or failed cleanup stops the batch. |
| Credential failure and expiration | Replay missing, ambiguous and late responses. One approved reset reservation stays authoritative, expired or closed credentials cannot be read, and verified cleanup removes the DPAPI artifact. |
| Loopback and tunnel ownership | Reject invalid host, origin, CSRF, and session requests. Verify no-store responses, no persistent browser password, and termination of only the owned IAP tunnel. |

## Proposed live expiry test

This test requires separate approval of a fresh dashboard batch. Use the existing project, Standard g2-standard-4, one L4 RTX Virtual Workstation, Windows Server 2022, IAP RDP, a disposable 100 GiB balanced boot disk, and a 30-minute runtime. Review Singapore `asia-southeast1-c` first and Taiwan `asia-east1-b` as bounded fallback. The dashboard currently prepares a two-candidate batch. If the operator wants Singapore only, review that scope separately before enabling it in the dashboard. Review the exact candidate hashes, manifest, fresh cost estimates and one automatic password generation for the winner. Use a 1,800-second DELETE limit and the existing independent cleanup monitor.

1. After approval, verify the saved-plan apply receipt, the live cloud termination timestamp, and the independent cleanup-monitor identity. Confirm readiness and the credential record if available. Establish the owned IAP tunnel if readiness arrives in time.
2. Close the browser and stop only the dashboard backend after the monitor is running. Keep the Windows controller and independent monitor online. Record that the backend is down and leave the VM running until its original expiry.
3. Observe Compute Engine's automatic deletion record and timestamp independently. Allow the monitor to finish. Restart the backend and confirm it reconciles the original run without replay or a fresh credential reset. Confirm no resources, IAP grant, active tunnel, held lock or encrypted credential artifact remains. Verify empty or absent state for both candidates and record a deletion-time estimate or explicit unavailable value.
4. If there is a capacity failure, allow fallback only after verified cleanup and only within the approved batch. If the VM did not start, the expiry test remains unverified. On missing deletion or incomplete cleanup, keep the run blocked and follow scoped recovery. Do not extend the VM deadline. [Compute Engine runtime limit behavior](https://docs.cloud.google.com/compute/docs/instances/limit-vm-runtime)

Do not force cloud capacity exhaustion or send a duplicate production approval as a test. Offline fixtures cover both scenarios. This document is a proposal. It authorizes no deployment or controller shutdown.
