#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-or-later
# Turn directories of .deb files into a signed apt repository: pool/, and a
# Packages index and a signed Release for each of two suites. `forky` has the
# released packages; `forky-rc` has those and the release candidate's, so a
# phone that tests candidates can always go back. The result is plain files,
# so any static web host can serve it.
#
# Usage: tools/apt-repo.sh <debs_dir> <candidate_debs_dir> <repo_dir>
#   candidate_debs_dir may be empty: `forky-rc` then equals `forky`
# Signs with the default secret key of the current GNUPGHOME, then checks the
# signature against packaging/apt-key.asc, the key users are told to trust:
# a repository signed by any other key never gets published.
set -eu

# The suite the packages are built against
SUITE=forky
ORIGIN=fp6-mobian

HERE=$(dirname "$(realpath "$0")")
KEY=$HERE/../packaging/apt-key.asc
[ $# -eq 3 ] || { echo "usage: $0 <debs_dir> <candidate_debs_dir> <repo_dir>" >&2; exit 2; }
D=$(realpath "$1"); C=$(realpath "$2"); R=$(realpath -m "$3")
ls "$D"/*.deb >/dev/null
[ -d "$C" ]

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
gpg --batch --dearmor -o "$T/key.gpg" "$KEY"

rm -rf "$R"
mkdir -p "$R/pool/main" "$R/pool/rc"
cp "$D"/*.deb "$R/pool/main/"
# A package the candidate didn't change is the released file
for f in "$C"/*.deb; do
    [ ! -e "$f" ] || [ -e "$R/pool/main/$(basename "$f")" ] || cp "$f" "$R/pool/rc/"
done

suite() {   # name pool_dir
    cd "$R"
    mkdir -p "dists/$1/main/binary-arm64"
    # Architecture: all packages are listed in the arm64 index, where apt
    # looks for them
    apt-ftparchive packages "$2" >"dists/$1/main/binary-arm64/Packages"
    gzip -9nk "dists/$1/main/binary-arm64/Packages"
    apt-ftparchive \
        -o APT::FTPArchive::Release::Origin="$ORIGIN" \
        -o APT::FTPArchive::Release::Label="$ORIGIN" \
        -o APT::FTPArchive::Release::Suite="$1" \
        -o APT::FTPArchive::Release::Codename="$1" \
        -o APT::FTPArchive::Release::Architectures=arm64 \
        -o APT::FTPArchive::Release::Components=main \
        release "dists/$1" >"$T/Release"
    mv "$T/Release" "dists/$1/Release"

    cd "dists/$1"
    gpg --batch --yes --clearsign -o InRelease Release
    gpg --batch --yes --armor --detach-sign -o Release.gpg Release
    gpgv -q --keyring "$T/key.gpg" InRelease 2>/dev/null &&
        gpgv -q --keyring "$T/key.gpg" Release.gpg Release 2>/dev/null ||
        { echo "the signature doesn't verify against $KEY" >&2; exit 1; }
}
suite "$SUITE" pool/main
suite "$SUITE-rc" pool

cp "$KEY" "$R/fp6-mobian.asc"
for s in "$SUITE" "$SUITE-rc"; do
    echo "$s in $R:"
    grep -E '^(Package|Version):' "$R/dists/$s/main/binary-arm64/Packages" | paste - -
done
