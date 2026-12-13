# Governance

W11Kit has **one maintainer**, the owner of its GitHub repository, who decides what goes in,
reviews every change, makes the releases and holds the release key. This page says what that
means for you, and what keeps the kit trustworthy without a second reviewer.

## How decisions are made

- The maintainer decides, in the open where it matters: a change of a lasting decision is written
  into [docs/dev/DECISIONS.md](../docs/dev/DECISIONS.md) with its reason and its cost.
- Proposals and disagreements go in an issue. A good argument with evidence changes a decision;
  a vote doesn't.
- What the kit will not accept is written down in
  [CONTRIBUTING.md](CONTRIBUTING.md#what-will-not-be-accepted), so a "no" is not a surprise.

## What stands in for a second reviewer

A single maintainer reviews their own work, so the checks are automatic and their results are
published: anyone can read them, and repeat them on their own PC.

- **Every change** passes the syntax gate and the unit tests. Each release's pull request runs
  them again in the public lint checks, with CodeQL on the Python and workflow files; the
  OpenSSF Scorecard rates the repository after the merge.
- **Every change to what the image contains** is proven by a build and the hands-off Hyper-V VM
  test before it is released, graded against a fixed list of expected results
  ([TESTING](../docs/dev/TESTING.md)). From 0.1.1-beta each release carries that evidence as an
  asset, for at least one tested profile. The test runs on the maintainer's PC: the evidence is
  what it printed, not a third party's word.
- **Every release** is one pull request with the whole diff and a signed tag that GitHub shows
  as *Verified* ([SECURITY.md](SECURITY.md#verifying-a-release)). From 0.1.1-beta the release is
  also immutable: once published, it can't be edited. The kit's updater installs only a release
  signed by a key it already trusts, and never an older one.
- **Between releases**, each batch of changes is published on the branch `next`, after the same
  export checks as a release, so anyone can review it before it is released
  ([CONTRIBUTING](CONTRIBUTING.md#the-branch-next)).
- The security settings and every override are documented with their reason
  ([SECURITY-BASELINE](../docs/reference/SECURITY-BASELINE.md)), so anyone can check them.

Two OpenSSF Scorecard checks can't pass with one maintainer, and are expected to stay low.
*Code-Review* wants a second person to approve each change, and there is none. *Contributors*
looks for recent commits by people from several organizations, and the public history has one
commit per release, and one per batch on `next`, all under the neutral name
`W11Kit contributors`. The automatic checks, the VM test evidence and the signed release above
stand in for them.

## The OpenSSF Best Practices target

The target is the **silver** level of the OpenSSF Best Practices badge. It asks for what one
maintainer can do and show: a stated test policy, coding standards that tools enforce, a
documented response to vulnerability reports, and documented governance and roadmap. The
project works toward it in the open ([ROADMAP](../docs/ROADMAP.md)).

**Gold is not a target** while there is one maintainer. It asks for a bus factor of at least 2,
a significant share of contributors who are not associated with the maintainer, and two people
to review each change. One person cannot meet those, and the project will not claim them. The
same limit is why the Scorecard checks named above stay low. Gold becomes possible only if
other people take on that work.

## If the maintainer is gone

The project depends on one person. If the maintainer stops (no release and no answer for three
months):

- **PCs already installed are not affected.** They get their updates from Windows Update and
  don't need the project.
- **The kit still works**, but its update list ages. The build says so, and
  [MAINTAINING](../docs/dev/MAINTAINING.md) shows how to refresh the list yourself.
- **No one else can sign a release.** A fork must use its own key, and its users must check that
  key themselves: the kit's updater will (correctly) refuse it.
- The licence (MIT) allows anyone to fork and carry on.

## Conduct

The [Code of Conduct](CODE_OF_CONDUCT.md) applies everywhere the project works. Reports go
privately to the maintainer (the *Security* tab → *Report a vulnerability*; say that it is about
conduct). There is no second person yet to take a report about the maintainer: for that, use
GitHub's own *Report content* or *Report abuse*, which goes to GitHub.

## Changing this page

This page changes like any decision: in a release, with the reason in its CHANGELOG entry.
