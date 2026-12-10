# GCP Cloud Gaming

An on-demand Windows Server 2022 Desktop Experience VM for testing Universe Sandbox through Epic Games. The default is Mumbai (`asia-south1-a`), with one NVIDIA T4 Virtual Workstation GPU, an `n1-standard-4` VM (4 vCPUs and 15 GiB RAM), and a 100 GiB balanced boot disk. The Google-provided Windows image uses a pay-as-you-go license.

The VM gets an ephemeral public IPv4 address for Windows Update, GPU drivers and game downloads. Its dedicated VPC allows inbound TCP 3389 only from Google's IAP proxy range. The optional IAM grant allows one principal to tunnel to this VM on port 3389. If you omit it, the connecting user needs an existing IAP tunnel grant. The VM has no attached service account.

## Preflight and plan

Use an existing billing-enabled project with `compute.googleapis.com` and `iap.googleapis.com` enabled. Install Terraform and Google Cloud CLI. Authenticate gcloud and Terraform independently if necessary.

```powershell
gcloud auth login
gcloud auth application-default login
if (!(Test-Path terraform.tfvars)) { Copy-Item terraform.tfvars.example terraform.tfvars }
# Edit terraform.tfvars with the intended project, zone and optional IAP principal.
terraform init
terraform fmt -check
terraform validate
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
terraform plan -input=false -out=tfplan
terraform show -no-color tfplan
```

Use the region containing your selected zone in the quota check. Deployment needs permissions to create the network, subnet, firewall, and VM. Setting `iap_member` also requires permission to update IAP tunnel IAM on the instance. The connecting principal needs Compute Engine instance read permissions for gcloud and permission to set instance metadata if it runs the Windows password reset. Keep `terraform.tfvars`, plan files, state and credentials off GitHub. Keep local state available until teardown is verified.

## Cost review and approval

For a one-hour trial in Mumbai, use a preliminary budget of **about US$1.05 before egress, credits and taxes**. The estimate includes about $0.23 for the N1 host, $0.18 for Windows, roughly $0.55–$0.62 for the T4 vWS (check the Mumbai regional price), $0.02 for disk and $0.005 for IPv4. The disk is roughly $12 per month if retained. Connection time and setup time both count as runtime, and streaming or other outbound internet traffic can add charges.

Confirm regional rates and credit eligibility for the **Virtual Workstation** SKU in your billing account before approving the saved plan. A budget alert is a notification. [Cloud Pricing Calculator](https://cloud.google.com/products/calculator) · [GPU prices](https://cloud.google.com/products/compute/gpus-pricing) · [VM, Windows and disk prices](https://cloud.google.com/products/compute/pricing/general-purpose) · [IPv4 and egress prices](https://cloud.google.com/vpc/pricing)

Run the next command only after the user has reviewed the plan and estimate and explicitly approved deployment. Regenerate and review the plan if you change inputs.

```powershell
terraform apply tfplan
```

## Connect and test

After the Windows guest has initialized, generate credentials in a private terminal and store them in a password manager. The reset command displays the password.

```powershell
$Project = terraform output -raw project_id
$Zone = terraform output -raw zone
$Vm = terraform output -raw instance_name
gcloud compute reset-windows-password $Vm --project=$Project --zone=$Zone --user=gamingadmin
gcloud compute start-iap-tunnel $Vm 3389 --project=$Project --zone=$Zone --local-host-port=127.0.0.1:13389
```

Leave the tunnel running. Open Remote Desktop with `mstsc /v:127.0.0.1:13389` from a second terminal and sign in as the VM's local user. Follow Google's [Windows GPU workstation guide](https://docs.cloud.google.com/compute/docs/virtual-workstation/windows-gpu) to install the supported NVIDIA RTX vWS driver. Reboot if required. Verify the T4 and driver with `nvidia-smi` and verify Direct3D acceleration in the remote session with `dxdiag`. The Windows policy **Use hardware graphics adapters for all Remote Desktop Services sessions** may be needed if RDP uses software rendering.

Try Epic Games Launcher and Universe Sandbox once Direct3D is working. Launcher and game compatibility on Windows Server, performance over an IAP TCP tunnel, and live capacity are part of the experiment. The optional plain `nvidia-tesla-t4` SKU is useful for a compute-only comparison and lacks the bundled vWS graphics license.

## Clean up

Export any game saves you want to keep. Closing RDP leaves the VM running. Stopping the VM leaves its disk allocated. Review and apply a destroy plan from the same checkout and state when finished.

```powershell
terraform plan -destroy -input=false -out=destroy.tfplan
terraform show -no-color destroy.tfplan
terraform apply destroy.tfplan
terraform state list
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
.\Invoke-StandardT4Fallback.ps1 -Project $Project -IapMember 'user:you@example.com' -ReviewPath $ReviewPath
```

After explicit approval of the complete batch, apply mode takes the reviewed run ID and manifest SHA-256. The script attempts Singapore b, Singapore c, Jakarta a, and Jakarta b in order. Each attempt has its own Terraform state in the ignored repository directory `.terraform-fallback`. Keep this directory until cleanup is verified.

The script advances only after confirming a capacity error and verifying cleanup in Terraform and Google Cloud. If an operation remains pending, cleanup fails, or a prior attempt is unresolved, inspect the journal and the attempt state before continuing.

A verified running VM ends the sequence and is left available for the test. Use the reported attempt directory and the same project, zone, VM name, and IAP member from the manifest to review a destroy plan there after the test.

### Standard L4 profile

Pass `-Profile L4` in plan mode to prepare Standard `g2-standard-4` with one `nvidia-l4-vws` in Singapore `asia-southeast1-c` and then Taiwan `asia-east1-b`. This profile uses the same approval checks and verified cleanup as T4. Compute Engine independently deletes the VM after 3,600 running seconds. The winner monitor removes and verifies the remaining Terraform resources at the end of the session.
