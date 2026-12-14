#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
# Lands a reviewed release and signs its tag: steps 4 to 7 of "Publishing a release"
# (docs/dev/MAINTAINING.md). Runs in WSL or Linux, in the clone of the public repository where
# the release commit was made (the commands dev/Export-Public.sh prints), on branch
# release/<version>. It asks before each step that can't be undone, and stops at the first
# check that fails.
#
#   dev/Land-Release.sh <version> [options]
#
#   <version>             e.g. 0.1.1-beta (the tag is v<version>)
#   -C <dir>              the release clone (default: the current folder)
#   --key <file>          the private release key (default: ~/.ssh/w11kit-release; the backup
#                         key only if the release key is lost: SECURITY.md)
#   --evidence <file>     a test evidence file to attach to the draft release (repeat it;
#                         at least one: a release with no file attached is not seen by
#                         Scorecard's Signed-Releases check)
#
# The steps:
#   1  checks: branch release/<version>, a clean tree, the commit 'W11Kit <version>' by
#      'W11Kit contributors', directly on top of the public main (a fast-forward), and signed by
#      a key in the release's own config/release-signers (verify-commit): an unsigned or
#      wrongly signed commit is refused, before anything is pushed
#   2  lands it: git push origin release/<version>:main, then checks origin/main is that commit
#   3  the signed tag v<version> (asks for the key's passphrase; tagger = the release commit's
#      committer), checked with verify-tag against the release's own config/release-signers,
#      and that it names v<version> and points at the release commit
#   4  pushes the tag (a v* tag can't be moved or deleted afterwards)
#   5  with gh: a DRAFT GitHub release from the tag, the CHANGELOG section as its notes, the
#      evidence files attached, marked a pre-release when the version has a suffix (-beta).
#      Publishing it stays a step by hand, after reading it
#   6  with gh, once the release is published: runs the Scorecard workflow
#      (gh workflow run scorecard.yml), so its Signed-Releases check sees the new release
# Run it again after a stop: steps already done are checked and skipped.
set -euo pipefail

die() { echo "STOP: $*" >&2; exit 1; }
ask() { local a; read -r -p "$1 [y/N] " a; [[ $a == y || $a == Y ]] || die "not confirmed: nothing more was done"; }

VERSION=''; DIR=.; KEY="$HOME/.ssh/w11kit-release"; EVIDENCE=()
while (( $# )); do
    case $1 in
        -C) DIR=${2:?-C needs a folder}; shift 2 ;;
        --key) KEY=${2:?--key needs a file}; shift 2 ;;
        --evidence) EVIDENCE+=("${2:?--evidence needs a file}"); shift 2 ;;
        -h|--help) sed -n '4,35p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option $1" ;;
        *) [[ -z $VERSION ]] || die "one version only"; VERSION=$1; shift ;;
    esac
done
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "give the version, e.g. 0.1.1-beta"
TAG="v$VERSION"; BRANCH="release/$VERSION"
for f in "${EVIDENCE[@]}"; do [[ -f $f ]] || die "no evidence file $f"; done
cd "$DIR"

echo "== 1. Checks"
[[ $(git rev-parse --abbrev-ref HEAD) == "$BRANCH" ]] || die "not on branch $BRANCH in $(pwd)"
[[ -z $(git status --porcelain) ]] || die "the tree has changes: the release is the commit, nothing else"
git fetch -q origin
HEAD_SHA=$(git rev-parse HEAD)
[[ $(git log -1 --format=%s) == "W11Kit $VERSION" ]] || die "the commit's subject is not 'W11Kit $VERSION'"
NAME=$(git log -1 --format=%cn); EMAIL=$(git log -1 --format=%ce)
[[ $NAME == 'W11Kit contributors' && $(git log -1 --format=%an) == 'W11Kit contributors' ]] \
    || die "author and committer must be 'W11Kit contributors'"
MAIN=$(git rev-parse origin/main)
if [[ $MAIN == "$HEAD_SHA" ]]; then
    echo "   main is already the release commit: step 2 is done"
else
    [[ $(git rev-parse HEAD^) == "$MAIN" ]] || die "the release commit is not directly on top of origin/main: export and commit again"
fi
[[ -f config/release-signers ]] || die "no config/release-signers in the release"
git -c gpg.ssh.allowedSignersFile=config/release-signers verify-commit "$HEAD_SHA" \
    || die "the release commit is not signed by a key in config/release-signers: make it again with the signed commit command bash dev/Export-Public.sh prints (git commit -S), then run this again"
