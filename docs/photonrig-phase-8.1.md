# PhotonRig Phase 8.1 architecture proposal

**Your rig. At the speed of light.**

Forge your gaming universe.

December 12, 2026. Phase 8.1 planning checkpoint. GitHub Actions delivery decisions are approved. Hosted architecture choices listed below remain open where no decision was made. Target project is `photonrig`. The experimental project `project-2f858498-ee5b-467f-b06` remains the home of the existing local workflow.

## Baseline and reuse

The stable annotated tag `v0.7.8` resolves to `ea16e29`. Commit `c15cf79` records the subsequent live closeout. Preserve both and keep the current Windows workflow runnable. Start future implementation from the reviewed main branch in an isolated branch, with separate project configuration, artifacts and state. Existing plans and historical state stay in the experimental workflow. There is no cutover until the new workflow passes separately approved tests. [Current architecture](architecture.md) · [Phase 7.8 live evidence](phase-7.8-live-result.md)

| Component | Migration strategy |
| --- | --- |
| React/Vite/Chakra design, session snapshots and mock lifecycle | Reuse views, typed contracts, pricing UI and simulations. Replace the loopback-specific transport and local launch actions at the provider boundary. |
| Fastify TypeScript API | Reuse schemas and serialization. Extract the lifecycle state machine and run it on durable transactions. Replace local files, process-scoped locks and in-memory recovery in hosted mode. |
| PowerShell orchestration | Keep the CLI baseline. Port planning policy, Compute inspection, journal reconciliation and teardown sequencing to TypeScript adapters. Keep Windows guest bootstrap PowerShell and its regression fixtures. |
| Terraform and guest | Reuse reviewed session modules, RDP firewall, IAP binding, disposable disk, Windows readiness and runtime limit. Explicitly separate hosted platform state from per-candidate state. Reconcile guest outbound connectivity against organization policy before changing the VM networking baseline. |

## Proposed components

```mermaid
flowchart LR
  U[Operator browser] --> H[Firebase Hosting SPA]
  U --> A[Cloud Run Fastify API]
  U --> F[Firebase Auth]
  A --> D[(Firestore runs and event journal)]
  A --> Q[Cloud Tasks]
  S[Cloud Scheduler reconciler] --> C[Private Cloud Run control service]
  Q --> C
  C --> J[Private Cloud Run Jobs]
  J --> B[(Private Cloud Storage plans and Terraform state)]
  J --> D
  J --> G[Compute Engine and IAP APIs]
  G --> V[Disposable Windows GPU VM]
  U -. One-time connection intent .-> W[Signed Windows agent]
  W --> A
  W --> I[IAP RDP tunnel]
  I --> V
```

