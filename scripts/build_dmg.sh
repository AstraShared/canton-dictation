#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Canton Dictation"
EXECUTABLE_NAME="CantonDictation"
VERSION="1.0.0"
BUNDLE_ID="com.astrashared.canton-dictation"

DIST_DIR="${ROOT_DIR}/dist"
STAGE_DIR="${DIST_DIR}/dmg_stage"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/CantonDictation-${VERSION}-arm64.dmg"

echo "==> 1. Building release Swift executable..."
cd "${ROOT_DIR}"
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/${EXECUTABLE_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "ERROR: Built executable not found at ${BIN_PATH}"
    exit 1
fi

echo "==> 2. Generating macOS AppIcon.icns..."
ICONSET_DIR="${DIST_DIR}/AppIcon.iconset"
rm -rf "${ICONSET_DIR}"
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${DIST_DIR}/AppIcon.icns"
rm -rf "${ICONSET_DIR}"

echo "==> 3. Creating ${APP_NAME}.app bundle..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources/worker"
mkdir -p "${APP_BUNDLE}/Contents/Resources/runtime"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
cp "${DIST_DIR}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
cp "${ROOT_DIR}/worker/asr_worker.py" "${APP_BUNDLE}/Contents/Resources/worker/asr_worker.py"
chmod +x "${APP_BUNDLE}/Contents/Resources/worker/asr_worker.py"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_HK</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSArchitecturePriority</key>
    <array>
        <string>arm64</string>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Canton Dictation uses your microphone to transcribe Hong Kong Cantonese speech locally on your Mac.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Canton Dictation pastes transcribed Traditional Chinese text into your active application.</string>
</dict>
</plist>
PLIST

echo "==> 4. Bundling relocatable standalone Python 3.12 + MLX runtime..."
uv python install 3.12 --managed-python
STANDALONE_PY_BIN="$(uv python find 3.12 --managed-python)"
STANDALONE_PY_REAL="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${STANDALONE_PY_BIN}")"
STANDALONE_PY_ROOT="$(cd "$(dirname "${STANDALONE_PY_REAL}")/.." && pwd)"
echo "    Using standalone Python from: ${STANDALONE_PY_ROOT}"

BUNDLED_PY_ROOT="${APP_BUNDLE}/Contents/Resources/runtime/python"
cp -R "${STANDALONE_PY_ROOT}" "${BUNDLED_PY_ROOT}"
rm -f "${BUNDLED_PY_ROOT}/lib/python3.12/EXTERNALLY-MANAGED"

uv pip install \
    --python "${BUNDLED_PY_ROOT}/bin/python3" \
    --break-system-packages \
    --no-cache-dir \
    -r "${ROOT_DIR}/worker/requirements.txt"

# Trim unneeded stdlib test/GUI suites and bytecode caches to keep DMG compact
echo "==> 5. Trimming unused Python stdlib tests & caches..."
rm -rf \
    "${BUNDLED_PY_ROOT}/lib/python3.12/test" \
    "${BUNDLED_PY_ROOT}/lib/python3.12/idlelib" \
    "${BUNDLED_PY_ROOT}/lib/python3.12/tkinter" \
    "${BUNDLED_PY_ROOT}/lib/python3.12/turtledemo" \
    "${BUNDLED_PY_ROOT}/lib/python3.12/ensurepip" \
    "${BUNDLED_PY_ROOT}/share" \
    "${BUNDLED_PY_ROOT}/include"
find "${BUNDLED_PY_ROOT}" -name "__pycache__" -type d -prune -exec rm -rf {} + 2>/dev/null || true
find "${BUNDLED_PY_ROOT}" -name "*.pyc" -delete 2>/dev/null || true

echo "==> 6. Verifying bundled Python + MLX imports..."
PYTHONHOME="${BUNDLED_PY_ROOT}" "${BUNDLED_PY_ROOT}/bin/python3" -c "import mlx.core, mlx_qwen3_asr, opencc; print('Bundled MLX OK:', mlx.core.__version__, mlx_qwen3_asr.__version__)"

echo "==> 7. Ad-hoc signing app bundle..."
# Sign native Mach-O dylibs/so/binaries inside bundled Python first
find "${BUNDLED_PY_ROOT}" \( -name "*.dylib" -o -name "*.so" \) -type f -exec codesign --force --sign - {} \; 2>/dev/null || true
codesign --force --sign - "${BUNDLED_PY_ROOT}/bin/python3.12" 2>/dev/null || true
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> 8. Packaging compressed DMG installer..."
rm -rf "${STAGE_DIR}" "${DMG_PATH}"
mkdir -p "${STAGE_DIR}"
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/"
ln -s /Applications "${STAGE_DIR}/Applications"

hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGE_DIR}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${DMG_PATH}"

rm -rf "${STAGE_DIR}" "${DIST_DIR}/AppIcon.icns"

echo ""
echo "✅ Build complete!"
echo "   App bundle: ${APP_BUNDLE}"
echo "   DMG file:   ${DMG_PATH}"
ls -lh "${DMG_PATH}"
