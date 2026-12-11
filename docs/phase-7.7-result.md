# Phase 7.7 validation result

Batch `2c22e322` completed terminal-free live validation on December 11, 2026. The Standard g2-standard-4 Windows Server 2022 VM with NVIDIA L4 RTX Virtual Workstation ran in Singapore `asia-southeast1-c` with disposable storage and IAP-only RDP. Taiwan was approved as fallback and was never attempted.

## Live acceptance

- The journal records a single Singapore START and WINNER. The apply worker returned a successful structured receipt with exit code 0 before any backend restart. Windows reached Ready and the independent cleanup monitor was running.
- One credential reservation and one corresponding successful Compute Engine metadata operation were recorded. The operator confirmed automatic generation, masked display, reveal and copy, and the same credentials after refreshing. A deliberate backend restart after initial deployment recovered the same ready run, deadline and credential. The DPAPI record and reservation remained unchanged, and credential equality was checked in memory.
- The RDP worker returned a successful receipt and the dashboard acknowledged the owned loopback listener. The operator confirmed Windows login. The same established TCP socket, tunnel process and cleanup monitor survived backend restart.
- Compute Engine reported DELETE at 22:25:56.437 IST and the dashboard matched it. A copy of the active snapshot rejected duplicate planning and approval in the real session guards with a bridge stub that cannot deploy. No duplicate was sent to the live API.

## Teardown and cost

The operator selected **Stop and Clean Up**. Compute Engine completed VM deletion at 21:40:59.746 IST and the runner recorded SESSION_CLEAN at 21:42:41.112 IST. Independent inventory found no VM, boot disk, VPC, subnet, firewall, address or forwarding rule for either candidate. Both IAP policy reads returned 404. Singapore Terraform state was empty and Taiwan had no state file.

The stop worker exited 0. The owned tunnel process, listener and record disappeared. The original cleanup monitor logged verified cleanup and exited with empty stderr. A numeric monitor exit code was not persisted. The Terraform, dashboard worker and monitor-start locks were free. The DPAPI credential and staging file were absent, and the closed credential route returned HTTP 409. The empty one-attempt marker remains as a non-secret audit record.

History records a completed live Singapore session with verified cleanup. VM start at 21:26:02.993 IST to confirmed deletion was 14 minutes 56.753 seconds. The versioned Singapore infrastructure rate yields **US$0.32** when rounded, matching the dashboard. Cleanup verification time was excluded. No invoice, actual egress, taxes or credits were reconciled.

Phase 7.7 acceptance is complete for the reviewed scope. Natural deadline expiry and Taiwan failover were outside this run. [Pre-approved validation checklist](phase-7.7-validation.md)

The final checkpoint independently rechecked project inventory. No instances, disks, snapshots, instant snapshots, project-owned images, machine images, reserved addresses, forwarding rules, routers, reservations or buckets remained. Only the default VPC, subnets and firewall rules were present. All local candidate states were empty or absent, and no encrypted Windows credential artifacts remained.
