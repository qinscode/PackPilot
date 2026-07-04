#!/bin/bash
# Assemble a double-clickable PackPilot.app from the SwiftPM release build.
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG=release
APP_NAME="PackPilot"
BUILD_DIR=".build/${CONFIG}"
APP="${APP_NAME}.app"
CONTENTS="${APP}/Contents"

echo "==> Building ${APP_NAME} (${CONFIG})"
swift build -c "${CONFIG}" --product "${APP_NAME}"

BIN="${BUILD_DIR}/${APP_NAME}"
if [[ ! -x "${BIN}" ]]; then
  echo "error: built binary not found at ${BIN}" >&2
  exit 1
fi

echo "==> Assembling ${APP}"
rm -rf "${APP}"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Resources"

cp "${BIN}" "${CONTENTS}/MacOS/${APP_NAME}"

# Copy SwiftPM resource bundles (e.g. SwiftTerm Metal shaders) next to the binary.
for b in "${BUILD_DIR}"/*.bundle; do
  [[ -e "$b" ]] && cp -R "$b" "${CONTENTS}/Resources/"
done

# App icon (referenced by CFBundleIconFile below).
[[ -e AppIcon.icns ]] && cp AppIcon.icns "${CONTENTS}/Resources/AppIcon.icns"

cat > "${CONTENTS}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>            <string>PackPilot</string>
  <key>CFBundleDisplayName</key>     <string>PackPilot</string>
  <key>CFBundleExecutable</key>      <string>PackPilot</string>
  <key>CFBundleIconFile</key>        <string>AppIcon</string>
  <key>CFBundleIdentifier</key>      <string>com.packpilot.launcher</string>
  <key>CFBundleVersion</key>         <string>1</string>
  <key>CFBundleShortVersionString</key> <string>1.0</string>
  <key>CFBundlePackageType</key>     <string>APPL</string>
  <key>LSMinimumSystemVersion</key>  <string>14.0</string>
  <key>NSPrincipalClass</key>        <string>NSApplication</string>
  <key>NSHighResolutionCapable</key> <true/>
  <key>LSApplicationCategoryType</key> <string>public.app-category.developer-tools</string>
</dict>
</plist>
PLIST

# Ad-hoc codesign so macOS lets it launch without "damaged" prompts.
codesign --force --deep --sign - "${APP}" >/dev/null 2>&1 || \
  echo "warn: codesign skipped/failed (app still runnable)"

echo "==> Done: $(pwd)/${APP}"
