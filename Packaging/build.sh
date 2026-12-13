#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Swift Build can otherwise stamp the deployment target into both Mach-O
# version fields, opting the status menu into the older macOS appearance.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
xcrun swift build --scratch-path .build/xcode -c release \
    -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk"
work="$(mktemp -d .build/bundle.XXXXXXXX)"
app="$work/Glen.app"
resources="$app/Contents/Resources"
icons="$work/Glen.iconset"
mkdir -p "$app/Contents/MacOS" "$resources" "$icons"
cp Packaging/Info.plist "$app/Contents/"
cp .build/xcode/release/Glen "$app/Contents/MacOS/"

# Finder masks the edges, so both masters fill the square. Choose by point
# size so Retina lists get the same simplified sunrise as standard displays.
for size in 16 32 128 256 512; do
    artwork=Packaging/GlenDisplay.png
    if (( size <= 32 )); then
        artwork=Packaging/GlenSunrise.png
    fi
    base="$icons/icon_${size}x$size"
    sips -z "$size" "$size" "$artwork" --out "$base.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$artwork" --out "$base@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/Glen.icns"
cp LICENSE "$resources/"

if [[ -n "${PROFILE:-}" || -n "${SIGN_IDENTITY:-}" ]]; then
    : "${PROFILE:?Set PROFILE to a macOS provisioning profile}"
    : "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a matching code signing identity}"
    security cms -D -i "$PROFILE" > "$work/profile.plist"
    plist=/usr/libexec/PlistBuddy
    capability=com.apple.developer.hid.virtual.device
    [[ "$("$plist" -c "Print :Entitlements:$capability" "$work/profile.plist")" == true ]] ||
        { echo "The profile must include HID Virtual Device." >&2; exit 1; }
    appID=$("$plist" -c 'Print :Entitlements:com.apple.application-identifier' "$work/profile.plist")
    team=$("$plist" -c 'Print :TeamIdentifier:0' "$work/profile.plist")
    bundleID="${appID#*.}"
    [[ "$bundleID" != *"*"* && "$bundleID" != "$appID" ]] ||
        { echo "Use an explicit application identifier." >&2; exit 1; }
    plutil -replace CFBundleIdentifier -string "$bundleID" "$app/Contents/Info.plist"
    cp "$PROFILE" "$app/Contents/embedded.provisionprofile"
    plutil -create xml1 "$work/sign.plist"
    "$plist" -c "Add :$capability bool true" \
        -c "Add :com.apple.application-identifier string $appID" \
        -c "Add :com.apple.developer.team-identifier string $team" "$work/sign.plist"
    codesign --sign "$SIGN_IDENTITY" --options runtime --entitlements "$work/sign.plist" "$app"
else
    codesign --sign - "$app"
fi
codesign --verify --strict "$app"
if [[ -e Glen.app ]]; then
    mv Glen.app "$work/previous.app"
fi
mv "$app" Glen.app
echo "Built $PWD/Glen.app"
