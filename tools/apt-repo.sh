#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-or-later
# Turn a directory of .deb files into a signed apt repository: pool/, the
# Packages index and a signed Release for one suite. The result is plain
# files, so any static web host can serve it.
#
# Usage: tools/apt-repo.sh <debs_dir> <repo_dir>
# Signs with the default secret key of the current GNUPGHOME, then checks the
# signature against packaging/apt-key.asc, the key users are told to trust:
# a repository signed by any other key never gets published.
set -eu

# The suite the packages are built against
SUITE=forky
ORIGIN=fp6-mobian

HERE=$(dirname "$(realpath "$0")")
KEY=$HERE/../packaging/apt-key.asc
[ $# -eq 2 ] || { echo "usage: $0 <debs_dir> <repo_dir>" >&2; exit 2; }
D=$(realpath "$1"); R=$(realpath -m "$2")
ls "$D"/*.deb >/dev/null

rm -rf "$R"
mkdir -p "$R/pool/main" "$R/dists/$SUITE/main/binary-arm64"
cp "$D"/*.deb "$R/pool/main/"
cd "$R"

# Architecture: all packages are listed in the arm64 index, where apt looks
# for them
apt-ftparchive packages pool >"dists/$SUITE/main/binary-arm64/Packages"
gzip -9nk "dists/$SUITE/main/binary-arm64/Packages"
apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="$ORIGIN" \
    -o APT::FTPArchive::Release::Label="$ORIGIN" \
    -o APT::FTPArchive::Release::Suite="$SUITE" \
    -o APT::FTPArchive::Release::Codename="$SUITE" \
    -o APT::FTPArchive::Release::Architectures=arm64 \
    -o APT::FTPArchive::Release::Components=main \
    release "dists/$SUITE" >Release
mv Release "dists/$SUITE/Release"

cd "dists/$SUITE"
gpg --batch --yes --clearsign -o InRelease Release
gpg --batch --yes --armor --detach-sign -o Release.gpg Release

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
gpg --batch --dearmor -o "$T/key.gpg" "$KEY"
gpgv -q --keyring "$T/key.gpg" InRelease 2>/dev/null ||
    { echo "the signature doesn't verify against $KEY" >&2; exit 1; }
gpgv -q --keyring "$T/key.gpg" Release.gpg Release 2>/dev/null ||
    { echo "the signature doesn't verify against $KEY" >&2; exit 1; }

cp "$KEY" "$R/fp6-mobian.asc"
echo "apt repository in $R:"
grep -E '^(Package|Version):' "$R/dists/$SUITE/main/binary-arm64/Packages" | paste - -
