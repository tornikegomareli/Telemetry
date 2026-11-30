#!/usr/bin/env bash
#
# Cuts a Telemetry release: tests, builds and signs the app with Developer ID,
# notarizes it, writes the Sparkle appcast, and publishes a GitHub release.
#
#   Scripts/release.sh 0.2.0
#
# Two copies of the same zip ship with every release. Telemetry-vX.Y.Z.zip is
# the one the appcast points to. Telemetry.zip keeps
# github.com/<repo>/releases/latest/download/Telemetry.zip working for install.sh.
#
# Notarization uses a notarytool keychain profile:
#   NOTARY_PROFILE   keychain profile name (default: camus-notary)
#
# The Sparkle private key is in the login Keychain. The first run can show a
# Keychain prompt for generate_appcast. Choose Always Allow.

set -euo pipefail

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: Scripts/release.sh <x.y.z>" >&2; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

REPO="tornikegomareli/Telemetry"
TAG="v$VERSION"
TEAM_ID="539293JFA3"
APP_IDENTITY="Developer ID Application: Techzy LLC ($TEAM_ID)"
NOTARY_PROFILE="${NOTARY_PROFILE:-camus-notary}"
APP="$ROOT/Telemetry.app"
OUT="$ROOT/.build/dist"
# generate_appcast reads every archive in this folder, so it holds only the update zip.
SPARKLE_DIR="$OUT/sparkle"
SPARKLE_ZIP="$SPARKLE_DIR/Telemetry-$TAG.zip"
STABLE_ZIP="$OUT/Telemetry.zip"
SPARKLE_BIN="$ROOT/.build/artifacts/sparkle/Sparkle/bin"

step() { printf '\n\033[1;33m▸ %s\033[0m\n' "$1"; }
fail() { printf '\033[1;31m✗ %s\033[0m\n' "$1" >&2; exit 1; }

step "Preflight"
gh auth status >/dev/null 2>&1 || fail "gh is not logged in. Run: gh auth login"
security find-identity -v -p codesigning | grep -q "$APP_IDENTITY" || fail "missing identity: $APP_IDENTITY"
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
  || fail "notarytool profile '$NOTARY_PROFILE' not found"
[[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || fail "releases are cut from main"
[[ -z "$(git status --porcelain)" ]] || fail "the working tree is dirty"
git rev-parse "$TAG" >/dev/null 2>&1 && fail "tag $TAG already exists"
echo "  $TAG from main, signed by $TEAM_ID"

step "Tests"
swift test 2>&1 | tail -1

step "Building $VERSION"
BUILD_NUMBER="$(git rev-list --count HEAD)"
printf 'MARKETING_VERSION=%s\nBUILD_NUMBER=%s\n' "$VERSION" "$BUILD_NUMBER" > version.env
APP_IDENTITY="$APP_IDENTITY" Scripts/package_app.sh release >/dev/null
codesign --verify --deep --strict "$APP" || fail "the signed app fails verification"
echo "  $VERSION ($BUILD_NUMBER), $(du -sh "$APP" | cut -f1)"

step "Notarizing"
rm -rf "$OUT"
mkdir -p "$SPARKLE_DIR"
# ditto keeps the bundle's symlinks. zip does not, and that breaks the signature.
ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
xcrun notarytool submit "$OUT/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
spctl -a -t exec -vv "$APP" 2>&1 | sed 's/^/  /'

ditto -c -k --keepParent "$APP" "$SPARKLE_ZIP"
cp "$SPARKLE_ZIP" "$STABLE_ZIP"

step "Writing the appcast"
"$SPARKLE_BIN/generate_appcast" \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --link "https://github.com/$REPO" \
  --maximum-versions 5 \
  -o appcast.xml \
  "$SPARKLE_DIR"
grep -q "sparkle:edSignature" appcast.xml || fail "the appcast has no EdDSA signature"

step "Publishing"
git add version.env appcast.xml
git commit -q -m "Release $VERSION"
git tag -a "$TAG" -m "Telemetry $VERSION"
git push -q origin main "$TAG"

PREVIOUS_TAG="$(git describe --tags --abbrev=0 "$TAG^" 2>/dev/null || true)"
{
  echo '```sh'
  echo "curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash"
  echo '```'
  echo
  git log --no-merges --pretty='- %s' ${PREVIOUS_TAG:+"$PREVIOUS_TAG.."}"$TAG^"
} > "$OUT/notes.md"
gh release create "$TAG" "$SPARKLE_ZIP" "$STABLE_ZIP" appcast.xml \
  --title "Telemetry $VERSION" --notes-file "$OUT/notes.md"

step "Done"
gh release view "$TAG" --json url -q .url
