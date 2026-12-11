# First live dashboard test proposal

The default server runs the simulator. The live adapter is implemented and has been validated against mocked PowerShell results and local regression fixtures. A live deployment requires a separate approval.

## Prepare the review

1. Confirm Google Cloud CLI sign-in and the intended project in a trusted local terminal. Verify quota and region SKU availability. Refresh the estimate inputs before approving any run. The versioned pricing data comes from the previous CLI infrastructure estimates and is not a billing feed.
2. Close the simulation server. Run `npm run build`, then `node backend/src/server.ts --enable-live`. Open the loopback dashboard and explicitly select **Live mode** in Settings. Fresh startup defaults to simulation. A live-enabled restart recovers unfinished live sessions or unresolved journals.
3. Enter the project ID and run **Check prerequisites**. Select Standard, Singapore, 60 minutes, RDP Only and disposable storage. A generated Singapore-first batch may include Taiwan as fallback. Review both candidate scopes and estimates before deciding whether both are acceptable.
4. Open the full plan in trusted local Notepad. Compare its manifest and candidate hashes with the browser review. Record the run ID, both zones, resource scope, duration, saved binary hashes, manifest hash and quoted rates. Stop here for separate explicit approval of that batch.

## Only after separate approval

1. Approve the exact saved batch in the dashboard. The existing runner verifies the manifest and both binary hashes before it can apply. An approved fallback runs only after a confirmed capacity failure and successful teardown. An unexpected error blocks further attempts until it is reconciled.
2. Confirm the reported cloud deadline and independent cleanup monitor. For approvals with Phase 7.6 credential generation, wait for Windows readiness and use **View Windows Credentials**. **Connect RDP** starts the IAP loopback tunnel and opens Remote Desktop. Sign in there. Keep the password out of chat and clear your clipboard after copying it.
3. Verify guest readiness, then refresh the browser and restart Fastify with live integration still enabled. Confirm the same run, VM and cloud deadline appear. For optional streaming, complete Tailscale sign-in, Sunshine pairing and the console handoff in the guest before launching Moonlight.
4. Approve teardown for the test session or wait for its authorized deadline. Confirm the session is marked clean only after the runner verifies Terraform state and cloud resources. Check the cloud inventory before starting another test. Verify that the owned local RDP tunnel exited.

## Remaining live checks

The integrated credential modal, RDP acknowledgement and cloud-time history accounting have offline coverage only. See the [Phase 7.6 review](phase-7.6-result.md).

This milestone did not validate project IAM, capacity, the cloud's effective deadline telemetry for a real VM, the Windows tunnel process tree, interactive credential generation, streaming, or behavior after a real controller outage. If the cloud timestamp is absent, the dashboard shows it as unavailable. The existing max-run-duration and DELETE action remain on the VM. The cleanup monitor is a separate local process and still requires an available signed-in controller. If the controller sleeps or loses authentication, the VM deadline remains enforced and remaining networking or IAM cleanup may need an explicit retry. A corrupted manifest or saved plan requires local recovery with the verified records.
