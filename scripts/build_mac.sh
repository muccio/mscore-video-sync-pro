#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# MScore Video Sync Pro - Automated macOS Universal Build, Sign & Deploy Script
# Produces self-contained Universal (arm64 + x86_64) VST3, AU & Standalone
# with ZERO external Homebrew dylib dependencies.
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/build"
FFMPEG_UNIVERSAL_DIR="${BUILD_DIR}/ffmpeg-universal"
VST3_DEST="${HOME}/Library/Audio/Plug-Ins/VST3"
AU_DEST="${HOME}/Library/Audio/Plug-Ins/Components"

echo "============================================================"
echo "  Building MScore Video Sync Pro (macOS Universal)"
echo "============================================================"

# 1. Verify prerequisites
for tool in cmake ninja; do
    if ! command -v "${tool}" &> /dev/null; then
        echo "[-] Missing required tool: ${tool} (install via Homebrew: brew install ${tool})"
        exit 1
    fi
done

# 2. Architecture selection (Universal by default)
ARCH_ARG="arm64;x86_64"
USE_STATIC_FFMPEG=1
if [[ "${1:-}" == "--native" ]]; then
    ARCH="$(uname -m)"
    echo "[*] Configuring native architecture only (${ARCH})..."
    ARCH_ARG="${ARCH}"
else
    echo "[*] Configuring Universal Binary (arm64 + x86_64, macOS 12.0+)..."
fi

# 3. Build self-contained static Universal FFmpeg
if [[ "${USE_STATIC_FFMPEG}" -eq 1 ]]; then
    "${SCRIPT_DIR}/build_ffmpeg_universal.sh" "${FFMPEG_UNIVERSAL_DIR}"
fi

# 4. CMake Configuration
mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"

echo "[*] Running CMake configuration..."
cmake -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="12.0" \
    -DCMAKE_OSX_ARCHITECTURES="${ARCH_ARG}" \
    -DFFMPEG_STATIC_ROOT="${FFMPEG_UNIVERSAL_DIR}" \
    "${PROJECT_ROOT}"

# 5. Compile with Ninja
echo "[*] Compiling plugin targets (VST3, AU, Standalone)..."
ninja

# 6. Sign & Verify all bundles cleanly (after JUCE generates moduleinfo.json)
VST3_BUNDLE="${BUILD_DIR}/MScoreVideoSyncPro_artefacts/Release/VST3/MScore Video Sync Pro.vst3"
AU_BUNDLE="${BUILD_DIR}/MScoreVideoSyncPro_artefacts/Release/AU/MScore Video Sync Pro.component"
APP_BUNDLE="${BUILD_DIR}/MScoreVideoSyncPro_artefacts/Release/Standalone/MScore Video Sync Pro.app"

SIGN_ID="${CODESIGN_IDENTITY:--}"

sign_and_verify() {
    local BUNDLE="$1"
    local BIN="${BUNDLE}/Contents/MacOS/MScore Video Sync Pro"

    if [[ ! -d "${BUNDLE}" ]]; then
        echo "[-] Missing expected bundle: ${BUNDLE}"
        exit 1
    fi

    echo "[*] Signing & verifying: $(basename "${BUNDLE}")"
    xattr -cr "${BUNDLE}" 2>/dev/null || true
    codesign --force --deep --sign "${SIGN_ID}" --timestamp=none "${BUNDLE}"
    codesign --verify --deep --strict --verbose=2 "${BUNDLE}"

    echo "    Architectures:"
    lipo -info "${BIN}"

    echo "    Checking for non-system dylib links..."
    if otool -L "${BIN}" | grep -E '(/opt/homebrew|/usr/local)'; then
        echo "[-] ERROR: Found non-system dylib dependency in ${BIN}!"
        exit 1
    fi
    echo "    [+] Clean: only Apple system frameworks/libraries linked."
}

sign_and_verify "${VST3_BUNDLE}"
sign_and_verify "${AU_BUNDLE}"
sign_and_verify "${APP_BUNDLE}"

# 7. Clean deploy to local user Plug-Ins folders
mkdir -p "${VST3_DEST}" "${AU_DEST}"
rm -rf "${VST3_DEST}/MScore Video Sync Pro.vst3"
ditto "${VST3_BUNDLE}" "${VST3_DEST}/MScore Video Sync Pro.vst3"

rm -rf "${AU_DEST}/MScore Video Sync Pro.component"
ditto "${AU_BUNDLE}" "${AU_DEST}/MScore Video Sync Pro.component"

echo "============================================================"
echo "  SUCCESS! MScore Video Sync Pro Universal built & verified."
echo "  VST3:       ${VST3_DEST}/MScore Video Sync Pro.vst3"
echo "  AU:         ${AU_DEST}/MScore Video Sync Pro.component"
echo "  Standalone: ${APP_BUNDLE}"
echo "============================================================"
