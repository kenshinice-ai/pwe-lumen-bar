#!/bin/bash
#
# Build, sign and package PWE Lumen Bar as a distributable .dmg.
#
#   ./scripts/package.sh                 build + sign + dmg
#   ./scripts/package.sh --notarize      also submit to Apple and staple the ticket
#   ./scripts/package.sh --skip-checks   skip the pre-flight self-check
#
# Signing identity is picked automatically:
#   1. "Developer ID Application: …"  → distributable, notarisable   (what you want)
#   2. anything else                  → refused; a menu bar app that Gatekeeper
#                                       blocks is not worth the download
#
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="PWE Lumen Bar"
TEAM_ID="2SQV3H5MH9"
PROFILE="${NOTARY_PROFILE:-PWE_NOTARY}"
VERSION="$(./scripts/version.sh)"

# Everything that carries a signature is assembled outside the repository:
# iCloud Drive re-attaches com.apple.FinderInfo to anything inside it, and
# codesign refuses to verify a bundle that has it. Only the finished disk image
# comes back into dist/.
WORK="${TMPDIR:-/tmp}/pwelumenbar-release"
# Where build-app.sh assembles the bundle. Same reason it is not in the repository:
# iCloud's file provider stamps com.apple.FinderInfo on anything it manages, and
# codesign will not sign or verify a bundle that carries it.
BUILT="${TMPDIR:-/tmp}/pwelumenbar-build/$APP_NAME.app"
STAGE="$WORK/stage"
DIST_DIR="dist"
DMG="$DIST_DIR/$APP_NAME $VERSION.dmg"

NOTARIZE=0
SKIP_CHECKS=0
for arg in "$@"; do
  case "$arg" in
    --notarize)    NOTARIZE=1 ;;
    --skip-checks) SKIP_CHECKS=1 ;;
    *) echo "✗ unknown option: $arg"; exit 1 ;;
  esac
done

# ---------------------------------------------------------------- build

echo "▸ Building $APP_NAME $VERSION…"
./scripts/build-app.sh >/dev/null
APP="$BUILT"
[[ -d "$APP" ]] || { echo "✗ $APP not found"; exit 1; }
# A clone without ../sparkle-deps.sh builds without the updater. Fine to run, not to hand out: those
# copies would never hear of a fix.
[[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]] \
  || { echo "✗ this build has no updater (../sparkle-deps.sh is missing) — not packaging"; exit 1; }

# ---------------------------------------------------------------- pre-flight
#
# This app stands on private symbols resolved at run time. `compat` is the
# self-check that says whether they all still exist on the machine doing the
# packaging — if one has gone missing, the build in front of you is not a
# release, it is a bug report.

# Some files exist in more than one of the PWE apps, with nowhere shared to put them. This tells
# when a fix reached one copy and not the others. Skipped quietly when the script is not beside
# this repository.
if [[ -x ../check-shared-sources.py ]]; then
  echo "== shared sources =========================================="
  ../check-shared-sources.py || exit 1
fi

# iCloud writes "Forecast 2.swift" beside "Forecast.swift" and nothing warns; a published tag
# once carried fourteen of them. Same "skip quietly when absent" rule as above.
if [[ -x ../check-icloud-copies.py ]]; then
  ../check-icloud-copies.py . || exit 1
fi

