#!/bin/bash
# Build, notarise, publish a Modulr release and bump the cask.
# The version is the one given, or the latest release's with its last part raised by one.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=".build/Modulr.app"
CASK="Casks/modulr.rb"

command -v gh >/dev/null || { echo "gh CLI required." >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login" >&2; exit 1; }

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" = "main" ] || { echo "Release from main only (on $BRANCH)." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Working tree not clean; commit or stash first." >&2; exit 1; }

git fetch --quiet --tags origin
LATEST="$(git tag --list 'v*' --sort=-v:refname | head -1)"
if [ -n "${1:-}" ]; then
  VERSION="${1#v}"
elif [ -n "$LATEST" ]; then
  # 1.0 is followed by 1.0.1, 1.0.1 by 1.0.2.
  VERSION="$(echo "${LATEST#v}" | awk -F. -v OFS=. '{ if (NF < 3) print $0 ".1"; else { $NF += 1; print } }')"
else
  VERSION="1.0"
fi
gh release view "v$VERSION" >/dev/null 2>&1 && { echo "Release v$VERSION already exists." >&2; exit 1; }

# Build + sign + notarise + DMG. package.sh prints the version and sha256.
MODULR_VERSION="$VERSION" ./scripts/package.sh

DMG="dist/Modulr-$VERSION.dmg"
TAG="v$VERSION"
[ -f "$DMG" ] || { echo "Missing $DMG." >&2; exit 1; }
SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"

echo
echo "About to publish:"
echo "  tag     $TAG"
echo "  dmg     $DMG"
echo "  sha256  $SHA"
read -r -p "Publish and merge the cask bump? [y/N] " reply
[ "$reply" = "y" ] || { echo "Aborted."; exit 0; }

# Bump the in-repo cask to the new version + sha.
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/" "$CASK"
sed -i '' -E "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"

# Tag, publish the DMG, then merge the cask bump through a PR.
git tag "$TAG"
git push origin "$TAG"
gh release create "$TAG" "$DMG" --title "Modulr $VERSION" --notes "Modulr $VERSION"
RELEASE_BRANCH="release/$TAG"
git switch -c "$RELEASE_BRANCH"
git add "$CASK"
git commit -m "release: $TAG"
git push -u origin "$RELEASE_BRANCH"
gh pr create --base main --head "$RELEASE_BRANCH" --title "release: $TAG" --body "Bump the cask to $VERSION."
git switch main
gh pr merge "$RELEASE_BRANCH" --squash --delete-branch
git pull --ff-only

echo
echo "Released $TAG."
echo "Sync the Homebrew tap (fromlost/homebrew-modulr) with:"
echo "  version \"$VERSION\"  sha256 \"$SHA\""
