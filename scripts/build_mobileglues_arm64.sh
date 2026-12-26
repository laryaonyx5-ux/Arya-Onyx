#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$NDK" || ! -f "$NDK/build/cmake/android.toolchain.cmake" ]]; then
  echo "ANDROID_NDK_HOME (or ANDROID_NDK_ROOT) must point to an installed Android NDK." >&2
  exit 1
fi

# MobileGlues 2.0.1 core. This commit contains the token-aware uniform-default
# parser that fixes identifiers such as _uniform_instance_00_03 being mistaken
# for a GLSL uniform declaration.
MOBILEGLUES_COMMIT="e341beb88fea57e9e4153d36efa0ba1333f77dc0"
WORK_DIR="${RUNNER_TEMP:-/tmp}/arya-onyx-mobileglues"
SOURCE_DIR="$WORK_DIR/MobileGlues"
BUILD_DIR="$WORK_DIR/build-arm64"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

git clone https://github.com/MobileGL-Dev/MobileGlues.git "$SOURCE_DIR"
git -C "$SOURCE_DIR" checkout "$MOBILEGLUES_COMMIT"
git -C "$SOURCE_DIR" submodule update --init --recursive

# Minecraft 26.x can emit fragment-output arrays that are rejected by some
# mobile GLES compilers when indexed dynamically. Apply the maintained
# compatibility transform, and fail rather than silently building unpatched.
PATCH_FILE="$ROOT_DIR/patches/mobileglues/mc26x-output-arrays.patch"
git -C "$SOURCE_DIR" apply --check "$PATCH_FILE"
git -C "$SOURCE_DIR" apply "$PATCH_FILE"
git -C "$SOURCE_DIR" apply "$ROOT_DIR/patches/mobileglues/mc26x-output-arrays.patch"

cmake -S "$SOURCE_DIR/MobileGlues-cpp" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-21 \
  -DCMAKE_BUILD_TYPE=Release \
  -DANDROID_STL=c++_static

cmake --build "$BUILD_DIR" --target mobileglues --parallel

LIBRARY="$BUILD_DIR/libmobileglues.so"
if [[ ! -s "$LIBRARY" ]]; then
  echo "MobileGlues build did not produce $LIBRARY" >&2
  exit 1
fi

LLVM_BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
"$LLVM_BIN/llvm-strip" --strip-unneeded "$LIBRARY"
"$LLVM_BIN/llvm-readelf" -h "$LIBRARY" | grep -q "AArch64" || {
  echo "The generated MobileGlues library is not an AArch64 binary." >&2
  exit 1
}

DEST="$ROOT_DIR/app_pojavlauncher/src/main/jniLibs/arm64-v8a"
mkdir -p "$DEST"
install -m 0644 "$LIBRARY" "$DEST/libmobileglues.so"

echo "Bundled MobileGlues 2.0.1 for arm64-v8a:"
ls -lh "$DEST/libmobileglues.so"
