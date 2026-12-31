---
layout: home
title: A clean, hardened Windows 11 Pro install for your own PC
permalink: /
---

<section class="hero" markdown="1">
<div class="wrap hero-grid" markdown="1">
<div markdown="1">

W11Kit · open source · beta
{: .eyebrow}

# Rebuild Windows 11 Pro on your own PC, hardened.

W11Kit builds a custom install ISO from Microsoft's official Windows, with your PC's own
drivers, Microsoft's security baselines and this month's updates already inside. It tests that
ISO in a virtual machine before you install it, and it gives you a one-click check for the
finished PC.
{: .lead}

<div class="actions" markdown="1">

[Start with the guide](../docs/GUIDE.md)
[Is this for you?](../README.md#is-this-for-you)
[Source on GitHub](https://github.com/jim-wyatt/w11kit)

</div>
</div>
<div class="sheet" markdown="1">

Status: beta
{: .eyebrow}

- {: .proven} **Proven** The image builds and passes the build's own read-back check.
- {: .proven} **Proven** The hands-off Hyper-V VM test passes for two hardware profiles.
- {: .proven} **Proven** An install on one real PC model, the reference PC.
- {: .open} **Not yet** An install on any other PC model.
- {: .open} **Not yet** Turning BitLocker on with the kit's script on a real PC.

One maintainer, in spare time. No support promise. The full table:
[Status](../README.md#status-beta) and [what is proven](../docs/dev/TESTING.md#status).

</div>
</div>
</section>

<section markdown="1">
<div class="wrap" markdown="1">

What it does today
{: .eyebrow}

## One install file, made from your PC, checked before and after

You run the kit on the PC you want to reinstall, while it still runs its current Windows.
Each point below links to the page that describes it.
{: .intro}

- ### Your PC's own drivers

  Copied from the Windows the PC runs today, and chosen by the PC's hardware profile.
  Never firmware updates. [Drivers](../docs/reference/DRIVERS.md)

- ### Microsoft's security baselines

  The Windows 11 and Edge baselines, applied with a short list of documented exceptions,
  plus selected DISA STIG settings. The image is not STIG-compliant.
  [Security baseline](../docs/reference/SECURITY-BASELINE.md)

- ### This month's updates, built in

  Windows 11 Pro with the month's updates already in the image. The build tells you when
  its update list is getting old. [Base image](../docs/reference/CONFIGURATION.md#base-image)

- ### Tested hands-off in a virtual machine

  A full install in a Hyper-V VM with Secure Boot and a virtual TPM, with nobody at the
  keyboard. It ends in `RESULT: PASS` or `RESULT: FAIL`.
  [The Hyper-V VM test](../docs/dev/TESTING.md#the-hyper-v-vm-test)

- ### Installed from a USB stick

  You start the PC from the stick and the install runs unattended. At the first sign-in the
  PC configures itself. [Install](../docs/GUIDE.md#step-12-install)

- ### Checked with one click

  *Validate PC*, a shortcut on the desktop, checks about 150 rows covering several hundred
  settings. [Check the PC](../docs/GUIDE.md#step-14-check-the-pc)
{: .grid}

Also in the image: two local accounts and no Microsoft account, privacy settings, fewer
preinstalled apps, BitLocker ready to turn on. The whole list:
[What you get](../README.md#what-you-get).

</div>
</section>

<section class="caution-band" markdown="1">
<div class="wrap" markdown="1">

Read this first
{: .eyebrow}

## It erases a disk, and it changes how Windows behaves

- **Installing deletes everything on the disk you choose.** Back up first and check the
  backup. There is no undo.
- **Some programs, devices and habits stop working until you change a setting.** The list,
  with the reason for each: [What is different on this PC](../docs/AFTER-INSTALL.md#what-is-different-on-this-pc).
- **You need your own Windows 11 Pro licence.** The kit contains no Windows and no Microsoft
  files, and does nothing to activation.
- **It is not a compliance product.** A hardened configuration lowers risk. It does not make a
  PC secure, and nobody has certified or audited the image.
- **No warranty.** Beta software from one maintainer, at your own risk.

The complete notice is at the top of the [overview](../README.md). Read it before you build.

</div>
</section>

<section markdown="1">
<div class="wrap" markdown="1">

Who it is for
{: .eyebrow}

## A first-time power user, and a careful skeptic

<div class="pair" markdown="1">
<div class="card" markdown="1">

Today
{: .label .today}

### You are comfortable in Windows Settings and can follow exact steps

You don't need to write code, and you don't need to have built install media before.
The guide explains every step and every term.

- Your PC runs Windows 11 **Pro** today, and you have your own licence. Windows 10 Pro 22H2 can build
  too, but was tried only once, in a virtual machine: [building on Windows 10](../docs/GUIDE.md#building-on-windows-10).
- You want local accounts and a locked-down PC.
- You have a spare evening and a backup drive.

[Is this for you?](../README.md#is-this-for-you) · [What it costs](../README.md#what-it-costs)

</div>
<div class="card" markdown="1">

Planned
{: .label .planned}

### You stayed on Windows 10 and want evidence you can check

Telemetry, Recall, Copilot, ads, a forced Microsoft account: the aim is to answer each one
with evidence, not with a claim. That is the direction, not today's state.

- Building from Windows 10 22H2 works in a virtual machine: the ISO passed the VM test. No real Windows 10 PC has been tried yet. The best-tested build PC runs Windows 11 Pro.
- Today the settings exist and are checked. The page that answers each objection is planned.

[Where this is going](../README.md#where-this-is-going)

</div>
<div class="card" markdown="1">

Not for
{: .label}

### Some PCs and some needs are out of scope

- Windows 11 Home, or a PC managed by an employer or school.
- A PC that must share folders or printers with other computers.
- Fleets, regulated systems, or anyone who needs a certified configuration.

[What this is, and what it is not](../README.md#what-this-is-and-what-it-is-not)

</div>
</div>
</div>
</section>

<section markdown="1">
<div class="wrap" markdown="1">

How it works
{: .eyebrow}

## Seven steps, most of them waiting

About 3 to 4 hours the first time, plus your backup. The [guide](../docs/GUIDE.md) walks
through each step. How the build works inside: [build internals](../docs/dev/BUILD-INTERNALS.md).
{: .intro}

1. **Prepare.** The kit checks the PC and offers to install the build tools and Hyper-V.
   You download Windows from Microsoft, and the build checks its hash.

   [Guide, step 3](../docs/GUIDE.md#step-3-prepare-the-pc)
   {: .where}

2. **Profile.** The kit writes a small hardware profile from the Windows that is running:
   what differs between PC models.

   [Guide, step 5](../docs/GUIDE.md#step-5-your-pcs-profile)
   {: .where}

3. **Collect the drivers.** The running Windows' drivers are exported, and the ones the
   profile names are kept.

   [Guide, step 6](../docs/GUIDE.md#step-6-collect-the-drivers)
   {: .where}

4. **Build.** Updates, drivers, baselines and settings go into the image. Every download is
   checked against its pin. The build reads the finished image back before it writes the ISO.

   [Guide, step 8](../docs/GUIDE.md#step-8-build-the-iso) · [the pins](../docs/dev/DEPENDENCIES.md)
   {: .where}

5. **Test.** The ISO installs itself in a Hyper-V virtual machine and is graded:
   `RESULT: PASS` or `RESULT: FAIL`.

   [Guide, step 9](../docs/GUIDE.md#step-9-test-it-in-a-virtual-machine)
   {: .where}

6. **Install.** You copy the ISO to a USB stick, start the PC from it, and choose the disk.
   The rest runs by itself.

   [Guide, steps 10 to 13](../docs/GUIDE.md#step-10-copy-to-your-backup-drive-and-make-the-usb-stick)
   {: .where}

7. **Check.** You run *Validate PC*, then turn on BitLocker. Once a month: a backup, the
   check again, and a fresh ISO.

   [Guide, step 14](../docs/GUIDE.md#step-14-check-the-pc) · [monthly routine](../docs/MONTHLY.md)
   {: .where}
{: .steps}

</div>
</section>

<section markdown="1">
<div class="wrap" markdown="1">

Where it is going
{: .eyebrow}

## Plans, next to what exists today

Nothing here has a date. The project is maintained in spare time. The order and the detail
are in the [roadmap](../docs/ROADMAP.md).
{: .intro}

| Planned | Today |
|---|---|
| **Build from Windows 10 22H2 or Windows 11** | Windows 11 Pro is the proven build PC. On Windows 10 22H2, one build in a virtual machine passed the VM test |
| **Published compliance mappings**: each setting traced to Microsoft's baseline, the CIS benchmark, the DISA STIG and NIST SP 800-53 | Microsoft's baselines are applied and checked. Selected STIG settings are adopted, with a [rule-by-rule review](../docs/dev/reviews/STIG-REVIEW.md). No published mapping yet |
| **An evidence pack with every release**, signed, with a plain-language summary | Each release carries its VM-test evidence. The tag is signed |
| **Proof of where a fresh install connects**: a published network capture | Not done yet |
| **A check you can rerun** and compare with the published results | The VM test exists. The comparison does not |
| **Answers to the common objections** to Windows 11, each with its evidence | The settings exist. The page does not |
| **Supply-chain evidence**: build provenance, OpenSSF Scorecard and Best Practices | Signed tags and pinned, verified inputs. No build provenance yet. The scores, with the reason for each low check, are in [the overview](../README.md#where-this-is-going) |
{: .plan}

<div class="pair" markdown="1">
<div class="card" markdown="1">

Planned next
{: .label .planned}

- The last checks on real hardware: BitLocker with the kit's script, and restoring the build
  inputs from the stick.
- Windows in another display language. Today the build refuses one.
- More hardware profiles, each with a report from a real install.

[Roadmap: next](../docs/ROADMAP.md#next)

</div>
<div class="card" markdown="1">

Will not change
{: .label}

- Windows 11 **Pro** only.
- Hardware that meets Windows 11's requirements. The kit bypasses nothing.
- Your own licence.
- The same guided console.

[Roadmap: direction](../docs/ROADMAP.md#direction) · [Changelog](../docs/CHANGELOG.md)

</div>
<div class="card" markdown="1">

How it is made
{: .label}

Much of the code and documentation was written with an AI coding assistant, directed,
reviewed and tested by the maintainer. Every change to what the image contains is proven by
a build and the VM test before it is released.

[How it is made](../README.md#how-it-is-made) · [Governance](../.github/GOVERNANCE.md) ·
[Security policy](../.github/SECURITY.md)

</div>
</div>
</div>
</section>
