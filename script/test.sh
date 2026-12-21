#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Swift Build in standalone CLT 27 can omit the test-only macro when emitting
# the test module. Use the plug-in shipped by the active toolchain.
TOOLCHAIN="$(dirname "$(/usr/bin/xcrun --find swiftc)")"
MACROS="$(dirname "$TOOLCHAIN")/lib/swift/host/plugins/testing/libTestingMacros.dylib"
SERVER="$TOOLCHAIN/swift-plugin-server"
if [[ $TOOLCHAIN == */CommandLineTools/usr/bin && -f "$MACROS" && -x "$SERVER" ]]; then
    swift test -Xswiftc -Xfrontend -Xswiftc -load-resolved-plugin \
        -Xswiftc -Xfrontend -Xswiftc "$MACROS#$SERVER#TestingMacros" "$@"
else
    swift test "$@"
fi
