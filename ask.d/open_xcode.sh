#!/bin/sh
set -e
cd "$(dirname "$0")/.."
sh ask.d/requirements.sh
xcodegen generate
open Booknotes.xcodeproj
printf "  Choose your team under Signing, choose the iPhone, then press Run.\n"
