#!/usr/bin/env bash
# Cuts a GitHub release of Orbit.
#
#   scripts/release.sh 0.2.0                  # notes = commit subjects since the last tag
#   scripts/release.sh 0.2.0 -n notes.md      # your own "What's new" text
#   scripts/release.sh 0.2.0 --dry-run        # build + zip only; no commit, tag, push or release
#
# Steps: check the tree is clean on main → bump Info.plist (version + build number)
# → run tests → build and verify the signature → zip into dist/ → commit, tag, push
# → create the GitHub release with the zip attached, marked Latest.
set -euo pipefail

cd "$(dirname "$0")/.."

die() { echo "error: $*" >&2; exit 1; }

VERSION="${1:-}"
shift || true
NOTES_FILE=""
DRY_RUN=0
YES=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--notes) NOTES_FILE="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -y|--yes) YES=1; shift ;;
    *) die "unknown option: $1" ;;
  esac
done

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: scripts/release.sh X.Y.Z [-n notes.md] [--dry-run] [-y]"
[[ -z "$NOTES_FILE" || -f "$NOTES_FILE" ]] || die "notes file not found: $NOTES_FILE"
TAG="v$VERSION"
PLIST="Resources/Info.plist"
ZIP="dist/Orbit-$VERSION.zip"

# --- Preflight -------------------------------------------------------------
command -v gh >/dev/null || die "gh is not installed"
if [[ $DRY_RUN -eq 0 ]]; then
  [[ "$(git branch --show-current)" == "main" ]] || die "switch to main first"
  [[ -z "$(git status --porcelain)" ]] || die "working tree has uncommitted changes"
  git fetch -q origin main --tags
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not in sync with origin/main"
  git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
  gh auth status >/dev/null 2>&1 || die "gh is not logged in (run: gh auth login)"
fi

PREV_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
OLD_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
NEW_BUILD=$((OLD_BUILD + 1))

echo "Releasing Orbit $VERSION (build $NEW_BUILD)${PREV_TAG:+, previous $PREV_TAG}"

# --- Bump version ----------------------------------------------------------
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEW_BUILD" "$PLIST"
# In a dry run, put the plist back however the script exits.
[[ $DRY_RUN -eq 1 ]] && trap 'git checkout -q -- "$PLIST"' EXIT

# --- Test, build, package --------------------------------------------------
swift test
./scripts/bundle.sh release
codesign --verify --strict build/Orbit.app
BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Orbit.app/Contents/Info.plist)"
[[ "$BUILT_VERSION" == "$VERSION" ]] || die "built app reports $BUILT_VERSION, expected $VERSION"

mkdir -p dist
[[ -e "$ZIP" ]] && mv "$ZIP" "$ZIP.old"   # keep, don't delete, an earlier attempt
ditto -c -k --keepParent build/Orbit.app "$ZIP"
SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
echo "Packaged $ZIP ($(du -h "$ZIP" | awk '{print $1}'), sha256 $SHA)"

# --- Release notes ---------------------------------------------------------
NOTES="$(mktemp -t orbit-notes)"
{
  echo "## What's new"
  if [[ -n "$NOTES_FILE" ]]; then
    cat "$NOTES_FILE"
  else
    git log --no-merges --format='- %s' ${PREV_TAG:+"$PREV_TAG"..HEAD} | grep -v '^- Bump version' || echo "- Maintenance release."
  fi
  cat <<EOF

## Install
1. Download \`Orbit-$VERSION.zip\`, unzip, move \`Orbit.app\` to **Applications** (replace the old copy if updating).
2. This build is ad-hoc signed, not notarized. On first launch, right-click \`Orbit.app\` → **Open** → **Open**, or run:
   \`xattr -dr com.apple.quarantine /Applications/Orbit.app\`
3. Allow **Input Monitoring** when asked. Existing settings and pinned items are kept.

Requires macOS 14 or later, Apple silicon.

SHA-256: \`$SHA\`
EOF
} > "$NOTES"

if [[ $DRY_RUN -eq 1 ]]; then
  echo; echo "----- release notes (dry run) -----"; cat "$NOTES"
  echo "-----------------------------------"
  echo "Dry run: nothing committed, tagged, pushed or released. $PLIST restored."
  exit 0
fi

echo; echo "----- release notes -----"; cat "$NOTES"; echo "-------------------------"
if [[ $YES -eq 0 ]]; then
  read -r -p "Commit, tag $TAG, push and publish on GitHub? [y/N] " answer
  if [[ "$answer" != [yY] ]]; then
    git checkout -q -- "$PLIST"
    die "aborted; $PLIST restored, $ZIP left in place"
  fi
fi

# --- Commit, tag, push, publish --------------------------------------------
git add "$PLIST"
git commit -q -m "Bump version to $VERSION"
git tag -a "$TAG" -m "Orbit $VERSION"
git push -q origin main
git push -q origin "$TAG"
gh release create "$TAG" "$ZIP" --title "Orbit $VERSION" --notes-file "$NOTES" --latest
rm -f "$NOTES"
echo "Done: $(gh release view "$TAG" --json url -q .url)"
