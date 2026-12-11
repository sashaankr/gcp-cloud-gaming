#Requires -Version 7.0
function Get-GamingRuntimeRoot {
    $directory = if ($env:CLOUD_GAMING_RUNTIME_ROOT) { $env:CLOUD_GAMING_RUNTIME_ROOT }
    else { Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CloudGaming' }
    if (![IO.Path]::IsPathFullyQualified($directory)) { throw 'The gaming runtime path must be absolute.' }
    [IO.Path]::GetFullPath($directory)
}

function Initialize-GamingRuntime {
    $root = Get-GamingRuntimeRoot
    if (!(Test-Path -LiteralPath $root)) { New-Item -Path $root -ItemType Directory | Out-Null }
    if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The gaming runtime root cannot be a reparse point.'
    }
    if ($IsWindows -and !$env:CLOUD_GAMING_RUNTIME_ROOT) {
        $allowed = @([Security.Principal.WindowsIdentity]::GetCurrent().User.Value, 'S-1-5-18') | Select-Object -Unique
        $directory = [IO.DirectoryInfo]::new($root)
        $acl = [IO.FileSystemAclExtensions]::GetAccessControl($directory, [Security.AccessControl.AccessControlSections]::Access)
        $rules = @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
        $full = [Security.AccessControl.FileSystemRights]::FullControl
        $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
        if ($acl.AreAccessRulesProtected -and $rules.Count -eq $allowed.Count -and
            @($rules | Where-Object {
                $_.IdentityReference.Value -notin $allowed -or $_.IsInherited -or
                $_.AccessControlType -ne 'Allow' -or $_.FileSystemRights -ne $full -or
                $_.InheritanceFlags -ne $inherit -or $_.PropagationFlags -ne 'None'
            }).Count -eq 0 -and @($rules.IdentityReference.Value | Select-Object -Unique).Count -eq $allowed.Count) {
            return $root
        }
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($rule in $acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier])) { $acl.RemoveAccessRuleSpecific($rule) }
        foreach ($sid in $allowed) {
            $identity = [Security.Principal.SecurityIdentifier]::new($sid)
            $rule = [Security.AccessControl.FileSystemAccessRule]::new($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
            $acl.AddAccessRule($rule)
        }
        [IO.FileSystemAclExtensions]::SetAccessControl($directory, $acl)
    }
    $root
}

function Assert-GamingRuntimeMigrated {
    $repository = Split-Path -Parent $PSScriptRoot
    if ((Test-Path -LiteralPath (Join-Path $repository '.terraform-fallback')) -or
        (Test-Path -LiteralPath (Join-Path $repository '.terraform-game-disks'))) {
        throw 'Historical Terraform directories still exist in this checkout. Complete runtime migration first.'
    }
}
