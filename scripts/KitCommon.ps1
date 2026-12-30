# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Small helpers that several kit scripts share, so each exists once. Defines functions only.

    Loaded the scriptblock way (a policy may block .ps1 files):
        . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitCommon.ps1'))))

    It travels with the two scripts the build copies into the ISO on their own
    (Restore-BuildInputs.ps1 and Install-BuildTools.ps1): in BuildInputs it lies next to them,
    and they load it from there.

    Test-KitAdmin                    $true when this process runs elevated.
    Invoke-KitQuiet { ... }          Runs a block under a local $ErrorActionPreference =
                                     'Continue' (a native tool's stderr is a terminating error
                                     under 'Stop' in Windows PowerShell 5.1).
    Get-KitSha256 <path>             A file's SHA-256, upper-case hex.
    Find-KitOscdimg -WorkRoot <w> [-Signer <subject>]
                                     oscdimg.exe: a copy restored from an ISO's BuildInputs
                                     (<w>\tools\Oscdimg), then the ADK, then PATH; each only if
                                     validly signed by exactly the ADK's pinned signer
                                     (config\installers.json 'adk'), not just any Microsoft-signed
                                     program renamed oscdimg.exe. $null if none.
    Get-KitAdkSigner <installers.json>
                                     The ADK's pinned signer from that file, or Microsoft's
                                     code-signing subject when the file has none.
#>

function Test-KitAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-KitQuiet([scriptblock]$Block) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & $Block } finally { $ErrorActionPreference = $old }
}

function Get-KitSha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant() }

function Get-KitAdkSigner([string]$Config) {
    $signer = try { "$(([IO.File]::ReadAllText($Config) | ConvertFrom-Json).adk.signer)" } catch { '' }
    if (-not $signer) { $signer = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US' }
    $signer
}

function Find-KitOscdimg([string]$WorkRoot, [string]$Signer) {
    if (-not $Signer) { $Signer = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US' }
    $c = @((Join-Path $WorkRoot 'tools\Oscdimg\oscdimg.exe'),
        "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe",
        "$env:ProgramFiles\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe",
        (Get-Command oscdimg.exe -ErrorAction SilentlyContinue).Source) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    foreach ($x in $c) {
        $sig = Get-AuthenticodeSignature -LiteralPath $x
        if ($sig.Status -eq 'Valid' -and "$($sig.SignerCertificate.Subject)" -ceq $Signer) { return $x }
        Write-Warning "Ignoring ${x}: not validly signed by '$Signer' (status $($sig.Status), signer '$($sig.SignerCertificate.Subject)')."
    }
    return $null
}