if [[ "$SKIP_CHECKS" == "0" ]]; then
  # The decisions about whether a display may be switched off, and whether one that was
  # is still off, are the ones that can lose a screen. They are tested; a release that
  # fails them does not get built into a disk image.
  echo "▸ Pre-flight: the tests…"
  swift test --scratch-path "${TMPDIR:-/tmp}/pwelumenbar-test" > "${TMPDIR:-/tmp}/pwelumenbar-tests.log" 2>&1 || {
    echo "✗ The tests failed — not packaging."
    tail -30 "${TMPDIR:-/tmp}/pwelumenbar-tests.log"; exit 1; }
  grep -E "Test run with" "${TMPDIR:-/tmp}/pwelumenbar-tests.log" | sed 's/^/    /'

  echo "▸ Pre-flight: the private interfaces…"
  REPORT="$("$APP/Contents/Resources/pwelumenctl" compat 2>&1)"
  if grep -qi "missing" <<<"$REPORT"; then
    echo "✗ Some private symbols did not resolve on this Mac — not packaging."
    echo "$REPORT" | sed 's/^/    /'
    exit 1
  fi
  echo "$REPORT" | tail -3 | sed 's/^/    /'

  # The update check is the only outgoing request this app makes, and what it does not send is
  # printed in Settings and on the download page. Gate that promise before anything ships.
  echo "▸ Pre-flight: what the update check sends…"
  if ! "$APP/Contents/Resources/pwelumenctl" updatecheck > /tmp/pwelumen-updatecheck.txt 2>&1; then
    echo "✗ The update check self-test failed — not packaging."
    sed 's/^/    /' /tmp/pwelumen-updatecheck.txt
    exit 1
  fi
  tail -2 /tmp/pwelumen-updatecheck.txt | sed 's/^/    /'
fi

# ---------------------------------------------------------------- sign

IDENTITY="$(security find-identity -v -p codesigning \
  | grep "Developer ID Application" | grep -v CSSMERR | head -1 \
  | sed -E 's/.*"(.*)".*/\1/' || true)"

if [[ -z "$IDENTITY" ]]; then
  cat <<'WARN'
✗ No "Developer ID Application" identity in the keychain.

  A disk image signed any other way is blocked by Gatekeeper on every Mac but
  this one, and cannot be notarised. To fix it you need the PRIVATE KEY that
  matches the certificate — the certificate alone is not enough:

    a) On the Mac where the CSR was created: Keychain Access → find
       "Developer ID Application: Li Liu (2SQV3H5MH9)" → right-click → Export
       → .p12 → copy here → double-click; or

    b) Revoke it at developer.apple.com → Certificates, then on THIS Mac:
       Keychain Access → Certificate Assistant → Request a Certificate From a
       Certificate Authority → "Saved to disk" → upload the CSR → download the
       .cer → double-click.
WARN
  exit 1
fi

echo "▸ Signing identity : $IDENTITY"
# The command line tool ships inside the bundle, and it has to be signed in its
# own right — inside out, nested code first.
#
# `Contents/Resources` is not one of the locations codesign treats as nested
# code, so signing only the bundle seals pwelumenctl as a *resource* and leaves
# the Mach-O inside it unsigned. Nothing local complains; notarisation rejects
# the whole submission with three errors about that one file (no Developer ID,
# no secure timestamp, no hardened runtime).
codesign --force --options runtime --timestamp --sign "$IDENTITY" \
  "$APP/Contents/Resources/pwelumenctl"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | sed 's/^/    /'

# ---------------------------------------------------------------- notarise the app
#
# The app is notarised and stapled BEFORE it goes into the disk image, so the
# copy a customer drags to /Applications carries its own ticket — first launch
# then passes Gatekeeper even with no internet. The image is notarised
# separately below, so the download itself also verifies.

if [[ "$NOTARIZE" == "1" ]]; then
  echo "▸ Submitting the app to Apple (profile: $PROFILE)…"
  APP_ZIP="$WORK/notarize-app.zip"
  mkdir -p "$WORK"
  ditto -c -k --keepParent "$APP" "$APP_ZIP"
  # notarytool exits 0 even when Apple rejects the submission — "Invalid" is a
  # status, not an error — so the status has to be read out of the output. The
  # first release was rejected this way and the failure only surfaced two steps
  # later, in stapler.
  SUBMIT="$(xcrun notarytool submit "$APP_ZIP" --keychain-profile "$PROFILE" --wait 2>&1)"
  echo "$SUBMIT" | sed 's/^/    /'
  rm -f "$APP_ZIP"
  if ! grep -q "status: Accepted" <<<"$SUBMIT"; then
    ID="$(grep -m1 "  id: " <<<"$SUBMIT" | awk '{print $2}')"
    echo "✗ Apple did not accept the app. What it objected to:"
    xcrun notarytool log "$ID" --keychain-profile "$PROFILE" 2>&1 | sed 's/^/    /'
    exit 1
  fi
  echo "▸ Stapling the app…"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
fi