Start with a supported Node LTS and Fastify shared packages. Use Google Cloud client libraries or documented REST for reads, operation polling, audit evidence and orchestration. Keep Terraform CLI as the one infrastructure subprocess in a pinned Linux job image, invoked with fixed arguments and no shell. Cloud Run service requests return an operation ID promptly. Use authenticated snapshot polling with cursor/backoff and visibility-aware frequency before adding streaming. Use a supported resident data region and colocate Firestore, worker and artifact storage where possible. [Cloud Run pricing and workload modes](https://cloud.google.com/run/pricing)

**Authentication recommendation.** Firebase Hosting serves static UI only. Call a dedicated API origin over HTTPS with strict CORS, allow only the exact dashboard origin, and verify Firebase ID token issuer, audience, signature, expiry and authorized UID on every route. Restrict authorization to explicitly enrolled operators, reject generic registration as authorization, require recent sign-in for approval and sensitive actions, and apply rate limits. Tokens stay in memory where practical. Direct API calls are protected by the same checks. Bearer-only write endpoints do not accept ambient cookies. The public ingress endpoint still receives unsolicited traffic and can incur costs. If policy or appetite requires IAM/IAP at ingress, evaluate direct Cloud Run IAP or an approved load balancer, including browser cookie, OAuth and cross-origin behavior, before implementation. Firebase Hosting native rewrites have a 60-second deadline and are incompatible with restricted ingress that blocks direct run.app access. Jobs and the reconciliation endpoint have separate private IAM boundaries. [Firebase token verification](https://firebase.google.com/docs/auth/admin/verify-id-tokens) · [Hosting and Cloud Run rewrites](https://firebase.google.com/docs/hosting/cloud-run) · [Cloud Run IAP](https://docs.cloud.google.com/run/docs/securing/identity-aware-proxy-cloud-run)

Use dedicated keyless identities for API, dispatch, read-only planning and privileged jobs, with service-to-service OIDC and least privilege at resource boundaries. The gaming VM keeps no service account. The browser never receives Terraform binaries, state, cloud IAM credentials or general-purpose commands. Redact request bodies, subprocess output and identity details from operational logs. Require separate approved platform bootstrap permissions and prohibit the session worker from provisioning platform services.

## Exact plans and durable cleanup

1. Take a transactional singleton lease per project, plus per-candidate GCS Terraform state locking. Allocate immutable run and operation IDs. Commit intent and an outbox record before enqueue. Reconcile duplicate delivery or job execution creation against durable receipts. A timed-out lease is an investigation signal; do not reapply when an older worker might still be mutating.
2. Use a pinned Terraform version, provider lockfile and worker image digest. Save each candidate plan privately with object generation and SHA-256. Hash the canonical manifest bytes and store that digest outside the manifest. The manifest binds candidate hashes, artifact generations, project, scopes, costs, runtime, input revision, source/bootstrap digest, execution image and state fingerprint. Show sanitized plan summaries and change details. Saved plans can contain cleartext sensitive inputs even if terminal output redacts them. Keep plan artifacts in a separately restricted lifecycle-managed prefix or bucket. Protect state with versioning and restricted access, with recovery drills. [HashiCorp saved plans](https://developer.hashicorp.com/terraform/cli/commands/plan) · [GCS backend locking and versioning](https://developer.hashicorp.com/terraform/language/backend/gcs)
3. Record explicit approval by authorized UID, time and exact manifest digest. Atomically consume the approval once. Recheck artifact generation and bytes, policy, revision, expiry and expected state before applying the saved plan. Config changes or drift require fresh review. Approve both regions only when both are reviewed and quota-eligible. Advance to Taiwan only on a confirmed Singapore capacity error and verified cleanup. Ambiguous outcomes stop dispatch.
4. Set cloud runtime DELETE independently and persist the actual Compute deadline and numeric VM identity. A private scheduled reconciler plus deadline task checks for missing receipts, expirations and partially applied runs. Reconcile operations and inventory read-only before acting. An explicitly approved, bounded expiry observation window may let cloud deletion win without a competing controller delete, followed by emergency teardown if overdue. Default safeguards stay active and unknown deadlines trigger attention. Never infer expiry from a browser timer.
5. Cleanup jobs reconcile exact resource identities, destroy the session scope, confirm VM and disks, VPC, subnet, firewall, IAP and remote state independently, and release the lease only after verification. Clean up agent tunnel and expire credential access. A cloud-side monitor removes reliance on the laptop for **cloud** teardown if validated. Phase 7 only verified backend-off operation with the Windows controller online. Actual Taiwan fallback remains unverified. Use bounded retries and alert on unresolved cleanup or suspended billing/API access. Record `compute.instances.deferredDelete` and ordinary `delete` for exact instance ID, exclude failed operations, and end costs at confirmed VM deletion. Preserve a null estimate when evidence is unavailable.

## Windows connection agent

Prototype a signed per-user .NET Windows agent using a fixed launch contract. Use system-browser login and a single-use, short-lived intent bound to the authenticated user, session, agent nonce and approved destination. A custom URI can wake the agent but must not carry a password or reusable bearer. The agent redeems over HTTPS and confirms a local user gesture. Store local credential material only in DPAPI or Windows Credential Manager, remove it at expiry and prevent password reset on refresh or duplicate requests. Keep the approved single-reset reservation durable. Compare direct local credential generation against a broker that encrypts the result for the paired agent before any implementation. Keep the operator's cloud identity scoped to the run's IAP tunnel. Do not ship worker credentials to the agent.

Initially invoke the supported installed `gcloud compute start-iap-tunnel` with fixed validated project, zone, instance and port 3389. Bind loopback only, validate listener ownership and start mstsc after readiness, retain process identity, and close the process tree on logout, expiry or agent recovery. Evaluate replacing the SDK only if there is a supported interface with verified authentication and lifecycle behavior. Moonlight is a later local launch adapter with validated client options, private Tailscale and interactive pairing. Use the CLI manual path as recovery. [IAP tunnel command](https://docs.cloud.google.com/sdk/gcloud/reference/compute/start-iap-tunnel)

## PhotonRig readiness

| Read-only check | Result |
| --- | --- |
| Project and billing linkage | Active under an organization. Billing enabled. Both projects resolve to the same linked billing account. |
| Enabled APIs | Logging, Monitoring, Cloud Storage and Datastore endpoints are enabled, among other baseline services. Compute Engine is disabled. Cloud Run, Firebase Hosting, Identity Toolkit, Firestore, Artifact Registry, Cloud Tasks, Scheduler, IAP and Secret Manager were absent from the enabled list. An enabled API is not proof of an initialized product or existing data store. |
| Quota | Singapore and Taiwan Compute queries and the global GPU query were blocked by SERVICE_DISABLED. L4/Virtual Workstation and global GPU quota, G2 capacity and any regional CPU constraints remain unknown. Check them only after separate API enablement approval. Existing project evidence does not transfer. |
| Direct IAM and organization policy | Project IAM returned one direct Owner principal. This view does not enumerate inherited roles or prove named runtime permissions. Effective checks allowed all values for the inspected location, VM external IP, legacy domain restriction, Cloud Run ingress and legacy service usage constraints. Legacy service-account key creation is blocked. The effective modern service-usage check returned ALLOW. Managed invoker-IAM and allowed-policy-members checks returned no enforcement value. Confirm inherited IAM and approved ingress with policy evaluation at implementation preflight. |
| Promotional credits | Shared billing is verified. Offer scope, expiration, remaining balance and eligibility for GPU, Windows/vWS, control-plane and data SKUs were not verified. Budget gross USD and reconcile the actual credit terms in Billing Reports or with billing support. Standard Free Trial restrictions and account-specific promotions require separate checks. [Google Cloud Free Program](https://docs.cloud.google.com/free/docs/free-cloud-features) |

## Gross cost model

Use versioned local rates only as a working compute estimate. A 60-minute Standard g2-standard-4 disposable Windows L4 session is roughly **US$1.28 Singapore** or **US$1.22 Taiwan**, including boot disk, VM, Windows, workstation and public IPv4 assumptions already in the baseline. Bootstrap counts from VM start. At 15 Mbps for one hour, 6.29 GiB at US$0.12/GiB is another **US$0.75** as an egress illustration. Replace these assumptions with approved project/region SKUs and actual network design before a test.

| Meter | Idle and active model |
| --- | --- |
| Firebase Hosting and Auth | Static release storage and transfer accrue without a VM. Sign-in usage and downloads count independently. Check project quota and any selected auth features. [Firebase pricing](https://firebase.google.com/pricing) |
| Cloud Run service and Jobs | Use request-based service billing and zero minimum instances. Traffic, cron invocations and job execution still meter CPU and memory. Illustrative monthly workload of 20 combined worker minutes at 1 vCPU and 512 MiB, using benchmark job rates of US$0.000018/vCPU-second and US$0.000002/GiB-second, is about US$0.02 before service requests, reconciliation, tier and region adjustments. [Cloud Run pricing](https://cloud.google.com/run/pricing) |
| Firestore, Tasks and Scheduler | History storage and scheduled queries continue without VMs. One five-minute reconciliation interval means about 8,640 invocations in a 30-day month. Bound reads with indexed due-work queries. Scheduler lists US$0.10 per job/month beyond the billing account's free allowance. Task operations and retries are separate. [Firestore pricing](https://cloud.google.com/firestore/pricing) · [Cloud Tasks pricing](https://cloud.google.com/tasks/pricing) · [Scheduler pricing](https://cloud.google.com/scheduler/pricing) |
| GCS, Registry, log retention and secret versions | Plans/state/backups and container images are persistent storage. Operations, log ingestion/retention and any optional Secret Manager versions or KMS keys can generate charges after VM teardown. Set retention limits with separate state recovery requirements. Price cross-region transfer, NAT and load balancing if the chosen design requires them. |
| Optional golden images | Compressed image storage times selected location rate, plus builder, clone tests, retention and any snapshots. A modeling example at 30 GiB billed times US$0.05/GiB-month is US$1.50/month per image before builders. Confirm actual bytes and storage SKU first. [Compute disk and image pricing](https://cloud.google.com/compute/disks-image-pricing) |

Pilot envelope for review: model **US$0–5/month** control-plane overhead for a low-volume single-operator setup with zero minimum instances, bounded logs and a few GiB of artifacts, before optional NAT, load balancer, private connectivity products, images or taxes. This is a planning allowance, not a billing cap or credit assumption. Measure idle usage before VM testing and add budget alerts and app-level limits on duration, simultaneous runs, attempts and regions.

## Epic and image path

Use Epic's official download route and validate installer provenance, redirect/domain, expected Authenticode publisher, installed product/version and uninstall registration. Treat first-launch self-update and Epic login/MFA as interactive until Epic documents a supported unattended path and it passes a clean-guest test. Measure install time, first-launch update size and time-to-play separately. Phase 6 preserved game files but Epic downloaded Universe Sandbox again, so keep disposable storage as default. [Official Epic download](https://store.epicgames.com/en-US/download)

Later build a versioned private Windows Server 2022 image with supported GRID, runtime prerequisites and optionally a verified system-wide launcher installer. Use a disposable builder and Google Windows generalization, validate driver licensing and readiness on clean L4 clones and preserve a public-image fallback. Do not capture credentials, user profiles or tokens, Tailscale identity, Sunshine keys, agent pairing keys or game entitlements. Document OS and driver patch cadence, clone evidence, revocation and image retention. Builder, image capture and clone require their own approvals. [Google Windows OS images](https://docs.cloud.google.com/compute/docs/instances/windows/creating-windows-os-image) · [Golden image strategy](phase-8-golden-image.md)

## Application delivery

GitHub Actions will build, test and release PhotonRig. Approved production jobs deploy Firebase Hosting and Cloud Run through federated OIDC. The hosted runtime remains responsible for gaming sessions. The [pipeline design](photonrig-cicd.md) covers trust boundaries, previews, versioned releases, rollback and cost.

## Approval and handoff

- Choose hosted authentication and operator enrollment, ingress, data region and retention, reconciliation cadence and the one-active-run policy. Near-zero idle spend and a preliminary US$5/month control-plane planning budget are agreed. The budget is an estimate and does not authorize spend.
- Approve the signed Windows agent scope and choose credential custody before replacing the local modal workflow. Approve a separate design if optional Moonlight is in scope.
- Authorize a later explicit API and IAM bootstrap checklist and quota readout. Quota requests, first hosted deployment, saved VM applies, and builder/image work are separate checkpoints.
- A new Work session should start with AGENTS.md, the Phase 7 live evidence and this document. Preserve the local `v0.7.8` rollback path. First implementation should use offline mocks for durable state, job replay, hash tampering, ambiguous receipts, billing limits, restart recovery and both deletion operation types. Run the existing offline suites before sharing an implementation review. This phase changed planning docs only.
