#!/bin/sh
# builds Tattle.app: the release build wrapped in a minimal app package, ad-hoc signed. macOS gives location only to
# an app package whose Info.plist says why it wants it (Milestone 4, Part 0: a bare binary never gets the prompt).
# usage: scripts/build-app.sh [output folder]   (default ~/dev/tattle-bin)
# then:  open ~/dev/tattle-bin/Tattle.app
set -eu
cd "$(dirname "$0")/.." || exit 1
out=${1:-$HOME/dev/tattle-bin}
app="$out/Tattle.app"
swift build -c release --product TattleApp >/dev/null
bin=$(swift build -c release --show-bin-path)
mkdir -p "$out"
rm -rf "$app.new"
mkdir -p "$app.new/Contents/MacOS" "$app.new/Contents/Resources"
cp "$bin/TattleApp" "$app.new/Contents/MacOS/TattleApp"
# the data bundles go in Resources, where DatasetManifest looks (Bundle.main.resourceURL)
for b in Tattle_Companies Tattle_Summary Tattle_WorldMap; do
  [ -d "$bin/$b.bundle" ] || { echo "missing $b.bundle in $bin" >&2; exit 1; }
  cp -R "$bin/$b.bundle" "$app.new/Contents/Resources/"
done
version=$(git describe --always --dirty 2>/dev/null || echo dev)
cat > "$app.new/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.tattle.mac</string>
  <key>CFBundleName</key><string>Tattle</string>
  <key>CFBundleDisplayName</key><string>Tattle</string>
  <key>CFBundleExecutable</key><string>TattleApp</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.4</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocationUsageDescription</key><string>Tattle starts the company map's lines from your area. It keeps only a rounded position (about 10 km), in memory, and never sends it anywhere.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Tattle starts the company map's lines from your area. It keeps only a rounded position (about 10 km), in memory, and never sends it anywhere.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app.new" >/dev/null 2>&1
rm -rf "$app"
mv "$app.new" "$app"
echo "built $app ($version). Start it with: open \"$app\""
