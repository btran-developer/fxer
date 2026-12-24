#!/bin/bash
# Signs the app ad hoc: fine on this Mac, but macOS sees every build as a new app.
set -euo pipefail
codesign --force --sign - "$1"
