#!/bin/bash
# Builds the Tesseract text-recognition library that Kuralmark uses to read text from pictures and PDFs,
# as one libtesseract.dylib with Leptonica built in and no other libraries needed.
#
#   mac/scripts/build-tesseract.sh <output folder> [arch ...]     (default: the Mac's own arch)
#
# Both projects come from their GitHub repos at a fixed tag, and each checkout is checked against the commit
# it should be, so a moved tag is noticed. Kuralmark hands the library raw pixels, so Leptonica is built
# without its picture-file readers. A finished build is kept and reused until the versions here change.
# Needs CMake (brew install cmake) and git.

set -euo pipefail

LEPTONICA_TAG="1.87.0"
LEPTONICA_COMMIT="13275a278eb55b5746e33f95fbf5a2c8f604b3ab"
TESSERACT_TAG="5.5.5"
TESSERACT_COMMIT="4292f6890aa86ef64eba32090358f40f69dd6d28"
MIN_MACOS="14.0"

OUT="${1:?Give the folder for libtesseract.dylib}"
shift || true
ARCHS=("$@")
if [[ ${#ARCHS[@]} -eq 0 ]]; then ARCHS=("$(uname -m)"); fi

if ! command -v cmake >/dev/null 2>&1; then
    echo "✗ Kuralmark needs CMake to build its text-recognition library. Install it with: brew install cmake" >&2
    exit 1
fi

STAMP="leptonica-$LEPTONICA_TAG tesseract-$TESSERACT_TAG archs ${ARCHS[*]} macos $MIN_MACOS"
LIB="$OUT/libtesseract.dylib"
if [[ "$(uname)" != "Darwin" ]]; then LIB="$OUT/libtesseract.so"; fi
if [[ -f "$LIB" && "$(cat "$OUT/.built" 2>/dev/null)" == "$STAMP" ]]; then
    echo "→ Text-recognition library already built ($STAMP)"
    exit 0
fi

WORK="$OUT/.work"
mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"
JOBS="$( (sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4) | tr -d ' ')"

fetch() { # repo tag commit folder
    local repo="$1" tag="$2" commit="$3" dir="$WORK/$4"
    if [[ ! -d "$dir/.git" ]] || [[ "$(git -C "$dir" rev-parse HEAD)" != "$commit" ]]; then
        rm -rf "$dir"
        git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" "https://github.com/$repo" "$dir"
    fi
    local got
    got="$(git -C "$dir" rev-parse HEAD)"
    if [[ "$got" != "$commit" ]]; then
        echo "✗ $repo $tag is commit $got, not $commit as expected, so it wasn't used." >&2
        exit 1
    fi
}

echo "→ Getting Leptonica $LEPTONICA_TAG and Tesseract $TESSERACT_TAG"
fetch DanBloomberg/leptonica "$LEPTONICA_TAG" "$LEPTONICA_COMMIT" leptonica
fetch tesseract-ocr/tesseract "$TESSERACT_TAG" "$TESSERACT_COMMIT" tesseract

BUILT=()
for ARCH in "${ARCHS[@]}"; do
    echo "→ Building the text-recognition library for $ARCH (a few minutes the first time)"
    PREFIX="$WORK/prefix-$ARCH"
    APPLE=()
    CROSS=()
    if [[ "$(uname)" == "Darwin" ]]; then
        APPLE=(-DCMAKE_OSX_ARCHITECTURES="$ARCH" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_MACOS")
        # Tesseract picks its fast maths (NEON or AVX) from the processor CMake reports, which is the Mac's own
        # unless told otherwise. On an Apple silicon Mac, building for Intel needs it told (its checks then run
        # under Rosetta).
        if [[ "$ARCH" != "$(uname -m)" ]]; then
            CROSS=(-DCMAKE_APPLE_SILICON_PROCESSOR="$ARCH")
        fi
    fi

    cmake -S "$WORK/leptonica" -B "$WORK/build-leptonica-$ARCH" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DBUILD_PROG=OFF -DSW_BUILD=OFF -DENABLE_ZLIB=OFF -DENABLE_PNG=OFF -DENABLE_GIF=OFF -DENABLE_JPEG=OFF \
        -DENABLE_TIFF=OFF -DENABLE_WEBP=OFF -DENABLE_OPENJPEG=OFF "${APPLE[@]+"${APPLE[@]}"}" >/dev/null
    cmake --build "$WORK/build-leptonica-$ARCH" --config Release -j "$JOBS" >/dev/null
    cmake --install "$WORK/build-leptonica-$ARCH" >/dev/null

    cmake -S "$WORK/tesseract" -B "$WORK/build-tesseract-$ARCH" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_PREFIX_PATH="$PREFIX" -DBUILD_SHARED_LIBS=ON \
        -DBUILD_TRAINING_TOOLS=OFF -DBUILD_TESTS=OFF -DDISABLE_TIFF=ON -DDISABLE_ARCHIVE=ON -DDISABLE_CURL=ON \
        -DGRAPHICS_DISABLED=ON -DOPENMP_BUILD=OFF -DENABLE_NATIVE=OFF -DINSTALL_CONFIGS=OFF -DENABLE_CCACHE=OFF \
        -DCMAKE_INSTALL_NAME_DIR=@rpath "${APPLE[@]+"${APPLE[@]}"}" "${CROSS[@]+"${CROSS[@]}"}" >/dev/null
    cmake --build "$WORK/build-tesseract-$ARCH" --config Release --target libtesseract -j "$JOBS" >/dev/null

    if [[ "$(uname)" == "Darwin" ]]; then
        FOUND="$(find "$WORK/build-tesseract-$ARCH" -name 'libtesseract*.dylib' -type f | head -1)"
    else
        FOUND="$(find "$WORK/build-tesseract-$ARCH" -name 'libtesseract.so.*' -type f | head -1)"
    fi
    if [[ -z "$FOUND" ]]; then echo "✗ The text-recognition library wasn't built for $ARCH." >&2; exit 1; fi
    BUILT+=("$FOUND")
done

mkdir -p "$OUT"
rm -f "$LIB"
if [[ "$(uname)" == "Darwin" ]]; then
    lipo -create "${BUILT[@]}" -output "$LIB"
    install_name_tool -id "@rpath/libtesseract.dylib" "$LIB"
    # Only libraries that come with macOS may be needed.
    # (otool lists them under a heading line for each processor, which doesn't start with a space.)
    if otool -L "$LIB" | grep -E '^\s' | grep -v -E '^\s+(/usr/lib/|/System/Library/|@rpath/libtesseract)' | grep -q .; then
        echo "✗ libtesseract.dylib needs a library that isn't part of macOS:" >&2
        otool -L "$LIB" >&2
        exit 1
    fi
else
    cp "${BUILT[0]}" "$LIB"
fi
echo "$STAMP" > "$OUT/.built"
echo "✓ Built $LIB"
