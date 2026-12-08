#!/usr/bin/env bash
set -euo pipefail
version=${1:?usage: release-assets.sh <version>}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
for arch in AppleSilicon Intel; do
  echo "Thoth-$version-macOS-$arch.dmg"
  echo "Thoth-$version-macOS-$arch.zip"
done
printf 'Thoth-%s-Linux.tar.gz\n' "$version"
