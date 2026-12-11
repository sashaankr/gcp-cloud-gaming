# Phase 7.6 offline review

The deployment confirmation explains that the approved batch includes one automatic password generation for its winning VM. When Windows reaches readiness, **View Windows Credentials** shows the username, masked password, instance, and cloud-reported expiration. The modal supports reveal, copy, retry, and launching Remote Desktop. The browser holds the password in modal memory. Copying the password places it on the Windows clipboard by request.

## Security and recovery

- The PowerShell apply bridge records credential authorization against the reviewed manifest. Older approvals do not authorize generation.
- Before calling the Windows password endpoint, the controller verifies a fresh running winner and cloud deadline and reserves the reset under the existing orchestration lock. The user-scoped Windows DPAPI record is bound to the approved hash, run ID, instance name, numeric VM ID, and expiry.
- Reopening the modal, refreshing, and restarting the backend reuse the encrypted record. If a reset was reserved but the response was lost or invalid, the dashboard blocks another reset. Retry is available for transient issues before a reset was attempted. The next authorized operator action for an uncertain reset requires a separate decision.
- The authenticated loopback POST checks origin, CSRF, exact run and expiration, and responds with no-store headers. Secrets are excluded from durable worker receipts, dashboard snapshots, Terraform state and history. The scoped SDK invocation disables file and HTTP logging. Verified cleanup deletes the encrypted record. Cloud status and expiry independently gate access.
- The live RDP launch uses the durable Windows worker. Acknowledgement requires the owned IAP listener. A listening tunnel does not establish Windows login. Live history estimates end with the successful cloud VM delete operation. Missing timing is shown as unavailable. Existing historical entries remain intact.

## Offline evidence

The production build, two Edge lifecycle tests, 17 backend tests, actual Windows worker probes and Windows DPAPI regression passed. Mock infrastructure covered approval disclosure, the prior HTTP 409 window, retry, repeat viewing, restart-safe storage, process acknowledgement, expiry, exact-candidate deletion lookup, and cost cutoff. No VM, IAP tunnel or cloud password was created for these tests.

The next separately approved live test should confirm that the installed Google Cloud SDK returns a password without prompting, the same password is available after a backend restart, the owned IAP listener and RDP launch are acknowledged, and the encrypted record is gone after verified cleanup. Retest ambiguous failures with mocks.

The operator accepted the modal in the isolated simulation preview. The preview rejected missing or foreign origins, invalid CSRF and unauthenticated requests. Authorized responses were non-cacheable. No mock password appeared in application logs or persistent browser storage. [Phase 7.7 acceptance checklist](phase-7.7-validation.md)
