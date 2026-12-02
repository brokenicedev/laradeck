#!/usr/bin/env bash
# Archive LaraDeck, export it signed with Developer ID, notarize it, create a DMG,
# sign it for Sparkle, add the release to appcast.xml and version.json, and
# publish a GitHub Release (tag v<version>) with the DMG, appcast.xml and version.json attached.
#
# The app reads both feeds from the latest GitHub Release, so the newest published release
# is always the feed:
#   Sparkle      https://github.com/<repo>/releases/latest/download/appcast.xml  (SUFeedURL in laradeck/Info.plist)
#   Soft check   https://github.com/<repo>/releases/latest/download/version.json (AppLinks.versionFeed)
# appcast.xml and version.json (repository root) are the source files: commit them. The script also
# copies them to website/ (gitignored, the laradeck.brokenice.it site): deploying them there is only
# needed for the site and for installs up to 1.1.1, which still read the feeds from the site.
#
# Prerequisites:
#   brew install create-dmg
#   Xcode signed in (Settings › Accounts) to the team in DEVELOPMENT_TEAM, with access to
#     a Developer ID Application certificate (cloud-managed or in the Keychain)
#   Notary credentials — either NOTARY_KEYCHAIN_PROFILE or NOTARY_APPLE_ID / NOTARY_TEAM_ID / NOTARY_PASSWORD
#     xcrun notarytool store-credentials laradeck-notary --apple-id … --team-id … --password <app-specific>
#     export NOTARY_KEYCHAIN_PROFILE=laradeck-notary
#   gh (GitHub CLI) logged in with push access to the repository; HEAD pushed to origin
#   Sparkle EdDSA private key: Keychain account "laradeck", or the file secrets/sparkle/ed25519-priv.key
#     (gitignored; the public key is SUPublicEDKey in laradeck/Info.plist)
#
# Version: MARKETING_VERSION / CURRENT_PROJECT_VERSION of the laradeck target in laradeck.xcodeproj.
#
# Usage:
#   Usual flow: in Xcode, Product › Archive, then Organizer › Distribute App › Direct Distribution
#   (signs with Developer ID and notarizes); export the app, then:
#   ./scripts/release-dmg.sh --app ~/Desktop/laradeck/laradeck.app --notes "What changed in this version"
#
#   Everything from the terminal (needs the notary credentials above):
#   ./scripts/release-dmg.sh --notes "What changed in this version"
#   ./scripts/release-dmg.sh --skip-build      # dist/LaraDeck.app already exported
#   ./scripts/release-dmg.sh --skip-notarize   # local testing only
#   ./scripts/release-dmg.sh --skip-sparkle    # DMG only, feeds untouched, nothing published
#   ./scripts/release-dmg.sh --skip-publish    # DMG + feeds, no GitHub Release
#   ./scripts/release-dmg.sh --draft           # GitHub Release as a draft (not served to the apps)
#
# Outputs:
#   dist/LaraDeck.app
#   dist/LaraDeck-<version>.dmg
#   appcast.xml             (new or updated <item> for the version — commit it)
#   version.json            (latest / build / notes / direct_url — commit it)
#   website/appcast.xml, website/version.json  (copies for the site, if website/ exists)
#   GitHub Release v<version>  (assets: LaraDeck-<version>.dmg, appcast.xml, version.json)

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/laradeck.xcodeproj"
SCHEME="laradeck"
APP_NAME="LaraDeck"
EXPORTED_APP_NAME="laradeck.app"
BUILD_DIR="$ROOT/build/release"
ARCHIVE_PATH="$BUILD_DIR/laradeck.xcarchive"
EXPORT_PATH="$BUILD_DIR/export"
DIST_DIR="$ROOT/dist"
APP_PATH="$DIST_DIR/$APP_NAME.app"

