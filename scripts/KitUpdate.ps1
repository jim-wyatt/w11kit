# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Updates a kit clone to its newest signed release, and only to a release signed by a key
    the kit already trusts. Dot-sourced by Invoke-KitLauncher.ps1 (Run-Build.cmd's first
    question), as a scriptblock like every kit script.

.DESCRIPTION
    Update-KitToSignedRelease -KitRoot <clone> -GitExe <git.exe>:
      1. copies config\release-signers (the allowed_signers list of the release keys) out of
         the clone BEFORE anything is fetched: the list that decides is the one this kit
         came with, never one a new release brings along;
      2. fetches the tags from origin (an existing tag is never overwritten);
      3. takes the newest tag named v<version> (git's version sort, with a pre-release such as
         v1.0.0-beta sorted below its final v1.0.0);
      4. git verify-tag against the copied list: a tag that is unsigned, or signed by any
         other key, is refused, and the clone stays as it is;
      5. refuses a tag whose signed name is not its own name (an old signed release published
         again under a newer name), and a release that does not contain the kit's current
         commit (older than this kit, or from another history): an update never goes back;
      6. checks the tag out (detached HEAD: the kit is then exactly that release).
    Returns an object: Result (Updated, Current, NoRelease, Refused, Failed), Tag, Message.
    Git 2.34 or newer verifies SSH signatures; Git for Windows brings ssh-keygen with it.
    What it proves: the release was signed by a key in this kit's list. Whether that list is
    the project's: compare its key with the one shown in SECURITY.md on the project's page.
#>

function Update-KitToSignedRelease([string]$KitRoot, [string]$GitExe) {
    $res = { param($r, $t, $m) [pscustomobject]@{ Result = $r; Tag = $t; Message = $m } }
    # Native git under 'Continue': its progress and warnings go to stderr
    $git = {
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $out = @(& $GitExe -C $KitRoot @args 2>&1 | ForEach-Object { "$_" }); [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out } }
        finally { $ErrorActionPreference = $old }
    }
    $signers = Join-Path $KitRoot 'config\release-signers'
    if (-not (Test-Path -LiteralPath $signers -PathType Leaf)) {
        return (& $res 'Failed' $null 'This kit has no list of release keys (config\release-signers), so no update can be checked. Get the newest release from the project page (https://jim-wyatt.github.io/w11kit/docs/GUIDE.html#step-2-get-the-kit).')
    }
    $trusted = Join-Path ([IO.Path]::GetTempPath()) ('w11kit-signers-' + [guid]::NewGuid().ToString('N'))
    try {
        Copy-Item -LiteralPath $signers -Destination $trusted -ErrorAction Stop
        $f = & $git fetch --quiet --tags origin
        if ($f.Code -ne 0) { return (& $res 'Failed' $null "git fetch failed (exit code $($f.Code)): $($f.Out -join ' ')") }
        # versionsort.suffix: v1.0.0-beta sorts below v1.0.0 (git's plain version sort puts it above)
        $tags = @((& $git -c versionsort.suffix=- tag --list 'v*' --sort=-v:refname).Out | Where-Object { $_ -match '^v\d+\.\d+\.\d+' })
        if (-not $tags.Count) { return (& $res 'NoRelease' $null 'The project has no release yet (no tag v<version> on origin).') }
        $newest = $tags[0]
        $ref = "refs/tags/$newest"   # never a branch of the same name
        # Current: HEAD is the newest release's commit (two tags on one commit are one release)
        $here = (& $git rev-parse HEAD).Out | Select-Object -First 1
        $there = (& $git rev-parse "$ref^{commit}").Out | Select-Object -First 1
        if ("$here" -and "$here" -eq "$there") { return (& $res 'Current' $newest "The kit is the newest release already ($newest).") }
        $v = & $git -c "gpg.ssh.allowedSignersFile=$trusted" verify-tag $ref
        if ($v.Code -ne 0) {
            return (& $res 'Refused' $newest "$newest is not signed by a key this kit trusts (config\release-signers): not installed, the kit stays as it is. git verify-tag: $(($v.Out | Select-Object -Last 2) -join ' ')")
        }
        # The signature covers the tag's own name, not the name it is fetched under: an old signed
        # release, published again as v9.9.9, passes verify-tag. Its signed name must be its name.
        $signedName = ((& $git cat-file tag $ref).Out | Where-Object { $_ -like 'tag *' } | Select-Object -First 1) -replace '^tag ', ''
        if ("$signedName" -cne $newest) {
            return (& $res 'Refused' $newest "$newest is the signed release '$signedName' under another name: not installed, the kit stays as it is. Report it (SECURITY.md).")
        }
        # Only forward: the release must contain the commit the kit is on now
        $a = & $git merge-base --is-ancestor HEAD "$ref^{commit}"
        if ($a.Code -eq 1) {
            return (& $res 'Refused' $newest "$newest does not contain this kit's current version (it is older, or from another history): not installed, the kit stays as it is.")
        }
        if ($a.Code -ne 0) { return (& $res 'Failed' $newest "git merge-base failed (exit code $($a.Code)): $($a.Out -join ' ')") }
        $c = & $git -c advice.detachedHead=false checkout --quiet $ref
        if ($c.Code -ne 0) { return (& $res 'Failed' $newest "Signature good, but git checkout $newest failed (exit code $($c.Code)): $($c.Out -join ' ') (changed files in the kit folder? git -C $KitRoot status shows them)") }
        & $res 'Updated' $newest "Updated to $newest, signed by a key in config\release-signers: $(($v.Out | Where-Object { $_ -match 'Good' } | Select-Object -First 1))"
    } finally { Remove-Item -LiteralPath $trusted -Force -ErrorAction SilentlyContinue }
}
