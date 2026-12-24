# Shared by the other scripts. Source it, don't run it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DEV_DIR="$(xcode-select -p)"

# Build against the macOS 26 SDK when it is there, so that an API that only
# exists in a newer macOS is a compile error and not a surprise.
if [[ -z "${SDKROOT:-}" && -d "$DEV_DIR/SDKs/MacOSX26.sdk" ]]; then
  export SDKROOT="$DEV_DIR/SDKs/MacOSX26.sdk"
fi

SWIFT_FLAGS=()
# SwiftPM's default build system does not start with only the Command Line Tools.
if [[ "$DEV_DIR" == *CommandLineTools* ]]; then
  SWIFT_FLAGS+=(--build-system native)
fi
