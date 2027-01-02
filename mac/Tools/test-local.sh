#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
sdk="${HSK_MACOS_SDK:-$(xcrun --sdk macosx --show-sdk-path)}"
if [[ "$(basename "$sdk")" == MacOSX.sdk && -d "$(dirname "$sdk")/MacOSX26.5.sdk" ]]; then
    sdk="$(dirname "$sdk")/MacOSX26.5.sdk"
fi
bundle="$scratch/Checks.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp Data/*.json Data/*.tsv "$bundle/Resources/"
xcrun swiftc -sdk "$sdk" -target arm64-apple-macos15.0 -swift-version 5 \
    -module-cache-path "$scratch/modules" -O Shared/*.swift App/StudyStore.swift App/Excel.swift Tests/Checks.swift \
    -o "$bundle/MacOS/Checks"
"$bundle/MacOS/Checks" "$@"
