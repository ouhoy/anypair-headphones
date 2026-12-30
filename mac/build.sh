#!/bin/zsh
# Checks the protocol code, then builds "Space Pro.app" next to this script, for Apple silicon and Intel.
# "./build.sh dmg" also packs it into Space-Pro.dmg for sharing.
set -e
cd "${0:h}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
app="Space Pro.app"
swiftc Protocol.swift Update.swift check/main.swift -o "$tmp/check" & jobs=($!)
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target $arch-apple-macos14 App.swift Protocol.swift Update.swift -o "$tmp/$arch" & jobs+=($!)
done
for j in $jobs; do wait $j; done
"$tmp/check"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/Contents/MacOS/SpacePro"
cp Info.plist "$app/Contents/"
mkdir "$tmp/icon"
xcrun actool ../logo/Logo.icon --app-icon Logo --compile "$tmp/icon" --output-partial-info-plist "$tmp/icon.plist" \
  --platform macosx --minimum-deployment-target 14.0 > "$tmp/icon.log" || true
# actool can fail and still say it worked, so the copy is what tells: no icon, no app.
cp "$tmp/icon/Assets.car" "$tmp/icon/Logo.icns" "$app/Contents/Resources/" || { cat "$tmp/icon.log"; exit 1 }
codesign -fs - "$app"
echo "Built $PWD/$app"

if [[ $1 == dmg ]]; then
  # Both apps look at the same releases, so they need the same version, or one would keep offering an update it already has.
  version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
  grep -q "<Version>$version</Version>" ../windows/SpacePro.csproj || { echo "windows/SpacePro.csproj isn't version $version"; exit 1 }
  mkdir "$tmp/dmg"
  cp -R "$app" "$tmp/dmg/"
  ln -s /Applications "$tmp/dmg/Applications"
  # The window's look. DS_Store says where the icons go, and is made from layout.py.
  cp dmg/background.tiff "$tmp/dmg/.background.tiff"
  cp dmg/DS_Store "$tmp/dmg/.DS_Store"
  hdiutil create -quiet -ov -volname "Space Pro" -srcfolder "$tmp/dmg" -format UDZO Space-Pro.dmg
  echo "Built $PWD/Space-Pro.dmg"
fi
