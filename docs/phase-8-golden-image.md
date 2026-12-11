# Phase 8 proposed Windows golden image strategy

## Goal and baseline

Shorten time from VM start to Ready while preserving disposable storage, terminal-free credentials and the existing deployment safeguards. Compare a fresh public Windows Server 2022 VM using the current bootstrap with a VM from a pinned custom image in the same zone and machine profile. Measure VM start to guest readiness, credential readiness and successful RDP login, with separate installer timing and equivalent teardown checks. Keep the public image path available as the default and rollback.

## Candidate contents

Start with trusted Windows Server 2022 media and a dedicated build VM that has never hosted a gaming session. Bake vetted Windows updates, Visual C++ and DirectX runtimes, and other stable guest prerequisites only after checking redistribution, Windows licensing and compatibility. Keep Epic account state, game installations and frequently changing launcher setup out of the initial image. Evaluate baked NVIDIA GRID drivers separately on G2 with the L4 RTX Virtual Workstation license. Keep the supported first-boot install and verification path until a clean-image test confirms driver, WDDM and licensing behavior. No extra display or audio drivers enter the image without a verified need.

Apply Windows generalization using the Google-supported workflow, then capture only the generalized, shut-down builder. Never capture a live gaming VM, controller disk, signed-in user profile, Windows password or key material, DPAPI blobs, Tailscale identity, Sunshine pairing material, Epic account state, cloud credentials, Terraform state, or logs containing secrets. Use fresh, per-session credentials, identities, configuration and readiness telemetry on first boot. [Google Cloud Windows OS image workflow](https://docs.cloud.google.com/compute/docs/instances/windows/creating-windows-os-image)

## Build, promotion and rollback

1. Prepare the build manifest and reproducible offline checks first. Record the source image, installer versions and integrity checks, OS and driver compatibility, and approved image retention scope.
2. Separately review and approve any builder VM, disks, image capture and retention costs. Build in an isolated disposable environment, keep the image private, and record its immutable identity. Do not retain builder disks or snapshots by default.
3. Offer the image as an opt-in pinned image in a separately reviewed plan. Keep the same IAP restriction, no default VM service account, independent DELETE deadline, exact plan approval, credential isolation, teardown monitor and verified cleanup. Verify prerequisites on boot rather than treating a baked component as ready.
4. Promote only after a fresh-session compatibility and measurable startup improvement test. Roll back by selecting the public image or the previous approved immutable version in a fresh reviewed plan. Track ownership, patch cadence and the separately approved deletion of superseded images.

Estimate builder compute, boot disk, retained image storage, guest licensing and the test sessions before approval. Revisit retained game storage only when a workload demonstrates material reuse value. This is a design checkpoint. No builder, image, disk or snapshot is approved or scheduled.
