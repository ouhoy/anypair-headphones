#!/bin/zsh
# Checks the protocol code, then builds "Anypair Headphones.app" next to this script, for Apple silicon and Intel.
# "./build.sh dmg" also packs it into Anypair-Headphones.dmg for sharing.
set -e
cd "${0:h}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
app="Anypair Headphones.app"
swiftc Protocol.swift JieLi.swift Bluetrum.swift NothingEar.swift Update.swift check/main.swift -o "$tmp/check" & jobs=($!)
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target $arch-apple-macos14 *.swift -o "$tmp/$arch" & jobs+=($!)
done
for j in $jobs; do wait $j; done
"$tmp/check"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/Contents/MacOS/Anypair Headphones"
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
  hdiutil create -quiet -ov -volname "Anypair Headphones" -srcfolder "$tmp/dmg" -format UDZO Anypair-Headphones.dmg
  # Up to 1.6 the app was called Space Pro, and updates itself only from a disk with these names.
  mkdir "$tmp/old"
  cp -R "$app" "$tmp/old/Space Pro.app"
  hdiutil create -quiet -ov -volname "Space Pro" -srcfolder "$tmp/old" -format UDZO Space-Pro.dmg
  echo "Built $PWD/Anypair-Headphones.dmg, and Space-Pro.dmg for updating old versions"
fi
