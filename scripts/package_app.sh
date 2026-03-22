#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="KiprimControl"
BUNDLE_NAME="${APP_NAME}.app"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/${BUNDLE_NAME}"
ZIP_PATH="${DIST_DIR}/${BUNDLE_NAME}.zip"
PREFERRED_INSTALL="/Applications/${BUNDLE_NAME}"
FALLBACK_INSTALL="${HOME}/Applications/${BUNDLE_NAME}"

echo "==> Building ${APP_NAME} in release mode"
swift build -c release --package-path "${ROOT_DIR}"

RELEASE_BIN="$(find "${ROOT_DIR}/.build" -path "*/release/${APP_NAME}" -type f | head -n 1)"
if [[ -z "${RELEASE_BIN}" || ! -x "${RELEASE_BIN}" ]]; then
  echo "Release binary not found." >&2
  exit 1
fi

echo "==> Creating app bundle"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

cp "${RELEASE_BIN}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_DIR}/Contents/MacOS/${APP_NAME}"

cat > "${APP_DIR}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>KiprimControl</string>
    <key>CFBundleExecutable</key>
    <string>KiprimControl</string>
    <key>CFBundleIdentifier</key>
    <string>com.erwinst.kiprimcontrol</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>KiprimControl</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Codesigning bundle (ad hoc)"
/usr/bin/codesign --force --deep --sign - "${APP_DIR}" >/dev/null 2>&1 || true

echo "==> Creating zip archive"
mkdir -p "${DIST_DIR}"
rm -f "${ZIP_PATH}"
ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"

echo "==> Installing app"
if ditto "${APP_DIR}" "${PREFERRED_INSTALL}" 2>/dev/null; then
  INSTALL_PATH="${PREFERRED_INSTALL}"
else
  mkdir -p "${HOME}/Applications"
  ditto "${APP_DIR}" "${FALLBACK_INSTALL}"
  INSTALL_PATH="${FALLBACK_INSTALL}"
fi

echo "Bundle: ${APP_DIR}"
echo "Zip: ${ZIP_PATH}"
echo "Installed: ${INSTALL_PATH}"
