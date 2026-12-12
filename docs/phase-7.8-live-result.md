# Phase 7.8 live natural-expiry result

On December 12, 2026, batch `6dfd706a` provisioned one Standard g2-standard-4 Windows Server 2022 VM with NVIDIA L4 RTX Virtual Workstation in Singapore `asia-southeast1-c`. The 30-minute run used disposable storage and IAP-only RDP. Taiwan was approved under the capacity-failure rules and was never attempted. There was no retry, manual VM termination, or change to the safety controls.

## Evidence

- The saved Singapore, Taiwan and manifest hashes matched the reviewed batch. The experimental project was active, GPU quota was unused, cloud inventory and session state were clear, and Compute operation and both audit-log queries succeeded before approval.
- The VM `gcp-cloud-gaming-f6dfd706a-1`, numeric ID `6941023944907519749`, started at 09:43:37.961 IST. Compute Engine reported a 1,800-second limit, DELETE and a deadline of 10:13:31.397 IST. The dashboard matched the cloud deadline. All eight guest checks passed, including L4, driver, WDDM, workstation licensing and audio services.
- The authenticated credential endpoint returned HTTP 200 with no-store. The dashboard acknowledged Remote Desktop launch through an owned loopback IAP listener. An established RDP socket was observed. The operator independently confirmed interactive Windows sign-in.
- Fastify stopped at 09:53:57.730 IST. The original independent monitor remained running and the backend stayed offline through cleanup.
- Compute Engine operation `compute.instances.deferredDelete` targeted that exact VM ID, began at 10:13:32.862 IST and completed successfully at 10:14:04.146 IST. The matching System Event start and completion records identify `system@google.com`. No earlier controller-issued VM delete appeared in the operation or audit timeline. The monitor's later Terraform plan destroyed only the subnet, firewall and VPC. Cloud-enforced VM deletion and controller cleanup of the remaining infrastructure are separately verified.

## Cleanup and recovered history

The monitor recorded SESSION_CLEAN at 10:15:56.638 IST and exited. Its stderr contained empty-inventory filter warnings. A numerical monitor exit code was not persisted. Independent project-wide inventory found zero instances, disks, addresses and forwarding rules, with only the default VPC, subnets and firewall rules. Instance IAP policy reads returned HTTP 404 for both candidates. Singapore Terraform state contained zero resources and Taiwan state was absent. The execution, worker and monitor-start locks were free. The owned IAP processes, listener and ownership record were gone. The encrypted Windows credential and staging file were absent.

After Fastify restarted, history recovered a single completed live Singapore session with verified cleanup. Credential access returned HTTP 409 with no-store. The dashboard left the VM deletion timestamp and cost blank. Its lookup in `Get-GamingVmEnded` recognizes the ordinary `delete` operation but misses `compute.instances.deferredDelete`. The independently confirmed start-to-deletion interval was 30 minutes 26.185 seconds. Applying the versioned rate to that interval yields **US$0.65** in estimated infrastructure cost, excluding egress, taxes and credits. This is an estimate and no invoice was reconciled.

Phase 7 is closed at the local dashboard checkpoint. Accurate dashboard cost recovery after natural expiry remains an open follow-up. Laptop-off cleanup and actual dashboard Taiwan failover remain unverified. No PhotonRig changes were made. The annotated `v0.7.8` tag still points to the reviewed stable baseline `ea16e29`.

[Phase 7.8 acceptance matrix](phase-7.8-result.md) · [Compute Engine runtime limits](https://docs.cloud.google.com/compute/docs/instances/limit-vm-runtime)
