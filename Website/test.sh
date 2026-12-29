#!/bin/sh
# Checks the app in a disk image of Website/build.sh without installing it or starting the recorder.
#
#   Website/test.sh DISK_IMAGE
set -eu
image=$1
work=$(mktemp -d "${TMPDIR:-/tmp}/website-test.XXXXXX")
trap 'hdiutil detach -quiet -force "$work/volume" 2>/dev/null; rm -rf "$work"' EXIT
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/volume" "$image"
app="$work/volume/Deriba.app"
[ "$(readlink "$work/volume/Applications")" = /Applications ]
codesign --verify --deep --strict "$app"
if codesign -d --entitlements - "$app" 2>/dev/null | grep -q app-sandbox; then
  echo "the app has a sandbox, which prevents repairs" >&2
  exit 1
fi
if [ -e "$app/Contents/Helpers" ]; then
  echo "the app contains the login agent of the App Store" >&2
  exit 1
fi
scheme=$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:0:CFBundleURLSchemes:0" "$app/Contents/Info.plist" 2>/dev/null || true)
if [ "$scheme" != deriba ]; then
  echo "the app does not open license links" >&2
  exit 1
fi
programs="$app/Contents/Resources/deriba"
"$programs/bin/deriba" version
app_version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
if ! "$programs/bin/deriba" version | grep -q "^deriba $app_version "; then
  echo "the app has version $app_version, but its recorder has a different version" >&2
  exit 1
fi
"$programs/lib/deriba/deribad/bin/deribad" version
echo "the test of the disk image passed"
