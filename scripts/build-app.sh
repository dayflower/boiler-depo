#!/bin/bash
# Build dist/BoilerDepo.app for Apple Silicon.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --product BoilerDepo
bin_dir="$(swift build -c release --arch arm64 --show-bin-path)"

app=dist/BoilerDepo.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/BoilerDepo" "$app/Contents/MacOS/BoilerDepo"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>BoilerDepo</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.github.dayflower.boiler-depo</string>
    <key>CFBundleName</key><string>BoilerDepo</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>GCSupportsControllerUserInteraction</key><true/>
    <key>GCSupportedGameControllers</key>
    <array>
        <dict><key>ProfileName</key><string>ExtendedGamepad</string></dict>
    </array>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Generates Assets.car (macOS 26 and later) and AppIcon.icns (earlier versions).
# actool requires a partial Info.plist path; its icon keys are already set above.
partial_plist="$(mktemp)"
trap 'rm -f "$partial_plist"' EXIT
xcrun actool Resources/AppIcon.icon \
    --compile "$app/Contents/Resources" \
    --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$partial_plist" \
    --output-format human-readable-text --errors --warnings

codesign --force --sign - "$app"
echo "Built $app"
