#!/bin/sh
# Builds dist/BloodDive.app. macOS ties permissions to the signature: with SIGN_AS set to a certificate of yours they
# last from one build to the next.
set -eu
cd "$(dirname "$0")"
app=dist/BloodDive.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
blood build blooddive.main --release -o "$app/Contents/MacOS/BloodDive"
cp app/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${SIGN_AS:--}" "$app"
echo "Built $app"
