#!/bin/bash
# Runs the unit tests. Extra arguments go to `swift test`.
source "$(dirname "$0")/env.sh"

# The Command Line Tools ship Swift Testing, but outside the default search paths.
if [[ "$DEV_DIR" == *CommandLineTools* ]]; then
  FW="$DEV_DIR/Library/Developer/Frameworks"
  LIB="$DEV_DIR/Library/Developer/usr/lib"
  SWIFT_FLAGS+=(
    -Xswiftc "-F$FW"
    -Xswiftc -plugin-path -Xswiftc "$DEV_DIR/usr/lib/swift/host/plugins/testing"
    -Xlinker "-F$FW" -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$LIB"
  )
fi
# Its own build folder, because these flags would otherwise force full rebuilds.
exec swift test --scratch-path .build-tests "${SWIFT_FLAGS[@]}" "$@"
