#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
product="$(plutil -extract CFBundleExecutable raw -o - Packaging/Info.plist)"
swift build -c "$configuration" --product "$product"
bin="$(swift build -c "$configuration" --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/packaging.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/$product.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/$product" "$app/Contents/MacOS/$product"
install -m 644 Sources/Ztodo/Resources/TaskCompletion.wav "$app/Contents/Resources/"
cp Packaging/Info.plist "$app/Contents/Info.plist"
# Only read public client IDs. Environment values (including an explicit empty string) override local builds.
if [[ -z "${ZTODO_GOOGLE_CLIENT_ID+x}" && -f .calendar-ids/google ]]; then
    ZTODO_GOOGLE_CLIENT_ID="$(<.calendar-ids/google)"
fi
if [[ -z "${ZTODO_MICROSOFT_CLIENT_ID+x}" && -f .calendar-ids/microsoft ]]; then
    ZTODO_MICROSOFT_CLIENT_ID="$(<.calendar-ids/microsoft)"
fi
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
swift Scripts/icon.swift "$stage/$product.iconset"
iconutil -c icns "$stage/$product.iconset" -o "$app/Contents/Resources/$product.icns"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
destination="$PWD/$product.app"
if [[ -d "$destination" ]]; then mv "$destination" "$stage/previous.app"; fi
mv "$app" "$destination"
echo "Built $destination"
