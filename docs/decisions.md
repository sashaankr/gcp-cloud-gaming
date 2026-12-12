# Architectural decisions

| Decision | Rationale and consequence |
| --- | --- |
| Standard G2 with L4 RTX Virtual Workstation, Singapore first | T4 capacity was inconsistent and the Spot test was preempted within seconds. Standard L4 worked live through the CLI. Taiwan is a bounded fallback only where it is in the explicitly reviewed batch. |
| Keep Terraform and PowerShell as the deployment engine | The CLI already validates saved plans, serializes operations, handles confirmed capacity failure and verifies cleanup. The typed dashboard bridge reuses those safeguards. |
| Use React and loopback Fastify for the active dashboard | The WPF simulator proved the workflow. The browser monorepo fits ongoing frontend development and keeps orchestration local. WPF remains a tested reference. [Architecture](architecture.md) |
| Keep simulation separate and enabled by default | Screens and failure handling can be exercised without touching Google Cloud. Live mode is opt-in and exact-plan approval is a separate step. |
| Use two independent cleanup controls | Google Cloud enforces the VM deletion limit. The local monitor handles verified teardown of remaining disposable resources. The UI uses the reported cloud deadline when available. |
| Use a run-bound Windows DPAPI credential record | Approved readiness can provision one password. An ambiguous reset is reserved durably and cannot replay. Only the authenticated loopback credential endpoint can disclose the password to the modal. [Credential lifecycle](phase-7.6-result.md) |
| Keep IAP RDP as the default and Moonlight optional | IAP supports bootstrap access and recovery. Streaming adds private Tailscale connectivity, interactive pairing and a console handoff. Credentials stay in trusted local processes. |
| Keep disposable storage as the default | NVMe identity verification and file retention worked, but Epic's recovery did not avoid a download. A retained disk adds cost, zonal coupling and recovery work. The protected opt-in implementation remains available. |
| Keep virtual audio installation and Epic Preview out of bootstrap | Manual VB-CABLE playback worked, while unattended setup and endpoint routing on the Server image remain unverified. The official Legacy MSI remains the tested Epic deployment channel. [Phase 5 investigations](operations.md#phase-5-code-only-findings) |
| Store runtime and recovery material outside Git | Restricted LocalAppData lets the CLI, backend and monitor share state. Historical plans are archived away from the active runner. [Runtime and rollback](runtime.md) |

## Proposed PhotonRig decisions

The [Phase 8.1 proposal](photonrig-phase-8.1.md) records decisions awaiting approval on hosted identity, durable workers, exact Terraform artifact approval and the signed Windows agent. GitHub Actions is the approved delivery direction. Keep the repository public, use standard hosted runners, gate production on owner approval, use opt-in previews and federated identities, and retain ordinary CI artifacts for seven days. The tagged local architecture remains the operational fallback.
