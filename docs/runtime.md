# Runtime storage and recovery

PowerShell and Fastify share `%LOCALAPPDATA%\CloudGaming`. The PowerShell initializer applies a private Windows ACL for the current user and SYSTEM. `CLOUD_GAMING_RUNTIME_ROOT` is an absolute path override for isolated tests or a trusted local controller. If you intentionally use it, secure that directory yourself and use the same override for the server, CLI and monitor.

| Directory | Contents |
| --- | --- |
| `sessions/` | Per-run manifests, saved plans, state, execution journals, readiness and monitor logs, and the shared execution lock |
| `game-disks/` | Independent opt-in retained-disk state and recovery files |
| `terraform-cache/` | Provider cache for batch planning |
| `manual/` | Optional standalone Terraform workspace and private tfvars |
| `dashboard/` | Separate dashboard records for simulation and live mode |
| `archive/<id>/` | Historical files and a SHA-256 inventory |

## Migration

Stop the local server and CLI. Verify no running or interrupted cloud sessions and no gaming resources. From the repository root, inspect the read-only preview and confirm migration separately.

```powershell
pwsh -NoProfile -File .\powershell\Move-GamingRuntimeArchive.ps1
pwsh -NoProfile -File .\powershell\Move-GamingRuntimeArchive.ps1 -ArchiveConfirmedInactive
pwsh -NoProfile -File .\powershell\Move-GamingRuntimeArchive.ps1 -VerifyArchive <archive-id>
```

The script rejects nonempty current Terraform states, unresolved journals and reparse points. It preserves original paths and checks every file before removing the originals. The archive is outside the current runner's search paths. Archived saved plans are obsolete. Use them as review records and regenerate a plan with current configuration before any new operation.

## Restore

Keep the archive and its manifest together on a protected drive. For protection against drive failure, copy the entire archive to an encrypted location under your control. Inspect archived Terraform state using a verified copy. Do not import an object just because a historical state file named it.

If you need to restore the previous layout, stop the app, verify the archive, and run `Move-GamingRuntimeArchive.ps1 -RestoreArchive <archive-id>` from the repository root while the current migration script is available. Restore refuses to overwrite existing files. Use `checkpoint/phase7-4-before-runtime` to inspect the previous code. Check recovered state lineage, serial, scope and current cloud inventory before taking any action. Existing post-migration state stays under LocalAppData and must be reconciled separately before switching to older code. Never run a second controller on the same cloud session.
