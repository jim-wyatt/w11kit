# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    What a first build needs from the user, done for them: the source ISO is found, an ISO the
    kit does not know is accepted after a comparison with Microsoft's list, the few settings most
    people change are asked, and Run-Prepare.cmd's checks end in a short GO / CHECK / NO table.
    Defines functions only.

    Loaded the scriptblock way (a policy may block .ps1 files):
        . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitFirstRun.ps1'))))

    Find-KitSourceIso <work folder> [<users folder>]
        The newest Win11*.iso or Windows11*.iso in <work>\source and in every user's Downloads
        folder (a file object), or nothing. The build, Run-Build.cmd and Run-Prepare.cmd use it.
    Get-KitAcceptedIso <kit>
        The accepted ISOs: the kit's list and the user's own, one object per entry.
    Add-KitAcceptedIso -KitRoot -File -Sha256
        Adds one ISO to config\source-iso.local.json. Entries already in it stay. Returns $null,
        or what is wrong.
    Save-KitLocalSettings -KitRoot -Values
        Writes config\settings.local.json when the settings pass the build's own check
        (Get-KitSettings: load scripts\KitSettings.ps1 first). Never replaces a file. Returns the
        problems (none = written).
    Request-KitIsoAcceptance, Request-KitSettings
        Run-Build.cmd's two questions about these files. -Ask is the function that asks
        (Read-Host); dev\Test-KitFirstRun.ps1 passes answers instead.
    Get-KitGoNoGo <rows>
        The table's lines, from Run-Prepare.cmd's rows.
#>

function Find-KitSourceIso([string]$WorkRoot, [string]$UsersDir = "$env:SystemDrive\Users") {
    # <work>\source first (where Restore-BuildInputs puts the ISO an install stick carries),
    # then every profile's Downloads folder, Public included: elevation may run as a
    # different (admin) account than the one that downloaded the ISO. The newest file
    # wins; of two equally new ones, the first found (work\source).
    $dirs = @(Join-Path $WorkRoot 'source') + @(Get-ChildItem $UsersDir -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'Downloads' })
    $newest = $null
    foreach ($d in $dirs) {
        foreach ($f in @(Get-ChildItem -LiteralPath $d -File -Filter '*.iso' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(Windows11|Win11).*\.iso$' })) {
            if (-not $newest -or $f.LastWriteTime -gt $newest.LastWriteTime) { $newest = $f }
        }
    }
    $newest
}

function Get-KitAcceptedIso([string]$KitRoot) {
    foreach ($f in 'config\source-iso.json', 'config\source-iso.local.json') {
        # A list that can't be read is reported by the build's pre-flight
        try { ([IO.File]::ReadAllText((Join-Path $KitRoot $f)) | ConvertFrom-Json).accepted | Where-Object { $_ -and $_.sha256 } } catch { continue }
    }
}

function Add-KitAcceptedIso([string]$KitRoot, [string]$File, [string]$Sha256) {
    if ($Sha256 -notmatch '^[0-9A-Fa-f]{64}$') { return "'$Sha256' is not a SHA-256 (64 hexadecimal characters)" }
    $path = Join-Path $KitRoot 'config\source-iso.local.json'
    $own = @()
    if (Test-Path -LiteralPath $path) {
        try {
            $doc = [IO.File]::ReadAllText($path) | ConvertFrom-Json
            if ($doc -isnot [pscustomobject]) { throw 'not a JSON object' }
            $own = @($doc.accepted | Where-Object { $_ })
        } catch { return "$path is there but not readable ($($_.Exception.Message)): correct it, or delete it and start again" }
    }
    $entry = [pscustomobject][ordered]@{ file = $File; sha256 = $Sha256.ToUpperInvariant(); verified = "$(Get-Date -Format 'yyyy-MM-dd'), against Microsoft's download page" }
    $text = ConvertTo-Json -Depth 6 -InputObject ([ordered]@{ accepted = @($own) + @($entry) })
    try { [IO.File]::WriteAllText($path, $text + "`r`n", (New-Object Text.UTF8Encoding $false)) } catch { return "$path could not be written: $($_.Exception.Message)" }
    $null
}

