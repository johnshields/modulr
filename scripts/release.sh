#!/bin/bash
# Build, notarise, publish a Modulr release and bump the cask.
# The version is the one given, or the latest release's with its last part raised by one.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=".build/Modulr.app"
CASK="Casks/modulr.rb"
README="README.md"

command -v gh >/dev/null || { echo "gh CLI required." >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login" >&2; exit 1; }

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" = "main" ] || { echo "Release from main only (on $BRANCH)." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Working tree not clean; commit or stash first." >&2; exit 1; }
grep -q '^Latest release: ' "$README" || { echo "No 'Latest release:' line in $README." >&2; exit 1; }

# The newest Homebrew python@3.x with the analysis engine, as setup.sh and PythonRunner.swift pick it.
PY_FORMULA=""
for cand in $(./scripts/brew-pythons.sh); do
  if "$cand" -c 'import essentia' >/dev/null 2>&1; then
    PY_FORMULA="python@${cand##*/python}"
    break
  fi
done
[ -n "$PY_FORMULA" ] || { echo "No Homebrew Python has essentia; run just install first." >&2; exit 1; }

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

# Notes from the pull requests merged since the latest release; the title alone when they say nothing.
NOTES="$(git log --first-parent --format=%s ${LATEST:+"$LATEST..HEAD"} | python3 scripts/release_notes.py)"
[ -n "$NOTES" ] || NOTES="Modulr $VERSION"

# Build + sign + notarise + DMG. package.sh prints the version and sha256.
MODULR_VERSION="$VERSION" ./scripts/package.sh

# Homebrew's name for the oldest macOS the app runs on.
MACOS_MIN="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
MACOS_NAME="$(brew ruby -e 'puts MacOSVersion.new(ARGV[0]).to_sym' "${MACOS_MIN%%.*}")"

DMG="dist/Modulr-$VERSION.dmg"
TAG="v$VERSION"
[ -f "$DMG" ] || { echo "Missing $DMG." >&2; exit 1; }
SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"

echo
echo "About to publish:"
echo "  tag     $TAG"
echo "  dmg     $DMG"
echo "  sha256  $SHA"
echo "  python  $PY_FORMULA"
echo "  macos   $MACOS_NAME"
echo "  notes"
echo "$NOTES" | sed 's/^/    /'
LONG="$(echo "$NOTES" | python3 scripts/release_notes.py --long)"
if [ -n "$LONG" ]; then
  echo "  notes lines to shorten in their pull requests"
  echo "$LONG" | sed 's/^/    /'
fi
read -r -p "Publish and merge the cask bump? [y/N] " reply
[ "$reply" = "y" ] || { echo "Aborted."; exit 0; }

# Bump the in-repo cask to the new version + sha, the Python the analysis runs on and the oldest macOS.
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/" "$CASK"
sed -i '' -E "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
sed -i '' -E "s/^  depends_on formula: \"python@.*\"/  depends_on formula: \"$PY_FORMULA\"/" "$CASK"
sed -i '' -E "s/^  depends_on macos: .*/  depends_on macos: :$MACOS_NAME/" "$CASK"

# Point the README at the new release.
REPO_URL="$(gh repo view --json url -q .url)"
sed -i '' -E "s|^Latest release: .*|Latest release: [Modulr $VERSION]($REPO_URL/releases/tag/$TAG)|" "$README"

# Tag, publish the DMG, then merge the cask and README bump through a PR.
git tag "$TAG"
git push origin "$TAG"
gh release create "$TAG" "$DMG" --title "Modulr $VERSION" --notes "$NOTES"
RELEASE_BRANCH="release/$TAG"
git switch -c "$RELEASE_BRANCH"
git add "$CASK" "$README"
git commit -m "release: $TAG"
git push -u origin "$RELEASE_BRANCH"
gh pr create --base main --head "$RELEASE_BRANCH" --title "release: $TAG" --body "Bump the cask and README to $VERSION."
git switch main
gh pr merge "$RELEASE_BRANCH" --squash --delete-branch
git pull --ff-only

echo
echo "Released $TAG."
echo "Sync the Homebrew tap (fromlost/homebrew-modulr) with:"
echo "  version \"$VERSION\"  sha256 \"$SHA\""
