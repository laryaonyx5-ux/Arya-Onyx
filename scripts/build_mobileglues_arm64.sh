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

# Apply the compatibility transform by matching exact upstream source
# markers. This avoids brittle unified-diff line offsets.
PATCH_FILE="$ROOT_DIR/patches/mobileglues/mc26x-output-arrays.patch"
SOURCE_FILE="$SOURCE_DIR/MobileGlues-cpp/gl/glsl/glsl_for_es.cpp"
python3 - "$SOURCE_FILE" "$PATCH_FILE" <<'PY'
import pathlib, sys
source_path, patch_path = map(pathlib.Path, sys.argv[1:])
source = source_path.read_text()
patch = patch_path.read_text().splitlines()
hunks, current = [], None
for line in patch:
    if line.startswith("@@ "):
        current = []
        hunks.append(current)
    elif current is not None and line.startswith("+") and not line.startswith("+++"):
        current.append(line[1:])
if len(hunks) != 2 or not all(hunks):
    raise SystemExit("Expected two non-empty compatibility additions")
helper = "\n".join(hunks[0]) + "\n"
hook = "\n".join(hunks[1]) + "\n"
anchor = "#define DEBUG 0\n"
if source.count(anchor) != 1 or "legalize_output_arrays" in source:
    raise SystemExit("Unexpected upstream source: DEBUG marker missing/duplicated or patch already applied")
source = source.replace(anchor, anchor + helper, 1)
hook_anchor = "    essl = forceSupporterOutput(essl);\n"
if source.count(hook_anchor) != 1:
    raise SystemExit("Could not uniquely locate ESSL post-processing marker")
source = source.replace(hook_anchor, hook_anchor + hook, 1)
source_path.write_text(source)
print("Applied Minecraft 26.x output-array compatibility transform.")
PY

cmake -S "$SOURCE_DIR/MobileGlues-cpp" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a \
  -DCMAKE_ANDROID_ARCH_ABI=arm64-v8a \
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
ELF_HEADER="$("$LLVM_BIN/llvm-readelf" -h "$LIBRARY")"
printf '%s\\n' "$ELF_HEADER"
if ! grep -Eiq 'AArch64|EM_AARCH64' <<<"$ELF_HEADER"; then
  echo "MobileGlues was not compiled for arm64-v8a. CMake target settings:" >&2
  grep -E '^(ANDROID_ABI|CMAKE_ANDROID_ARCH_ABI|CMAKE_SYSTEM_PROCESSOR|CMAKE_ANDROID_NDK):' "$BUILD_DIR/CMakeCache.txt" >&2 || true
  echo "Compiler target flags:" >&2
  grep -oE -- '--target=[^ ]+' "$BUILD_DIR/compile_commands.json" | sort -u >&2 || true
  exit 1
fi
"$LLVM_BIN/llvm-strip" --strip-unneeded "$LIBRARY"

DEST="$ROOT_DIR/app_pojavlauncher/src/main/jniLibs/arm64-v8a"
mkdir -p "$DEST"
install -m 0644 "$LIBRARY" "$DEST/libmobileglues.so"

echo "Bundled MobileGlues 2.0.1 for arm64-v8a:"
ls -lh "$DEST/libmobileglues.so"
