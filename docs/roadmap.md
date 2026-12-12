# Roadmap

| Phase | Status | Outcome and follow-up |
| --- | --- | --- |
| 1 | Complete | T4 allocation was unreliable across Standard attempts, and the Spot VM was preempted almost immediately. Standard L4 became the working profile. The bounded fallback and verified teardown workflows were established. |
| 2 | Complete | Automated Windows provisioning and IAP RDP. A Windows PowerShell 5.1 atomic state-write failure led to an in-place bootstrap fix and execution regression tests. |
| 3 | Complete | Proved private Sunshine and Moonlight streaming over Tailscale with console handoff. Pairing errors, display mismatch and missing console audio informed the next phases. |
| 4 | Complete | Added enrollment, pairing and console helpers. Verified smooth audible gameplay after manual audio setup. Guest display mode, unattended VB-CABLE setup and automatic tailnet cleanup remained open. |
| 5 | Complete | Code and research pass for console handoff without SESSIONNAME, signed VB-CABLE review, Epic installer channel identification and first-stream diagnostics. |
| 6 | Closed | Proved retained NVMe storage survived two disposable RDP sessions. Epic redownloaded the game, so the disk was retired and its deletion verified. The opt-in capability remains. |
| 7 | Complete | Tested a WPF simulator, then moved active development to a React local dashboard. Preserved WPF under legacy and reorganized the existing repository. |
| 7.4 | Complete | Centralized runtime and recovery storage, aligned estimates and implemented the live provider. Offline regressions passed. |
| 7.5 | Live run and teardown verified | Singapore deployment, readiness, restart, IAP RDP and cleanup worked. Additional acceptance checks and dashboard follow-ups remain. [Live results](phase-7.5-result.md) |
| 7.6 | Simulation accepted | Integrated Windows credentials, acknowledged IAP RDP launch and cloud-deletion cost cutoff. Requires separate approval for live validation. [Offline results](phase-7.6-result.md) |
| 7.7 | Closed | Verified terminal-free Windows credentials, refresh and restart recovery, RDP, dashboard teardown, credential removal and runtime estimate. [Live results](phase-7.7-result.md) |
| 7.8 | Closed | Published the local baseline tag and verified cloud expiry and independent cleanup with Fastify offline. Natural-expiry dashboard cost recovery remains open. [Live result](phase-7.8-live-result.md) |
| 8 | Design only | Evaluate a generalized, versioned private Windows image against the public-image baseline. Builder, capture and retention require separate approval. [Golden image strategy](phase-8-golden-image.md) |

[CLI milestones and investigation notes](operations.md) · [Current handoff and evidence](project-status.md)

Later work depends on live findings. Automated virtual audio setup needs a clean-image installation and playback test. Reusable images remain an investigation and would need separate approval for cloud creation and storage. Revisit persistent game storage only for a workload with demonstrated reuse value.


PhotonRig is the planned product identity. Hosted delivery, TypeScript backend modernization, reduced PowerShell dependency, Epic Launcher improvements and a native Windows connection agent remain proposals. [Future scope](phase-7.8-result.md#future-product-direction)
