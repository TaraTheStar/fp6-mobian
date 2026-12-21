#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-or-later
# The packages workflow's questions about releases, for tags `vX` and their
# candidates `vX-rcN`. Reads GitHub through `gh` (GH_TOKEN) and changes nothing.
#
# Usage: tools/release-check.sh candidate <tag> <commit>
#          Print the candidate whose packages <tag> should ship: the newest
#          vX-rcN. Prints nothing for a candidate, or if there is none, which
#          means "build". Fails if the newest candidate is another commit or
#          was never published: what ships has to be what was tested.
#        tools/release-check.sh versions <debs_dir>
#          Fail if a release has a package of the same name and version with
#          different contents. apt goes by the version, so a phone that has
#          the first one would never get the second.
# GITHUB_REPOSITORY names the repository (default: TaraTheStar/fp6-mobian).
set -eu

REPO=${GITHUB_REPOSITORY:-TaraTheStar/fp6-mobian}
usage() { sed -n '6,16p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

candidate() {
    tag=$1 commit=$2
    if printf '%s\n' "$tag" | grep -qE -- '-rc[0-9]+$'; then return 0; fi
    # Tags, not releases: a newer candidate that failed to build counts
    refs=$(gh api --paginate "repos/$REPO/git/matching-refs/tags/$tag-rc" --jq '.[].ref')
    rc=$(printf '%s\n' "$refs" | sed 's|^refs/tags/||' | grep -E -- '-rc[0-9]+$' | sort -V | tail -n 1)
    if [ -z "$rc" ]; then
        echo "$tag has no candidate: building it" >&2
        return 0
    fi
    got=$(gh api "repos/$REPO/commits/$rc" --jq .sha)
    [ "$got" = "$commit" ] || {
        echo "$tag is $commit, but its newest candidate $rc is $got: tag that commit, or make a new candidate" >&2
        exit 1; }
    [ "$(gh api "repos/$REPO/releases/tags/$rc" --jq .prerelease)" = true ] || {
        echo "$rc isn't published as a pre-release" >&2; exit 1; }
    echo "$rc"
}

versions() {
    ls "$1"/*.deb >/dev/null
    released=$(gh api --paginate "repos/$REPO/releases?per_page=100" --jq \
        '.[] | .tag_name as $t | .assets[] | select(.name | endswith(".deb")) | "\(.digest) \(.name) \($t)"')
    bad=0
    for f in "$1"/*.deb; do
        name=$(basename "$f")
        # Versioned by the kernel series, whatever else its source changes
        case $name in linux-image-milos_*) continue ;; esac
        sum=sha256:$(sha256sum "$f" | cut -d' ' -f1)
        other=$(printf '%s\n' "$released" | awk -v n="$name" -v s="$sum" '$2 == n && $1 != s {print $3; exit}')
        [ -z "$other" ] || {
            echo "$name differs from the one in $other: give it a new version" >&2; bad=1; }
    done
    [ $bad = 0 ] || exit 1
    echo "no released version is reused with other contents"
}

case ${1:-} in
    candidate) [ $# -eq 3 ] || usage; candidate "$2" "$3" ;;
    versions) [ $# -eq 2 ] || usage; versions "$2" ;;
    *) usage ;;
esac
