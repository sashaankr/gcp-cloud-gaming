# GCP Cloud Gaming CLI operations

An on-demand Windows Server 2022 Desktop Experience VM for testing Universe Sandbox through Epic Games. The default is Mumbai (`asia-south1-a`), with one NVIDIA T4 Virtual Workstation GPU, an `n1-standard-4` VM (4 vCPUs and 15 GiB RAM), and a 100 GiB balanced boot disk. The Google-provided Windows image uses a pay-as-you-go license.

The VM gets an ephemeral public IPv4 address for Windows Update, GPU drivers and game downloads. Its dedicated VPC allows inbound TCP 3389 only from Google's IAP proxy range. The optional IAM grant allows one principal to tunnel to this VM on port 3389. If you omit it, the connecting user needs an existing IAP tunnel grant. The VM has no attached service account.

## Preflight and plan

Run these examples from the repository root. Direct Terraform commands in the moved module are for freshly reviewed plans. Keep prior root-level plans and state together and recover them with the corresponding historical code. See the [architecture guide](architecture.md) for the recovery checkpoint.

Use an existing billing-enabled project with `compute.googleapis.com` and `iap.googleapis.com` enabled. Install Terraform and Google Cloud CLI. Authenticate gcloud and Terraform independently if necessary.

```powershell
gcloud auth login
gcloud auth application-default login
$ManualTerraform = & .\powershell\New-GamingManualTerraformWorkspace.ps1
$PrivateVars = Join-Path $ManualTerraform 'terraform.tfvars'
if (!(Test-Path $PrivateVars)) { Copy-Item (Join-Path $ManualTerraform 'terraform.tfvars.example') $PrivateVars }
# Edit terraform.tfvars with the intended project, zone and optional IAP principal.
terraform "-chdir=$ManualTerraform" init
terraform "-chdir=$ManualTerraform" fmt -check
terraform "-chdir=$ManualTerraform" validate
```

Confirm the project's quota and the zone's offering before generating a plan. Google lists the T4 in Mumbai zones `asia-south1-a` and `asia-south1-b`. A listed accelerator and unused quota do not guarantee live capacity.

```powershell
$Project = "your-gcp-project-id"
$Zone = "asia-south1-a"
gcloud compute accelerator-types describe nvidia-tesla-t4-vws --project=$Project --zone=$Zone
(gcloud compute regions describe asia-south1 --project=$Project --format=json | ConvertFrom-Json).quotas |
  Where-Object metric -in 'NVIDIA_T4_VWS_GPUS','NVIDIA_T4_GPUS','IN_USE_ADDRESSES','CPUS'
(gcloud compute project-info describe --project=$Project --format=json | ConvertFrom-Json).quotas |
  Where-Object metric -eq 'GPUS_ALL_REGIONS'
terraform "-chdir=$ManualTerraform" plan -input=false -out=tfplan
terraform "-chdir=$ManualTerraform" show -no-color tfplan
```

Use the region containing your selected zone in the quota check. Deployment needs permissions to create the network, subnet, firewall, and VM. Setting `iap_member` also requires permission to update IAP tunnel IAM on the instance. The connecting principal needs Compute Engine instance read permissions for gcloud and permission to set instance metadata if it runs the Windows password reset. Keep `terraform.tfvars`, plan files, state and credentials off GitHub. Keep local state available until teardown is verified.

## Cost review and approval

For a one-hour trial in Mumbai, use a preliminary budget of **about US$1.05 before egress, credits and taxes**. The estimate includes about $0.23 for the N1 host, $0.18 for Windows, roughly $0.55–$0.62 for the T4 vWS (check the Mumbai regional price), $0.02 for disk and $0.005 for IPv4. The disk is roughly $12 per month if retained. Connection time and setup time both count as runtime, and streaming or other outbound internet traffic can add charges.

