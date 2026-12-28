#!/bin/zsh
# Checks the protocol code, then builds "Space Pro.app" next to this script.
set -e
cd "${0:h}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
app="Space Pro.app"
swiftc Protocol.swift check/main.swift -o "$tmp/check" & c=$!
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" App.swift Protocol.swift -o "$app/Contents/MacOS/SpacePro"
wait $c; "$tmp/check"
cp Info.plist "$app/Contents/"
codesign -fs - "$app"
echo "Built $PWD/$app"