echo "   release commit $(git log -1 --format='%h %s') by $NAME"
if command -v gh >/dev/null; then
    gh pr checks "$BRANCH" 2>/dev/null | sed 's/^/   check: /' || echo "   (gh: no pull request checks found for $BRANCH)"
fi

echo "== 2. Land on main (fast-forward)"
if [[ $MAIN != "$HEAD_SHA" ]]; then
    ask "Push $BRANCH to main as a fast-forward?"
    git push origin "$BRANCH:main"
    git fetch -q origin
fi
[[ $(git rev-parse origin/main) == "$HEAD_SHA" ]] || die "origin/main is not the release commit"
echo "   main is the reviewed commit"

echo "== 3. The signed tag $TAG"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    echo "   $TAG exists here: checking it"
else
    [[ -f $KEY ]] || die "no release key at $KEY"
    echo "   signing with $KEY (it asks for the key's passphrase)"
    TZ=UTC GIT_COMMITTER_NAME="$NAME" GIT_COMMITTER_EMAIL="$EMAIL" \
        git -c gpg.format=ssh -c user.signingkey="$KEY" tag -s "$TAG" -m "W11Kit $VERSION"
fi
git -c gpg.ssh.allowedSignersFile=config/release-signers verify-tag "$TAG" \
    || die "$TAG does not verify against config/release-signers: delete it (git tag -d $TAG) and find out why"
[[ $(git rev-parse "$TAG^{commit}") == "$HEAD_SHA" ]] || die "$TAG does not point at the release commit"
[[ $(git cat-file tag "$TAG" | sed -n 's/^tag //p') == "$TAG" ]] || die "the signed tag object does not name $TAG"

echo "== 4. Push the tag"
REMOTE_TAG=$(git ls-remote origin "refs/tags/$TAG" | cut -f1)
if [[ -n $REMOTE_TAG ]]; then
    [[ $REMOTE_TAG == $(git rev-parse "$TAG") ]] || die "origin already has a different $TAG"
    echo "   origin already has $TAG"
else
    ask "Push $TAG? A v* tag can't be moved or deleted afterwards."
    git push origin "refs/tags/$TAG"
fi

echo "== 5. Draft GitHub release"
if ! command -v gh >/dev/null; then
    echo "   no gh: create the draft by hand, publish it, then run the Scorecard workflow (MAINTAINING, steps 6 and 7)"; exit 0
fi
if gh release view "$TAG" >/dev/null 2>&1; then
    echo "   a release for $TAG exists: $(gh release view "$TAG" --json url,isDraft -q '"\(.url) (draft: \(.isDraft))"')"
else
    NOTES=$(mktemp); trap 'rm -f "$NOTES"' EXIT
    awk -v v="## $VERSION" 'index($0, v) == 1 { on = 1; next } on && /^## / { exit } on' docs/CHANGELOG.md > "$NOTES"
    [[ -s $NOTES ]] || die "no section '## $VERSION' in docs/CHANGELOG.md"
    (( ${#EVIDENCE[@]} )) || die "give at least one --evidence file: a release with no file attached is not seen by Scorecard's Signed-Releases check"
    ask "Create a DRAFT release for $TAG with the CHANGELOG notes and ${#EVIDENCE[@]} evidence file(s)?"
    PRE=(); [[ $VERSION == *-* ]] && PRE=(--prerelease)   # 0.1.1-beta: a pre-release, as GitHub marks it
    gh release create "$TAG" --draft "${PRE[@]}" --verify-tag --title "W11Kit $VERSION" --notes-file "$NOTES" "${EVIDENCE[@]}"
fi

echo "== 6. Publish, then re-run Scorecard"
if [[ $(gh release view "$TAG" --json isDraft -q .isDraft) == true ]]; then
    echo "   Read the draft on GitHub, then publish it there (releases are immutable once published)."
    ask "Have you published it?"
fi
[[ $(gh release view "$TAG" --json isDraft -q .isDraft) == false ]] \
    || die "$TAG is still a draft: publish it on GitHub, then run this script again"
ask "Run the Scorecard workflow (gh workflow run scorecard.yml), so its Signed-Releases check sees $TAG?"
gh workflow run scorecard.yml
echo "   Scorecard started: its result shows on the repository's Security tab and on the README's badge."