GITHUB_REPO="${GITHUB_REPO:-brokenicedev/laradeck}"
APPCAST_PATH="$ROOT/appcast.xml"
VERSION_JSON_PATH="$ROOT/version.json"
SITE_DIR="$ROOT/website"
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-laradeck}"
SPARKLE_KEY_FILE="${SPARKLE_KEY_FILE:-$ROOT/secrets/sparkle/ed25519-priv.key}"

SKIP_BUILD=0
SKIP_NOTARIZE=0
SKIP_SPARKLE=0
SKIP_PUBLISH=0
DRAFT=0
NOTES="${RELEASE_NOTES:-}"
SOURCE_APP=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-build) SKIP_BUILD=1 ;;
    --skip-notarize) SKIP_NOTARIZE=1 ;;
    --skip-sparkle) SKIP_SPARKLE=1; SKIP_PUBLISH=1 ;;
    --skip-publish) SKIP_PUBLISH=1 ;;
    --draft) DRAFT=1 ;;
    --notes)
      shift
      NOTES="${1:?--notes needs a text}"
      ;;
    --app)
      shift
      SOURCE_APP="${1:?--app needs the path of the app exported by Xcode}"
      ;;
    -h|--help)
      sed -n '2,46p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

if [[ "$SKIP_SPARKLE" -eq 0 && -z "$NOTES" ]]; then
  echo "Release notes are required for the feeds: --notes \"…\" (or RELEASE_NOTES=…), or use --skip-sparkle." >&2
  exit 1
fi

if ! command -v create-dmg >/dev/null 2>&1; then
  echo "create-dmg not found. Install with: brew install create-dmg" >&2
  exit 1
fi

