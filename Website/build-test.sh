#!/bin/sh
# Tests that build.sh stops if deriba checks licenses and the app does not contain the address of the shop.
# The test replaces Xcode and deriba. Successful builds end at the replacement for sign-macos.sh.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/build-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/archive/bin" "$work/archive/lib" "$work/cli/contrib/release"
export PATH="$work/bin:$PATH" DERIBA_ROOT="$work/cli" VERSION=1.0.0

cat >"$work/bin/xcodebuild" <<'END'
#!/bin/sh
for argument; do
  case $argument in CONFIGURATION_BUILD_DIR=*) contents="${argument#*=}/Deriba.app/Contents" ;; esac
done
mkdir -p "$contents/Resources"
plutil -create xml1 "$contents/Info.plist"
plutil -insert CFBundleIdentifier -string org.example.Deriba "$contents/Info.plist"
plutil -insert DeribaWebsite -string "$WEBSITE" "$contents/Info.plist"
END
cat >"$work/archive/bin/deriba" <<'END'
#!/bin/sh
case $* in
version) echo "deriba 1.0.0 (test)" ;;
"license --json") echo "{\"state\": \"$LICENSE\"}" ;;
esac
END
chmod +x "$work/bin/xcodebuild" "$work/archive/bin/deriba"
echo 'echo "signs the programs" >&2; exit 1' >"$work/cli/contrib/release/sign-macos.sh"

# expect LICENSE_STATE DOMAIN TEXT runs build.sh and searches its output for the text.
expect() {
  LICENSE=$1 WEBSITE=$2 sh "$here/build.sh" "$work/archive" "$work/output" >"$work/log" 2>&1 || true
  if ! grep -q "$3" "$work/log"; then
    echo "build-test.sh: with the license \"$1\" and the domain \"$2\", the output lacks: $3" >&2
    cat "$work/log" >&2
    exit 1
  fi
}
expect trial example.com "signs the programs"
expect unlimited "" "signs the programs"
expect trial "" "set DERIBA_WEBSITE"
expect trial https: "set DERIBA_WEBSITE"
echo "the test of build.sh passed"
