#!/bin/bash
# release
# Publishes a release and updates the Homebrew cask.

set -euo pipefail
cd "$(dirname "$0")/.."

APP=".build/package/Modulr.app"
CASK="Casks/modulr.rb"
README="README.md"
GUIDE="assets/user-guide.md"
INDEX="assets/web/index.html"

command -v gh >/dev/null || { echo "gh CLI required." >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login" >&2; exit 1; }

BRANCH="$(git symbolic-ref --quiet --short HEAD)" || { echo "Check out a branch before releasing." >&2; exit 1; }
COMMIT="$(git rev-parse HEAD)"
PREVIEW=false
if [ "${1:-}" = "preview" ]; then
  PREVIEW=true
  shift
fi

check_source() {
  local paths=(.)
  if [ "$BRANCH" != main ]; then
    paths+=(":!$CASK" ":!$README")
  fi
  [ "$(git branch --show-current)" = "$BRANCH" ] && [ "$(git rev-parse HEAD)" = "$COMMIT" ] &&
    git diff --cached --quiet && [ -f "$CASK" ] && [ -z "$(git status --porcelain -- "${paths[@]}")" ] || {
      echo "Commit the changes on $BRANCH before publishing, or run just release preview to package them locally." >&2
      exit 1
    }
}

$PREVIEW || check_source
grep -q '^Latest release: ' "$README" || { echo "No 'Latest release:' line in $README." >&2; exit 1; }

git fetch --quiet --tags origin
LATEST="$(git tag --list 'v*' --sort=-v:refname | head -1)"
PUBLISHED="$(gh release list --exclude-drafts --exclude-pre-releases --limit 1 --json tagName -q '.[0].tagName')"
RESUME=false
REQUESTED="${1:-$LATEST}"
if ! $PREVIEW && [ -n "$LATEST" ] && [ "$LATEST" != "$PUBLISHED" ] && [ "${REQUESTED#v}" = "${LATEST#v}" ]; then
  RESUME=true
  VERSION="${LATEST#v}"
elif [ -n "${1:-}" ]; then
  VERSION="${1#v}"
elif [ -n "$LATEST" ]; then
  VERSION="$(echo "${LATEST#v}" | awk -F. -v OFS=. '{ if (NF < 3) print $0 ".1"; else { $NF += 1; print } }')"
else
  VERSION="1.0"
fi
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "Invalid version: $VERSION" >&2; exit 1; }
TAG="v$VERSION"
REPO_URL="$(gh repo view --json url -q .url)"
python3 scripts/config.py check "$TAG" "$REPO_URL"
NAME="$(python3 scripts/config.py name)"
DESCRIPTION="$(python3 scripts/config.py description)"
INDEX_HTML="$(just _web-index "$TAG" < "$INDEX")"
if $PREVIEW; then
  export MODULR_DIST="temp/release-preview"
fi
DMG="${MODULR_DIST:-dist}/Modulr-$VERSION.dmg"
SOURCE="$COMMIT"
if $RESUME; then
  SOURCE="$(git rev-parse "$TAG^{commit}")"
  git merge-base --is-ancestor "$SOURCE" "$COMMIT" || { echo "$TAG is outside main." >&2; exit 1; }
  [ -f "$DMG" ] || { echo "Cannot resume $TAG without the original $DMG." >&2; exit 1; }
  echo "Unfinished release $TAG at $SOURCE. Reusing $DMG."
elif git show-ref --verify --quiet "refs/tags/$TAG"; then
  echo "$TAG already exists." >&2
  exit 1
fi

STATE="$(gh api 'repos/{owner}/{repo}/releases?per_page=100' --paginate \
  --jq ".[] | select(.tag_name == \"$TAG\") | if .draft then \"draft\" else \"published\" end")"
if [ "$STATE" = published ] || { [ "$STATE" = draft ] && ! $RESUME; }; then
  echo "$TAG already exists on GitHub." >&2
  exit 1
fi
if [ "$STATE" = draft ]; then
  NOTES="$(gh release view "$TAG" --json body -q .body)"
else
  NOTES="$(git log --first-parent --format=%s "${PUBLISHED:+$PUBLISHED..}$SOURCE" | python3 scripts/release_notes.py)"
  [ -n "$NOTES" ] || NOTES="$NAME $VERSION"
fi

if $RESUME; then
  MACOS_MIN="$(git show "$TAG:Package.swift" | sed -nE 's/.*\.macOS\(\.v([0-9]+)\).*/\1/p')"
else
  just _build-release
  export SDKROOT
  SDKROOT="$(bash scripts/sdk.sh)"
  MODULR_BUILT=1 MODULR_VERSION="$VERSION" ./scripts/package.sh
  MACOS_MIN="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
fi
MACOS_NAME="$(brew ruby -e 'puts MacOSVersion.new(ARGV[0]).to_sym' "${MACOS_MIN%%.*}")"
[ -f "$DMG" ] || { echo "Missing $DMG." >&2; exit 1; }
SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"
SPARKLE=".build/artifacts/sparkle/Sparkle/bin"
ACCOUNT="com.fromlost.modulr"
FEED_DIR="$(mktemp -d)"
trap 'rm -rf "$FEED_DIR"' EXIT
cp "$DMG" "$FEED_DIR/"
printf '%s\n' "$NOTES" > "$FEED_DIR/Modulr-$VERSION.txt"
"$SPARKLE/generate_appcast" --account "$ACCOUNT" --embed-release-notes \
  --download-url-prefix "$REPO_URL/releases/download/$TAG/" "$FEED_DIR"
FEED="$FEED_DIR/appcast.xml"
"$SPARKLE/sign_update" --account "$ACCOUNT" --verify "$FEED"
grep -Fq "url=\"$REPO_URL/releases/download/$TAG/${DMG##*/}\"" "$FEED"
FEED_SHA="$(shasum -a 256 "$FEED" | awk '{print $1}')"

echo
echo "  branch  $BRANCH"
echo "  tag     $TAG"
echo "  dmg     $DMG"
echo "  sha256  $SHA"
echo "  macos   $MACOS_NAME"
echo "  notes"
echo "$NOTES" | sed 's/^/    /'
LONG="$(echo "$NOTES" | python3 scripts/release_notes.py --long)"
if [ -n "$LONG" ]; then
  echo "  notes lines to shorten in their pull requests"
  echo "$LONG" | sed 's/^/    /'
fi
if $PREVIEW; then
  echo "Preview only. Nothing published."
  exit 0
fi
prompt="Publish $TAG from $BRANCH and update the cask, README and download page?"
if [ "$BRANCH" = main ]; then
  prompt="Publish $TAG and merge the cask, README and download page updates?"
fi
if $RESUME; then
  prompt="Resume $TAG from $SOURCE and publish the existing DMG?"
fi
read -r -p "$prompt [y/N] " reply
[ "$reply" = "y" ] || { echo "Aborted."; exit 0; }

check_source
if ! $RESUME; then
  git tag "$TAG" "$COMMIT"
fi
git push origin "$TAG"
if [ "$STATE" != draft ]; then
  gh release create --draft --verify-tag "$TAG" --title "$NAME $VERSION" --notes "$NOTES"
fi
python3 scripts/release_upload.py "$TAG" "$DMG" "$SHA"
check_source
gh release upload "$TAG" "$FEED" --clobber
REMOTE_SHA="$(gh release view "$TAG" --json assets --jq '.assets[] | select(.name == "appcast.xml") | .digest')"
[ "$REMOTE_SHA" = "sha256:$FEED_SHA" ] || { echo "Could not verify appcast.xml. Draft retained." >&2; exit 1; }
gh release edit "$TAG" --draft=false --latest

python3 scripts/config.py sync "$TAG"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/" "$CASK"
sed -i '' -E "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
sed -i '' -E '/^  depends_on formula: "(python@[^"]+|ffmpeg)"$/d' "$CASK"
sed -i '' -E "s/^  depends_on macos: .*/  depends_on macos: :$MACOS_NAME/" "$CASK"

printf '%s\n' "$INDEX_HTML" > "$INDEX"

if [ "$BRANCH" != main ]; then
  echo "Released $TAG. Cask, README and download page changes are ready to commit on $BRANCH."
  exit 0
fi
RELEASE_BRANCH="release/$TAG"
git switch -c "$RELEASE_BRANCH"
git add "$CASK" "$README" "$GUIDE" "$INDEX"
git commit -m "release: $TAG"
HEAD_SHA="$(git rev-parse HEAD)"
just push
gh pr create --base main --head "$RELEASE_BRANCH" --title "release: $TAG" --body "Update the cask, README and download page to $VERSION."
git switch main
CI_ATTEMPTS="${MODULR_CI_ATTEMPTS:-30}"
for ((attempt = 1; ; attempt++)); do
  checks="$(gh api "repos/{owner}/{repo}/commits/$HEAD_SHA/check-runs" --jq '.check_runs[].name')"
  grep -qx 'local-build-check' <<< "$checks" && break
  [ "$attempt" -lt "$CI_ATTEMPTS" ] || { echo "CI has not started. Left $RELEASE_BRANCH open." >&2; exit 1; }
  sleep 2
done
gh pr checks "$RELEASE_BRANCH" --watch
gh pr merge "$RELEASE_BRANCH" --match-head-commit "$HEAD_SHA" --squash --delete-branch
git pull --ff-only

if ! CURRENT_DESCRIPTION="$(gh repo view --json description -q .description)"; then
  echo "Could not check the GitHub description for $TAG." >&2
elif [ "$CURRENT_DESCRIPTION" != "$DESCRIPTION" ]; then
  gh repo edit --description "$DESCRIPTION" || echo "Could not update the GitHub description for $TAG." >&2
fi

echo
echo "Released $TAG."
