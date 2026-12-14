# Roadmap

What comes next, roughly in order. Nothing here has a date: the project is maintained in spare
time ([Support](../README.md#support)). Issues on the project page track each item.

## Direction

W11Kit is being generalized into a kit anyone with a supported PC can use, built to professional
standards and written for people who are not professionals. The aim is a Windows 11 that a
careful skeptic can trust, shown with evidence rather than claimed. This work starts once the
items under *Next* give it a tested baseline. What it covers, and what exists today:
[Where this is going](../README.md#where-this-is-going).

- **Windows 10 22H2 as a build PC**, as well as Windows 11, both tested.
- **Compliance mappings** to Microsoft's security baseline, the CIS benchmark, the DISA STIG and
  NIST SP 800-53 / CSF, generated from the checks the kit runs.
- **Evidence with every release**: a signed pack (VM-test results, validator report, mappings,
  manifest), a plain-language summary, a network capture of a fresh install, and a way to rerun
  the check yourself.
- **Answers to the common objections** to Windows 11, each with its evidence.
- **Supply chain**: build provenance (SLSA), and the OpenSSF Scorecard and Best Practices work.

The OpenSSF Best Practices target is **silver**. Gold is not a target while there is one
maintainer: it needs a bus factor of 2, contributors from outside the project and a second
reviewer for every change, and one person cannot supply them
([Governance](../.github/GOVERNANCE.md#the-openssf-best-practices-target)).

What stays: Windows 11 Pro only, supported hardware only, your own licence, the guided console.

## Next

- **Refuse an unsupported PC with a clear reason**, before anything is downloaded, and **one
  launcher at the top** of the kit folder instead of five.
- **Fixes that change the image:** a recovery partition large enough for future WinRE updates,
  and `winget` working on the installed PC.
- **The last checks on real hardware**, at the reference PC's next reinstall: turning BitLocker
  on with the kit's own script, and restoring the build inputs from the stick
  ([A release is proven by the VM test](dev/DECISIONS.md#a-release-is-proven-by-the-vm-test)).

- **Windows in another display language.** Today the build refuses one: the answer file names the
  account groups in English. Next: set the groups by their security IDs, and a VM test on a German
  image ([Another language](reference/CONFIGURATION.md#another-language)).
- **More hardware.** Profiles for an Intel desktop, a laptop, and a PC with Wi-Fi only, each with
  a report from a real install ([Contributing a hardware profile](../.github/CONTRIBUTING.md#contributing-a-hardware-profile)).
- **Tests for the PowerShell logic** in the public lint workflow (the Python logic has them).
- **One shared helper file** for functions several scripts carry today, and one profile schema
  instead of two.
- **A "this kit is stale" signal**, and a list of every input of a build (an SBOM-style record).
- **A check of the build PC**: Smart App Control's state, before a build starts.

Want to help? [CONTRIBUTING.md](../.github/CONTRIBUTING.md) says how; a hardware profile from your own PC
helps most.