function Save-KitLocalSettings([string]$KitRoot, $Values) {
    $path = Join-Path $KitRoot 'config\settings.local.json'
    if (Test-Path -LiteralPath $path) { return "$path is already there: change it in Notepad" }
    $text = (ConvertTo-Json -Depth 6 -InputObject $Values) + "`r`n"
    $utf8 = New-Object Text.UTF8Encoding $false
    # Checked as the build will read it, before it is in its place
    $try = Join-Path ([IO.Path]::GetTempPath()) ('w11kit-settings-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        [IO.File]::WriteAllText($try, $text, $utf8)
        $problems = @((Get-KitSettings -KitRoot $KitRoot -SettingsFile $try).Problems | Where-Object { $_ })
        if ($problems.Count) { return $problems }
        [IO.File]::WriteAllText($path, $text, $utf8)
    } catch { return "$path could not be written: $($_.Exception.Message)" }
    finally { Remove-Item -LiteralPath $try -Force -ErrorAction SilentlyContinue }
}

# An ISO the kit does not know: the user pastes the SHA-256 Microsoft lists, and the kit compares.
# The file's own SHA-256 is not shown before the answer: pasted back, it would prove nothing.
function Request-KitIsoAcceptance([string]$KitRoot, [string]$IsoPath, [scriptblock]$Ask) {
    $name = Split-Path -Leaf $IsoPath
    $accepted = @(Get-KitAcceptedIso $KitRoot)
    # A listed name: nothing to ask. The build's pre-flight checks the SHA-256 of every ISO.
    if (@($accepted | Where-Object { "$($_.file)" -eq $name }).Count) { return }
    Write-Host ''
    Write-Host "Reading the Windows ISO $IsoPath (SHA-256, about a minute)..."
    $sha = (Get-FileHash -LiteralPath $IsoPath -Algorithm SHA256).Hash
    if (@($accepted | Where-Object { "$($_.sha256)" -eq $sha }).Count) { return }
    $release = try { "$(([IO.File]::ReadAllText((Join-Path $KitRoot 'config\updates.json')) | ConvertFrom-Json).release)" } catch { '' }
    Write-Host 'The kit does not know this ISO. Usually that means Microsoft has published a newer one.' -ForegroundColor Yellow
    Write-Host 'You can accept it after comparing it with the list on Microsoft''s own page:'
    Write-Host '  1. Open https://www.microsoft.com/software-download/windows11 and choose the same language as for this ISO.'
    if ($release) { Write-Host "  2. Check that the page still offers Windows 11 version $release. A newer version: press Enter, the kit needs an update for it." }
    Write-Host "  $(if ($release) { 3 } else { 2 }). Open 'Verify your download', copy the SHA-256 of your language and paste it here."
    $typed = "$(& $Ask 'The SHA-256 on Microsoft''s page (Enter: do not accept this ISO)')" -replace '[\s:-]', ''
    if (-not $typed) {
        Write-Host 'Not accepted. Continuing: the build''s pre-flight will stop at this ISO.' -ForegroundColor Yellow
    } elseif ($typed -notmatch '^[0-9A-Fa-f]{64}$') {
        Write-Host "That is not a SHA-256 (64 characters, 0-9 and A-F; you gave $($typed.Length)). Not accepted: start Run-Build.cmd again to retry." -ForegroundColor Yellow
    } elseif ($typed -ne $sha) {
        Write-Host 'NOT THE SAME: this ISO is damaged, in another language, or not Microsoft''s. Not accepted: delete it and download it again.' -ForegroundColor Red
        Write-Host "  Microsoft's: $($typed.ToUpperInvariant())"
        Write-Host "  this file's: $sha"
    } else {
        $bad = Add-KitAcceptedIso -KitRoot $KitRoot -File $name -Sha256 $sha
        if ($bad) { Write-Host "The same, but not saved: $bad" -ForegroundColor Yellow }
        else { Write-Host 'The same: accepted, and saved in config\source-iso.local.json (yours: a kit update never touches it).' -ForegroundColor Green }
    }
}

