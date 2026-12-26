# Shared by the other scripts. Source it, don't run it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DEV_DIR="$(xcode-select -p)"

# What the app is called. A branch that has to live beside the app in daily use says otherwise in identity.sh.
APP_NAME=FXer
APP_ID=dev.btran.fxer
APP_IS_TRIAL=no
if [[ -f scripts/identity.sh ]]; then source scripts/identity.sh; fi

# Build against the macOS 26 SDK when it is there, so that an API that only
# exists in a newer macOS is a compile error and not a surprise.
if [[ -z "${SDKROOT:-}" && -d "$DEV_DIR/SDKs/MacOSX26.sdk" ]]; then
  export SDKROOT="$DEV_DIR/SDKs/MacOSX26.sdk"
fi

# SwiftPM's default build system does not start with only the Command Line Tools. With Xcode the same one is used, so
# that a build elsewhere is the build here.
SWIFT_FLAGS=(--build-system native)
