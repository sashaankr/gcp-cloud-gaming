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

Review a separately approved Singapore-only, disposable RDP test with the shortest supported session that leaves enough time for setup. Budget for the full configured runtime and potential egress. Keep the original cloud DELETE deadline and the independent cleanup monitor. Capture the run, deadline and worker receipt. Close the browser and deliberately stop only the dashboard backend once the monitor is verified running. Let the VM expire with the independent monitor available. Restart the backend and reconcile the original run. Do not restart the VM or extend its deadline. [Compute Engine runtime limit behavior](https://docs.cloud.google.com/compute/docs/instances/limit-vm-runtime)

Pass requires a cloud record of automatic VM deletion, independent inventory showing no VM, boot disk, VPC, subnet, firewall or IAP grant, empty Terraform state, an exited owned tunnel and monitor, no encrypted credential file, and a completed history record with a verified deletion-time estimate or an explicit unavailable value. If cleanup cannot be verified, leave the run blocked and follow the existing recovery procedure. Record clock evidence, the approved manifest, and sanitized outcomes locally.

Live capacity exhaustion generally cannot be scheduled. Exercise that branch offline. A later approved live batch can supply evidence if a natural capacity error occurs. This proposal authorizes no deployment, forced capacity failure, or controller outage beyond what is explicitly reviewed for the future test.