Confirm regional rates and credit eligibility for the **Virtual Workstation** SKU in your billing account before approving the saved plan. A budget alert is a notification. [Cloud Pricing Calculator](https://cloud.google.com/products/calculator) · [GPU prices](https://cloud.google.com/products/compute/gpus-pricing) · [VM, Windows and disk prices](https://cloud.google.com/products/compute/pricing/general-purpose) · [IPv4 and egress prices](https://cloud.google.com/vpc/pricing)

Run the next command only after the user has reviewed the plan and estimate and explicitly approved deployment. Regenerate and review the plan if you change inputs.

```powershell
terraform "-chdir=$ManualTerraform" apply tfplan
```

## Connect and test

After the Windows guest has initialized, generate credentials in a private terminal and store them in a password manager. The reset command displays the password.

```powershell
$Project = terraform "-chdir=$ManualTerraform" output -raw project_id
$Zone = terraform "-chdir=$ManualTerraform" output -raw zone
$Vm = terraform "-chdir=$ManualTerraform" output -raw instance_name
gcloud compute reset-windows-password $Vm --project=$Project --zone=$Zone --user=gamingadmin
gcloud compute start-iap-tunnel $Vm 3389 --project=$Project --zone=$Zone --local-host-port=127.0.0.1:13389
```

Leave the tunnel running. Open Remote Desktop with `mstsc /v:127.0.0.1:13389` from a second terminal and sign in as the VM's local user. Follow Google's [Windows GPU workstation guide](https://docs.cloud.google.com/compute/docs/virtual-workstation/windows-gpu) to install the supported NVIDIA RTX vWS driver. Reboot if required. Verify the T4 and driver with `nvidia-smi` and verify Direct3D acceleration in the remote session with `dxdiag`. The Windows policy **Use hardware graphics adapters for all Remote Desktop Services sessions** may be needed if RDP uses software rendering.

Try Epic Games Launcher and Universe Sandbox once Direct3D is working. Launcher and game compatibility on Windows Server, performance over an IAP TCP tunnel, and live capacity are part of the experiment. The optional plain `nvidia-tesla-t4` SKU is useful for a compute-only comparison and lacks the bundled vWS graphics license.

## Clean up

Export any game saves you want to keep. Closing RDP leaves the VM running. Stopping the VM leaves its disk allocated. Review and apply a destroy plan from the same checkout and state when finished.

```powershell
terraform "-chdir=$ManualTerraform" plan -destroy -input=false -out=destroy.tfplan
terraform "-chdir=$ManualTerraform" show -no-color destroy.tfplan
terraform "-chdir=$ManualTerraform" apply destroy.tfplan
terraform "-chdir=$ManualTerraform" state list
```

Expect an empty Terraform state and no matching resources in the project. Replace the prefix if you changed the instance name.

```powershell
$Prefix = "gcp-cloud-gaming"
gcloud compute instances list --project=$Project --filter="name~^$Prefix"
gcloud compute disks list --project=$Project --filter="name~^$Prefix"
gcloud compute addresses list --project=$Project --filter="name~^$Prefix"
gcloud compute snapshots list --project=$Project --filter="name~^$Prefix"
gcloud compute networks list --project=$Project --filter="name~^$Prefix"
```

The automatically created boot disk is marked for deletion with the VM. Snapshots and separately reserved addresses created outside Terraform need their own cleanup. The experiment leaves the existing project and enabled APIs in place. Review the project's billing report after usage appears.

## Standard T4 zone fallback

Run the PowerShell 7 script in plan mode to snapshot the Terraform configuration and generate four saved plans plus a text review. Pass your project ID, IAP member, and an absolute review file path using the parameters named below.

```powershell
.\powershell\Invoke-StandardT4Fallback.ps1 -Project $Project -IapMember 'user:you@example.com' -ReviewPath $ReviewPath
```

After explicit approval of the complete batch, apply mode takes the reviewed run ID and manifest SHA-256. The script attempts Singapore b, Singapore c, Jakarta a, and Jakarta b in order. Each attempt has its own Terraform state in the private runtime directory `%LOCALAPPDATA%\CloudGaming\sessions`. Keep this directory until cleanup is verified.

The script advances only after confirming a capacity error and verifying cleanup in Terraform and Google Cloud. If an operation remains pending, cleanup fails, or a prior attempt is unresolved, inspect the journal and the attempt state before continuing.

A verified running VM ends the sequence and is left available for the test. Use the reported attempt directory and the same project, zone, VM name, and IAP member from the manifest to review a destroy plan there after the test.

### Standard L4 profile

Pass `-Profile L4` in plan mode to prepare Standard `g2-standard-4` with one `nvidia-l4-vws` in Singapore `asia-southeast1-c` and then Taiwan `asia-east1-b`. This profile uses the same approval checks and verified cleanup as T4. Compute Engine independently deletes the VM after 3,600 running seconds. The winner monitor removes and verifies the remaining Terraform resources at the end of the session.

## Automated gaming sessions

Run these commands in PowerShell 7 on the Windows controller. Install Terraform and the Google Cloud CLI, sign in with `gcloud auth login`, and use a billing-enabled project with the Compute Engine and IAP APIs enabled. The operator needs the existing deployment and IAP permissions plus `compute.instances.getGuestAttributes` to read status and compute.instances.getSerialPortOutput to detect startup-runner errors if guest telemetry stalls. The VM has no service account, and the scripts never require an Epic, Sunshine, or Tailscale token.

```powershell
# Read-only review mode
.\powershell\Start-GamingPC.ps1 -Project $Project

# Plan, review the costs and Terraform file, then type the displayed DEPLOY phrase
.\powershell\Start-GamingPC.ps1 -Project $Project -Deploy

# Optional Sunshine/Tailscale, larger VM, or alternate primary region
.\powershell\Start-GamingPC.ps1 -Project $Project -Deploy -Streaming -MachineType g2-standard-8 -SessionMinutes 90
.\powershell\Start-GamingPC.ps1 -Project $Project -Region Taiwan

# In a second terminal while the VM is running
.\powershell\Connect-GamingPC.ps1 -ResetPassword
.\powershell\Get-GamingPCStatus.ps1
.\powershell\Stop-GamingPC.ps1
```

The Gaming profile defaults to Standard `g2-standard-4` and Singapore `asia-southeast1-c`, with Taiwan `asia-east1-b` as its sole fallback. `-Region Taiwan` explicitly reverses the order. The runner uses one saved plan per zone, locks execution on this checkout, advances only after a confirmed capacity failure and verified teardown, and stops at its first running VM. Run from a single controller checkout per project. Use `-RunId` to select a specific batch.

The duration can be 15–480 minutes. It includes Windows startup, downloads, and the bootstrap reboot. Compute Engine deletes the VM and its boot disk independently when its runtime limit is reached. Keep the local controller awake and signed in until the cleanup monitor verifies the remaining networking and IAM resources. If the monitor is interrupted, run `.\powershell\Stop-GamingPC.ps1`. The process log and local Terraform state remain under `%LOCALAPPDATA%\CloudGaming\sessions`. The monitor refreshes Google authentication before teardown.

### Windows setup and readiness

The Google Windows Server 2022 image runs the guest bootstrap at startup. It installs the pinned [Google GRID script](https://docs.cloud.google.com/compute/docs/gpus/install-grid-drivers), publisher-verified Epic Launcher and Microsoft Visual C++ x86/x64 and legacy DirectX packages, then sets the three Remote Desktop hardware acceleration policies. It replaces broad Windows RDP rules with an IAP-source allow rule. The script records completed steps, retries each installer up to three times, schedules post-reboot probes, and stores logs in `C:\ProgramData\CloudGaming\logs`. Guest attributes contain advisory status and no credentials.

The bootstrap configures Windows Audio Endpoint Builder and Windows Audio for automatic startup and starts them in dependency order. After reboot, the controller's `Checks.AudioServices` must confirm both services are automatic and running before the guest reports `ready`. Actual audio playback over IAP RDP and through Sunshine/Moonlight requires a live test in each session type.

| Status | Meaning |
|---|---|
| `PLAN_READY` or `START` | A plan exists or Terraform is creating the infrastructure |
| `RUNNING / installing` or `rebooting` | Infrastructure is up while Windows setup continues |
| `verifying` | One or more guest checks are still pending |
| `awaiting-authentication` | Sign in to Tailscale from the Windows desktop |
| `awaiting-stream-test` | The stream firewall or preliminary headless probe has not passed |
| `ready` | Required guest checks passed for the selected mode |
| `failed` or stale telemetry | Check local logs over IAP if the VM is still running |
| `SESSION_CLEAN` | Terraform and Google Cloud cleanup verified |

Epic sign-in, MFA, game installs, and Moonlight pairing are interactive. Windows or a game can need additional user-session setup even after the host reports ready. The first live run must validate software installs, signed vendor artifacts in the guest, the exact NVIDIA license output, and Windows firewall behavior.

### Optional Sunshine and Moonlight

1. Connect over IAP RDP. In a Windows PowerShell window on the VM, run the command below with the **Compute Engine instance name** printed by Start. Open the login prompt interactively. Enable unattended mode to maintain the tailnet connection after RDP disconnects. On the streaming client, sign in to the same tailnet.
2. In the VM, open **https://localhost:47990**, set the Sunshine web credentials, and leave the admin page reachable only from localhost. Run `.\powershell\Connect-GamingPC.ps1 -Moonlight` locally to verify the expected tailnet peer. Add its private IP to Moonlight and enter the PIN in Sunshine.
3. Disconnect RDP without signing out. Try Moonlight's Desktop profile at 1080p H.264 first. Check that frames and audio keep flowing and that Sunshine reports NVENC; then test HEVC and AV1 if the client decodes them. Record Sunshine logs and NVIDIA display status if the screen is black. The probe checks display and encoder evidence, and only a client stream confirms headless capture. The bootstrap installs no virtual display driver.

```powershell
& "$env:ProgramFiles\Tailscale\tailscale.exe" up --unattended --hostname=<instance-name>
```

Sunshine uses NVENC, always supports negotiating H.264, and advertises HEVC and AV1 based on encoder capabilities. UPnP is disabled. Windows stream allow rules are scoped to the authenticated Tailscale IPv4 interface and range. The GCP firewall exposes only RDP from IAP, and RDP over Tailscale is blocked. Tailscale may relay when it cannot establish a direct tunnel. Review your tailnet access rules. After a disposable session, remove its stale device in the Tailscale admin console as needed.

### Cost and validation

Estimated Standard USD list prices for one running hour, including Windows, workstation license, public IPv4, and one hour of the balanced boot disk. Outbound traffic, credits, and taxes are excluded.

| Zone | g2-standard-4 | g2-standard-8 |
|---|---:|---:|
| Singapore | $1.2761 | $1.6412 |
| Taiwan | $1.2211 | $1.5751 |

The 100 GB boot disk costs about $0.0151/hour in Singapore or $0.0137/hour in Taiwan while allocated, including time before or after VM runtime. At 15 Mbps for a full hour, the stream sends about 6.29 GiB. At a sample $0.12/GiB, that adds about $0.75 before free allowances. Use the Start script's estimate inputs to match your rate and average bitrate. Verify current [G2 and Windows rates](https://cloud.google.com/products/compute/pricing), [network rates](https://cloud.google.com/vpc/pricing), and applicable credits for the billing account before deployment.

```powershell
terraform -chdir=terraform fmt -check
terraform -chdir=terraform validate
.\tests\Test-GamingReadiness.ps1
.\tests\Test-GamingFallback.ps1
```

For the first approved live run, allow an estimated 10–25 minutes for boot, software installation and verification, plus any game downloads. Start with RDP-only, confirm WDDM and the vWS license and verify early stop. Then run the streaming profile, sign in and pair, verify that 47990 is localhost-only and that streaming ports are reachable only through Tailscale, and test desktop capture with RDP disconnected. Finally let a short approved test expire to verify independent VM deletion and local cleanup.

### Future work

- A [generalized Windows image](https://docs.cloud.google.com/compute/docs/instances/windows/creating-windows-os-image) could shorten setup after validating licensing, image patching, and sanitization of user profiles, caches, and logs before Sysprep. Image retention would require separate approval.
- A separately managed game disk could preserve installations. A zonal disk would tie sessions to its zone; regional failover would need a separate copy or restore strategy and a storage budget.
- Epic documents a [verify and resume workflow](https://www.epicgames.com/help/c-32735058/c-36403860/a12469649) for existing game files. Test it with a clean launcher and interactive sign-in before relying on it across disposable VMs.
- A later localhost dashboard could call these PowerShell entry points and display the per-run status. It should preserve plan approval and the single-controller execution lock and keep credentials out of the browser.
If Windows bootstrap exits before readiness, inspect the Windows Application log or the read-only Compute Engine serial output. For an approved same-VM retry, generate a Terraform update-only plan against that run's original state and confirm that only windows-startup-script-ps1 changes. Preserve the existing runtime and password-reset metadata. From an elevated PowerShell window inside IAP RDP, run Google's run_startup_scripts.cmd under Program Files\Google\Compute Engine\metadata_scripts. The corrected bootstrap resumes from disk, reports its new invocation, and can reboot Windows. Allow enough time within the original deletion deadline for setup to finish.

### Phase 2 live integration test

On December 10, 2026, a Standard `g2-standard-4` in Singapore (`asia-southeast1-c`) ran Windows Server 2022 with IAP RDP. The first bootstrap exited during atomic state replacement under Windows PowerShell 5.1. An in-place Terraform update changed only the startup script. Rerunning the corrected metadata script completed installation and reboot in approximately 5–6 minutes. The VM kept its original deletion deadline and ran without a service account.

The controller reported `ready` after reboot with all seven RDP-only checks passing. The combined runtimes check confirmed Visual C++ x64 and x86 and the presence of `d3dx9_43.dll` and `XAudio2_7.dll` in both `System32` and `SysWOW64`. Manual checks confirmed NVIDIA GRID 596.86, an L4 with 23,034 MiB VRAM in WDDM mode, an active RTX Virtual Workstation license, all three RDP policies set to 1, and the Epic Games Launcher installation. The test used RDP only. Taiwan and streaming were outside this run.

### Phase 3 live integration test

On December 10, 2026, run `d6cb3fdb` used a Standard `g2-standard-8` with an L4 in Singapore. The Gaming profile was planned with `-PrimaryOnly`, which restricts the saved batch to the primary region. Teardown was verified at 10:34 p.m. IST. Terraform state was empty, and the cleanup monitor confirmed completion. The operator confirmed a direct Tailscale connection and successful Moonlight streaming after handing the Windows RDP session to the console with `tscon`. The test used the existing GRID display. The guest reported healthy Windows Audio services, but the console session had no audio playback endpoint. The operator also reported pairing errors 401 and 409 before successful streaming, a resolution mismatch, mouse responsiveness issues, and no bidirectional clipboard synchronization. The controller briefly reported a startup failure when the readiness probe ran without a signed-in user. The probe now keeps reporting readiness and requires an active console session for its preliminary headless check.

#### Repeatable streaming checks

- **Console handoff.** Complete Tailscale login and Sunshine pairing over IAP RDP first. If simply disconnecting leaves Sunshine without a capturable desktop, run `query user` in elevated PowerShell inside the VM and identify your current session ID. Run `tscon.exe <session-id> /dest:console` with that ID. RDP disconnects immediately. Resume Moonlight without signing out. Use `tailscale ping <VM-tailnet-IP>` from the client to verify whether the path is direct or relayed. [Microsoft tscon reference](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/tscon) · [Tailscale connection types](https://tailscale.com/docs/reference/connection-types)
- **Pairing errors.** For 401, identify whether the error came from the Sunshine web UI or Moonlight. Sign in again at `https://localhost:47990` if the web UI returned 401. If Moonlight reports an unauthorized client, remove the stale client pairing and re-add the host by its current tailnet IP. For 409, cancel any pending request in Sunshine, close the old Moonlight pairing dialog, then start one fresh request and approve its new PIN. Record the exact error and endpoint if it persists. The two codes were observed during testing. Their exact causes were not captured. [Sunshine pairing internals for the pinned release](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/namespacenvhttp.html)
- **Display and pointer.** After console handoff, check that the GRID display offers 1920×1080 at 60 Hz. Try the native mode first. To test automatic mode matching, enable Sunshine's Windows display configuration with `ensure_active` and automatic resolution and refresh rate, then enable Moonlight's **Optimize game settings**. For desktop use, compare mouse behavior with `Ctrl+Alt+Shift+M` to toggle absolute pointer mode. Use captured mouse mode for games. If lag persists, record network, decode and render statistics with `Ctrl+Alt+Shift+S` before changing bitrate. [Sunshine display configuration](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html) · [Moonlight input settings](https://github.com/moonlight-stream/moonlight-qt/blob/master/app/gui/SettingsView.qml)
- **Clipboard.** Moonlight's `Ctrl+Alt+Shift+V` types client clipboard text into a focused field on the host. Use IAP RDP for bidirectional clipboard when enabled by local policy. [Moonlight clipboard behavior](https://github.com/moonlight-stream/moonlight-qt/issues/1056)
- **Console audio.** After handoff, check Windows Sound for a playback endpoint and inspect the Sunshine audio log. If an endpoint exists, select it as the Windows default or set Sunshine's `audio_sink`, then test live playback. If none exists, a separate test can evaluate a signed virtual audio endpoint, such as Steam Streaming Speakers with Steam installed. Confirm it is visible in the console session and selectable as Sunshine's `virtual_sink` before making it part of bootstrap. [Sunshine audio configuration](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#virtual_sink)

## Phase 4 streaming setup

Preview a streaming deployment with your desired duration and video settings. Add `-Deploy -LaunchMoonlight` when you are ready to review and approve a live run from the launcher. Use a second terminal for IAP while the launcher waits for guest readiness.

```powershell
.\powershell\Start-GamingPC.ps1 -Project $Project -Streaming -SessionMinutes 60 -Resolution 1920x1080 -Fps 60 -BitrateMbps 20
```

The bitrate feeds the transfer estimate unless you override it with `-EstimateBitrateMbps`. For an existing run, use `.\powershell\Connect-GamingPC.ps1 -RunId <run-id> -Moonlight -Launch -Resolution 1920x1080 -Fps 60 -BitrateMbps 20`. The launcher starts Moonlight PC's Desktop stream after guest readiness and verifies that the expected host and IP appear on your tailnet. Complete first-time pairing before relying on automatic launch. Recent Moonlight PC versions expose `pair <host>` as well as `stream <host> <app>`. Pairing still displays a PIN for operator approval. [Moonlight PC CLI](https://github.com/moonlight-stream/moonlight-qt/blob/master/app/cli/commandlineparser.cpp)

### Enrollment, pairing, and console

1. Connect using IAP RDP and sign in interactively. Copy the repository's `powershell\guest\Complete-GamingStreaming.ps1` to the guest using RDP folder redirection or another trusted transfer. Run it in elevated Windows PowerShell. With `-EnrollTailscale`, enter a fresh, one-off, short-lived key with **Ephemeral** selected and a least-privilege tag. Use pre-approval only if your tailnet policy calls for it. Tailscale's Windows CLI reads the key from a temporary Administrators/SYSTEM-only file, which the helper deletes in its cleanup block. The key is masked at entry and kept out of command arguments, Terraform, metadata and logs. A forced termination can interrupt file cleanup, so use a one-off key and revoke unused keys if enrollment is interrupted. Browser-based Tailscale login remains available. [Auth keys](https://tailscale.com/docs/features/access-control/auth-keys) · [CLI file input](https://github.com/tailscale/tailscale/blob/main/cmd/tailscale/cli/up.go)
2. The guest reports its private Tailscale IP after authentication. The controller checks the IP against the expected local tailnet peer before connecting. Tailscale automatically removes inactive **ephemeral** devices after they go offline. Removal is asynchronous and managed by Tailscale. After verified cloud teardown, check the Machines page for the exact run hostname if it lingers. Remove it there if you used browser enrollment or a non-ephemeral key. This workflow needs no tailnet API deletion credential. [Ephemeral nodes](https://tailscale.com/kb/1111/ephemeral-nodes)
3. Configure Sunshine credentials and approve the Moonlight PIN at `https://localhost:47990` inside the VM. The vendor CLI credential setter takes the password on the process command line. The pinned build also uses local web endpoints for credentials and pending pairing, but automating those safely needs authenticated loopback TLS and a stable API contract. Use the web workflow for now. If a 401 persists, sign in again or remove the stale pairing for that specific client. For 409, cancel the pending request and initiate one fresh PIN exchange. Each disposable host generates its own identity. Persisting that identity would require an encrypted, access-controlled secret store, restoration before Sunshine starts, and a way to prevent simultaneous use of the same identity. [Sunshine pairing implementation](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/namespacenvhttp.html)
4. Run the same helper with `-ConsoleHandoff` to transfer your current RDP session to the console. It uses the current process session ID and disconnects RDP immediately. It requires an existing interactive sign-in and has no password input. System startup cannot create your authenticated desktop safely with the current design. Sysinternals Autologon leaves an administrator-readable LSA secret, so interactive IAP sign-in remains the entry point and recovery path. [Microsoft tscon](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/tscon) · [Sysinternals Autologon](https://learn.microsoft.com/en-us/sysinternals/downloads/autologon)

### Display, audio, and diagnostics

Sunshine requests the client's resolution and refresh rate for the active Windows display. Moonlight CLI launch enables game optimization so those settings are sent. In the Moonlight GUI, turn on **Optimize game settings**. The existing GRID display must offer the requested mode. Verify the actual mode at 1080p60 before trying other modes. The Windows Server guest still needs a live test of this negotiation. [Sunshine display options](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#dd_resolution_option)

From the controller, `.\powershell\Get-GamingPCStatus.ps1 -RunId <run-id> | ConvertTo-Json -Depth 6` reads through Google Cloud IAM without touching the console session. Streaming diagnostics include `ConsoleSession` and `ConsoleAudioEndpoint`. The endpoint flag checks for an active Windows render device other than RDP audio after handoff. An unset flag means there is no verified active console session. A false flag means the probe found no eligible endpoint. Video can be ready independently. This probe does not establish which device is the session default or whether sound is audible.

If Windows exposes a suitable console endpoint, select it under Windows Sound and set Sunshine's `audio_sink` to the same playback device if automatic selection chooses another device. Use Moonlight to verify actual playback after disconnecting RDP. Steam Streaming Speakers and VB-CABLE are candidates when no endpoint exists. Steam Streaming Speakers requires Steam. The VB-CABLE vendor page lists desktop Windows versions and does not establish Windows Server 2022 support. Test the exact package signature and Server compatibility during a separately approved live run before adding a driver or setting a default endpoint automatically. [Sunshine audio options](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#virtual_sink) · [VB-CABLE vendor](https://vb-audio.com/Cable/)

### Phase 4 live validation checklist

On newly planned streaming VMs, bootstrap writes the reviewed helper to `C:\ProgramData\CloudGaming\Complete-GamingStreaming.ps1`. Use that copy from elevated Windows PowerShell for `-EnrollTailscale` and `-ConsoleHandoff`. The helper is bundled with the startup script. Authentication remains separate and the bundle contains no auth material.

1. Record the VM start and the first post-reboot readiness timestamp. Verify the L4 license, audio services, Sunshine, and the Tailscale authentication prompt. Enroll using a one-time ephemeral key, confirm the expected private peer, set Sunshine credentials on localhost, and pair using a fresh Moonlight PIN.
2. Hand off to the console and launch Moonlight from the controller at 1920x1080, 60 FPS, 20 Mbps. Compare the Windows display mode in the streamed desktop against Moonlight's performance overlay. Check mouse behavior, recording frame drops and latency. In a focused field, try harmless clipboard text with `Ctrl+Alt+Shift+V`. Read controller diagnostics while leaving RDP disconnected.
3. Test stock audio first. If no usable console endpoint exists, try the official VB-CABLE Pack 46 x64 installer. The reviewed ZIP SHA-256 is `BC44E8974191A5A2427D6C979E2DAB08DBB09925F3F435DFA2F0BA3E45B6EB90`. Verify the archive hash, the vendor Authenticode signature on the x64 installer, and the Microsoft Windows Hardware Compatibility Publisher signature on the x64 Windows 10 catalog before installing. Use the vendor installer and keep Windows driver signature enforcement enabled. Reboot within the existing test window, select CABLE Input as the playback endpoint and Sunshine capture sink, repeat the console handoff, and play a Windows test sound through Moonlight. Presence of an endpoint alone does not pass the playback test. Steam Streaming Speakers is a fallback candidate via official Steam if already present. Sunshine's automatic Steam driver install is disabled for this controlled test. [VB-Audio download](https://vb-audio.com/Cable/) · [Sunshine audio settings](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#virtual_sink)
4. If time permits, launch Universe Sandbox through Moonlight after interactive store sign-in. At teardown, confirm Terraform and Google Cloud cleanup and verify removal of the exact ephemeral node in Tailscale's Machines page. Record actual durations and any remaining operator actions before automating driver installation.

#### Run 29e817c6 observations

On December 11, 2026, the Singapore-only run applied the reviewed Standard G2 plan. The startup runner began at 11:14:44 a.m. IST and restarted after bootstrap at about 11:19:22 a.m. IST, roughly 6 minutes 22 seconds after VM start. The controller reported the L4, workstation license, runtimes, Windows Audio services, and Sunshine healthy. The controller found the expected private peer and a direct Tailscale path at about 48 ms. Guest telemetry showed the console handoff and initially found no active console render endpoint. A later poll found an active endpoint. The client log recorded a successful 1920x1080 H.264 stream configured for 60 FPS and two-channel audio. One completed sample reported 47 ms average network latency, no network loss, and 0.04% jitter drops.

The preliminary headless probe stayed pending while the client had a working stream. The explicit Moonlight launcher now permits the first stream attempt after the console handoff and private stream firewall are verified. The existing tailnet peer and freshness checks still apply. The 1920x1080 at 60 FPS result describes the negotiated Moonlight stream. The actual Windows guest desktop resolution and refresh rate remain unverified.

Compute Engine enforced the original 3,600-second limit. The cleanup monitor verified teardown at 12:14 p.m. IST, with empty Terraform state. The exact Tailscale peer was offline immediately after teardown. Tailscale documents a normal 30–60 minute inactivity window for automatic removal of ephemeral devices. [Tailscale ephemeral nodes](https://tailscale.com/docs/features/ephemeral-nodes)

The operator removed the Tailscale device manually. The controller confirmed it was absent from the tailnet at 12:48 p.m. IST. This run did not validate automatic ephemeral node removal.

The operator confirmed audible Moonlight playback after manually installing VB-CABLE, configuring the playback endpoint, rebooting, and handing the session back to the console. Universe Sandbox played smoothly with audible sound effects and no noticeable lag. Automated driver installation and endpoint configuration were outside this test.

## Phase 5 code-only findings

### VB-CABLE and playback

The reviewed official **VB-CABLE Pack 46** contains the x64 vendor installer version **2.1.5.8** and the Windows 10 x64 INF driver version **3.5.2.0** dated October 31, 2026. The x64 installer passed Authenticode verification with the vendor signer and its associated `vbaudio_cable64_win10.cat` passed with the Microsoft Windows Hardware Compatibility Publisher signer. The ZIP hash is pinned in the checklist above. The package was inspected locally without running the installer. The vendor download page does not list Windows Server 2022. The successful manual run establishes playback on our image, while the precise version installed during that run was not captured. [Official VB-CABLE package](https://vb-audio.com/Cable/) · [Windows driver signing](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/driver-signing)

For a repeatable live test, verify the exact archive hash, x64 installer signature, INF driver version and matching catalog before running the vendor setup in an elevated interactive session. Keep driver signing enabled. Reboot within the existing runtime, confirm the driver and CABLE Input render endpoint are present, select CABLE Input in Windows Sound, and set Sunshine's `audio_sink` to that render endpoint. If duplicate names exist, identify the exact endpoint using Sunshine's audio diagnostics. Hand off to the console and play a test sound through Moonlight. A supported unattended install switch and an unattended way to set the per-user Windows default endpoint were not confirmed. Keep the driver out of bootstrap until an approved run verifies both installation and routing from a clean image. [Sunshine audio configuration](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#virtual_sink)

### Epic installer channels

The current bootstrap URL matches Epic's official **Legacy x64 MSI**. The checked package reported MSI product version **1.3.210.0**. The official modern **Preview** uses a separate `EpicGamesLauncherSetup-x86_64.exe`, checked at version **0.133.0**. Both packages had valid Epic Games Inc. signatures. Epic documents that Preview replaces an existing Legacy installation. Legacy can also request a normal in-place update on first launch. The exact prompt from the test was not captured. Identify the channel from the vendor URL, package properties and the launcher's Settings/About view. Automatic provisioning still uses Legacy. Epic's Preview lists Windows 10 and 11 and would need a separate Windows Server compatibility and install-flow test. [Legacy x64 download](https://www.epicgames.com/help/c-32735058/c-31292734/epic-games-a18308251) · [Preview and migration behavior](https://launcher.epicgames.com/) · [Epic's channel identification guide](https://www.epicgames.com/help/c-32735058/c-36403860/epic-games-epic-games-a16795756)

### Handoff and first-stream diagnostics

The elevated helper uses its own Windows process session ID and verifies that it matches an active RDP row in `query session`. It works without `SESSIONNAME`. The normal English Windows image supplies the `Active` state text used in validation. Pair Moonlight over IAP before handing off. Opt-in launch uses the same console and private firewall gates whether called through Start or Connect, so it can attempt the first stream even when the preliminary capture probe is pending.

Controller status exposes the GPU display flag, Sunshine's recent NVENC and capture-error hints, console audio endpoint presence, and the Legacy launcher file version when available. The capture hints are advisory. Verify the actual Windows display mode inside the console session and listen for audio through Moonlight to close the live checklist.

## Phase 6 optional Singapore game disk

Disposable sessions remain the default. The optional profile attaches one 20 GiB balanced zonal persistent disk in `asia-southeast1-c`. It costs an estimated **USD 2.20/month while allocated**, even when detached. Review the disk plan and session plan separately. The 100 GB disposable boot disk, IAP-only RDP, private streaming and independent VM deletion deadline still apply. [Google Cloud storage pricing](https://cloud.google.com/compute/disks-image-pricing)

1. **Plan disk creation.** Run `.\powershell\Manage-GamingDisk.ps1 -Action Create -Project $Project -Name gcp-cloud-gaming-library-main`. Review the single disk creation and hash. In a separately authorized operation, repeat with `-ApprovedPlanHash <hash>` and enter the displayed approval phrase. Retain the numeric disk ID from the verified result. The disk root and state live under ignored `%LOCALAPPDATA%\CloudGaming\game-disks\<project>\<name>`.
2. **Plan a session.** Run `.\powershell\Start-GamingPC.ps1 -Project $Project -Streaming -GameDiskName gcp-cloud-gaming-library-main -GameDiskId <numeric-id>`. The plan still creates five session resources. The existing disk appears only as an inline VM attachment. The runner checks the full location, numeric ID, purpose label, size, type and absence of other attachments before plan and apply, and checks exclusive ownership and auto-delete after apply. A capacity failure ends this profile after cleanup in Singapore. Approval of the disk creation does not approve the session plan.
3. **Mount inside Windows.** When the bootstrap has delivered the helper, use elevated Windows PowerShell over IAP. For first use, run `& 'C:\ProgramData\CloudGaming\Mount-GamingDisk.ps1' -ExpectedDiskId <numeric-id> -InitializeEmpty -WhatIf` to check the device match without writing. After confirming it, repeat without `-WhatIf` and review the PowerShell confirmation. It requires the nonboot, read-write metadata attachment and a unique matching Windows device identity. For NVMe it checks the complete Windows EUI against the approved numeric namespace ID; for other interfaces it uses the exact device serial, refuses letter conflicts and scans the full RAW device for nonzero data before initializing. On later boots supply the same `-ExpectedDiskId` and run it without `-InitializeEmpty` to mount the expected NTFS volume at `G:`. Unsupported serial mapping, offline disk, damaged filesystem or interrupted partial initialization requires manual inspection. The helper never reformats an existing partition. Use `G:\Epic Games` as the Epic Games library root and install Universe Sandbox at `G:\Epic Games\UniverseSandbox` and keep launcher login state on the disposable OS disk.
4. **Stop or let the deadline expire.** Status and teardown show the retained disk and monthly estimate. Teardown rejects unexpected session state, unsafe attachment flags and disk deletion actions. It verifies session resources are gone and the exact retained disk still exists detached. If interrupted after apply begins, run `.\powershell\Stop-GamingPC.ps1 -RunId <run-id>` after reviewing the journal. The retained disk is never imported into session state.
5. **Plan permanent deletion separately.** Run `.\powershell\Manage-GamingDisk.ps1 -Action Delete -Project $Project -Name gcp-cloud-gaming-library-main -DiskId <numeric-id>`. Review the one-disk deletion and hash, then use the separate approval flag and phrase. The canonical disk root has `prevent_destroy`. The delete planner stages an isolated configuration pointing at the same state only for the saved plan. It rechecks the state ID and detached status before applying. The local execution lock is shared with session operations; cloud attachment restrictions protect single-writer usage across controllers. Avoid concurrent out-of-band administration of the same disk name.

Before live use, validate the exact device-serial mapping on the Windows G2 image in read-only mode, then validate first-use scan and mount, a second-session mount, Epic verification, and detachment on both early stop and expiry. Use a fresh, separately approved sandbox disk. Snapshot creation and image baking are separate work.

### Back up and recover retained disk state

Keep a local backup after verified disk creation or import. Wait until the disk is detached and the controller has no operation running. Copy only the independent root's `terraform.tfstate` to a timestamped folder outside the Git workspace on an encrypted volume. Restrict that folder to your Windows account and SYSTEM, and keep one encrypted offline copy if recovery after controller failure matters. Record the backup SHA-256 plus the exact disk resource path and numeric ID in the same protected location. Save the matching Git commit ID. Keep state, plans, provider caches and credentials out of commits, cloud drives, chat, and shared logs. [Terraform local state and sensitive data](https://developer.hashicorp.com/terraform/language/state/sensitive-data)

If the root is lost or corrupted, first halt local session and disk management and quarantine the old root outside Git. Treat all its saved plans as invalid. From the protected identity record, independently verify the exact project and full resource path, numeric disk ID, zone `asia-southeast1-c`, size 20 GiB, type `pd-balanced`, purpose label `cloud-gaming-library`, and that it is detached. Use a read-only disk description scoped to the project and zone. A matching name alone is insufficient. If the disk or its verified ID is unavailable, stop recovery and investigate.

- **Intact backup.** Verify the backup checksum and identity, then restore only `terraform.tfstate` to a freshly initialized canonical game disk root using the guarded `game-disk` configuration from the recorded commit. Run a fresh read-only Terraform plan to check that it resolves to the exact existing disk with zero managed changes. Discard that plan after the check.
- **Missing or corrupt backup.** Run `.\powershell\Manage-GamingDisk.ps1 -Action Recover -Project <project> -Name <disk-name> -DiskId <recorded-id>` against a fresh root. The script asks for an import-specific confirmation, checks cloud identity and detachment before import, and verifies that the recovered state owns exactly that disk. Import reads the existing disk and writes local Terraform state. It does not provision or delete anything. Review a fresh plan before subsequent operations. [Terraform import](https://developer.hashicorp.com/terraform/cli/commands/import)
- **Interrupted deletion.** Check cloud inventory, relevant Compute Engine operations, and local state before retrying. If the original disk is gone, treat that deletion as complete on the cloud side and quarantine stale state and plans. If the same name now has a different numeric ID, stop. If the original disk still exists, wait for pending operations and prepare a fresh deletion plan only after verifying the original ID is detached. Keep the canonical `prevent_destroy` guard in place. The separate deletion planner unlocks only its staging copy.

### Session A findings and Session B recovery

Session A `0c909e45` verified the exact NVMe identity of the retained game disk on the Windows G2 guest. Compute Engine metadata reported namespace ID `6346856502731866284` and Windows exposed the complete EUI `eui.5814905CB5B600AC0000000000000000`. The operator verified the helper hash and read-only preview. The full blank-media scan passed before GPT initialization, NTFS formatting, and assignment of `G:`. Universe Sandbox was successfully installed at `G:\Epic Games\UniverseSandbox`. The operator described installation as nearly immediate, with observed download speeds around 4 Gbps. Exact bytes and elapsed duration were not measured. The operator confirmed successful gameplay through IAP RDP. Tailscale enrollment, Sunshine pairing, Moonlight streaming and console handoff were intentionally skipped.

Session A was stopped after gameplay. At 3:34 PM IST, cleanup verified that the VM, boot disk, VPC, subnet, firewall rule and IAP grant were removed. Session Terraform state was empty. The retained game disk was READY and detached with the same numeric ID.

For a separately approved Session B, verify this exact disk is READY and detached, then attach it to a fresh VM in `asia-southeast1-c`. For an RDP-only run, plan with `.\powershell\Start-GamingPC.ps1 -Project $Project -MachineType g2-standard-8 -SessionMinutes 60 -GameDiskName gcp-cloud-gaming-library-phase6 -GameDiskId 6346856502731866284` and leave off `-Streaming`. The guest skips Sunshine and Tailscale installation. Connect through IAP to validate game reuse and gameplay. In elevated Windows PowerShell, run the delivered mount helper with `-ExpectedDiskId '6346856502731866284'` and leave off `-InitializeEmpty`. Confirm `G:\Epic Games\UniverseSandbox` exists before opening Epic. Keep a staging copy of the game folder on the same disk with adequate free space. Sign in interactively and use Epic Legacy's supported start, cancel, copy, and resume workflow. Use `G:\Epic Games` as the install root and verify the final target is `G:\Epic Games\UniverseSandbox` before copying the staged files back. If Epic already recognizes the game, use **Library → Manage → Verify**. Preserve the staging copy until verification and launch succeed. Record launcher-reported download bytes where available, verification duration and time to playable. [Epic game move and verification workflow](https://www.epicgames.com/help/c-32735058/c-36403860/a12469649) · [Epic's Verify command](https://www.epicgames.com/help/c-32735058/c-36403860/a17813569)

### Session B result and decision

Session B `578e4684` used a fresh Singapore Windows Server 2022 VM and IAP RDP. The operator confirmed that the retained disk matched its NVMe identity, that the existing NTFS volume returned as `G:` without initialization or formatting, and that `G:\Epic Games\UniverseSandbox` survived Session A teardown. This validated the persistent storage lifecycle.

Epic Games Launcher downloaded Universe Sandbox again despite the attempted recovery. No download savings were demonstrated. The operator discontinued persistent storage for this workload because the observed download speed made the extra disk and recovery steps offer little practical benefit. The implementation remains opt-in and the default workflow stays disposable. Reserve any future use for a workload where file retention or measured download savings justify the storage cost.

Session B was stopped after testing. At 5:49 p.m. IST, teardown verified that the VM, boot disk, IAP grant and networking were removed and session state was empty. The retained disk remained READY and detached with ID 6346856502731866284. Its disk-only deletion was handled separately as recorded below.

### Phase 6 closure

On December 11, 2026, the separately approved deletion plan removed only the retained Singapore game disk, numeric ID `6346856502731866284`, without creating a snapshot. Google Cloud disk inventory confirmed the disk was absent, and the independent Terraform state was empty. The project inventory showed zero instances, disks, snapshots, instant snapshots, custom images, machine images, addresses, forwarding rules, routers, reservations, and storage buckets. The remaining Compute Engine network, subnets, and firewall rules belonged to the pre-existing default VPC. The tested storage capability stays opt-in and disposable sessions remain the default.

## Legacy WPF dashboard

The local Windows dashboard prototype runs offline with simulated Terraform and Google Cloud responses. See the [dashboard guide](../legacy/wpf-dashboard/README.md) for launch instructions, regression checks and the proposed live integration.
