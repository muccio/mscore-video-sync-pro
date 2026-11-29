#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Build Self-Contained Universal (arm64 + x86_64) Static FFmpeg for macOS 12.0+
# Zero Homebrew / external runtime dylib dependencies.
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_ROOT="${1:-${PROJECT_ROOT}/build/ffmpeg-universal}"

FFMPEG_VERSION="7.1.1"
FFMPEG_TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
FFMPEG_URL="https://ffmpeg.org/releases/${FFMPEG_TARBALL}"

WORK_DIR="${BUILD_ROOT}/work"
SRC_DIR="${WORK_DIR}/ffmpeg-${FFMPEG_VERSION}"
PREFIX_ARM64="${WORK_DIR}/install-arm64"
PREFIX_X86_64="${WORK_DIR}/install-x86_64"
UNIVERSAL_PREFIX="${BUILD_ROOT}"

DEPLOYMENT_TARGET="12.0"
CPU_COUNT="$(sysctl -n hw.ncpu)"

if [[ -f "${UNIVERSAL_PREFIX}/lib/libavcodec.a" && \
      -f "${UNIVERSAL_PREFIX}/lib/libavformat.a" && \
      -f "${UNIVERSAL_PREFIX}/lib/libswscale.a" && \
      -f "${UNIVERSAL_PREFIX}/lib/libswresample.a" && \
      -f "${UNIVERSAL_PREFIX}/lib/libavutil.a" ]]; then
    if lipo -info "${UNIVERSAL_PREFIX}/lib/libavcodec.a" 2>/dev/null | grep -q "x86_64" && \
       lipo -info "${UNIVERSAL_PREFIX}/lib/libavcodec.a" 2>/dev/null | grep -q "arm64"; then
        echo "[+] Universal static FFmpeg already built at ${UNIVERSAL_PREFIX}"
        exit 0
    fi
fi

mkdir -p "${WORK_DIR}"

if [[ ! -d "${SRC_DIR}" ]]; then
    if [[ ! -f "${WORK_DIR}/${FFMPEG_TARBALL}" ]]; then
        echo "[*] Downloading FFmpeg ${FFMPEG_VERSION}..."
        curl -fL --retry 3 "${FFMPEG_URL}" -o "${WORK_DIR}/${FFMPEG_TARBALL}"
    fi
    echo "[*] Extracting ${FFMPEG_TARBALL}..."
    tar -xf "${WORK_DIR}/${FFMPEG_TARBALL}" -C "${WORK_DIR}"
fi

COMMON_FLAGS=(
    --enable-static
    --disable-shared
    --disable-programs
    --disable-doc
    --disable-debug
    --disable-autodetect
    --disable-network
    --disable-avdevice
    --disable-avfilter
    --disable-postproc
    --disable-everything
    --enable-pic
    --enable-pthreads
    --enable-zlib
    --enable-bzlib
    --enable-iconv
    --enable-videotoolbox
    --enable-audiotoolbox
    # Protocols
    --enable-protocol=file
    # Demuxers (film scoring & production video containers)
    --enable-demuxer=mov,matroska,avi,mpegts,mpegps,m4v,h264,hevc,mjpeg,wav,mp3,flac,ogg,aiff
    # Parsers
    --enable-parser=h264,hevc,mpeg4video,mpegvideo,mjpeg,vp8,vp9,dnxhd,aac,aac_latm,mpegaudio,ac3,flac,opus,vorbis
    # Video Decoders
    --enable-decoder=h264,hevc,prores,dnxhd,mpeg4,mpeg2video,mpeg1video,mjpeg,vp8,vp9,png,rawvideo,dvvideo
    # Hardware Acceleration (Apple VideoToolbox)
    --enable-hwaccel=h264_videotoolbox,hevc_videotoolbox,prores_videotoolbox,mpeg4_videotoolbox,mpeg2_videotoolbox,mpeg1_videotoolbox,vp9_videotoolbox
    # Audio Decoders
    --enable-decoder=aac,aac_latm,aac_at,mp3,mp3_at,mp2,ac3,eac3,flac,opus,vorbis,alac,alac_at,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be,pcm_f32le,pcm_f32be,pcm_f64le,pcm_u8,pcm_alaw,pcm_mulaw
    # Bitstream filters
    --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb,aac_adtstoasc
)

build_arch() {
    local ARCH="$1"
    local PREFIX="$2"
    local ARCH_BUILD_DIR="${WORK_DIR}/build-${ARCH}"

    echo "============================================================"
    echo "  Building static FFmpeg ${FFMPEG_VERSION} for ${ARCH} (macOS ${DEPLOYMENT_TARGET}+)"
    echo "============================================================"

    rm -rf "${ARCH_BUILD_DIR}" "${PREFIX}"
    mkdir -p "${ARCH_BUILD_DIR}"

    local EXTRA_CONF=()
    if [[ "${ARCH}" == "x86_64" ]]; then
        EXTRA_CONF+=(--arch=x86_64 --enable-cross-compile --target-os=darwin --disable-x86asm)
    else
        EXTRA_CONF+=(--arch=arm64 --target-os=darwin)
    fi

    local CFLAGS="-arch ${ARCH} -mmacosx-version-min=${DEPLOYMENT_TARGET} -O2"
    local LDFLAGS="-arch ${ARCH} -mmacosx-version-min=${DEPLOYMENT_TARGET}"

    (
        cd "${ARCH_BUILD_DIR}"
        "${SRC_DIR}/configure" \
            --prefix="${PREFIX}" \
            --cc="clang" \
            --cxx="clang++" \
            --extra-cflags="${CFLAGS}" \
            --extra-ldflags="${LDFLAGS}" \
            "${EXTRA_CONF[@]}" \
            "${COMMON_FLAGS[@]}"

        make -j"${CPU_COUNT}"
        make install
    )
}

build_arch "arm64" "${PREFIX_ARM64}"
build_arch "x86_64" "${PREFIX_X86_64}"

echo "[*] Creating Universal (arm64 + x86_64) static FFmpeg libraries..."
mkdir -p "${UNIVERSAL_PREFIX}/lib" "${UNIVERSAL_PREFIX}/include"
cp -R "${PREFIX_ARM64}/include/"* "${UNIVERSAL_PREFIX}/include/"

for lib in libavcodec.a libavformat.a libswscale.a libswresample.a libavutil.a; do
    lipo -create \
        "${PREFIX_ARM64}/lib/${lib}" \
        "${PREFIX_X86_64}/lib/${lib}" \
        -output "${UNIVERSAL_PREFIX}/lib/${lib}"
    lipo -info "${UNIVERSAL_PREFIX}/lib/${lib}"
done

echo "[+] Universal static FFmpeg ready at: ${UNIVERSAL_PREFIX}"
