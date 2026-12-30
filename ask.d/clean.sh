#!/bin/sh
set -e
cd "$(dirname "$0")/.."
rm -rf build Booknotes.xcodeproj
printf "  Removed build and Booknotes.xcodeproj.\n"
