#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcodebuild -version >/dev/null; then
    echo "Serve Xcode completo. Verifica la selezione con xcode-select -p." >&2
    exit 1
fi
derived="$PWD/build/Local"
app="$derived/Build/Products/Release/MyFotoCatalog.app"
xcodebuild -quiet -project MyFotoCatalog.xcodeproj -scheme MyFotoCatalog \
    -configuration Release -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$derived" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    ONLY_ACTIVE_ARCH=YES build
test -x "$app/Contents/MacOS/MyFotoCatalog"
codesign --verify --deep --strict "$app"
printf 'Applicazione pronta in %s\n' "$app"
if [[ "${1:-}" == "--open" ]]; then
    open "$app"
fi
