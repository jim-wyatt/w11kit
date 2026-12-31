# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Tests Test-KitCmsCertificate (scripts\KitCommon.ps1) and what the build does with it: a
    passwords file encrypted to two certificates opens with either private key. The keys are made
    for the test and never enter a certificate store. Needs no administrator rights. Loaded as a
    scriptblock like every kit script: pass -KitRoot. Exit code = the number of failed checks.
#>
param([string]$KitRoot)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) { throw 'Pass -KitRoot (the kit folder).' }
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitCommon.ps1'))))
Add-Type -AssemblyName System.Security

$state = @{ Failed = 0 }   # a hashtable: no $script: scope in a scriptblock
function Test-That([string]$What, [bool]$Ok) { if ($Ok) { "PASS  $What" } else { "FAIL  $What"; $state.Failed++ } }

$dir = Join-Path ([IO.Path]::GetTempPath()) ("w11kit-test-common & it's-" + [guid]::NewGuid().ToString('N'))
# <name>.cer (public) and <name>.pfx (with the private key; the password is only for this test)
function New-TestCertificate([string]$Name, [string]$Eku) {
    $rsa = New-Object Security.Cryptography.RSACng 2048
    $req = New-Object Security.Cryptography.X509Certificates.CertificateRequest("CN=Test $Name", $rsa, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $req.CertificateExtensions.Add((New-Object Security.Cryptography.X509Certificates.X509KeyUsageExtension(([Security.Cryptography.X509Certificates.X509KeyUsageFlags]'KeyEncipherment, DataEncipherment'), $true)))
    $oids = New-Object Security.Cryptography.OidCollection; $null = $oids.Add((New-Object Security.Cryptography.Oid $Eku))
    $req.CertificateExtensions.Add((New-Object Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension($oids, $false)))
    $c = $req.CreateSelfSigned([DateTimeOffset]::Now.AddDays(-1), [DateTimeOffset]::Now.AddDays(2))
    [IO.File]::WriteAllBytes("$dir\$Name.cer", $c.Export('Cert'))
    [IO.File]::WriteAllBytes("$dir\$Name.pfx", $c.Export('Pfx', 'test'))
    [IO.File]::WriteAllBytes("$dir\$Name-open.pfx", $c.Export('Pfx'))
}
function Read-WithKey([string]$File, [string]$Name) {
    $body = @([IO.File]::ReadAllLines($File) | Where-Object { $_ -notmatch '^(-----|ISO:)' }) -join ''
    $cms = New-Object Security.Cryptography.Pkcs.EnvelopedCms; $cms.Decode([Convert]::FromBase64String($body))
    $keys = New-Object Security.Cryptography.X509Certificates.X509Certificate2Collection
    $null = $keys.Add((New-Object Security.Cryptography.X509Certificates.X509Certificate2("$dir\$Name.pfx", 'test')))
    try { $cms.Decrypt($keys); [Text.Encoding]::UTF8.GetString($cms.ContentInfo.Content) } catch { "not opened: $($_.Exception.Message)" }
}
try {
    New-Item -ItemType Directory -Path $dir | Out-Null
    $docEnc = '1.3.6.1.4.1.311.80.1'
    New-TestCertificate 'owner' $docEnc; New-TestCertificate 'recovery' $docEnc; New-TestCertificate 'stranger' $docEnc
    New-TestCertificate 'web' '1.3.6.1.5.5.7.3.1'

    $o = Test-KitCmsCertificate "$dir\owner.cer"; $r = Test-KitCmsCertificate "$dir\recovery.cer"
    Test-That 'a Document Encryption certificate is accepted' ($o.Ok -and $o.Detail -match '^CN=Test owner, expires \d{4}-\d\d-\d\d$')
    Test-That 'two certificates have two thumbprints' ($o.Thumbprint -and $r.Thumbprint -and $o.Thumbprint -ne $r.Thumbprint)
    $x = Test-KitCmsCertificate "$dir\web.cer"
    Test-That 'a web server certificate is refused' (-not $x.Ok -and $x.Detail -match 'not a Document Encryption certificate')
    $x = Test-KitCmsCertificate "$dir\owner-open.pfx"
    Test-That 'a file with the private key is refused' (-not $x.Ok -and $x.Detail -match 'holds the private key')
    $x = Test-KitCmsCertificate "$dir\missing.cer"
    Test-That 'a missing file is refused' (-not $x.Ok -and $x.Detail -match 'not readable')

    # As the build writes it: the encrypted block, then the line that names the ISO
    $two = Protect-CmsMessage -Content "LocalAdmin  example-1`r`nLocalUser  example-2" -To @("$dir\owner.cer", "$dir\recovery.cer")
    [IO.File]::WriteAllText("$dir\accounts.txt.cms", ((@($two) -join "`r`n").TrimEnd() + "`r`nISO: x.iso  SHA-256 0`r`n"))
    Test-That 'the owner''s key opens the file' ((Read-WithKey "$dir\accounts.txt.cms" 'owner') -match 'LocalUser  example-2')
    Test-That 'the recovery key opens the file' ((Read-WithKey "$dir\accounts.txt.cms" 'recovery') -match 'LocalUser  example-2')
    Test-That 'another key does not' ((Read-WithKey "$dir\accounts.txt.cms" 'stranger') -match '^not opened')
} finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
exit $state.Failed
