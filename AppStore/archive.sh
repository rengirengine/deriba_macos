#!/bin/sh
# Creates the package for the App Store in AppStore/build:
#
#   AppStore/archive.sh [--upload] [BUILD_NUMBER]
#
# If certificates, profiles or programs are missing on this Mac, the script lists them and stops. App Store
# Connect accepts each build number of a version once. The default is the number of commits.
#
# --upload sends the build to App Store Connect and does not create a package. NOTARY_KEY_PATH (an absolute
# path), NOTARY_KEY_ID and NOTARY_ISSUER_ID specify the API key, as in Website/build.sh. Without them, Xcode
# uses the account in its settings.
set -eu
cd "$(dirname "$0")"

fail() {
  echo "$1" >&2
  exit 1
}

destination=export
if [ "${1:-}" = --upload ]; then
  destination=upload
  shift
fi
build=${1:-}
if [ -z "$build" ]; then
  if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
    fail "This copy of the repository does not have all commits. Enter the build number as an argument."
  fi
  build=$(git rev-list --count HEAD)
fi
case $build in
*[!0-9]*) fail "The build number $build is not a whole number." ;;
esac

settings=$(xcodebuild -project Deriba.xcodeproj -scheme Deriba -configuration Release -showBuildSettings 2>/dev/null) ||
  fail "Xcode cannot read the project. Run \`xcodebuild -list\` in AppStore to see the reason."
setting() {
  echo "$settings" | sed -n "s/^ *$1 = //p" | head -1
}
team=$(setting DEVELOPMENT_TEAM)
identifier=$(setting PRODUCT_BUNDLE_IDENTIFIER)
website=$(setting DERIBA_WEBSITE)
minimum=$(setting MACOSX_DEPLOYMENT_TARGET)
version=$(setting MARKETING_VERSION)
cli=$(setting DERIBA_ROOT)

work=$(mktemp -d "${TMPDIR:-/tmp}/deriba-archive.XXXXXX")
trap 'rm -rf "$work"' EXIT

read_profile() {
  plutil -extract "$1" raw "$work/profile" 2>/dev/null
}
# find_profile prints the UUID of the profile for the App Store. Profiles of other types contain the key
# ProvisionedDevices or ProvisionsAllDevices.
find_profile() {
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for file in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.provisionprofile \
    "$HOME/Library/MobileDevice/Provisioning Profiles"/*.provisionprofile; do
    [ -f "$file" ] && security cms -D -i "$file" >"$work/profile" 2>/dev/null || continue
    if [ "$(read_profile 'Entitlements.com\.apple\.application-identifier')" = "$team.$identifier" ] &&
      ! read_profile ProvisionedDevices >/dev/null && ! read_profile ProvisionsAllDevices >/dev/null &&
      [ "$(read_profile ExpirationDate)" \> "$now" ]; then
      read_profile UUID
      return
    fi
  done
}

missing() {
  echo "- $1" >>"$work/missing"
}
profile=
if [ -z "$team" ]; then
  missing "The team: set DEVELOPMENT_TEAM in AppStore/Local.xcconfig to the team ID of your Apple Developer account."
else
  identities=$(security find-identity -v)
  case $identities in
  *"Apple Distribution: "*"($team)"*) ;;
  *) missing "The certificate of the app: create \"Apple Distribution\" in Xcode > Settings > Accounts > Manage Certificates." ;;
  esac
  case $identities in
  *"Mac Developer Installer: "*"($team)"* | *"Mac Installer Distribution: "*"($team)"*) ;;
  *) missing "The certificate of the package: create \"Mac Installer Distribution\" in Xcode > Settings > Accounts > Manage Certificates." ;;
  esac
  profile=$(find_profile)
  if [ -z "$profile" ]; then
    missing "The provisioning profile: create one of the type \"Mac App Store Connect\" for $identifier at developer.apple.com, and open the file."
  fi
fi
case $website in
"" | *[!A-Za-z0-9.-]*)
  missing "The website: set DERIBA_WEBSITE in AppStore/Local.xcconfig to its domain, such as example.com. The app contains a link to its page about privacy."
  ;;
esac
daemon="$cli/lib/deriba/deribad"
if [ ! -x "$cli/bin/deriba" ] || [ ! -x "$daemon/bin/deribad" ]; then
  missing "The programs of Deriba: run \`make build\` in $cli."
# If deriba checked licenses, it would not accept a purchase in the App Store.
elif [ "$(XDG_CONFIG_HOME="$work" XDG_DATA_HOME="$work" XDG_STATE_HOME="$work" "$cli/bin/deriba" license --json |
  plutil -extract state raw - 2>/dev/null)" != unlimited ]; then
  missing "The programs of Deriba without licenses: run \`make build\` in $cli without DERIBA_LICENSE_PUBLIC_KEY."
elif ! sh "$cli/contrib/release/macos-minimum.sh" "$daemon/bin" "$minimum" >/dev/null; then
  missing "The recorder for macOS $minimum: the programs in $cli require a newer macOS."
fi
if [ -f "$work/missing" ]; then
  echo "The archive for the App Store requires:" >&2
  cat "$work/missing" >&2
  exit 1
fi

# run prints the errors of Xcode if the build fails.
run() {
  if ! xcodebuild "$@" >"$work/log" 2>&1; then
    grep -E 'error:' "$work/log" >&2 || tail -20 "$work/log" >&2
    exit 1
  fi
}

mkdir -p build
name="Deriba-$version-$build"
archive="build/$name.xcarchive"
rm -rf "$archive"
echo "Archiving Deriba $version ($build)."
# The automatic signing of the project does not support distribution certificates.
run -project Deriba.xcodeproj -scheme Deriba -configuration Release -destination generic/platform=macOS \
  -archivePath "$archive" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  PROVISIONING_PROFILE_SPECIFIER="$profile" CURRENT_PROJECT_VERSION="$build" archive

app="$archive/Products/Applications/Deriba.app"
agent="$app/Contents/Helpers/DeribaAgent.app"
codesign --verify --deep --strict "$app" || fail "The signature of the app is not valid."
for bundle in "$app" "$agent"; do
  if ! codesign -d --entitlements - --xml "$bundle" 2>/dev/null | grep -q com.apple.security.app-sandbox; then
    fail "$(basename "$bundle") does not have a sandbox, which the App Store requires."
  fi
  if [ "$(plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist")" != "$build" ]; then
    fail "$(basename "$bundle") does not have the build number $build."
  fi
done

options="$work/ExportOptions.plist"
cp ExportOptions.plist "$options"
plutil -replace destination -string "$destination" "$options"
plutil -replace teamID -string "$team" "$options"
plutil -replace provisioningProfiles -json "{\"$identifier\": \"$profile\"}" "$options"
set -- -exportArchive -archivePath "$archive" -exportPath "build/$name" -exportOptionsPlist "$options"
if [ "$destination" = upload ] && [ -n "${NOTARY_KEY_PATH:-}" ]; then
  set -- "$@" -authenticationKeyPath "$NOTARY_KEY_PATH" -authenticationKeyID "$NOTARY_KEY_ID" \
    -authenticationKeyIssuerID "$NOTARY_ISSUER_ID"
fi
run "$@"
if [ "$destination" = upload ]; then
  echo "Uploaded Deriba $version ($build) to App Store Connect."
else
  echo "The package is in AppStore/build/$name."
fi
