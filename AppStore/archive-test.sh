#!/bin/sh
# Tests archive.sh with replacements for Xcode, the keychain and codesign. The test does not require a
# developer account.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/archive-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/AppStore" "$work/cli/bin" "$work/cli/contrib/release" "$work/cli/lib/deriba/deribad/bin"
cp "$here/archive.sh" "$here/ExportOptions.plist" "$work/AppStore/"
export HOME="$work/home" PATH="$work/bin:$PATH" WORK="$work"
export TEAM=ABCDE12345 WEBSITE=example.com SANDBOX=com.apple.security.app-sandbox LICENSE=unlimited

cat >"$work/bin/xcodebuild" <<'END'
#!/bin/sh
case $* in
*-showBuildSettings*)
  printf '    %s\n' "DEVELOPMENT_TEAM = $TEAM" "DERIBA_WEBSITE = $WEBSITE" "DERIBA_ROOT = $WORK/cli" \
    "PRODUCT_BUNDLE_IDENTIFIER = org.example.Deriba" "MACOSX_DEPLOYMENT_TARGET = 26.0" "MARKETING_VERSION = 1.0"
  ;;
*-exportArchive*)
  echo "$*" >"$WORK/export"
  while [ "$1" != -exportOptionsPlist ]; do shift; done
  cp "$2" "$WORK/options.plist"
  ;;
*)
  echo "$*" >"$WORK/archive"
  for argument; do
    case $argument in CURRENT_PROJECT_VERSION=*) build=${argument#*=} ;; esac
  done
  while [ "$1" != -archivePath ]; do shift; done
  app="$2/Products/Applications/Deriba.app"
  for bundle in "$app" "$app/Contents/Helpers/DeribaAgent.app"; do
    mkdir -p "$bundle/Contents"
    plutil -create xml1 "$bundle/Contents/Info.plist"
    plutil -insert CFBundleVersion -string "$build" "$bundle/Contents/Info.plist"
  done
  ;;
esac
END
cat >"$work/bin/security" <<'END'
#!/bin/sh
case $1 in
find-identity) cat "$WORK/identities" ;;
cms) cat "$4" ;;
esac
END
cat >"$work/bin/codesign" <<'END'
#!/bin/sh
echo "$SANDBOX"
END
cat >"$work/bin/git" <<'END'
#!/bin/sh
case $1 in rev-parse) echo false ;; rev-list) echo 321 ;; esac
END
chmod +x "$work/bin"/*

# make_ready creates the certificates, profiles and programs that archive.sh requires.
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
make_ready() {
  printf '1) A "%s: Name (%s)"\n' "Apple Distribution" "$TEAM" "3rd Party Mac Developer Installer" "$TEAM" >"$work/identities"
  mkdir -p "$profiles"
  for name in store old development; do
    file="$profiles/$name.provisionprofile"
    plutil -create xml1 "$file"
    plutil -insert UUID -string "$name" "$file"
    plutil -insert ExpirationDate -date 2099-01-01T00:00:00Z "$file"
    plutil -insert Entitlements -json "{\"com.apple.application-identifier\": \"$TEAM.org.example.Deriba\"}" "$file"
  done
  plutil -replace ExpirationDate -date 2020-01-01T00:00:00Z "$profiles/old.provisionprofile"
  plutil -insert ProvisionedDevices -json '["A"]' "$profiles/development.provisionprofile"
  cat >"$work/cli/bin/deriba" <<'END'
#!/bin/sh
[ "$*" = "license --json" ] && [ -w "$XDG_STATE_HOME" ] && echo "{\"state\": \"$LICENSE\"}"
END
  chmod +x "$work/cli/bin/deriba"
  cp "$work/cli/bin/deriba" "$work/cli/lib/deriba/deribad/bin/deribad"
  echo "exit 0" >"$work/cli/contrib/release/macos-minimum.sh"
}

archive() {
  rm -f "$work/archive" "$work/export"
  sh "$work/AppStore/archive.sh" "$@" >"$work/output" 2>&1
}
stop() {
  echo "archive-test.sh: $1" >&2
  cat "$work/output" >&2
  exit 1
}
# expect_failure checks that archive.sh stops before the build and lists exactly these missing items.
expect_failure() {
  if archive; then
    stop "the archive succeeded without: $*"
  fi
  [ ! -e "$work/archive" ] || stop "Xcode ran although this was missing: $*"
  [ "$(grep -c '^- ' "$work/output")" = $# ] || stop "the output does not have $# lines"
  for text; do
    grep -q "^- $text: " "$work/output" || stop "the output does not name: $text"
  done
}

: >"$work/identities"
(export TEAM='' WEBSITE=https: && expect_failure "The team" "The website" "The programs of Deriba")
expect_failure "The certificate of the app" "The certificate of the package" "The provisioning profile" "The programs of Deriba"
make_ready
echo "exit 1" >"$work/cli/contrib/release/macos-minimum.sh"
rm "$profiles/store.provisionprofile"
expect_failure "The provisioning profile" "The recorder for macOS 26.0"
(export LICENSE=trial && expect_failure "The provisioning profile" "The programs of Deriba without licenses")

make_ready
archive || stop "the archive failed"
for text in CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Apple Distribution" PROVISIONING_PROFILE_SPECIFIER=store CURRENT_PROJECT_VERSION=321; do
  grep -q "$text" "$work/archive" || stop "the archive lacks $text"
done
option() {
  plutil -extract "$1" raw "$work/options.plist"
}
[ "$(option destination)" = export ] || stop "a call without --upload uploads the build"
[ "$(option teamID)" = "$TEAM" ] || stop "the export has another team"
[ "$(option 'provisioningProfiles.org\.example\.Deriba')" = store ] || stop "the export has another profile"

(export NOTARY_KEY_PATH=/key NOTARY_KEY_ID=id NOTARY_ISSUER_ID=issuer && archive --upload 7) || stop "the upload failed"
[ "$(option destination)" = upload ] || stop "--upload does not upload the build"
grep -q "CURRENT_PROJECT_VERSION=7 " "$work/archive" || stop "the archive has another build number"
grep -q -- "-authenticationKeyPath /key " "$work/export" || stop "the upload does not use the key"

if (export SANDBOX='' && archive) || [ -e "$work/export" ]; then
  stop "an app without a sandbox was exported"
fi
if archive 1.x || ! grep -q "not a whole number" "$work/output"; then
  stop "a wrong build number was accepted"
fi
echo "the test of archive.sh passed"
