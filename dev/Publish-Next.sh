#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
# Publishes an interim version on the public branch next: the checked export of one commit, as
# one commit under the neutral name, never a release (no tag, no signature). Runs in WSL or
# Linux, in the working repository (docs/dev/MAINTAINING.md, "Publishing an interim version").
# It asks before the push, and stops at the first check that fails.
#
#   dev/Publish-Next.sh "<summary>" --author-email <address> [options]
#
#   <summary>             one line for the commit subject 'W11Kit next: <summary>'
#                         (letters, digits, spaces and , . : ; ( ) / + _ - only; at most 60)
#   --author-email <a>    the neutral identity's e-mail address, as for a release
#   --ref <git ref>       the commit to export (default: HEAD)
#   --remote-url <url>    the public repository (default: its GitHub address)
#   --results <folder>    the CI results folder, one subfolder per run (default:
#                         /mnt/c/W11Kit/work/ci); read for the VM-test line of the commit message
#
# The steps:
#   0  the VM test: the passed runs in the results folder for this commit, or for an earlier
#      commit when its image-input hash is the same; written into the message
#   1  the export: dev/Export-Public.sh --final into a temporary folder; it must end in EXPORT OK
#   2  a fresh clone of the public repository, into a temporary folder
#   3  the commit, on the public next. Its parent is next; if a release landed on main since,
#      main is a second parent, so next never needs a force-push. No next yet: its parent is main.
#      docs/UPDATE-CHECKS.md, the weekly update checks, is only on next: it is carried over
#   4  asks, then pushes it as a fast-forward of next, and checks that next is that commit
# Run it again after a stop: when next already holds this export, it says so and does nothing.
set -euo pipefail

AUTHOR_NAME='W11Kit contributors'
die() { echo "STOP: $*" >&2; exit 1; }
ask() { local a=''; read -r -p "$1 [y/N] " a || true; [[ $a == y || $a == Y ]] || die "not confirmed: nothing was pushed"; }

summary='' ref=HEAD author_email='' remote_url='git@github.com:jim-wyatt/w11kit.git' results=/mnt/c/W11Kit/work/ci
while (( $# )); do
    case $1 in
        --ref)          ref=${2:?--ref needs a value}; shift 2 ;;
        --author-email) author_email=${2:?--author-email needs a value}; shift 2 ;;
        --remote-url)   remote_url=${2:?--remote-url needs a value}; shift 2 ;;
        --results)      results=${2:?--results needs a value}; shift 2 ;;
        -h|--help)      sed -n '4,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*)             die "unknown option $1 (see --help)" ;;
        *)              [[ -z $summary ]] || die "one summary only (quote it)"; summary=$1; shift ;;
    esac
done
[[ -n $summary ]] || die 'give a summary, e.g. "update pins, new validator rows"'
[[ $summary =~ ^[A-Za-z0-9][A-Za-z0-9\ ,.:\;()/+_-]{2,59}$ ]] \
    || die "the summary must be 3 to 60 characters: letters, digits, spaces and , . : ; ( ) / + _ -"