# The settings most people change, when there is no settings file yet. Needs KitSettings.ps1 loaded.
function Request-KitSettings([string]$KitRoot, [string]$ProfileComputerName, [scriptblock]$Ask) {
    if (Test-Path -LiteralPath (Join-Path $KitRoot 'config\settings.local.json')) { return }
    $d = [IO.File]::ReadAllText((Join-Path $KitRoot 'config\settings.defaults.json')) | ConvertFrom-Json
    $pcName = if ($ProfileComputerName) { $ProfileComputerName } else { 'a random name' }
    Write-Host ''
    Write-Host "Your settings: the new Windows gets the accounts $($d.accounts.admin) (administrator) and $($d.accounts.user) (daily use),"
    Write-Host "$(if ($ProfileComputerName) { "the PC name $pcName" } else { 'a random PC name' }), and no gaming tweaks. Keyboard, formats, time zone and country are taken from this PC."
    if ("$(& $Ask 'Change the account names, the PC name or the gaming tweaks first? [y/N]')" -notmatch '^\s*y') { return }
    while ($true) {
        Write-Host 'Press Enter to keep what is in [brackets].'
        $admin = "$(& $Ask "  Administrator account [$($d.accounts.admin)]")".Trim()
        $user = "$(& $Ask "  Daily account [$($d.accounts.user)]")".Trim()
        $pc = "$(& $Ask "  PC name [$pcName]")".Trim()
        $gaming = "$(& $Ask '  Gaming tweaks (Game Mode, GPU scheduling, Xbox services and app)? [y/N]')" -match '^\s*y'
        $values = [ordered]@{}
        $acc = [ordered]@{}
        if ($admin -and $admin -cne $d.accounts.admin) { $acc.admin = $admin }
        if ($user -and $user -cne $d.accounts.user) { $acc.user = $user }
        if ($acc.Count) { $values.accounts = $acc }
        if ($pc -and $pc -ne $ProfileComputerName) { $values.computerName = $pc }
        if ($gaming) { $values.options = [ordered]@{ gamingTweaks = $true } }
        if (-not $values.Count) { Write-Host 'Nothing changed: no settings file is needed.'; return }
        $problems = @(Save-KitLocalSettings -KitRoot $KitRoot -Values $values)
        if (-not $problems.Count) {
            Write-Host 'Saved in config\settings.local.json (yours: a kit update never touches it). Every other setting:' -ForegroundColor Green
            Write-Host 'https://jim-wyatt.github.io/w11kit/docs/reference/CONFIGURATION.html#your-settings'
            return
        }
        Write-Host 'Not saved:' -ForegroundColor Yellow
        foreach ($p in $problems) { Write-Host "  $p" -ForegroundColor Yellow }
        if ("$(& $Ask 'Try again? [Y/n]')" -match '^\s*n') { Write-Host 'Continuing without a settings file.' -ForegroundColor Yellow; return }
    }
}

# Rows: State, Item and Verdict ('' or 'NO'). The last row of an item counts (a tool that was missing and is
# installed now). A row that isn't OK or DONE makes its line CHECK: also one that could not be read.
function Get-KitGoNoGo($Rows) {
    $groups = @(
        @{ Text = 'Build the ISO on this PC'; Match = '^(Windows edition|Windows version|Processor architecture|Not managed|Controlled Folder Access|ASR prevalence rule|Free space|Kit location|Git|Python|Windows ADK)' }
        @{ Text = 'Test it here in a virtual machine'; Match = '^(Virtualization|Hyper-V)' }
        @{ Text = 'Reinstall this PC with it'; Match = '^(Windows 11 needs: |Windows 11 Pro licence|2023 Secure Boot certificate)' }
        @{ Text = 'The Windows 11 ISO from Microsoft'; Match = '^Windows 11 ISO' }
    )
    foreach ($g in $groups) {
        $last = [ordered]@{}
        foreach ($r in @($Rows | Where-Object { $_.Item -match $g.Match })) { $last["$($r.Item)"] = $r }
        $no = @($last.Values | Where-Object { $_.State -in 'BLOCK', 'FAIL' -or $_.Verdict -eq 'NO' })
        $check = @($last.Values | Where-Object { $_.State -notin 'OK', 'DONE' })
        $verdict = if ($no.Count) { 'NO' } elseif ($check.Count -or -not $last.Count) { 'CHECK' } else { 'GO' }
        $why = @(if ($no.Count) { $no } else { $check }) | ForEach-Object { "$($_.Item)" -replace '^Windows 11 needs: ', '' }
        [pscustomobject]@{ Verdict = $verdict; Text = $g.Text; Why = @($why) -join ', ' }
    }
}
