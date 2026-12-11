# Phase 7.5 live dashboard result

Batch `7b3ae5ea` ran on December 11, 2026 with Standard g2-standard-4, L4 RTX Virtual Workstation, Windows Server 2022, and disposable RDP-only storage. Singapore won. Taiwan was never attempted. All times below are IST.

| Time | Evidence |
| --- | --- |
| 20:10:58 | First and only START in the execution journal, in Singapore |
| 20:11:55 | Compute Engine VM start |
| 20:12:17 | WINNER recorded and independent cleanup monitor started |
| 20:22:19 | Dashboard reported Ready with four readiness checks passing |
| 20:23:08 | Dashboard logged opening the private Windows credentials window after a backend restart |
| 20:24:06 | Dashboard requested the IAP RDP client. The operator confirmed login |
| 20:26:11 | Operator initiated dashboard Stop and Clean Up |
| 20:27:28 | Compute Engine VM deletion completed |
| 20:28:25 | Compute Engine VPC deletion completed |
| 20:29:05 | Runner recorded SESSION_CLEAN |

The operator verified the live countdown. Compute Engine reported automatic deletion at 21:11:49, with a 3,600-second maximum and DELETE action. The backend restart recovered the same run and deadline with the original independent monitor still running.

## Teardown

Google Cloud independently reported no instance, boot disk, VPC, subnet, firewall, address or forwarding rule for either candidate. Compute Engine reports successful VM, subnet, VPC and firewall delete operations in Singapore and no Taiwan operations for this batch. The original instance-scoped IAP policy returned HTTP 404, as did the unused Taiwan candidate. The saved cleanup plan included removal of the IAP grant. Singapore Terraform state was empty and Taiwan had no state file.

The owned local IAP listener and tunnel process were absent, and the monitor exited after logging that session cleanup was already verified. A durable numeric monitor exit code was unavailable. The runner, dashboard worker and monitor-start locks were free. The cleanup worker recorded exit code 0 and a successful structured response.

## History and cost

Dashboard history correctly records a completed live Singapore session with verified cleanup and disconnected tunnel. It displays an infrastructure estimate of US$0.37 because it counts from VM start to verified cleanup, about 17 minutes 11 seconds. The same rate applied through cloud VM deletion, about 15 minutes 33 seconds, gives roughly US$0.33. Neither figure is an actual invoice or includes measured egress, tax or credits. Use cloud VM stop/deletion time when available to avoid counting cleanup as compute runtime in a future history change.

## Resolved issues and open checks

- The first approved dashboard batch, `d19042bb`, failed in the detached Windows process launcher before either candidate applied. It was recovered as unstarted and closed with verified cleanup. The independent worker with durable receipt fixed this launch path.
- On the replacement run, the VM was ready before the deployment worker's native pipe closed. Its busy flag caused the credentials HTTP 409 and also gated RDP. Restarting the backend and releasing only the stale collector recovered the session without changing the VM or monitor. The fix waits only for the direct bridge process, and passed the real Windows descendant-monitor regression and all 15 backend tests. The credentials window, operator RDP login and dashboard teardown worked live. A later live apply still needs to confirm the new collector writes its receipt without a backend restart.
- Dashboard activity captured the RDP request but no launched event. The operator confirmed login, and the owned tunnel was verified gone after cleanup. Connection launch acknowledgement and active connection status remain open.
- Natural cloud expiry and automatic teardown at the deadline, live duplicate-deployment rejection, Taiwan capacity fallback, browser-refresh recovery as a distinct check, and Moonlight are still unverified in this run. Previous offline coverage does not substitute for these live checks.
