# Maintaining the kit

> For contributors and maintainers. Using the kit? Start with the [guide](../GUIDE.md).

What a maintainer does to keep the kit current: move the pins each month, follow a new Windows
release or security baseline, update the build tools, build without anyone watching, and make
the public export. A user's own monthly routine is in [MONTHLY](../MONTHLY.md): they update the
kit and rebuild, and the pins you moved come with it.

The project's rule: stay on the latest **stable** version of everything the kit brings in. No
previews, release candidates or Insider builds. Every input and where it is pinned:
[DEPENDENCIES](DEPENDENCIES.md).

Commands here are for a contributor's shell (WSL or Linux, from the repository), so they use
`python3`. On Windows the same scripts run with `py`.

## Monthly: move the pins

Do this after Microsoft's update day, the second Tuesday of the month.
On the public repository, the workflow `.github/workflows/stale-pins.yml` asks the catalog every
Wednesday and opens an issue when there are newer updates than the pins (one open issue at a
time; a later run with a different list adds it as a comment). It downloads nothing. Each check that
worked, also one that finds nothing, is one commit on the public branch `next`: a line in
[docs/UPDATE-CHECKS.md](https://github.com/jim-wyatt/w11kit/blob/next/docs/UPDATE-CHECKS.md) with
the date, the pins it checked, what is newer and the run. A week without a line is a week whose check
failed or didn't run: look at the workflow's runs.

GitHub runs the schedule from `main`, so it checks the newest release's pins, with the workflow that
release has. To check the pins on `next`, or to use a newer workflow before it is released, start it
there by hand:

```
gh workflow run stale-pins.yml --repo jim-wyatt/w11kit --ref next
```

### 1. The updates

`config/updates.json` pins four groups of updates, by KB number:

| Group | What | Used for |
|---|---|---|
| `lcu` | The cumulative update | The install image, WinRE and `boot.wim` |
| `dotnet` | The .NET Framework cumulative update | The install image |
| `safeos` | Safe OS Dynamic Updates | WinRE |
| `setup` | Setup Dynamic Updates | The media's `sources\` folder |

Ask the Update Catalog for the newest of each:

```
python3 scripts/Get-Updates.py --discover
```

It downloads nothing. Exit code 0 means newer KBs exist (it prints a `CHANGED` line per group);
3 means nothing is newer. To write the new pins into the file:

```
python3 scripts/Get-Updates.py --discover --write
```

That updates the KB lists, `lcuBuild` (the OS build the LCU brings) and `pinned` (today's date).

How discovery chooses (the `discover` rules in the same file):

- Each rule is a catalog title. The newest month with that title wins.
- The `lcu` rule excludes titles with `Preview`, so the kit follows the security releases.
  Remove the exclusion to follow the optional preview releases too.
- It never goes backwards: an LCU with a lower OS build than `lcuBuild` is ignored.

Then fetch them, to test with:

```
python3 scripts/Get-Updates.py
```

It finds exactly one catalog entry per KB, downloads the file from Microsoft, and checks the
SHA-1 that Microsoft puts in each file name. It also **removes every other file** from the four
folders, because the build applies all it finds there. `--list` only shows the catalog matches.

The file holds KB numbers, not hashes. The hash check is the SHA-1 in the file name, on download
and again in the build right before a file is applied.

**Why `pinned` matters.** A user who builds with old pins gets an image that is months behind
and a boot manager that an up-to-date PC may refuse. So preflight prints a note when `pinned` is
more than 35 days old, and `Run-Build.cmd` asks before it goes on when it is more than 70 days
old. Both point to `Get-Updates.py --discover --write`.

### 2. Everything else that has versions

1. **Security baselines.** Open the
   [toolkit page](https://www.microsoft.com/download/details.aspx?id=55319): a new Windows or
   Edge baseline, or a renamed file (`... v2.zip`), is an update. Then check that each pinned
   file still downloads and still matches:
   `python3 scripts/Import-Baseline.py windows-11-v26h2 --check`, and the same for the Edge id.
   It writes nothing: it downloads the pinned zip again into a temporary folder
   (`<file>: Microsoft still serves the pinned file (SHA-256 OK)`) and compares a fresh import
   with the data in `<work>/baselines/<id>/`. A failure means Microsoft replaced the file
   ([below](#new-microsoft-security-baseline)).
2. **Build tools.** Git for Windows, Python and the ADK
   ([below](#updating-the-build-tools)).
3. **DISA STIG.** [NIST NCP checklist 1028](https://ncp.nist.gov/checklist/1028) lists a new
   Windows 11 STIG release. A new release means a new review
   ([DISA STIG additions](../reference/SECURITY-BASELINE.md#disa-stig-additions)).
4. **The lint workflow's actions.** `actions/checkout` is pinned by commit hash, with the version
   in a comment. Dependabot opens a pull request on the public repository when there is a newer
   one: check that the hash is the one the action's release tag points at, make the same change
   in the working repository, and close Dependabot's pull request with a link to it. Don't merge
   it on GitHub: the public `main` gets release commits only, and the next release's export
   would undo a change the working repository doesn't have
   ([DECISIONS](DECISIONS.md#one-public-commit-per-release-through-a-pull-request)). PSScriptAnalyzer is pinned by
   version and SHA-256 in the same workflow, and Dependabot doesn't follow it: for a newer
   version from the [PowerShell Gallery](https://www.powershellgallery.com/packages/PSScriptAnalyzer),
   download its package (`.nupkg`), take its SHA-256, and change `PSSA_VERSION` and
   `PSSA_SHA256` together,. New rules can find new warnings; an error fails the lint run.
   zizmor and Bandit are pinned in `.github/requirements-lint.in`: change the version there,
   then run the `uv pip compile` command in the header of `.github/requirements-lint.txt`. It
   writes the new versions and the SHA-256 of every package they need. actionlint is pinned in
   `.github/workflows/lint.yml`: take the new release's line for
   `actionlint_<version>_linux_amd64.tar.gz` from its `actionlint_<version>_checksums.txt`, and
   change `ACTIONLINT_VERSION` and `ACTIONLINT_SHA256` together. atheris is pinned in
   `.github/requirements-fuzz.txt`, with the SHA-256 of each wheel from its PyPI page. Dependabot
   follows none of these. A new version can find new problems, and any finding fails the run:
   run the syntax gate with the new tools installed first.
5. **The source ISO.** Microsoft's download page, in a browser. A newer build means a new entry
   in `config/source-iso.json`, with the SHA-256 from the page's *Verify your download* list.

### 3. Test, then record

1. For anything but the monthly updates (their numbers live only in `config/updates.json`): update
   the base-image table in [CONFIGURATION](../reference/CONFIGURATION.md#base-image) and the
   *Pinned version* and *Last checked* columns in [DEPENDENCIES](DEPENDENCIES.md#the-inputs).
2. Run a test build and the VM test until `RESULT: PASS`
   ([Reporting a test run](TESTING.md#reporting-a-test-run)).
3. Add a line to `docs/CHANGELOG.md`.

## New Windows feature release

The image pins Windows Update to its own feature version, so an installed PC moves to a new
release only when it is rebuilt. The pin is three values in `scripts/Set-KitRegistry.ps1`:
`TargetReleaseVersion` = 1, `ProductVersion` = `Windows 11` and `TargetReleaseVersionInfo` =
`26H2`.

For a new release (for example 27H2):

1. Download the new ISO and add its entry to `config/source-iso.json`.
2. Set `release` in `config/updates.json` and run `--discover --write`.
3. Change `TargetReleaseVersionInfo`, and `featureVersion` in `config/image.json` (version and
   the Home and Pro end-of-servicing date from Microsoft's lifecycle page; the validator warns
   from 90 days before it), and the date in [MONTHLY.md](../MONTHLY.md#when-this-windows-version-nears-its-end).
4. Take the ADK that supports the new release ([below](#updating-the-build-tools)).
5. Expect a new security baseline for it ([below](#new-microsoft-security-baseline)).
6. Search the scripts for the old release name: build-number checks and messages mention it.
7. Test, and update the docs that name the release.

## New Microsoft security baseline

The repository holds no baseline data. Each baseline is one folder, `config/baselines/<id>/`,
with one file, `source.json`: the official file name (`file`), its download URL (`url`), the
download page (`page`), its SHA-256, the GPOs to apply, in order (`gpos`), and the client-side
extensions to register (`extensions`). `config/baselines/baselines.json` lists which ids are
applied, in order. `scripts/Get-Baselines.py` downloads each pinned zip into `<work>/baselines`
and imports it (`Run-Build.cmd` offers to run it); every build then imports again from the zips
([Build steps](BUILD-INTERNALS.md#build-steps)).

**Microsoft replaces files in place.** A baseline zip can become `... v2.zip` on the same page,
with new GPO GUIDs and a changed setting, and the old URL then stops working. A user who does
not have the old zip yet can then not build until the pin moves, so check the pins monthly.
The download and the preflight name the download page and say how to use a zip you already
have: `python3 scripts/Get-Baselines.py --zip <file>` (any file name; its SHA-256 decides).

For a new release (a new Windows baseline, or a new Edge version):

1. **Download the zip** from the toolkit page (the page's source lists the
   `download.microsoft.com` links) and hash it.
2. **Make `config/baselines/<new-id>/source.json`**, copied from the old one. Change the name,
   file, URL and SHA-256.
3. **Check the GPO list.** Take the names from the zip's `Scripts/Baseline-LocalInstall.ps1`.
   For Windows, use the set it applies with `-Win11DomainJoined`. The script applies its GPOs
   **sorted by display name**, not in the order it lists them; keep that order. `extensions` are
   the client-side extensions its `LGPO /e` line registers.
4. **Import it**: `python3 scripts/Import-Baseline.py <new-id> --zip <file>`. The data goes to
   `<work>/baselines/<new-id>/`, never into `config/`. The importer refuses a zip with another
   hash and a GPO the package's own installer does not name. It re-encodes every `registry.pol`
   from its records and compares the bytes with the original before it writes anything.
5. **Replace the old id** in `baselines.json` and delete the old folder.
6. **Compare old and new data** (a build or the importer leaves it in `<work>\baselines\<id>\`,
   in the work folder) for settings that conflict with the kit's decisions: standby,
   Secure Launch, UAC, UEFI locks, Xbox services, passwords. The decisions are in
   [DECISIONS](DECISIONS.md); the overrides are in
   [SECURITY-BASELINE](../reference/SECURITY-BASELINE.md#overrides).
7. **Update** `config/baseline-overrides.txt` / `.inf`, the override tables in SECURITY-BASELINE,
   and the validator's override rows in `payload/Test-InstalledPc.ps1`. Its *every baseline value
   in effect* row follows the data by itself.
8. Test.

One thing the data cannot carry: Microsoft's installer also disables the `XblGameSaveTask`
scheduled task as a script step, not as a GPO.

## Updating the build tools

The build tools are pinned in `config/installers.json`: Git for Windows and Python under
`installers` (the ISO carries these two as build inputs), the ADK under `adk`.

To pin a newer version, change `version`, `file`, `url`, `sha256` and `signer` **together**:

1. **Find the version.**
   - Git: `https://api.github.com/repos/git-for-windows/git/releases/latest`. The asset's
     `digest` is its SHA-256.
   - Python: the newest final 3.x on python.org, not an alpha, beta or release candidate.
   - ADK: the release that Microsoft's
     [ADK page](https://learn.microsoft.com/windows-hardware/get-started/adk-install) says
     supports the Windows release the kit builds. That is not always the highest version number.
2. **Download the file and hash it.** Compare with the publisher's hash where there is one.
3. **Read the signer**, in Windows PowerShell:
   `(Get-AuthenticodeSignature <file>).SignerCertificate.Subject`. The status must be `Valid`.
   The kit compares the whole subject, so copy it exactly. If Git's signer changes, change the
   name in [GUIDE step 2](../GUIDE.md#install-git) too: the guide tells people to check it by
   hand before the kit exists on their PC.
4. **Test** that `C:\W11Kit\launchers\Run-Prepare.cmd` installs it on a PC without the tool.

A PC that already has a tool keeps its version: the kit leaves an installed tool alone. `oscdimg`
is used only when it is signed by exactly the ADK's pinned signer, so a wrong `signer` under
`adk` stops every build.

## Unattended builds and encrypted passwords

A build that nobody watches (a scheduled task, a CI job) must not leave plain-text passwords
behind. `-EncryptAccountsTo <file.cer>` writes the one-time passwords encrypted to a certificate
whose private key only you hold. The file is then `<work>\accounts.txt.cms`, and no plain-text
copy is written.

**Once, make the certificate.** As yourself, in PowerShell, on the PC where you will read the
passwords:

```powershell
$c = New-SelfSignedCertificate -Type DocumentEncryptionCert -Subject "CN=W11Kit accounts ($env:USERNAME)" `
     -CertStoreLocation Cert:\CurrentUser\My -KeyExportPolicy NonExportable -NotAfter (Get-Date).AddYears(5)
Export-Certificate -Cert $c -FilePath C:\W11Kit\work\accounts-recipient.cer
```

The `.cer` holds only the public key. Preflight checks that it is a Document Encryption
certificate.

The private key can't be exported, so it doesn't survive a reinstall of that PC: the passwords
files made for it can't be read afterwards, unless you have
[a recovery certificate](#a-recovery-certificate). Read the ones you still need before you reinstall,
then make a new certificate on the new install and replace the `.cer` before the next build.

**Build** with `-EncryptAccountsTo C:\W11Kit\work\accounts-recipient.cer`.

**Read the passwords** as the account that made the certificate, in a PowerShell that is **not**
elevated:

1. The file is readable by administrators only, so copy it out first. In PowerShell (as
   administrator):
   `Copy-Item C:\W11Kit\work\accounts.txt.cms C:\Users\Public\W11Kit-accounts.txt.cms`
2. In your normal PowerShell: `Unprotect-CmsMessage -Path C:\Users\Public\W11Kit-accounts.txt.cms`
3. Save the passwords, then delete the copy.

Why two windows: with Administrator protection on, an elevated window runs as a separate
`ADMIN_<name>` account that does not hold your key. Without it, an elevated window as yourself
can read the file directly.

Good to know:

- The last line of the file, outside the encrypted block, names the ISO and its SHA-256.
- The key is not exportable, on purpose. To read the passwords on another PC, make the
  certificate there and copy the `.cer` to the build PC.
- **The ISO still holds the passwords**, only obfuscated, as any unattended install must. Every
  local user of the build PC can read the ISO. The forced change at first sign-in retires them.
- The VM test keeps only a copy of the answer file with the passwords removed.

### A recovery certificate

Optional. With `-AccountsRecoveryCert <file.cer>` next to `-EncryptAccountsTo`, the build encrypts
the passwords to a second certificate too. Either private key opens the file, on its own. Keep the
second one away from the build PC: it is for the day that PC is lost or reinstalled.

**Once, make it** on another computer, with OpenSSL (it is in WSL and in most Linux systems). It
asks for a passphrase, which protects the private key:

```
openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -subj "/CN=W11Kit accounts recovery" \
    -addext "keyUsage=critical,keyEncipherment,dataEncipherment" \
    -addext "extendedKeyUsage=1.3.6.1.4.1.311.80.1" \
    -keyout recovery-key.pem -out accounts-recovery.cer
```

- `accounts-recovery.cer` is public. Copy it to `C:\W11Kit\work\` on the build PC.
- `recovery-key.pem` is the private key. Store it where you keep your other keys, never on the build
  PC, with its passphrase somewhere else.

**Build** with both: `-EncryptAccountsTo C:\W11Kit\work\accounts-recipient.cer
-AccountsRecoveryCert C:\W11Kit\work\accounts-recovery.cer`. Preflight checks that the second one is a
Document Encryption certificate, not the first one again, and that the file holds no private key.

**Read a passwords file with it**, on any computer with OpenSSL. Try it once, right after the first
build that uses it:

```
openssl cms -decrypt -inform PEM -in accounts.txt.cms -recip accounts-recovery.cer -inkey recovery-key.pem
```

Only files written after the certificate was added can be opened with it.

### Direct builds and test cycles

A build asks nothing when you call `scripts\Build-Iso.ps1` directly: the questions belong to
`Run-Build.cmd`. Running a whole test cycle on a runner: [CI](CI.md).

## Versions, breaking changes and releases

The kit's version is `MAJOR.MINOR.PATCH` in `docs/CHANGELOG.md`, and a release is a tag `v<version>`
on a commit that passed the tests. While the version is `0.x`, a **minor** bump may break an
adopter's files and a **patch** bump may not.

**Breaking** means that someone who runs `git pull` has to change something they own, or that
an ISO built before can't restore into the kit after. That is any of:

- a field renamed, removed or re-typed in `config/settings.defaults.json` (an adopter's
  `settings.local.json` is then refused as "unknown field") or in the profile schema;
- a path that moved in the payload folder (`C:\ProgramData\W11Kit`) or in the work folder;
- a change of the build inputs' layout in the ISO;
- a launcher or `Build-Iso.ps1` parameter renamed or removed.

For a breaking change, in the same commit:

1. Raise `schemaVersion` in the file whose shape changed (settings or profile), and make the
   error for the old shape name the new field ("`x` is now `y`").
2. Add the change to `docs/CHANGELOG.md` under a **Breaking** heading, with the one edit the adopter
   makes.
3. Keep reading the old work-folder or build-input layout for one release where that is
   possible (`scripts/Move-KitWork.ps1` is the pattern), and say so.

A monthly move of the pins, a new check, a new default-off option and a doc change are not
breaking.

**Cutting a release:**

1. The gate passes (`dev/Test-KitSyntax.sh`) and the Hyper-V test ends in `RESULT: PASS` for
   `legion-t5` and `generic` on the commit ([TESTING.md](TESTING.md)). Keep the build manifest
   of at least one of these tests: the release's evidence is made from it
   ([step 6 below](#publishing-a-release)).
2. `docs/CHANGELOG.md` gets a section `## <version>` with the date, what changed for the user, the
   Windows build and update numbers the pins give, and the breaking changes first.
   Each fix names its regression test, or says why there is none (CONTRIBUTING, *The test policy*).
3. Update the *Status* table in [TESTING.md](TESTING.md#status) if what is proven changed.
4. Publish it ([below](#publishing-a-release)): the export goes to GitHub as a pull request, the
   signed tag `v<version>` is made on the merged commit, and the release notes come from the
   CHANGELOG section. The notes name the commit, so a download can be compared with it.

## The website

The website, <https://jim-wyatt.github.io/w11kit/>, is the repository's own Markdown shown as
pages. Nothing is copied: `README.md`, `docs/`, the four community files in `.github/` and each
profile's `README.md` are the pages, so a fact still has one home. GitHub's Jekyll turns them
into HTML with three of its supported plugins: no front matter is needed, a page's title is its
first heading, and a link to another `.md` file becomes a link to that page.

| File | What it is |
|---|---|
| `_config.yml` | The Jekyll configuration: the address, the plugins, what is left out of the site (`scripts`, `payload`, `config`, `dev`, `work`, the launchers). It must be at the top, because the source folder is the top: only then do the links between the Markdown files resolve as they do on GitHub |
| `site/index.md` | The front page. Every claim on it links to the page that backs it |
| `site/_data/nav.yml` | The menu: sections, and for each entry a label and the path of a Markdown file |
| `site/_layouts/`, `site/_includes/` | The page frame: header, menu, footer |
| `site/assets/site.css`, `site/assets/favicon.svg` | The one style sheet and the icon. No fonts, no scripts, nothing from another server |
| `site/404.md`, `site/robots.txt` | The *Page not found* page; the pointer to the sitemap |
| `.github/workflows/pages.yml` | Builds and publishes the site on every push to `main` |

Things to know when you change a page or add one:

- **A new Markdown file under `docs/` is a page by itself.** Add it to `site/_data/nav.yml` to
  put it in the menu.
- **A link to a file that is not a page** (a script, a file in `config/`, `LICENSE`) goes to
  that file on GitHub. `site/_includes/content.html` rewrites it, for the folders it lists: a
  link into a folder it doesn't list would be dead on the site.
- **The pages from `.github/` are published under `/project/`.** The Pages upload leaves out
  every folder whose name starts with a dot.
- **Images from other servers are not shown.** The README's badges become plain links on the
  site, so a reader's browser contacts no one else.
- **The front page states no score and no number of its own.** It links to the page that has
  the number and its reason. When the roadmap or the status changes, check `site/index.md`: it
  summarizes both.
- **The kit's messages link to the website**, to the section they mean:
  `https://jim-wyatt.github.io/w11kit/docs/GUIDE.html#step-12-install`. A page's address is its
  Markdown file with `.html` (`.github/X.md` is `project/X.html`), and the anchor is the
  heading's. The syntax gate checks every such link against the Markdown file, so renaming a
  heading that a message points to fails the gate. Comments in the code keep file paths. The
  same pages are in the kit folder under `docs\`, for reading offline.
- **Folders in `exclude` have no trailing slash.** With one, Jekyll still walks into the
  folder, and a `README.md` in it would be published.
- `robots.txt` is published for completeness. Search engines read only the one at the top of
  a host, and this site lives under `/w11kit/`; the sitemap is what they find.

**Preview it** before you push, with the image the workflow builds with (Docker, in WSL or
Linux; the first run downloads about 1 GB):

```bash
mkdir -p work/site
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD":/src:ro -v "$PWD/work/site":/out \
    -e GITHUB_WORKSPACE=/src -e INPUT_SOURCE=. -e INPUT_DESTINATION=../out/w11kit \
    -e GITHUB_REPOSITORY=jim-wyatt/w11kit \
    ghcr.io/actions/jekyll-build-pages:v1.0.13
python3 -m http.server --directory work/site 8000
```

Then open <http://localhost:8000/w11kit/>. Look at a page in light and in dark mode, and at
phone width.

**How it deploys.** `pages.yml` runs on every push to `main` of the public repository (and by
hand: `gh workflow run pages.yml`). Its `build` job can only read; it builds the site, then
fails if the result holds anything but pages and the site's assets, if a page loads something
from another server, or if a link still points at a `.md` file. Its `deploy` job has the only
write rights (`pages` and `id-token`) and publishes what `build` uploaded. The public `main`
gets release commits only, so the site changes with a release.

**Once, on GitHub:** *Settings → Pages → Build and deployment → Source: GitHub Actions*. Then
*Settings → Environments → github-pages → Deployment branches and tags*: only `main`.

## The public export

The public repository is a filtered snapshot of the working repository, with a fresh history.
`dev/Export-Public.sh` makes it:

```
bash dev/Export-Public.sh <target-dir> [options]
bash dev/Export-Public.sh --check-only [options]
```

| Option | Meaning |
|---|---|
| `<target-dir>` | Where the public tree goes: a new or empty folder outside this repository |
| `--ref <git ref>` | The commit to export. Default: `HEAD` |
| `--allow-dirty` | Run although the worktree has uncommitted changes. They are not exported |
| `--check-only` | Export into a temporary folder, run the checks, delete the folder |
| `--final` | For the real publication: a placeholder that is still there is an error, and it refuses to run without gitleaks |
| `--author-email <address>` | The e-mail address for the commit commands it prints |
| `--remote-url <url>` | The public repository's address for the commands it prints |

It writes the tree of one commit (`git archive`) into the target folder, without the paths the
export's exclude list names. It works from the commit, so commit first; with uncommitted changes
it refuses, unless you pass `--allow-dirty`. It uses no network, makes no commit and pushes
nothing. Exit code 0 means every check passed, 1 means violations, 2 means it refused to run.

Then it runs eight checks, `[a]` to `[h]`, and prints one line per violation:

| | The exported tree must have |
|---|---|
| a | Nothing the exclude list names, and no hidden file or folder at the top other than `.github`, `.gitattributes` and `.gitignore` |
| b | No text and no file name that matches the maintainer's deny-list (names, addresses, host names, old project names). A hit prints the file, the line number and the pattern, never the line |
| c | No placeholder other than the three the script lists (`--help` shows them). With `--final`, none at all |
| d | Only relative Markdown links and anchors that resolve (`dev/Test-DocLinks.py`) |
| e | No file over 1 MB, and no binary, executable, archive or symbolic link |
| f | A passing syntax gate of its own (`dev/Test-KitSyntax.sh`, run on the exported tree) |
| g | No commit hash of the working repository in its text: after the squash it would point at nothing |
| h | No secret that gitleaks finds (`gitleaks dir`, its default rules, secrets redacted). A finding prints the file, the line number and the rule, never the line |

**gitleaks** is needed for check `[h]`. With `--final` the script refuses to run without it;
without `--final` it prints a warning and skips the check. Install the pinned release (Linux or
WSL, x64), and check its hash before you unpack it:

```
v=8.30.1; f=gitleaks_${v}_linux_x64.tar.gz
curl -fLO https://github.com/gitleaks/gitleaks/releases/download/v$v/$f
echo "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb  $f" | sha256sum -c
tar -xzf $f gitleaks && sudo install -m 755 gitleaks /usr/local/bin/
```

The script prints a note when the installed version is not `GITLEAKS_PIN` (in the script). To
move the pin: take the new release's hash from its `gitleaks_<version>_checksums.txt`, change
`v` and the hash above and `GITLEAKS_PIN`, and run `--check-only` with the new release.
`dev/gitleaks.toml` is its configuration: gitleaks' default rules, plus one allowed finding, the
generic Windows 11 Pro installation key in `scripts/Build-Iso.ps1` (Microsoft publishes it; it
activates nothing). Allow a false positive there, as narrowly: one rule, one file, the exact
value, with the reason. A `gitleaks:allow` comment and a `.gitleaksignore` file in the tree
count for nothing.

It ends with `EXPORT OK: ...` or `EXPORT FAIL: <n> violation(s) ...`. After a failed run the tree
is left in the target folder to look at: don't publish it, and delete it before the next run.

When it passes, it prints the commands that publish the release, and does not run them. An
interim version on the branch `next` is published by `dev/Publish-Next.sh`, which runs the export
itself ([below](#publishing-an-interim-version)).

### The image-input hash

A test of one commit proves another when the two build the same image. The *image-input hash* of a
commit is the SHA-256 of these lines, one per path, sorted by path: `<git object id> <path>` for
`config`, `payload`, `profiles`, `scripts`, `launchers` (a commit before 0.2.0 has none) and each
top-level `*.cmd` file. A change to the docs,
`dev/`, the CI files or the README does not change it; a change to anything the image is built
from does. The build manifest names the built commit (`kitRevision`), and the hash is computed
from that commit, never typed in. `python3 dev/Get-ReleaseEvidence.py --image-hash <commit>` prints
it; `dev/Publish-Next.sh` and the release evidence use that one function.

The tree ids are the same in the working repository and in the public tag, so anyone can
recompute the hash from the tag with plain git (`<tag>` is the release tag):

```bash
for p in config payload profiles scripts $(git ls-tree --name-only <tag> | grep -e '^launchers$' -e '[.]cmd$'); do echo "$(git rev-parse <tag>:$p) $p"; done | LC_ALL=C sort -k2,2 | sha256sum
```

### Publishing a release

Before the export, bring `docs/ROADMAP.md` up to date from the issue milestones: move what this release
finished out of it, and say where the next items stand. It is the public view of the plan, so
it says only what is decided, never a date. Then check the website's front page
(`site/index.md`): its status sheet and its plans table summarize the README's status and the
roadmap ([The website](#the-website)).

Each release is one commit on top of the public `main`, under the neutral name
`W11Kit contributors`, signed with the release key, landed through a pull request
([DECISIONS](DECISIONS.md#one-public-commit-per-release-through-a-pull-request)). The version
comes from `TAG` in `dev/Export-Public.sh`: raise it with the CHANGELOG section.

1. Export the released commit: `bash dev/Export-Public.sh <empty folder> --final
   --author-email <address>`. It must end in `EXPORT OK`.
2. Run the commands it prints. They clone the public repository, make a branch
   `release/<version>` from its `main`, replace every file with the export, commit once with
   the release key (`git commit -S`, `gpg.format=ssh`; it asks for the key's passphrase), check
   the signature with `verify-commit`, and show the diff. Read the diff: it is the whole release. For each outside contributor in the
   release, add a `Co-authored-by: Name <address>` line to that commit's message (the address
   they commit with, often their GitHub `noreply` address).
3. Push the branch and open the pull request on GitHub. Its text is the CHANGELOG section, and it
   closes the open *update pins* issue if there is one. Wait for the lint and CodeQL checks
   (Scorecard runs after the merge).
   Steps 4 to 7 are one script, run in that clone: `bash <kit>/dev/Land-Release.sh <version>
   --evidence <file>` (one `--evidence` per evidence file, at least one). It checks the commit,
   refuses a commit that does not verify against `config/release-signers`, lands it, signs and
   verifies the tag, pushes it, creates the draft release, waits until you
   have published it and starts Scorecard. It asks before each step that can't be undone. Run it
   again after a stop: steps already done are checked and skipped.
4. Land it as a **fast-forward**: `git push origin release/<version>:main`, with the `main`
   ruleset's bypass (the maintainer's, mode *always*). Don't use a merge button: squash or merge
   writes a new commit under the account of whoever presses it, so the reviewed commit and its
   neutral name would not be what lands. GitHub marks the pull request merged when its commit
   reaches `main`. Check that `origin/main` is the reviewed commit (the printed command), then
   close the outside contributors' pull requests with a link to the release
   ([CONTRIBUTING](../../.github/CONTRIBUTING.md#how-an-accepted-pull-request-reaches-a-release)).
5. On that commit: make the signed tag with the release key, check it with `verify-tag`,
   and push the tag. GitHub shows the tag and the release commit as **Verified** (the release
   key is a signing key of the maintainer's account, and the committer and tagger address, the
   export's `--author-email`, is one of that account's verified addresses; its `noreply`
   address counts); anything else, stop and find out
   why before the release. Only the
   maintainer can push tags: the `release tags` ruleset stops anyone else from creating a `v*`
   tag, and anyone from moving or deleting one.
6. Create the GitHub release as a **draft** from the tag, with the CHANGELOG section as its notes:
   `python3 dev/Get-ReleaseNotes.py <version>` prints it with full addresses, because the changelog's
   relative links lead nowhere on a release page.
   Attach the test evidence. Each passed CI run already wrote `evidence-<profile>.md` in its
   results folder (with the image-input hash and no version: the version isn't known then), and
   `Land-Release.sh --evidence` takes that file as it is. To put the version in the title, run
   `python3 dev/Get-ReleaseEvidence.py <results folder of the passed
   test> --release <version>`, which writes `evidence-<profile>.md` (the result, the Windows build, the
   update files, the baselines with their SHA-256, the image checks and the VM test summary). It
   needs the test's build manifest (next to the tested ISO, or given with `--manifest`), so a
   release carries one file for each passed test whose manifest was kept, not one for every
   profile it was tested on. It copies only fields on an allow-list, and refuses a test that did
   not pass, a test of a commit whose [image-input hash](#the-image-input-hash) differs from the
   released commit's (or a build that names no commit), and any output with an account name, the
   computer name, a path, the commit or a line of the export's deny-list in it. The evidence
   file prints the image-input hash, so a test of an earlier commit stays valid across a
   docs-only change. **Every release
   carries at least one file**: Scorecard's *Signed-Releases* check skips a release that has
   none. Check the draft, then publish it. Releases are immutable: a published release can't be
   edited.
7. Run Scorecard again (`gh workflow run scorecard.yml`), so its *Signed-Releases* check sees the
   published release now, not at its next weekly run.

### Publishing an interim version

Between releases, each batch merged into the working repository's `main` is published on the
public branch `next`: one commit, no tag, no signature, never a release
([DECISIONS](DECISIONS.md#interim-versions-on-the-public-branch-next)). One script does it, in
the working repository, on the merged commit:

```
bash dev/Publish-Next.sh "<summary>" --author-email <address> [--ref <commit>] [--remote-url <url>] [--results <folder>]
```

| Option | Meaning |
|---|---|
| `<summary>` | One line for the commit subject `W11Kit next: <summary>`: 3 to 60 characters, letters, digits, spaces and `, . : ; ( ) / + _ -`. It is refused if it matches the export's deny-list or names a commit |
| `--author-email <address>` | The address release commits use (the export's `--author-email`) |
| `--ref <commit>` | The commit to export. Default: `HEAD` |
| `--remote-url <url>` | The public repository. Default: its GitHub address |
| `--results <folder>` | The CI results folder, one subfolder per run. Default: `/mnt/c/W11Kit/work/ci` |

It does these steps, and stops at the first that fails:

0. Finds the VM test of the commit in the results folder: each run's `RESULT` names its commit
   and ends in `RESULT: PASS`, and its `W11Kit-Validation.json` names the profile. A passed run of
   an earlier commit counts only when its [image-input hash](#the-image-input-hash) is the
   commit's. The commit message says what it
   found, in one line: `VM test: passed for this version (profiles: ...)`, `passed for an
   earlier version with the same image inputs`, or `no passed run`. It is read from the runs'
   own records, never typed in.

1. Runs the export with `--final` into a temporary folder: the same eight checks as a release.
   Anything but `EXPORT OK` stops it, and prints the violations.
2. Clones the public repository afresh into a temporary folder.
3. Makes one commit with the exported tree, under `W11Kit contributors`, in UTC, unsigned. Its
   parent is `next`. If a release has landed on `main` since, the release commit is its second
   parent. If there is no `next` yet, its parent is `main`. `docs/UPDATE-CHECKS.md`, the page
   the [weekly check](#monthly-move-the-pins) writes, exists only on `next`: it is carried over as it
   is there. It shows the commit, the files
   changed since the previous `next`, and the size of the change since the release.
4. Asks, then pushes the commit to `next`, always as a fast-forward, and checks that `next` is
   that commit.

Run it again after a stop: when `next` already holds this export, it says so and does nothing.
It never changes `main` and makes no tag. A release is still made from the working repository
([above](#publishing-a-release)), never from `next`. On GitHub, only the maintainer has write
access, and of the workflows only `stale-pins` asks for it (its `record` job). The `next` ruleset
lets both add commits, and stops everyone but the maintainer from force-pushing or deleting the
branch. The lint workflow runs on every push of the maintainer's; GitHub starts no workflow for a
commit made by a workflow.

### The release keys

Two SSH keys sign releases, both in `config/release-signers`, both registered as signing keys on
the maintainer's GitHub account, each with its own passphrase:

- `w11kit-release` signs every release.
- `w11kit-release-backup` is kept off the PC, in an encrypted copy, and signs only if the first
  is lost.

**If the main key is lost:** sign the next release with the backup key
(`-c user.signingkey=<path of the backup key>` in step 5). Every kit already trusts it, so updates
keep working. In that same release, make a new backup key, list it in `config/release-signers`
instead of the lost key, register it on GitHub, and say so in the CHANGELOG. Kits that update to
that release trust the new list from then on.

**If both keys are lost** (or the main key is lost before any release trusts a backup): make a
new pair, list both in `config/release-signers` instead of the old keys, register them on GitHub
and remove the old ones, and sign the next release with the new main key. Kits that trust only
the old keys refuse that update: the CHANGELOG and SECURITY.md (*Verifying a release*) say how to
update by hand once, and SECURITY.md keeps the retired key's line, so older tags can still be
checked. Make each passphrase in a password manager, and prove it from there
(`ssh-keygen -y -f <key>`) before the key signs anything.

**If a key is stolen:** follow [SECURITY.md](../../.github/SECURITY.md#if-the-release-key-is-lost-or-stolen):
a security advisory with the new key's fingerprint, a release signed with a new key, and the
stolen key taken out of `config/release-signers` and off the GitHub account. Kits that never
update keep trusting it: the advisory says to clone afresh.

What this means for anyone who writes docs or comments:

- A public page must not link to, or mention, a file the export leaves out. The syntax gate
  already fails on such a link.
- Write no names, host names, dates of internal decisions, commit hashes or run numbers into
  docs, code comments or messages. The technical reason stays; the diary goes.
