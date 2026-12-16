#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
swift build -c "$configuration" --product Ztodo
bin="$(swift build -c "$configuration" --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/packaging.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Ztodo.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/Ztodo" "$app/Contents/MacOS/Ztodo"
cp Packaging/Info.plist "$app/Contents/Info.plist"
# Optional public IDs for distribution. Local builds can set these in Calendar Settings.
if [[ -n "${ZTODO_GOOGLE_CLIENT_ID:-}" ]]; then
    if [[ ! "$ZTODO_GOOGLE_CLIENT_ID" =~ ^[a-zA-Z0-9-]+\.apps\.googleusercontent\.com$ ]]; then
        echo "Invalid ZTODO_GOOGLE_CLIENT_ID" >&2
        exit 1
    fi
    plutil -insert ZtodoGoogleClientID -string "$ZTODO_GOOGLE_CLIENT_ID" "$app/Contents/Info.plist"
fi
if [[ -n "${ZTODO_MICROSOFT_CLIENT_ID:-}" ]]; then
    if [[ ! "$ZTODO_MICROSOFT_CLIENT_ID" =~ ^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$ ]]; then
        echo "Invalid ZTODO_MICROSOFT_CLIENT_ID" >&2
        exit 1
    fi
    plutil -insert ZtodoMicrosoftClientID -string "$ZTODO_MICROSOFT_CLIENT_ID" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
swift Scripts/icon.swift "$stage/Ztodo.iconset"
iconutil -c icns "$stage/Ztodo.iconset" -o "$app/Contents/Resources/Ztodo.icns"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ -d Ztodo.app ]]; then mv Ztodo.app "$stage/previous.app"; fi
mv "$app" "$PWD/Ztodo.app"
echo "Built $PWD/Ztodo.app"