if [[ "$SKIP_PUBLISH" -eq 0 ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "gh not found. Install with: brew install gh, then gh auth login (or use --skip-publish)." >&2
    exit 1
  fi
  if ! gh auth status >/dev/null 2>&1; then
    echo "gh is not logged in: run gh auth login (or use --skip-publish)." >&2
    exit 1
  fi
  # Ask GitHub (through gh, so no SSH needed) whether HEAD is on the repository's default branch.
  HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD)"
  DEFAULT_BRANCH="$(gh repo view "$GITHUB_REPO" --json defaultBranchRef -q .defaultBranchRef.name)"
  if ! gh api "repos/$GITHUB_REPO/compare/$DEFAULT_BRANCH...$HEAD_SHA" -q .status 2>/dev/null \
      | grep -qE '^(identical|behind)$'; then
    echo "HEAD ($HEAD_SHA) is not on GitHub's $DEFAULT_BRANCH: push it first, the release tag is created on this commit (or use --skip-publish)." >&2
    exit 1
  fi
fi

build_setting() {
  xcodebuild -showBuildSettings -project "$PROJECT" -target "$SCHEME" -configuration Release 2>/dev/null \
    | awk -F' = ' -v key=" $1" '$1 ~ key"$" { print $2; exit }'
}

VERSION="$(build_setting MARKETING_VERSION)"
BUILD="$(build_setting CURRENT_PROJECT_VERSION)"
TEAM_ID="$(build_setting DEVELOPMENT_TEAM)"
if [[ -z "$VERSION" || -z "$BUILD" || -z "$TEAM_ID" ]]; then
  echo "Could not read MARKETING_VERSION / CURRENT_PROJECT_VERSION / DEVELOPMENT_TEAM from $PROJECT." >&2
  exit 1
fi
DMG_NAME="$APP_NAME-${VERSION}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
TAG="v$VERSION"
DMG_URL="https://github.com/$GITHUB_REPO/releases/download/$TAG/$DMG_NAME"

build_and_export() {
  echo "→ Cleaning build output"
  rm -rf "$BUILD_DIR"
  mkdir -p "$BUILD_DIR" "$DIST_DIR"

  echo "→ Archiving Release build"
  xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE_PATH" \
    -quiet

  local export_options="$BUILD_DIR/ExportOptions.plist"
  cat >"$export_options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>signingStyle</key>
	<string>automatic</string>
</dict>
</plist>
EOF

  echo "→ Exporting Developer ID signed app (team $TEAM_ID)"
  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist "$export_options" \
    -allowProvisioningUpdates

  if [[ ! -d "$EXPORT_PATH/$EXPORTED_APP_NAME" ]]; then
    echo "Expected app not found at $EXPORT_PATH/$EXPORTED_APP_NAME" >&2
    exit 1
  fi
  rm -rf "$APP_PATH"
  ditto "$EXPORT_PATH/$EXPORTED_APP_NAME" "$APP_PATH"
}

notarize_app() {
  local zip_path="$BUILD_DIR/$APP_NAME-${VERSION}.zip"
  mkdir -p "$BUILD_DIR"
  echo "→ Creating zip for notarization"
  ditto -c -k --keepParent "$APP_PATH" "$zip_path"

  echo "→ Submitting to Apple notary service (this can take a few minutes)"
  if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
    xcrun notarytool submit "$zip_path" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
  else
    : "${NOTARY_APPLE_ID:?Set NOTARY_APPLE_ID or NOTARY_KEYCHAIN_PROFILE}"
    : "${NOTARY_TEAM_ID:?Set NOTARY_TEAM_ID or NOTARY_KEYCHAIN_PROFILE}"
    : "${NOTARY_PASSWORD:?Set NOTARY_PASSWORD (app-specific password) or NOTARY_KEYCHAIN_PROFILE}"
    xcrun notarytool submit "$zip_path" \
      --apple-id "$NOTARY_APPLE_ID" \
      --team-id "$NOTARY_TEAM_ID" \
      --password "$NOTARY_PASSWORD" \
      --wait
  fi

  echo "→ Stapling notarization ticket"
  xcrun stapler staple "$APP_PATH"
  spctl --assess --type execute --verbose "$APP_PATH"
}

create_dmg() {
  echo "→ Creating DMG with create-dmg"
  mkdir -p "$BUILD_DIR"
  rm -f "$DMG_PATH" "$DIST_DIR"/rw.*.dmg

  # Pack a folder that holds only the app: create-dmg writes its temporary image next to
  # the output (dist/), so packing dist/ itself would copy that image into the DMG.
  local stage_dir="$BUILD_DIR/dmg-stage"
  rm -rf "$stage_dir"
  mkdir -p "$stage_dir"
  ditto "$APP_PATH" "$stage_dir/$APP_NAME.app"

  create-dmg \
    --volname "$APP_NAME" \
    --window-pos 200 120 \
    --window-size 660 420 \
    --icon-size 110 \
    --icon "$APP_NAME.app" 170 210 \
    --hide-extension "$APP_NAME.app" \
    --app-drop-link 490 210 \
    "$DMG_PATH" \
    "$stage_dir/"

  rm -rf "$stage_dir"
}

find_sign_update() {
  if [[ -n "${SPARKLE_SIGN_UPDATE:-}" && -x "${SPARKLE_SIGN_UPDATE}" ]]; then
    echo "$SPARKLE_SIGN_UPDATE"
    return
  fi
  local candidate
  for candidate in \
    "$ROOT"/build/*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update \
    "$HOME"/Library/Developer/Xcode/DerivedData/laradeck-*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update; do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return
    fi
  done
  command -v sign_update 2>/dev/null || true
}

sign_for_sparkle() {
  local sign_update
  sign_update="$(find_sign_update)"
  if [[ -z "$sign_update" ]]; then
    echo "sign_update not found. Build the project once in Xcode (resolves Sparkle) or set SPARKLE_SIGN_UPDATE." >&2
    exit 1
  fi

  echo "→ Signing DMG for Sparkle" >&2
  local output
  if ! output="$("$sign_update" --account "$SPARKLE_ACCOUNT" "$DMG_PATH" 2>&1)"; then
    if [[ ! -f "$SPARKLE_KEY_FILE" ]]; then
      echo "$output" >&2
      echo "No Sparkle key: Keychain account \"$SPARKLE_ACCOUNT\" or $SPARKLE_KEY_FILE" >&2
      exit 1
    fi
    echo "→ Keychain key not found, using $SPARKLE_KEY_FILE" >&2
    output="$("$sign_update" --ed-key-file "$SPARKLE_KEY_FILE" "$DMG_PATH")"
  fi
  echo "$output"
}

update_appcast() {
  local length="$1" signature="$2"
  echo "→ Updating $APPCAST_PATH for $VERSION (build $BUILD)"
  python3 - "$APPCAST_PATH" "$VERSION" "$BUILD" "$length" "$signature" "$DMG_URL" "$NOTES" "$GITHUB_REPO" <<'PY_APPCAST'
import html, os, re, sys
from email.utils import formatdate
path, version, build, length, signature, url, notes, repo = sys.argv[1:9]
if os.path.exists(path):
    text = open(path, encoding="utf-8").read()
else:
    text = f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Laradeck</title>
    <link>https://github.com/{repo}/releases</link>
    <description>Laradeck updates</description>
    <language>en</language>
  </channel>
</rss>
'''
paragraphs = "".join(f"<p>{html.escape(line)}</p>" for line in notes.splitlines() if line.strip())
item = f'''    <item>
      <title>{version}</title>
      <pubDate>{formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{paragraphs}]]></description>
      <enclosure
        url="{url}"
        length="{length}"
        type="application/octet-stream"
        sparkle:edSignature="{signature}" />
    </item>
'''
# Replace the item for this version if it exists, otherwise add it as the first item.
existing = re.compile(rf"    <item>\s*<title>{re.escape(version)}</title>.*?</item>\n", re.DOTALL)
if existing.search(text):
    text = existing.sub(lambda _: item, text, count=1)
else:
    anchor = re.search(r"\n    <item>", text) or re.search(r"\n  </channel>", text)
    text = text[:anchor.start() + 1] + item + text[anchor.start() + 1:]
open(path, "w", encoding="utf-8").write(text)
PY_APPCAST
}

update_version_json() {
  echo "→ Updating $VERSION_JSON_PATH for $VERSION (build $BUILD)"
  python3 - "$VERSION_JSON_PATH" "$VERSION" "$BUILD" "$NOTES" "$DMG_URL" <<'PY_VERSION'
import json, os, sys
path, version, build, notes, url = sys.argv[1:6]
data = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {"mas_url": None, "min_os": "14.0"}
data.update({"latest": version, "build": int(build), "notes": " ".join(notes.split()), "direct_url": url})
ordered = {k: data[k] for k in ("latest", "build", "notes", "direct_url", "mas_url", "min_os") if k in data}
ordered.update({k: v for k, v in data.items() if k not in ordered})
with open(path, "w", encoding="utf-8") as f:
    json.dump(ordered, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY_VERSION
}

publish_github_release() {
  local commit
  commit="$(git -C "$ROOT" rev-parse HEAD)"
  if gh release view "$TAG" --repo "$GITHUB_REPO" >/dev/null 2>&1; then
    echo "→ GitHub Release $TAG exists: replacing its assets"
    gh release upload "$TAG" "$DMG_PATH" "$APPCAST_PATH" "$VERSION_JSON_PATH" --repo "$GITHUB_REPO" --clobber
  else
    echo "→ Creating GitHub Release $TAG on $GITHUB_REPO"
    local flags=(--repo "$GITHUB_REPO" --target "$commit" --title "$APP_NAME $VERSION" --notes "$NOTES")
    if [[ "$DRAFT" -eq 1 ]]; then flags+=(--draft); else flags+=(--latest); fi
    gh release create "$TAG" "$DMG_PATH" "$APPCAST_PATH" "$VERSION_JSON_PATH" "${flags[@]}"
  fi
}

use_exported_app() {
  local source="${SOURCE_APP%/}"
  if [[ ! -d "$source" ]]; then
    echo "App not found: $source" >&2
    exit 1
  fi
  echo "→ Checking $source"
  if ! xcrun stapler validate "$source" >/dev/null 2>&1; then
    echo "$source has no notarization ticket: in Xcode use Distribute App › Direct Distribution and wait for" >&2
    echo "the notarization to finish before exporting (or run without --app to notarize from here)." >&2
    exit 1
  fi
  spctl --assess --type execute "$source"
  local app_version app_build
  app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source/Contents/Info.plist")"
  app_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source/Contents/Info.plist")"
  if [[ "$app_version" != "$VERSION" || "$app_build" != "$BUILD" ]]; then
    echo "The app is $app_version ($app_build) but the project is $VERSION ($BUILD): archive again or fix the version." >&2
    exit 1
  fi
  # Already the app in dist/: compare the files, not the names (APFS ignores case, so
  # dist/laradeck.app IS dist/LaraDeck.app and deleting one would delete the source).
  if [[ -e "$APP_PATH" && "$source" -ef "$APP_PATH" ]]; then
    return
  fi
  mkdir -p "$DIST_DIR"
  rm -rf "$APP_PATH"
  ditto "$source" "$APP_PATH"
}

echo "$APP_NAME release DMG — version $VERSION (build $BUILD)"

if [[ -n "$SOURCE_APP" ]]; then
  use_exported_app
  SKIP_NOTARIZE=1
elif [[ "$SKIP_BUILD" -eq 0 ]]; then
  build_and_export
elif [[ ! -d "$APP_PATH" ]]; then
  echo "Expected $APP_PATH — run without --skip-build." >&2
  exit 1
else
  DIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
  DIST_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PATH/Contents/Info.plist")"
  if [[ "$DIST_VERSION" != "$VERSION" || "$DIST_BUILD" != "$BUILD" ]]; then
    echo "$APP_PATH is $DIST_VERSION ($DIST_BUILD) but the project is $VERSION ($BUILD): export it again." >&2
    exit 1
  fi
fi

if [[ "$SKIP_NOTARIZE" -eq 0 ]]; then
  if xcrun stapler validate "$APP_PATH" >/dev/null 2>&1; then
    echo "→ $APP_PATH is already notarized (stapled ticket found)"
  else
    notarize_app
  fi
fi

create_dmg

if [[ "$SKIP_SPARKLE" -eq 0 ]]; then
  SIGN_OUTPUT="$(sign_for_sparkle)"
  LENGTH="$(sed -n 's/.*length="\([0-9]*\)".*/\1/p' <<<"$SIGN_OUTPUT" | head -1)"
  SIGNATURE="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<<"$SIGN_OUTPUT" | head -1)"
  if [[ -z "$LENGTH" || -z "$SIGNATURE" ]]; then
    echo "Could not parse sign_update output: $SIGN_OUTPUT" >&2
    exit 1
  fi
  update_appcast "$LENGTH" "$SIGNATURE"
  update_version_json
  if [[ -d "$SITE_DIR" ]]; then
    echo "→ Copying the feeds to $SITE_DIR (deploy them to the site for installs up to 1.1.1)"
    cp -f "$APPCAST_PATH" "$VERSION_JSON_PATH" "$SITE_DIR/"
  fi
fi

if [[ "$SKIP_PUBLISH" -eq 0 ]]; then
  publish_github_release
fi

echo
echo "Done."
echo "  App: $APP_PATH"
echo "  DMG: $DMG_PATH"
if [[ "$SKIP_SPARKLE" -eq 0 ]]; then
  echo "  Feeds: $APPCAST_PATH, $VERSION_JSON_PATH (commit them)"
fi
if [[ "$SKIP_PUBLISH" -eq 0 ]]; then
  echo "  Release: https://github.com/$GITHUB_REPO/releases/tag/$TAG"
  if [[ "$DRAFT" -eq 1 ]]; then
    echo "  It's a draft: publish it on GitHub to serve the update to the apps."
  fi
fi
