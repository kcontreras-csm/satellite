#!/bin/bash
# Shared by the scripts/test-*.sh checks that compile with the whole app module.
#
#   source scripts/test-lib.sh
#   build_checks Tests/Links/main.swift        # -> $CHECKS, a command that runs the checks
#   SATELLITE_HOME="$WORK/home" "$CHECKS" [args...]
#
# Satellite's web engine (Chromium, through CEF) only loads from an app bundle that carries its framework and helper
# apps, so the checks are wrapped in one: $WORK/Checks.app, with the framework and helpers dist/Satellite.app has.
# Expects $WORK (a temporary directory the caller cleans up) and the repository root as the current directory.

build_checks() {
    local test_source="$1"
    scripts/fetch-cef.sh >/dev/null
    swift build >/dev/null   # builds SwiftTerm, CEFKit and the helper, whose objects the checks link against
    local bin
    bin="$(swift build --show-bin-path)"
    local cef="Vendor/cef"
    local files
    files=$(ls Sources/Satellite/*.swift | grep -v '/main.swift$')

    local app="$WORK/Checks.app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
    # shellcheck disable=SC2086
    swiftc -sdk "$(xcrun --show-sdk-path)" -target arm64-apple-macos14 -I "$bin/Modules" \
        -Xcc -fmodule-map-file="$bin/CEFKit.build/module.modulemap" -I Sources/CEFKit/include \
        $files "$test_source" "$bin"/SwiftTerm.build/*.o "$bin"/CEFKit.build/*.o \
        -L "$cef/build/libcef_dll_wrapper" -lcef_dll_wrapper -lc++ -framework AppKit \
        -o "$app/Contents/MacOS/Checks"

    cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleExecutable</key><string>Checks</string>
    <key>CFBundleIdentifier</key><string>com.kcontreras.satellite.checks</string>
    <key>CFBundleName</key><string>Checks</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
    # A symlink would do for the framework, but CEF resolves its own location and needs a real path in the bundle.
    ditto "$cef/Release/Chromium Embedded Framework.framework" "$app/Contents/Frameworks/Chromium Embedded Framework.framework"
    local variant suffix helper
    for variant in "" " (Alerts)" " (GPU)" " (Plugin)" " (Renderer)"; do
        helper="$app/Contents/Frameworks/Checks Helper$variant.app"
        mkdir -p "$helper/Contents/MacOS"
        cp "$bin/SatelliteHelper" "$helper/Contents/MacOS/Checks Helper$variant"
        suffix="$(echo "$variant" | tr -d ' ()' | tr '[:upper:]' '[:lower:]')"
        cat > "$helper/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleExecutable</key><string>Checks Helper$variant</string>
    <key>CFBundleIdentifier</key><string>com.kcontreras.satellite.checks.helper${suffix:+.$suffix}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><string>1</string>
</dict></plist>
PLIST
        codesign --force --sign - --entitlements Resources/Helper.entitlements "$helper" 2>/dev/null
    done
    codesign --force --sign - "$app/Contents/Frameworks/Chromium Embedded Framework.framework" 2>/dev/null
    codesign --force --sign - --entitlements Resources/Satellite.entitlements "$app" 2>/dev/null
    CHECKS="$app/Contents/MacOS/Checks"
}
