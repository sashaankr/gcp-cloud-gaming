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
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($sid in [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,'S-1-5-18') {
            $identity = [Security.Principal.SecurityIdentifier]::new($sid)
            $rule = [Security.AccessControl.FileSystemAccessRule]::new($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
            $acl.AddAccessRule($rule)
        }
        Set-Acl -LiteralPath $root -AclObject $acl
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
