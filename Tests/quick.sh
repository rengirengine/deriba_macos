#!/bin/bash
#
# Builds the app and runs its tests in several processes, because most tests use the main thread. The script
# prints only the output of processes that fail.
#
# Usage: Tests/quick.sh [NUMBER_OF_PROCESSES]

set -euo pipefail
cd "$(dirname "$0")/.."
parts=${1:-6}
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

swift build --build-tests >"$logs/build" 2>&1 || { cat "$logs/build"; exit 1; }
helper=$(dirname "$(xcrun --find swift)")/../libexec/swift/pm/swiftpm-testing-helper
bundle=$PWD/.build/debug/DeribaTests.xctest/Contents/MacOS/DeribaTests
frameworks=$(xcrun --sdk macosx --show-sdk-platform-path)/Developer
run_tests() {
  DYLD_FRAMEWORK_PATH="$frameworks/Library/Frameworks" DYLD_LIBRARY_PATH="$frameworks/usr/lib" \
    "$helper" --test-bundle-path "$bundle" "$bundle" --testing-library swift-testing "$@"
}

# The slow suites are first in the list, so that different processes run them.
slow='LiveTargetsTests PathLayoutTests LiveGraphTests GraphPlacementTests GraphPictureTests RealRetroTests'
suites=$(run_tests --list-tests | sed 's|/.*||; s|.*\.||' | sort -u)
suites=$({ tr ' ' '\n' <<<"$slow"; echo "$suites"; } | awk 'NF && !seen[$0]++')

for part in $(seq 0 $((parts - 1))); do
  (
    names=$(awk -v part="$part" -v parts="$parts" 'NR % parts == part' <<<"$suites" | paste -sd '|' -)
    status=0
    run_tests --filter "\.($names)/" >"$logs/$part" 2>&1 || status=$?
    echo "$status" >"$logs/$part.status"
  ) &
done
wait

failed=0
total=0
for part in $(seq 0 $((parts - 1))); do
  # A test can end the whole process with the status 0, and the remaining tests of this part do not run.
  { [ "$(cat "$logs/$part.status")" = 0 ] && grep -q 'Test run with' "$logs/$part"; } ||
    { grep -E '✘|error:' "$logs/$part" || cat "$logs/$part"; failed=1; }
  count=$(grep -oE 'Test run with [0-9]+' "$logs/$part" | grep -oE '[0-9]+' || echo 0)
  total=$((total + count))
  echo "part $part: $(grep 'Test run with' "$logs/$part" || echo 'did not end')"
done
echo "$total tests"
exit "$failed"