# ---------------------------------------------------------------- dmg

echo "▸ Building the disk image…"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE" "$DIST_DIR"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# A first-run note inside the image itself. "I installed it and nothing
# happened" is the single most common report a menu bar app gets, and the disk
# image window is the last place we can answer it before the customer is on
# their own.
cp scripts/read-me-first.txt "$STAGE/Read Me First.txt"
cp LICENSE "$STAGE/LICENSE.txt"
# LICENSE points at these two, so they have to be beside it.
mkdir "$STAGE/Third-party licences"
cp THIRD-PARTY-NOTICES.md "$STAGE/Third-party licences/THIRD-PARTY-NOTICES.md"
cp "$APP/Contents/Resources/Sparkle-LICENSE.txt" "$STAGE/Third-party licences/Sparkle-LICENSE.txt"
grep -q "Sparkle" "$STAGE/Third-party licences/THIRD-PARTY-NOTICES.md" \
  && [[ -s "$STAGE/Third-party licences/Sparkle-LICENSE.txt" ]] \
  || { echo "✗ the image would ship Sparkle without its licence — not packaging"; exit 1; }

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  "$WORK/image.dmg" > /dev/null

# The image is signed too, so the download itself carries a valid signature.
codesign --force --sign "$IDENTITY" --timestamp "$WORK/image.dmg"

if [[ "$NOTARIZE" == "1" ]]; then
  echo "▸ Submitting the disk image to Apple…"
  SUBMIT="$(xcrun notarytool submit "$WORK/image.dmg" --keychain-profile "$PROFILE" --wait 2>&1)"
  echo "$SUBMIT" | sed 's/^/    /'
  if ! grep -q "status: Accepted" <<<"$SUBMIT"; then
    ID="$(grep -m1 "  id: " <<<"$SUBMIT" | awk '{print $2}')"
    echo "✗ Apple did not accept the disk image."
    xcrun notarytool log "$ID" --keychain-profile "$PROFILE" 2>&1 | sed 's/^/    /'
    exit 1
  fi
  xcrun stapler staple "$WORK/image.dmg"
  xcrun stapler validate "$WORK/image.dmg"
fi

cp "$WORK/image.dmg" "$DMG"
rm -rf "$STAGE" "$WORK/image.dmg"

echo
echo "▸ $DMG"
echo "    $(du -h "$DMG" | cut -f1)   sha256 $(shasum -a 256 "$DMG" | cut -c1-16)…"
if [[ "$NOTARIZE" == "1" ]]; then
  echo
  # What is inside the app, which Gatekeeper does not ask (../ship-check.sh, shared by the PWE apps;
  # the pwe-release skill's step 5). A failure stops here, before anything is tagged or uploaded.
  [[ -x ../ship-check.sh ]] || { echo "✗ ../ship-check.sh not found — it gates the release"; exit 1; }
  ../ship-check.sh "$APP" --profile scripts/ship-check.profile --source Sources

  # Sparkle's signature over the finished image (07 TOOLS/AUTO-UPDATE.md §2 step 7). The private
  # key stays in the login keychain under the account pwe-tools; without --account, sign_update
  # would use another key, and installed copies would refuse the update.
  echo
  echo "▸ Signing the image for Sparkle…"
  SPARKLE_SIG="$("$(zsh ../sparkle-deps.sh)/bin/sign_update" --account pwe-tools "$DMG")" \
    || { echo "✗ sign_update failed — the site cannot offer this image as an update"; exit 1; }
  [[ "$SPARKLE_SIG" == *'sparkle:edSignature="'*'" length="'* ]] \
    || { echo "✗ sign_update printed no signature: $SPARKLE_SIG"; exit 1; }
  echo "    $SPARKLE_SIG"
  echo "    CFBundleVersion $(defaults read "$APP/Contents/Info" CFBundleVersion)"
  echo "    Give these three to the tools-site session for updates/lumenbar.xml (AUTO-UPDATE.md §3)."
fi
if [[ "$NOTARIZE" == "0" ]]; then
  echo
  echo "  Not notarised. Gatekeeper will warn on other Macs until you run:"
  echo "      ./scripts/package.sh --notarize"
fi
