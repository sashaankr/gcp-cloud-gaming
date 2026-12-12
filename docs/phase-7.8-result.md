# Phase 7.8 stable local implementation checkpoint

The Phase 7 local dashboard baseline is ready to preserve. The review starts from GitHub main `6c9b113`, which contains the Phase 7.7 live closeout. This checkpoint is documentation and offline verification only. The proposed annotated tag is `v0.7.8` on the reviewed checkpoint commit. It represents the local dashboard baseline. Tag creation and publication are pending.

## Acceptance evidence

| Capability | Evidence |
| --- | --- |
| Saved review and exact approval | Phase 7.7 approved a fresh manifest and candidate hashes through the live dashboard. Offline checks cover revision changes, stale review, concurrent approval and rejection of invalid hashes. |
| Windows provisioning and worker lifetime | Phase 7.7 reached Ready and produced an apply receipt while the independent monitor remained alive, without restarting the backend during deployment. The actual Windows worker test also terminates the parent around a mocked long-running operation. |
| Recovery and RDP | Phase 7.7 exercised browser refresh and a deliberate backend restart after Ready. The same run, cloud deadline, owned IAP listener, established socket and monitor were retained. The dashboard acknowledged launch and the operator verified Windows login. Recovery during active apply or cleanup has offline evidence only. |
| Credential lifecycle | Phase 7.7 recorded one reset reservation and one successful metadata operation. The operator verified Windows generation, reveal, copying and refresh recovery. A backend restart preserved the credential and protected record. Verified teardown removed the encrypted record and subsequent reads were denied. DPAPI, ambiguous reset handling, expiry and auth/cache controls also have offline tests. |
| Duplicate prevention | The real controller guards rejected copied active Phase 7.7 state with a stub bridge and no mutation. Concurrent approvals and Windows worker locks have offline coverage. A duplicate mutating request was not sent to the live service. |
| Regional fallback | Mocked cloud scenarios cover confirmed capacity failure, cleanup before fallback, and stopping on unexpected errors or unresolved cleanup. The successful live batches stopped in Singapore. Taiwan was never attempted through dashboard fallback. |
| VM deadline and independent cleanup | Phase 7.7 matched the dashboard countdown with the cloud DELETE deadline, verified the monitor across a backend restart, and verified monitor and tunnel exit after dashboard-driven teardown. Natural expiry with the backend stopped remains unverified. |
| Cleanup and cost | Independent cloud inventory, IAP policy checks, and empty Terraform state confirmed Phase 7.7 teardown. History matched the observed VM lifetime of 14 minutes 56.753 seconds and the US$0.32 infrastructure estimate. Actual invoice and egress were not reconciled. |
| Streaming scope | Earlier CLI sessions verified private Moonlight streaming and manual audio playback. Phase 7.7 was RDP-only, so live dashboard streaming and automatic ephemeral tailnet cleanup were outside acceptance. |

See the [Phase 7.7 live result](phase-7.7-result.md) and the [exact proposed natural-expiry test](phase-7.8-safety.md). Live fallback should be recorded only if a natural capacity failure occurs during a separately approved batch. The offline release review does not require inducing a capacity event or submitting a duplicate to production.

## Verification record

The suite runs against simulated infrastructure, real local Windows worker and DPAPI probes, and local Terraform provider schemas. Runtime history and cloud inventory are read-only checks.

On December 12, 2026, the production build and TypeScript check, two Edge lifecycle tests, 17 backend tests, every PowerShell fixture, the WPF smoke test, recursive Terraform formatting check and validation of both Terraform modules passed. The PowerShell fixtures included runtime migration, retained disk controls and Windows PowerShell 5.1 bootstrap recovery.

Read-only inventory of the existing project found zero instances, disks, snapshots, instant snapshots, project-owned images, machine images, reservations, addresses, forwarding rules, routers and buckets. The default VPC, 42 default subnets and four default firewall rules were present. All local execution journals were closed, candidate states were empty or absent, and no encrypted session credentials remained.

## Future product direction

The planned brand is **PhotonRig**. Primary tagline **Your rig. At the speed of light.** Secondary tagline **Forge your gaming universe.** The operator reports that the organization project `photonrig` is active with billing enabled and shares the existing project's billing account. This was supplied as context and was not independently rechecked during this milestone.

Firebase Hosting, Cloud Run, TypeScript backend modernization, reduced PowerShell dependence, Epic Launcher improvements, and a native Windows connection agent are future work. [Phase 8 golden image strategy](phase-8-golden-image.md).
