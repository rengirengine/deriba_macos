#!/bin/sh
# Creates the disk image for the website and Homebrew. Unlike the version for the App Store, this app does
# not have a sandbox, can make all repairs and contains the command line.
#
#   VERSION=1.0.0 Website/build.sh ../deriba_cli/dist/deriba-1.0.0-darwin-arm64 dist
#
# The first argument is the directory of a release archive (see wiki/developers/release.md in deriba_cli),
# and the second one is the directory for the disk image.
#
# SIGNING_IDENTITY is the certificate, such as "Developer ID Application: Name (TEAMID)". NOTARY_KEY_PATH,
# NOTARY_KEY_ID and NOTARY_ISSUER_ID specify the API key for the notarization. Without the certificate and
# the notarization, macOS blocks the app on other Macs.
set -eu
if [ $# -ne 2 ]; then
  echo "usage: VERSION=1.0.0 build.sh ARCHIVE_DIRECTORY OUTPUT_DIRECTORY" >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
archive=$(cd "$1" && pwd)
mkdir -p "$2"
output=$(cd "$2" && pwd)
cli=${DERIBA_ROOT:-$root/../deriba_cli}
version=$("$archive/bin/deriba" version | sed -n 's/^deriba \([^ ]*\) .*/\1/p')
if [ "$version" != "${VERSION:?VERSION is not set}" ]; then
  echo "the archive contains version $version, not $VERSION" >&2
  exit 1
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/deriba-website.XXXXXX")
trap 'rm -rf "$work"' EXIT

# With DERIBA_EDITION=website, the project does not embed the login agent of the App Store app.
if ! xcodebuild -project "$root/AppStore/Deriba.xcodeproj" -scheme Deriba -configuration Release \
  -derivedDataPath "${DERIVED_DATA:-$work/xcode}" DERIBA_EDITION=website MARKETING_VERSION="$version" \
  CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$work/products" build >"$work/log" 2>&1; then
  grep -E 'error:' "$work/log" >&2 || tail -20 "$work/log" >&2
  exit 1
fi
mkdir "$work/image"
app="$work/image/Deriba.app"
ditto "$work/products/Deriba.app" "$app"

# The e-mail after a purchase contains a link such as deriba://license/KEY. Only this version registers the
# scheme, because the App Store does not allow license keys.
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes array" -c "Add :CFBundleURLTypes:0:CFBundleURLName string $(
  /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist"
)" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string deriba" \
  "$app/Contents/Info.plist"

# If deriba checks licenses, the app must contain a link to the shop.
case $(/usr/libexec/PlistBuddy -c "Print :DeribaWebsite" "$app/Contents/Info.plist") in
"" | *[!A-Za-z0-9.-]*)
  if [ "$(XDG_CONFIG_HOME="$work" XDG_DATA_HOME="$work" XDG_STATE_HOME="$work" "$archive/bin/deriba" license --json |
    plutil -extract state raw -)" != unlimited ]; then
    echo "deriba checks licenses, so set DERIBA_WEBSITE in AppStore/Local.xcconfig to the domain of the shop, such as example.com" >&2
    exit 1
  fi
  ;;
esac

programs="$app/Contents/Resources/deriba"
mkdir "$programs"
cp -R "$archive/bin" "$archive/lib" "$programs/"
sh "$cli/contrib/release/sign-macos.sh" "$programs"
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$app/Contents/Info.plist")
sh "$cli/contrib/release/macos-minimum.sh" "$programs" "${MACOS_MINIMUM-$minimum}"
timestamp=--timestamp
if [ "${SIGNING_IDENTITY:--}" = - ]; then
  timestamp=--timestamp=none
fi
codesign --force --options runtime "$timestamp" --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"

ln -s /Applications "$work/image/Applications"
image="$output/Deriba-$version.dmg"
rm -f "$image"
hdiutil create -quiet -volname Deriba -srcfolder "$work/image" -format ULMO "$image"
if [ "${SIGNING_IDENTITY:--}" != - ]; then
  codesign --timestamp --sign "$SIGNING_IDENTITY" "$image"
fi
if [ -n "${NOTARY_KEY_PATH:-}" ]; then
  xcrun notarytool submit "$image" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait
  xcrun stapler staple "$image"
fi
echo "Created $image."
