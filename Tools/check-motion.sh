#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/keydog-motion.XXXXXX")
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O -whole-module-optimization -module-cache-path "${KEYDOG_SWIFT_MODULE_CACHE:-$work}/motion" \
    Sources/{TypingArtwork,TypingPlayback,KeyboardLayout,PetRig,SeatedMouseArtwork,WorkingPose,MotionDriver,PaperPlay}.swift \
    Tools/CheckMotion.swift -o "$work/check"
"$work/check" "$@"
