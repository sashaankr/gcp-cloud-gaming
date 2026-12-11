# Phase 7.7 terminal-free live validation

Phase 7.6 passed its offline regression suite and the operator accepted the credentials modal in simulation. The first real use of automatic credentials still needs separate deployment approval.

Use Standard g2-standard-4 with NVIDIA L4 RTX Virtual Workstation and Windows Server 2022. Plan Singapore first and Taiwan fallback, 60 minutes, IAP RDP only, 100 GiB balanced boot disk and disposable storage. Review both candidate binaries, the manifest SHA-256, the scope and estimated costs in the dashboard. Full plan details are available locally under **View pending plan**. The approval binds both candidates and includes a single automatic Windows password generation for the winning VM. Stop at review.

## Evidence to collect after separate approval

| Acceptance check | Pass condition |
| --- | --- |
| Deployment and worker receipt | The VM reaches Ready without a backend restart. The apply worker records a valid receipt while the independent monitor continues running. |
| Automatic credentials and modal | The approved ready VM generates its password without a terminal prompt. The modal masks it by default, reveals it on request, and copies the correct username and password. |
| Refresh and controller restart | The same run, VM, cloud deadline and credential record remain available across browser refresh and a deliberate backend restart after the initial deployment. Verify that only one credential reset was attempted. |
| RDP launch and login | The dashboard acknowledges launch and verifies the owned loopback IAP listener. The operator confirms login through Remote Desktop. |
| Deadline and duplicate guard | Compare the countdown with Compute Engine's termination timestamp and verify a duplicate deployment request is rejected while the original session is active. |
| Teardown and credential removal | Stop through the dashboard. Independently verify neither candidate retains billable resources or a scoped IAP grant, Terraform state is empty, the tunnel and monitor exit, runtime locks are free, and the encrypted credential record is gone. Confirm credential reads are denied after closure. |
| Cost estimate and history | Compare the final infrastructure estimate with the observed VM start and cloud deletion timestamps. Record potential egress separately and leave actual billing unverified unless independently reconciled. |

Keep credentials out of logs, screenshots and documentation. Do not extend the deadline or retry an ambiguous credential reset. Explicitly approve any new batch or change to the reviewed scope.
