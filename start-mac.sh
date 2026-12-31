#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Windows 请使用 start-win.cmd。" >&2
  exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "请先安装 Apple Command Line Tools，再运行本脚本。" >&2
  exit 1
fi
# Keep the build in this checkout. Never replace a copy in Applications.
export KEYDOG_APP_PATH="$PWD/KeyDog.app"
export KEYDOG_ARCHS="$(uname -m)"
export KEYDOG_SWIFT_MODULE_CACHE="$PWD/.build/swift-cache"
app="$KEYDOG_APP_PATH"
check() {
  /usr/bin/codesign --verify --deep --strict "$app" && "$app/Contents/MacOS/KeyDog" --check-install
}
if [[ ! -x "$app/Contents/MacOS/KeyDog" ]] ||
   [[ -n "$(find Sources Resources Info.plist build.sh -type f -newer "$app/Contents/MacOS/KeyDog" -print -quit)" ]] ||
   ! check; then
  /bin/bash build.sh
  check
fi
if [[ "${1:-}" != --check ]]; then
  /usr/bin/open "$app"
fi
