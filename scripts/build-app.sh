#!/bin/bash
# Build dist/BoilerDepo.app for Apple Silicon.
#
# Signs with CODESIGN_IDENTITY when it is set, and ad hoc otherwise.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --product BoilerDepo
bin_dir="$(swift build -c release --arch arm64 --show-bin-path)"

app=dist/BoilerDepo.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/BoilerDepo" "$app/Contents/MacOS/BoilerDepo"
cp Resources/Info.plist "$app/Contents/Info.plist"

# Generates Assets.car (macOS 26 and later) and AppIcon.icns (earlier versions).
# actool requires a partial Info.plist path; its icon keys are already in Resources/Info.plist.
partial_plist="$(mktemp)"
trap 'rm -f "$partial_plist"' EXIT
xcrun actool Resources/AppIcon.icon \
    --compile "$app/Contents/Resources" \
    --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$partial_plist" \
    --output-format human-readable-text --errors --warnings

# actool can exit successfully without generating an icon.
for icon in Assets.car AppIcon.icns; do
    if [ ! -f "$app/Contents/Resources/$icon" ]; then
        echo "error: actool did not generate $icon" >&2
        exit 1
    fi
done

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    # Notarization requires the hardened runtime and a secure timestamp.
    codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict --verbose=2 "$app"
echo "Built $app"
