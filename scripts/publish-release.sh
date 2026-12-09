#!/usr/bin/env bash
set -euo pipefail
VERSION=${1:?usage: scripts/publish-release.sh <version, e.g. 1.0.1>}
TAG="v$VERSION"
REPO=LuYanFCP/thoth
expected=$(bash "$(dirname "$0")/release-assets.sh" "$VERSION")
[[ "$(gh release view "$TAG" -R "$REPO" --json isDraft -q .isDraft)" == true ]] || { echo "$TAG is not a draft" >&2; exit 1; }
assets=$(gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name')
echo "$assets"
while IFS= read -r f; do
  grep -Fxq -- "$f" <<< "$assets" || { echo "$TAG has no $f" >&2; exit 1; }
done <<< "$expected"$'\nchecksums.txt'
read -r -p "Publish $TAG as the latest release? [y/N] " ok
[[ "$ok" == y ]] || exit 1
gh release edit "$TAG" -R "$REPO" --draft=false --latest
echo "Published https://github.com/$REPO/releases/tag/$TAG"