[[ -n $author_email ]] || die 'give --author-email (the address release commits use)'
[[ $remote_url != *[[:space:]\'\"]* ]] || die '--remote-url must not contain spaces or quotes'

REPO=$(git -C "$(dirname "$0")" rev-parse --show-toplevel 2>/dev/null) || die 'run it from a git checkout of the kit'
commit=$(git -C "$REPO" rev-parse --verify --quiet "$ref^{commit}") || die "'$ref' is not a commit of this repository"
SUBJECT="W11Kit next: $summary"

# The subject is public too: the export's deny-list and commit-hash rules apply to it
deny=$REPO/private/export-denylist.txt allow=$REPO/private/export-allow.txt
[[ -f $deny ]] || die "no private/export-denylist.txt in $REPO"
text=$summary
if [[ -f $allow ]]; then
    while IFS= read -r a; do
        a=${a%$'\r'}; [[ -z ${a//[[:space:]]/} || $a == \#* ]] && continue
        text=${text//"$a"/}
    done <"$allow"
fi
while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    [[ -z ${line//[[:space:]]/} || $line == \#* ]] && continue
    opt=(-i); pat=$line
    if [[ $line == CASE:* ]]; then opt=(); pat=${line#CASE:}; fi
    if grep -q -E "${opt[@]}" -e "$pat" <<<"$text" 2>/dev/null; then
        die "the summary matches a line of private/export-denylist.txt: write it without names or hosts"
    fi
done <"$deny"
for w in $(grep -o -w -E '[0-9a-fA-F]{7,40}' <<<"$summary" || true); do
    if git -C "$REPO" cat-file -e "$w^{commit}" 2>/dev/null; then die "the summary names a commit ($w): it points at nothing in public"; fi
done

WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT

# The VM test, from the runs' own records: RESULT names the commit and ends in RESULT: PASS,
# W11Kit-Validation.json names the profile. An earlier commit counts only when nothing the
# image is built from has changed since: the same image-input hash (config, payload, profiles,
# scripts, the launchers), computed by dev/Get-ReleaseEvidence.py as the release evidence does.
image_hash() { python3 -I "$REPO/dev/Get-ReleaseEvidence.py" --image-hash "$1" --repo "$REPO" 2>/dev/null; }
this_hash=$(image_hash "$commit") || die "cannot compute the image-input hash of ${commit:0:12}"
echo "== 0. The VM test of ${commit:0:12}"
declare -A exact=() earlier=()
if [[ -d $results ]]; then
    for r in "$results"/*/RESULT; do
        [[ -r $r ]] || continue
        sha=$(sed -n '1s/.* sha \([0-9a-f]\{40\}\).*/\1/p' "$r")
        [[ -n $sha ]] || continue
        grep -q $'^RESULT: PASS\r\\?$' "$r" || continue   # the runner writes CRLF
        prof=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8-sig")).get("profile", ""))' \
               "$(dirname "$r")/W11Kit-Validation.json" 2>/dev/null) || continue
        [[ $prof =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || continue
        if [[ $sha == "$commit" ]]; then
            exact[$prof]=1
        elif git -C "$REPO" merge-base --is-ancestor "$sha" "$commit" 2>/dev/null &&
             [[ $(image_hash "$sha") == "$this_hash" ]]; then
            earlier[$prof]=1
        fi
    done
else
    echo "   no results folder at $results"
fi
for p in "${!exact[@]}"; do unset "earlier[$p]"; done
join() { local IFS=,; sort <<<"$(printf '%s\n' "$@")" | paste -sd, - | sed 's/,/, /g'; }
if (( ${#exact[@]} + ${#earlier[@]} == 0 )); then
    VMTEST='VM test: no passed run of this version, or of an earlier one with the same image inputs.'
else
    VMTEST='VM test: passed'
    (( ${#exact[@]} )) && VMTEST+=" for this version (profiles: $(join "${!exact[@]}"))"
    (( ${#exact[@]} && ${#earlier[@]} )) && VMTEST+=';'
    (( ${#earlier[@]} )) && VMTEST+=" for an earlier version with the same image inputs (profiles: $(join "${!earlier[@]}"))"
    VMTEST+='.'
fi
echo "   $VMTEST"

echo "== 1. The export of ${commit:0:12} ($ref), with --final"
rc=0
bash "$REPO/dev/Export-Public.sh" "$WORK/tree" --final --ref "$commit" --author-email "$author_email" \
    --remote-url "$remote_url" </dev/null >"$WORK/export.log" 2>&1 || rc=$?
if (( rc )) || ! grep -q '^EXPORT OK' "$WORK/export.log"; then
    # The checks' violations, or the export's refusal (it has no check lines then)
    { grep -q '^\[' "$WORK/export.log" && sed -n '/^\[/,$p' "$WORK/export.log" || cat "$WORK/export.log"; } |
        grep -v -e '^  ok' -e '^$' | sed 's/^/   /' | head -40 || true
    die "the export did not pass (exit code $rc): fix it in the working repository, commit, and run this again"
fi
grep '^EXPORT OK' "$WORK/export.log" | sed 's/^/   /'
TREE=$WORK/tree

echo "== 2. A fresh clone of $remote_url"
git clone -q --no-checkout -- "$remote_url" "$WORK/public" </dev/null || die "git clone failed"
cd "$WORK/public"
MAIN=$(git rev-parse -q --verify refs/remotes/origin/main) || die "the public repository has no main"
NEXT=$(git rev-parse -q --verify refs/remotes/origin/next || true)

echo "== 3. The commit"
# The tree, exactly as exported (-f: also a file the tree's own .gitignore would leave out)
export GIT_INDEX_FILE=$WORK/index
git --work-tree="$TREE" add -A -f .
# The page the public stale-pins workflow writes on next, as it is there
LOG=docs/UPDATE-CHECKS.md
[[ ! -e $TREE/$LOG ]] || die "$LOG belongs only on the public next: take it out of the working repository"
if [[ -n $NEXT ]]; then
    entry=$(git ls-tree "$NEXT" -- "$LOG")
    if [[ -n $entry ]]; then
        read -r mode _ blob _ <<<"$entry"
        git update-index --add --cacheinfo "$mode,$blob,$LOG"
        echo "   $LOG is kept as next has it"
    fi
fi
tree=$(git write-tree)
unset GIT_INDEX_FILE
if [[ -z $NEXT ]]; then
    parents=("$MAIN"); echo "   next does not exist yet: it starts from main"
elif git merge-base --is-ancestor "$MAIN" "$NEXT"; then
    parents=("$NEXT"); echo "   on top of next"
elif git merge-base --is-ancestor "$NEXT" "$MAIN"; then
    parents=("$MAIN"); echo "   next is behind main: it moves on from main"
else
    parents=("$NEXT" "$MAIN"); echo "   a release landed on main since: main is a second parent (no force-push)"
fi
if [[ -n $NEXT && $(git rev-parse "$NEXT^{tree}") == "$tree" ]]; then
    echo "   next already holds this export ($(git log -1 --format='%h %s' "$NEXT")): nothing to do"
    exit 0
fi
if [[ ${#parents[@]} -eq 1 && ${parents[0]} == "$MAIN" && $(git rev-parse "$MAIN^{tree}") == "$tree" ]]; then
    echo "   this export is the release on main: nothing to publish"
    exit 0
fi
pargs=(); for p in "${parents[@]}"; do pargs+=(-p "$p"); done
new=$(TZ=UTC GIT_AUTHOR_NAME="$AUTHOR_NAME" GIT_AUTHOR_EMAIL="$author_email" \
      GIT_COMMITTER_NAME="$AUTHOR_NAME" GIT_COMMITTER_EMAIL="$author_email" \
      git -c commit.gpgsign=false commit-tree "$tree" "${pargs[@]}" -m "$SUBJECT" \
      -m 'An interim version between releases: not a release, not signed, not installed by the
kit'\''s update. Releases are the signed v* tags on main.' -m "$VMTEST")
git log -1 --format='   %h %s%n   author %an <%ae> %ad%n   committer %cn <%ce> %cd' "$new"
echo "   $VMTEST"
[[ ${parents[0]} == "$MAIN" ]] && since=main || since='the previous next'
echo "   changes since $since:"
git diff --stat "${parents[0]}" "$new" | tail -n 25 | sed 's/^/     /'
echo "   since the release on main: $(git diff --shortstat "$MAIN" "$new")"

echo "== 4. Push to next"
ask "Push this commit to next on $remote_url (a fast-forward; it can't be taken back without a force-push)?"
git push -q origin "$new:refs/heads/next" || die "git push failed: next is unchanged; run this again"
[[ $(git ls-remote origin refs/heads/next | cut -f1) == "$new" ]] || die "origin's next is not the new commit"
echo "   next is $(git log -1 --format='%h %s' "$new")"
