# Changelog

Notable changes to W11Kit, newest first. What the kit is and how to use it:
[README.md](../README.md).

## 0.2.0-beta: one launcher, a first-run check, Windows 10 as a build PC (2026-12-31)

**Windows build:** unchanged, 26300.10253 (the pins in `config/updates.json`). Tested with a
build and the Hyper-V VM test (`RESULT: PASS`) for the `legion-t5` and `generic` profiles.

**Breaking**

- **The launchers moved to the `launchers\` folder**, with the same names and options. If you start
  one from a shortcut or a script, change its path, for example to
  `C:\W11Kit\launchers\Run-Prepare.cmd`.
- **When you update from 0.1.4-beta or older, the window closes by itself** right after the update,
  because the update removes the `Run-Build.cmd` that is running. The update is complete: open the kit
  folder and start `Start-W11Kit.cmd`. This happens once.

**Building**

- **One file to double-click: `Start-W11Kit.cmd`.** It opens a menu of the kit's steps, in order, and
  starts the launchers for you. The other launchers are no longer at the top ([why](dev/DECISIONS.md#one-launcher-at-the-top)).
- **Building on Windows 10 22H2.** A Windows 10 22H2 PC can build: the build loads
  the DISM of the ADK Deployment Tools, since Windows 10's own is too old for a 26H2 image, and
  checks that DISM's cmdlets come from it. `Run-Prepare.cmd` accepts Windows 10 22H2 with a
  warning. An ISO built in a Windows 10 virtual machine passed the VM test; a real Windows 10 PC has
  not been tried yet ([building on Windows 10](GUIDE.md#building-on-windows-10)).
- **The kit refuses a PC that can't run Windows 11.** `Run-Prepare.cmd` now reports Windows 11's
  hardware requirements for this PC (processor, TPM 2.0, Secure Boot, memory, system drive), with
  what each protects and what to do. `Run-Build.cmd` stops before any download when it would build
  for this PC and this PC fails one, and `New-Profile.cmd` makes no profile for it. The checks are
  the ones Microsoft's hardware readiness script makes; the kit bypasses none of them
  ([why](dev/DECISIONS.md#supported-windows-11-hardware-only),
  [what to do](TROUBLESHOOTING.md#windows-11s-hardware-requirements)). Building for another PC
  (`-Profile`) is unchanged.
- **Run-Prepare.cmd says in four lines whether you can go on.** After its checks it prints `GO`,
  `CHECK` or `NO` for building here, testing here, reinstalling this PC and the Windows ISO. New
  checks: a Windows 11 Pro licence, Microsoft's 2023 Secure Boot certificate in the firmware, the
  downloaded ISO, and a warning below the 150 GB a whole first build needs
  ([the checks](reference/BUILD-OPTIONS.md#run-preparecmd)).
- **Run-Build.cmd writes your two files for you.** For a Windows ISO the kit doesn't know, it asks for
  the SHA-256 on Microsoft's page, compares it and saves the ISO as accepted. Without a settings
  file, it offers to set the account names, the PC name and the gaming tweaks
  ([the questions](reference/BUILD-OPTIONS.md#what-run-buildcmd-asks)).
- **Encrypted passwords can have a recovery key.** An unattended build's passwords file could be opened
  only on the PC the certificate was made on. `-AccountsRecoveryCert` adds a second certificate, whose
  private key you keep elsewhere ([how](dev/MAINTAINING.md#a-recovery-certificate)). Its checks and
  the decryption were tried by hand; no real build has used it yet.
- **The kit's messages point to the website.** Where the build, the launcher, the validator or
  first-boot setup names a page of the documentation, it now gives its address on the website,
  with the section: <https://jim-wyatt.github.io/w11kit/>. The same pages stay in the kit folder
  under `docs\`. The syntax gate checks each of those links against the page's headings.
- **The download scripts say who they are.** They send `W11Kit` as their User-Agent instead of posing
  as a browser.
- **A kit update can't disturb the launcher that runs it.** When an update replaced a launcher while
  it was running, Windows could go on in the middle of the new file. The launchers are now read
  whole before they start. Regression test: `dev/Test-KitUpdate.ps1` replaces and deletes a running
  launcher.

**In the image**

- **The recovery partition gets room for Windows RE updates.** Setup's default recovery
  partition leaves less than the 250 MB free Microsoft asks for, and Windows RE updates then fail
  with `0x80070643`. First-boot setup now enlarges it by 250 MB when needed, following Microsoft's
  KB5028997 (`payload/Resize-RecoveryPartition.ps1`,
  [Recovery](reference/CONFIGURATION.md#recovery)), and the validator warns while there is less
  than 250 MB free. Regression test: the Hyper-V VM test now starts from a recovery partition of
  Setup's size (about 933 MB), so it fails unless the resize ran.

**Project**

- **One public commit a week for the update check.** The weekly look for newer Windows updates,
  out-of-band ones included, now leaves a line on the public branch `next`, also when there is nothing
  new ([MAINTAINING](dev/MAINTAINING.md#monthly-move-the-pins)).
- **New pages and sections:** [which PCs the kit was tried on](COMPATIBILITY.md), what a reviewer
  checks in a hardware profile, and [what *reproducible* means here](../.github/SECURITY.md#what-reproducible-means-here).
- **Where winget works, in the docs.** Run it as the daily account. In an administrator window it
  finds no programs: Windows doesn't let an account that isn't signed in install winget's catalogue
  ([what you see](TROUBLESHOOTING.md#everyday-use)). A limitation of Windows, not a kit setting.
- **Links in the release notes work.** The notes on GitHub were the changelog's text as it is, and its
  relative links led nowhere there (0.1.3-beta and 0.1.4-beta: read those notes in this file).
  Regression test: the `ReleaseNotes` tests in `dev/Test-Units.py`.
- **Shared helpers in one file.** The search for a validly signed `oscdimg`, the elevation
  test, the SHA-256 helper and the quiet native-tool wrapper were copied in several scripts; they
  are now in `scripts\KitCommon.ps1`. The ISO's `BuildInputs\` folder carries it next to
  `Restore-BuildInputs.ps1` and `Install-BuildTools.ps1`, which load it from there. Nothing the
  scripts do changes.
- **One profile check.** The syntax gate and the lint workflows now check the hardware profiles
  with `Test-KitProfile`, the function the build runs, instead of a second copy of its rules in
  Python. `dev/Test-Profiles.py` is gone; `dev/Test-Profiles.ps1` replaces it and also tests each
  rule ([Syntax gate](dev/TESTING.md#syntax-gate)).

## 0.1.4-beta: the documentation as a website (2026-12-14)

Nothing in this release changes the image or how you build: update the kit and build as before.

**Windows build:** unchanged, 26300.10253. The image inputs are the same as 0.1.3-beta's (the
same [image-input hash](dev/MAINTAINING.md#the-image-input-hash)), so its build and Hyper-V VM
test evidence (`RESULT: PASS` for the `legion-t5` and `generic` profiles) applies to this
release too.

- **The documentation is also a website**, at <https://jim-wyatt.github.io/w11kit/>: a front
  page, a menu, and the same Markdown files as its pages. It sets no cookies and loads nothing
  from other servers ([The website](dev/MAINTAINING.md#the-website)).

## 0.1.3-beta: CI that proves more, signed release commits (2026-12-13)

Nothing in this release changes how you build: update the kit and build as before.

**Windows build:** unchanged, 26300.10253 (the pins in `config/updates.json`). Tested with a
build and the Hyper-V VM test (`RESULT: PASS`) for the `legion-t5` and `generic` profiles.

- **The VM test waits for memory instead of failing at once.** When Hyper-V can't start the VM
  because Windows has too little free memory (`0x800705AA`), `scripts/Test-IsoInHyperV.ps1` tries
  again every 30 seconds for up to 5 minutes, then fails with a message that says what to close
  (`-StartRetryMinutes`, [BUILD-OPTIONS](reference/BUILD-OPTIONS.md)). Fix with no automated
  regression test: it needs Hyper-V short of memory; the retry was checked with a mocked
  `Start-VM`.
- **The release commit is signed, not only the tag.** From this release on, the public release
  commit is signed with the release key, and the landing script refuses one that does not verify
  against `config/release-signers` ([SECURITY](../.github/SECURITY.md#verifying-a-release)).
- **PSScriptAnalyzer can't pass by not running.** If the analyzer module fails to load, the lint
  run now fails, where it used to report no warnings. Fix with no automated regression test: it
  needs a machine whose policy blocks the module. The same check now runs from one shared
  script in both lint workflows, with the pins checked to match.
- **Each fix names its regression test.** From this release on, each fix in this file names its
  regression test or says why there is none, so the share of fixes with a test can be counted
  ([The test policy](../.github/CONTRIBUTING.md#the-test-policy)).
- **The build PC's CI jobs check before they start.** An image or test job reports free memory
  and stops in its first minute if the VM can't fit; prunes the work folder (the newest two
  releases are kept) and stops with under 100 GB free, naming what uses the space; and each
  passed run writes its own evidence file ([TESTING](dev/TESTING.md)).

- **Fewer files at the top.** CONTRIBUTING, SECURITY, CODE_OF_CONDUCT and GOVERNANCE are in
  `.github/` (GitHub still links them from the repository page), CHANGELOG and ROADMAP in `docs/`.
- **Release evidence is keyed on the image inputs, not the exact commit.** A passed VM test
  proves any later commit with the same image-input hash (the git ids of `config`, `payload`,
  `profiles`, `scripts` and the launchers), so a docs-only change after a test needs no new run.
  The evidence file shows the hash and how to recompute it from the public tag; a test of
  changed image inputs, or of a build with no known commit, is refused.
- **Best Practices: the test policy and coding standards.** CONTRIBUTING states the test policy
  (new functionality has tests, a bug fix has a regression test or a reason) and which tools
  enforce the coding rules. The pull request template asks for tests, SECURITY lists how a report
  is handled, and GOVERNANCE and ROADMAP say silver is the target and why gold is not.
  PSScriptAnalyzer warnings now fail the lint run, except the reviewed ones listed with their
  reasons in `dev/pssa-known-warnings.txt`.
- **Checks on every working-repository pull request.** A pull request there now runs the same
  linters at the same pins, the unit tests, the syntax gate and the public-export check, plus the
  PowerShell 5.1 parse and the updater test on the build PC
  ([TESTING](dev/TESTING.md#syntax-gate)).
- **The scores, up to date.** The README now says the OpenSSF Best Practices self-assessment is at
  *passing* and at 84% of silver, with the silver criteria still unmet, and Scorecard scores 8 of 10,
  with the reasons for its low checks
  ([README](../README.md#where-this-is-going)).
- **How the checks fit together.** DECISIONS describes the two sides: the working repository's
  CI builds and VM-tests the image, the public repository's CI checks everything that arrives,
  and only results cross, pushed by the maintainer
  ([DECISIONS](dev/DECISIONS.md#ci-the-working-repository-proves-the-public-repository-verifies)).
  The kit leaves beta only after a full lifecycle test on real hardware.

## 0.1.2-beta: stricter checks, interim versions in the open (2026-12-12)

Nothing in this release changes how you build: update the kit and build as before.

**Windows build:** unchanged, 26300.10253 (the pins in `config/updates.json`). Tested with a
build and the Hyper-V VM test (`RESULT: PASS`) for the `legion-t5` and `generic` profiles.

- **Update files must carry Microsoft's signature.** Right before it is applied, each update
  file is checked against the SHA-1 in its Update Catalog name, as before, and now also against
  its Authenticode signature (SHA-256), which must be valid and Microsoft's
  ([SECURITY.md](../.github/SECURITY.md#what-the-kit-is-designed-to-do-and-what-it-doesnt)).
- **A damaged baseline file gets a message, not a traceback.** A Registry.pol, security template
  or audit CSV that is cut short or not valid text now stops the import with a message naming
  the file. Fuzzing found these cases.
- **Downloads are HTTPS only.** The kit's downloader refuses any other address.
- **Interim versions on the branch `next`.** Between releases, each batch of changes is published
  on the public branch `next`, after the same checks as a release, so it can be reviewed before
  it is released. `next` is not a release: it is not signed, and the kit's update never installs
  it. Pull requests are still based on `main` ([CONTRIBUTING](../.github/CONTRIBUTING.md#the-branch-next)).
- **More checks on every change.** The lint workflow also runs zizmor and actionlint on the
  workflows and Bandit on the Python, each pinned by hash; any finding fails it. A new fuzz
  workflow runs Atheris on the parsers that read outside input: the Registry.pol reader, the
  security template and audit merges, and the Update Catalog parsing
  ([TESTING](dev/TESTING.md#fuzzing-the-python-parsers)). Dependabot waits until a
  release is a week old before it proposes it.
- **A safer path to a release.** The public export also runs gitleaks, and a final export
  refuses to run without it. `dev/Land-Release.sh` lands a reviewed release, signs its tag and
  drafts the release with its test evidence, which it now requires; after publishing it re-runs
  the Scorecard check. A test cycle keeps its build manifest, so each tested profile can have
  its evidence.
- **The repository's rules are stricter.** A pull request to `main` needs an approval, also after
  its last push, and only the maintainer can create a release tag.
- **Where the project is going.** The README and ROADMAP describe the direction: building from
  Windows 10 as well, published compliance mappings, and evidence with every release. They say
  what exists today and what is planned ([README](../README.md#where-this-is-going)).
- **How a contribution reaches a release, spelled out.** A contributed change is read in full
  before it goes anywhere near the build PC; Dependabot's pull requests are applied in the
  working repository, not merged on GitHub. Each commit on `next` says whether it passed the VM
  test, from the test runs' own records ([CONTRIBUTING](../.github/CONTRIBUTING.md#the-branch-next)).
- **The project's practices, rated.** The README shows the OpenSSF Best Practices badge.
  GOVERNANCE.md says which Scorecard checks a project with one maintainer can't meet, and why,
  and that releases are immutable from 0.1.1-beta on.

## 0.1.1-beta: December updates and polish (2026-12-12)

Nothing in this release changes how you build. One step by hand: a kit from 0.1.0-beta can't
update itself to this release, because the release key was replaced (below).

**Windows build:** 26300.10253, from the pins in `config/updates.json`: cumulative update
KB5143899, .NET Framework KB5137299, Safe OS KB5135568, Setup KB5135609. Tested with a build and
the Hyper-V VM test (`RESULT: PASS`) for the `legion-t5` and `generic` profiles.

- **A build on a PC installed from the kit should start.** The image turns Defender's
  Controlled Folder Access on, and the pre-flight failed on it before the build reached the
  pause that `Run-Build.cmd` asks for. Now only a value set by policy stops the build; a
  preference is a note, and the build pauses it with your consent. Not yet proven on such a PC
  ([status](dev/TESTING.md#status)).
- **The kit's update never goes back.** `Run-Build.cmd`'s update now moves from a pre-release to
  its final release, and refuses an old signed release published again under a newer name, and
  a release that does not contain the kit's current version
  ([verifying a release](../.github/SECURITY.md#verifying-a-release)).
- **New release keys, and a second one.** The key that signed 0.1.0-beta can no longer sign
  (it was not stolen: its passphrase is lost), so 0.1.1-beta is signed with a new key,
  `w11kit-release` (`SHA256:uWFQlIT21+GvIzw44pbTT3/Pa7Va9Rx8R77rL4HMdf4`). A backup key,
  `w11kit-release-backup` (`SHA256:L6rRed9XGBMWDeQ89yPS1lAlntMhTicrpnOf8FQfJEE`), is kept
  off the maintainer's PC and signs only if the first is lost, so from this release on the kit's
  update keeps working then ([if the release key is lost or stolen](../.github/SECURITY.md#if-the-release-key-is-lost-or-stolen)).
  **A kit from 0.1.0-beta refuses this update**, because it trusts only the old key: update it by
  hand once ([how](../.github/SECURITY.md#verifying-a-release)), and compare the new key's fingerprint with
  SECURITY.md on the project's page.
- **The guide checks the kit before it runs.** Step 2 now installs Git first and clones and checks
  the signed release before any of the kit's scripts run. The ZIP download stays for those who
  can't install Git, marked as not checked.
- **Test evidence with each release**: the release carries a summary of each passed VM test
  (the Windows build, the update files, the baselines with their SHA-256, the image checks and
  the graded results), one file per tested profile.
- **PowerShell analysis on every change**: the public lint checks run Microsoft's
  PSScriptAnalyzer over every script (pinned and signature-checked).
- **Quieter on the local network**: Link-Layer Topology Discovery (network mapping) is allowed
  on no network, next to mDNS, LLMNR and NetBIOS, which were already off.
- **AppLocker keeps its history**: its EXE and DLL log grows from 1 MB, a few minutes of a busy
  PC, to 256 MB, and its packaged-app log to 64 MB; the validator checks both.
- **Clearer messages**: an old build host and a failed driver archive now say what to do next.
- **The guide matches the build**: the question about pausing Defender's protection is in the
  guide's question table, and the docs say that the image turns Controlled Folder Access on.
- **Licence headers**: every script and workflow file starts with an SPDX licence line
  (`SPDX-License-Identifier: MIT`).
- **The project page**: badges for the lint checks, the release, the licence and the OpenSSF
  Scorecard, a weekly Scorecard rating of the repository's security practices, and the weekly
  update check adds newer updates to its open issue.
- **How the project works, in the open**: `GOVERNANCE.md` (one maintainer, what stands in for a
  second reviewer, what happens if the maintainer is gone), how an accepted pull request reaches
  a release (CONTRIBUTING), what to do if the release key is lost or stolen (SECURITY.md), and
  only the newest release is supported.

## 0.1.0-beta: first public release (2026-11-12)

The kit builds a Windows 11 Pro 26H2 install ISO for your own PC from the Windows that PC runs
today, tests it in a virtual machine, and installs it unattended.

**Windows build:** 26300.9974, from the pins in `config/updates.json`: cumulative update
KB5132061, .NET Framework KB5127694, Safe OS KB5132060, Setup KB5127650 and KB5128977. Tested
with a build and the Hyper-V VM test (`RESULT: PASS`) for the `legion-t5` and `generic`
profiles.

- **Hardware profiles**: what a PC model needs (driver providers, device checks, power mode and
  Wake-on-LAN, product-key source, BitLocker's DMA policy) in one small file. `generic` fits any
  PC, `legion-t5` is the reference, and `New-Profile.cmd` writes one for your PC.
- **Your settings in one file** (`config/settings.local.json`): keyboard, formats, time zone,
  account names, options (gaming tweaks, Smart App Control, Brave policies, long paths) and four
  validator reminders plus a list of apps you expect. With nothing set, the build takes locale and
  time zone from the build PC.
- **`Run-Build.cmd` carries the flow**: it offers the build tools, the downloads, a profile, the
  driver harvest and the VM test when each is needed.
- **A report that starts with what needs attention**: *Validate PC* shows the FAIL and WARN rows
  first, then a count per group.
- **Build tools on demand**: Git, Python and the Windows ADK Deployment Tools are installed only
  on a PC that builds, from official installers pinned by SHA-256 and signer.
- **Your PC's own drivers**, exported from the running Windows; firmware is never carried. Storage
  drivers also go into Setup's own image, so Setup can see the disk.
- **Pinned, verified inputs**: the official source ISO by SHA-256, the month's cumulative, .NET
  and recovery updates from the Microsoft Update Catalog, a warning when the pins are old.
- **Microsoft's Windows 11 v26H2 and Edge v151 security baselines**, applied in full with
  documented overrides, imported from Microsoft's own zips at build time and applied with Windows'
  built-in tools. Nothing of Microsoft's is in the repository.
- **Selected DISA STIG settings** and further hardening: outbound SMB to the Internet blocked,
  Remote Desktop and WinRM off, unused network services disabled, browsers blocked for
  administrator accounts, Windows' built-in Sysmon. The image is not STIG-compliant.
- **Two local accounts** (an administrator and a standard daily account) with generated one-time
  passwords of 20 characters that must be changed at the first sign-in. No Microsoft account
  needed.
- **Privacy defaults**: diagnostic data at *Required*; Recall, widgets, ads and suggestions off;
  consumer apps removed. Windows Update delivers no drivers.
- **Power per profile**: hibernate instead of sleep, with Wake-on-LAN, or Windows' defaults. A
  BitLocker helper (TPM-only, the recovery key saved where you choose).
- **Checked three times**: the build reads the finished image back before it writes the ISO; a
  hands-off install in a Hyper-V VM with Secure Boot and a TPM ends in `RESULT: PASS` or
  `RESULT: FAIL`; *Validate PC* on the installed PC checks the settings and devices and writes a
  report.
- **Locked build folders**: the kit and its one work folder are writable by administrators only
  while you build.
- **Boot media signed with the Windows UEFI CA 2023**, with Setup and its boot image serviced to
  the same update level as Windows.
- **Build inputs in the ISO**: a real build carries what it was built from, so the installed PC
  can rebuild its own ISO.
- **Told before anything is erased**: the build's pre-flight reads this PC's Secure Boot database
  and says whether its firmware will start a stick signed with the 2023 certificate.
- **A stick says what it is**: `W11KIT-THIS-STICK.txt` on every ISO names the ISO, the build time,
  the profile and the kit revision; a test build's volume label ends in `_TEST`, and the validator
  warns on a real PC installed from a test build.
- **Devices without a driver, listed before the reinstall**: the harvest prints the devices that
  are not working on this PC now, so none is a surprise afterwards.
- **`Collect-Diagnostics.cmd`** puts what a bug report needs into one zip, with names, serial
  numbers, MAC addresses, SIDs and e-mail addresses replaced and the passwords files never read.

### Known limitations

- **Installed on one real PC only.** Every change is built and tested in Hyper-V virtual
  machines. The `legion-t5` reference PC has been installed from the kit, but this version's
  `Enable-BitLocker.cmd` and the restore of the build inputs have not been run on real hardware.
- **One reference PC model** (`legion-t5`, a desktop with an AMD processor). Laptops, Intel PCs
  and PCs with Wi-Fi only are untested.
- **Storage drivers for Setup** (Intel VMD, RAID): the build adds them to Setup's image and checks
  them, but Setup finding a disk behind such a controller has not been seen on a real PC.
- **Only English (United States) is tested.** Another language is a setting; a few validator rows
  read English command output.
- **x64 only**, Windows 11 Pro only.
- **No upgrade in place.** The kit reinstalls: everything on the disk you install to is erased.
- The Windows ISO is a manual download (Microsoft blocks scripted downloads), and BIOS, firmware
  and driver updates on the installed PC are manual by design.
