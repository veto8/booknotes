#!/bin/sh
set -e
cd "$(dirname "$0")/.."
sh ask.d/requirements.sh
xcodegen generate
xcodebuild -project Booknotes.xcodeproj -scheme Booknotes -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
