#!/bin/sh
set -e
[ "$(uname)" = "Darwin" ] || { printf "  This task needs a Mac.\n"; exit 1; }
xcode-select -p >/dev/null 2>&1 || { printf "  miss  Xcode - install it from the App Store\n"; exit 1; }
printf "  ok    Xcode\n"
if ! command -v xcodegen >/dev/null 2>&1; then
  command -v brew >/dev/null 2>&1 || { printf "  miss  Homebrew - see https://brew.sh\n"; exit 1; }
  brew install xcodegen
fi
printf "  ok    XcodeGen\n"
