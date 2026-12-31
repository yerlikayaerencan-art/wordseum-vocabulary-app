#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
output="${1:-$PWD/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
scratch="$(mktemp -d /private/tmp/diller-build.XXXXXX)"
app="$scratch/Wordseum.app"
extension="$app/Contents/PlugIns/HSKKartWidget.appex"
share="$app/Contents/PlugIns/HSKKartShare.appex"
trap 'rm -rf "$scratch"' EXIT
sdk="${HSK_MACOS_SDK:-$(xcrun --sdk macosx --show-sdk-path)}"
if [[ "$(basename "$sdk")" == MacOSX.sdk && -d "$(dirname "$sdk")/MacOSX26.5.sdk" ]]; then
    sdk="$(dirname "$sdk")/MacOSX26.5.sdk"
fi

identity="${HSK_SIGN_IDENTITY:--}"
group="${HSK_APP_GROUP:-group.local.hskkart.study}"
bundle="${HSK_BUNDLE_ID:-local.hskkart.study}"
scheme="${HSK_URL_SCHEME:-hskkart}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$extension/Contents/MacOS" "$share/Contents/MacOS"

sdk_version="$(/usr/libexec/PlistBuddy -c 'Print :Version' "$sdk/SDKSettings.plist")"
swift=(xcrun swiftc -sdk "$sdk" -target arm64-apple-macos15.0 -swift-version 5 -module-cache-path "$scratch/modules" -O
       -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk_version")
pids=()
"${swift[@]}" -module-cache-path "$scratch/modules-app" -module-name HSKKart Shared/*.swift App/*.swift -o "$app/Contents/MacOS/Wordseum" & pids+=($!)
"${swift[@]}" -application-extension -Xlinker -e -Xlinker _NSExtensionMain -module-name HSKKartWidget Shared/*.swift Widget/*.swift -o "$extension/Contents/MacOS/HSKKartWidget" & pids+=($!)
"${swift[@]}" -module-cache-path "$scratch/modules-share" -application-extension -Xlinker -e -Xlinker _NSExtensionMain -module-name HSKKartShare Shared/*.swift Share/*.swift -o "$share/Contents/MacOS/HSKKartShare" & pids+=($!)
for pid in "${pids[@]}"; do wait "$pid"; done

render_plist() {
    sed -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$3/g" \
        -e "s/\$(EXECUTABLE_NAME)/$4/g" \
        -e "s/\$(MACOSX_DEPLOYMENT_TARGET)/15.0/g" \
        -e "s/\$(HSK_URL_SCHEME)/$scheme/g" \
        -e "s/\$(HSK_APP_GROUP)/$group/g" "$1" > "$2"
    plutil -lint "$2"
}
render_plist App/Info.plist "$app/Contents/Info.plist" "$bundle" "Wordseum"
render_plist Widget/Info.plist "$extension/Contents/Info.plist" "$bundle.cards" "HSKKartWidget"
render_plist Share/Info.plist "$share/Contents/Info.plist" "$bundle.share" "HSKKartShare"
sed -e "s/\$(HSK_APP_GROUP)/$group/g" Shared/HSKKart.entitlements > "$scratch/entitlements.plist"
cp -RX Data/. "$app/Contents/Resources"
cp -X App/AppIcon.icns "$app/Contents/Resources/"
mkdir -p "$share/Contents/Resources"
cp -X App/AppIcon.icns "$share/Contents/Resources/"
mkdir -p "$extension/Contents/Resources"
cp -X Data/strokes.json "$extension/Contents/Resources/"
python3 Tools/make-strings.py "$app/Contents/Resources" "$extension/Contents/Resources" "$share/Contents/Resources"
codesign --force --sign "$identity" --entitlements "$scratch/entitlements.plist" "$extension"
codesign --force --sign "$identity" --entitlements "$scratch/entitlements.plist" "$share"
sed -e "s/[$](HSK_APP_GROUP)/$group/g" App/HSKKart.entitlements > "$scratch/app-entitlements.plist"
codesign --force --sign "$identity" --entitlements "$scratch/app-entitlements.plist" "$app"
codesign --verify --deep --strict --verbose=4 "$app"
cp -RX "$app" "$output/"
printf '%s\n' "$output/Wordseum.app"
