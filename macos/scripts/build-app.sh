#!/bin/bash
# Makes "Novrin VPN.app" in .build/app/. Usage: build-app.sh [--debug] [--id BUNDLE_ID] [--sign IDENTITY] [--dmg]
# Signed with the same identity ("Novrin Local Signing"), an update keeps the permissions macOS gave the app before; unsigned, it loses them.
set -euo pipefail
cd "$(dirname "$0")/.."
config=release id=org.novrin.vpn.mac sign="${NOVRIN_SIGN:--}" dmg=no
while [ $# -gt 0 ]; do
  case "$1" in
    --debug) config=debug; shift ;;
    --id) id="${2:?--id needs a bundle id}"; shift 2 ;;
    --sign) sign="${2:?--sign needs an identity}"; shift 2 ;;
    --dmg) dmg=yes; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done
name="Novrin VPN" version="$(tr -d '[:space:]' < ../VERSION)" work=.build/app
app="$work/$name.app"

# The WireGuard tools come from Homebrew, for Apple Silicon only.
build=(swift build -c "$config" --arch arm64 --product NovrinVPN)

# The sums of what runs as root go into the signed program itself, so changing those files alone gets nothing run; see HelperCommand.swift.
# The file's name changes with what is in it, so the program is always linked again.
for tool in wg wireguard-go; do
  [ -x "vendor/arm64/$tool" ] || { echo "vendor/arm64/$tool is missing: run scripts/prepare-mac.sh" >&2; exit 1; }
done
sums="$(cd resources && shasum -a 256 novrin-vpn-helper; cd ../vendor/arm64 && shasum -a 256 wg wireguard-go)"
mkdir -p .build/sums
sumfile=".build/sums/$(printf '%s\n' "$sums" | shasum -a 256 | cut -c1-16).txt"
printf '%s\n' "$sums" > "$sumfile"
build+=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __novrin_helper -Xlinker "$PWD/$sumfile")
"${build[@]}"
binary="$("${build[@]}" --show-bin-path)/NovrinVPN"

# Only a debug build may know about made-up homes; see Launch.swift.
trial=no
if LC_ALL=C grep -aqF 'NOVRIN_VPN_TRIAL_HOME' "$binary" || LC_ALL=C grep -aqF 'NOVRIN_VPN_TRIAL_HOME' "$(dirname "$binary")"/*.dylib 2>/dev/null; then trial=yes; fi
case "$config/$trial" in
  release/yes) echo "The release build still has the test-copy code in it." >&2; exit 1 ;;
  debug/no) echo "The test-copy name is missing, so the release check means nothing." >&2; exit 1 ;;
esac

rm -rf "$app" "$work/AppIcon.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/bin" "$work/AppIcon.iconset"
for tool in wg wireguard-go; do
  cp "vendor/arm64/$tool" "$app/Contents/Resources/bin/$tool"
done
cp resources/novrin-vpn-helper "$app/Contents/Resources/novrin-vpn-helper"
cp "$binary" "$app/Contents/MacOS/$name"
[ "$config" = debug ] || strip -x "$app/Contents/MacOS/$name"
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon.png --out "$work/AppIcon.iconset/icon_${size}x${size}.png" > /dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon.png --out "$work/AppIcon.iconset/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>$name</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"
# With the hardened runtime no other program can load its code into the app and read the Keychain as it.
codesign --force --options runtime --sign "$sign" "$app"
signed="$(codesign -dv "$app" 2>&1)"
[[ "$signed" == *"flags="*"runtime"* ]] || { echo "The app is not signed with the hardened runtime." >&2; exit 1; }
codesign --verify --strict "$app"
# What the finished program holds must be the sums of the files beside it.
for file in novrin-vpn-helper bin/wg bin/wireguard-go; do
  sum="$(shasum -a 256 < "$app/Contents/Resources/$file")"
  LC_ALL=C grep -aqF "${sum%% *}  ${file##*/}" "$app/Contents/MacOS/$name" || { echo "The app does not hold the sum of $file." >&2; exit 1; }
done
if [ "$dmg" = yes ]; then
  rm -rf "$work/dmg"; mkdir "$work/dmg"
  ditto "$app" "$work/dmg/$name.app"
  ln -s /Applications "$work/dmg/Applications"
  hdiutil create -quiet -ov -volname "$name" -srcfolder "$work/dmg" -format UDZO "$work/novrin-vpn-$version-arm64.dmg"
  echo "$PWD/$work/novrin-vpn-$version-arm64.dmg"
fi
echo "$PWD/$app"
