#!/usr/bin/env bash
# Builds the model runtime that is bundled into the app, from source, for a chosen minimum macOS.
#
#   ./scripts/build_llama_runtime.sh        builds if needed; prints the folder with the result
#
# Why from source: a prebuilt runtime (Homebrew's, for one) is made for the macOS of the machine it
# is installed on and refuses to start on anything older. Built here, the runtime runs on
# WRITERIGHT_MIN_MACOS (default 26.0) and later, whatever macOS the release machine has.
#
# What is built: ONE program, llama-server, from the release sources of llama.cpp and ggml (the
# two archives named below, each checked against its SHA-256). The Metal (GPU), CPU and Accelerate
# backends are linked into it, so it needs nothing but macOS itself: no library next to it, no
# folder to look in for backends. Left out, because the app never uses them: the web interface,
# HTTPS (the app talks plain HTTP to 127.0.0.1) and OpenMP.
#
# The result is kept in .build/llama-runtime/<key>/ and built once: the key is made of the two
# versions, the minimum macOS and a hash of everything else that shapes the program (this script,
# the build options, the compiler, the SDK and cmake). In that folder:
#   Runtime/llama-server      the program
#   licenses/                 the licences of what is in it, and THIRD_PARTY_VERSIONS.txt
#   RUNTIME_INFO.txt          sources with their checksums, deployment target, tools used, and the
#                             checksum of every other file in the folder
#
# Needs: Xcode, and cmake (from PATH, or WRITERIGHT_CMAKE=/path/to/cmake). The two archives are
# fetched with curl on the first build; to build without a network, put them into
# .build/llama-runtime/downloads/ under the file names below.
#
# Environment:
#   WRITERIGHT_MIN_MACOS      minimum macOS of the runtime (default 26.0)
#   WRITERIGHT_CMAKE          the cmake to use (default: the one on PATH)
#   WRITERIGHT_BUILD_JOBS     compile jobs at a time (default: the number of processor cores)
#   WRITERIGHT_RUNTIME_CACHE  where downloads and results are kept (default .build/llama-runtime)
set -euo pipefail

# Everything this script says goes to the error stream; the only line on standard output is the
# folder of the finished runtime, for scripts/package_dmg.sh to read.
exec 3>&1 1>&2

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MIN_MACOS="${WRITERIGHT_MIN_MACOS:-26.0}"
CACHE_DIR="${WRITERIGHT_RUNTIME_CACHE:-${ROOT_DIR}/.build/llama-runtime}"
JOBS="${WRITERIGHT_BUILD_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

# The versions the app is tested with. They are the release sources: the llama.cpp archive is the
# tree of the commit below (tag v1.2.0), the ggml one carries the checksum Homebrew's formula for
# ggml 1.3.0 names. To move to other versions, change the six lines, run
# ./scripts/update_llama_notices.py for the new llama.cpp tag, and run the live model tests
# (README, "Build, Test & Standalone .dmg Packaging") against the new runtime.
LLAMA_VERSION="1.2.0"
LLAMA_COMMIT="7b923e60af99239b876f33c192b736623ab573cf"
LLAMA_URL="https://github.com/ggml-org/llama.cpp/archive/refs/tags/v${LLAMA_VERSION}.tar.gz"
LLAMA_SHA256="37b7738ab4410424bc0534720c39b9cfd0157f2ee99f971b2428f512c386f895"
GGML_VERSION="1.3.0"
GGML_URL="https://github.com/ggml-org/ggml/archive/refs/tags/v${GGML_VERSION}.tar.gz"
GGML_SHA256="23607509b44d9a6ced6f0ebfbc19505c014a47395e8edd1082b1a9fc61322832"
# What llama-server says about itself. A build from a git checkout reads both from git; an archive
# has no history, so they are given here: the number of commits up to the tag and the short commit.
LLAMA_BUILD_NUMBER="13368"
LLAMA_BUILD_COMMIT="${LLAMA_COMMIT:0:9}"

LLAMA_ARCHIVE="llama.cpp-${LLAMA_VERSION}.tar.gz"
GGML_ARCHIVE="ggml-${GGML_VERSION}.tar.gz"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

sha256_of() {
  shasum -a 256 "$1" | awk '{print $1}'
}

if [[ ! "$MIN_MACOS" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  fail "WRITERIGHT_MIN_MACOS must be a macOS version such as 26.0, not \"${MIN_MACOS}\"."
fi
if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
  fail "WRITERIGHT_BUILD_JOBS must be a number, not \"${JOBS}\"."
fi
if [[ "$(uname -m)" != "arm64" ]]; then
  fail "the model runtime is built on and for Apple Silicon; this Mac is $(uname -m)."
fi

CMAKE_BIN="${WRITERIGHT_CMAKE:-$(command -v cmake || true)}"
if [[ -z "$CMAKE_BIN" || ! -x "$CMAKE_BIN" ]]; then
  fail "cmake is needed to build the model runtime and was not found: put it on PATH or set WRITERIGHT_CMAKE=/path/to/cmake (one way to get it without installing anything system-wide: python3 -m venv <folder> && <folder>/bin/pip install cmake)."
fi

CC_BIN="$(xcrun -f clang)"
CXX_BIN="$(xcrun -f clang++)"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
COMPILER_VERSION="$("$CC_BIN" --version | head -1)"
CMAKE_VERSION="$("$CMAKE_BIN" --version | head -1 | awk '{print $3}')"

# Options that both builds share. Nothing is taken from Homebrew or /usr/local: with them on the
# search path cmake could link a library from there, which would exist on no other Mac.
shared_options() {
  cat <<OPTIONS
-DCMAKE_BUILD_TYPE=Release
-DCMAKE_OSX_ARCHITECTURES=arm64
-DCMAKE_OSX_DEPLOYMENT_TARGET=${MIN_MACOS}
-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local;/opt/local
-DCMAKE_FIND_USE_PACKAGE_REGISTRY=OFF
-DCMAKE_FIND_USE_SYSTEM_PACKAGE_REGISTRY=OFF
-DBUILD_SHARED_LIBS=OFF
-DBLA_VENDOR=Apple
OPTIONS
}

# ggml as Homebrew builds it (link-time optimisation on, not tuned for the build machine's
# processor), except: static libraries in place of loadable backends, and no OpenMP. Loadable
# backends are what allow one CPU backend per processor generation; a static build has one, and
# it is the one for every Apple Silicon Mac (the flags of Homebrew's "apple_m1" variant). The GPU
# does the work in the app; the CPU backend is the fallback.
ggml_options() {
  cat <<OPTIONS
-DGGML_ALL_WARNINGS=OFF
-DGGML_BUILD_EXAMPLES=OFF
-DGGML_BUILD_TESTS=OFF
-DGGML_CCACHE=OFF
-DGGML_LTO=ON
-DGGML_NATIVE=OFF
-DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod
-DGGML_METAL=ON
-DGGML_METAL_EMBED_LIBRARY=ON
-DGGML_ACCELERATE=ON
-DGGML_BLAS=ON
-DGGML_BLAS_VENDOR=Apple
-DGGML_OPENMP=OFF
OPTIONS
}

# llama.cpp as Homebrew builds it (a release build against the separately built ggml), except:
# static, without the web interface (LLAMA_BUILD_UI; nothing is downloaded in its place either)
# and without OpenSSL.
llama_options() {
  cat <<OPTIONS
-DLLAMA_BUILD_IS_DEV=OFF
-DLLAMA_BUILD_NUMBER=${LLAMA_BUILD_NUMBER}
-DLLAMA_BUILD_COMMIT=${LLAMA_BUILD_COMMIT}
-DLLAMA_USE_SYSTEM_GGML=ON
-DLLAMA_ALL_WARNINGS=OFF
-DLLAMA_BUILD_TESTS=OFF
-DLLAMA_BUILD_EXAMPLES=OFF
-DLLAMA_BUILD_APP=OFF
-DLLAMA_BUILD_TOOLS=ON
-DLLAMA_BUILD_SERVER=ON
-DLLAMA_BUILD_UI=OFF
-DLLAMA_USE_PREBUILT_UI=OFF
-DLLAMA_CONNECT=OFF
-DLLAMA_OPENSSL=OFF
OPTIONS
}

RECIPE="$(
  echo "llama.cpp ${LLAMA_VERSION} ${LLAMA_SHA256} ${LLAMA_BUILD_NUMBER} ${LLAMA_BUILD_COMMIT}"
  echo "ggml ${GGML_VERSION} ${GGML_SHA256}"
  echo "compiler ${COMPILER_VERSION}"
  echo "sdk ${SDK_VERSION}"
  echo "cmake ${CMAKE_VERSION}"
  # How the options are used (compiler flags, checks, what is copied) is written further down.
  echo "script $(sha256_of "${BASH_SOURCE[0]}")"
  shared_options
  ggml_options
  llama_options
)"
RECIPE_HASH="$(printf '%s\n' "$RECIPE" | shasum -a 256 | cut -c1-12)"
KEY="llama.cpp-${LLAMA_VERSION}_ggml-${GGML_VERSION}_macos-${MIN_MACOS}_${RECIPE_HASH}"
# The folder's real name, without links or "..": the compiler reports files by that name, and the
# mapping below, which keeps the build machine's folders out of the program, has to match it.
mkdir -p "$CACHE_DIR"
CACHE_DIR="$(cd "$CACHE_DIR" && pwd -P)"
OUT_DIR="${CACHE_DIR}/${KEY}"
DOWNLOADS_DIR="${CACHE_DIR}/downloads"

# files_in <folder>: every file of a finished build except the record itself, one per line.
files_in() {
  (cd "$1" && find . ! -type d ! -path ./RUNTIME_INFO.txt | sed 's|^\./||' | LC_ALL=C sort)
}

# is_finished <folder>: true for a finished build in which every file, the licences included, still
# has the checksum that was written down for it, with none missing and none added.
is_finished() {
  local DIR="$1" RECORD NAME
  [[ -f "${DIR}/RUNTIME_INFO.txt" && -x "${DIR}/Runtime/llama-server" ]] || return 1
  RECORD="$(sed -n 's/^file: //p' "${DIR}/RUNTIME_INFO.txt")"
  [[ "$(sed 's/^[^ ]* //' <<< "$RECORD")" == "$(files_in "$DIR")" ]] || return 1
  while IFS= read -r NAME; do
    [[ "${NAME%% *}" == "$(sha256_of "${DIR}/${NAME#* }")" ]] || return 1
  done <<< "$RECORD"
}

if is_finished "$OUT_DIR"; then
  echo "==> Model runtime for macOS ${MIN_MACOS} is already built: ${OUT_DIR}"
  echo "$OUT_DIR" >&3
  exit 0
elif [[ -d "$OUT_DIR" ]]; then
  echo "==> The model runtime in ${OUT_DIR} does not match its record; building it again."
fi

# fetch <file name> <address> <sha256>: the archive, from the downloads folder or the network,
# and in both cases only with the expected checksum.
fetch() {
  local FILE="${DOWNLOADS_DIR}/$1" URL="$2" EXPECTED="$3" ACTUAL
  mkdir -p "$DOWNLOADS_DIR"
  if [[ -f "$FILE" ]]; then
    ACTUAL="$(sha256_of "$FILE")"
    if [[ "$ACTUAL" == "$EXPECTED" ]]; then
      return 0
    fi
    fail "${FILE} is not the expected source archive (SHA-256 ${ACTUAL}, expected ${EXPECTED}). Remove it to have it fetched again."
  fi
  echo "    Fetching ${URL}"
  rm -f "${FILE}.part"
  if ! curl -fsSL --retry 3 --connect-timeout 20 --max-time 900 -o "${FILE}.part" "$URL"; then
    rm -f "${FILE}.part"
    fail "could not fetch ${URL}."
  fi
  ACTUAL="$(sha256_of "${FILE}.part")"
  if [[ "$ACTUAL" != "$EXPECTED" ]]; then
    rm -f "${FILE}.part"
    fail "the archive fetched from ${URL} has SHA-256 ${ACTUAL}, expected ${EXPECTED}. Refusing to build from it."
  fi
  mv "${FILE}.part" "$FILE"
}

echo "==> Building the model runtime for macOS ${MIN_MACOS} or later (llama.cpp ${LLAMA_VERSION}, ggml ${GGML_VERSION})..."
fetch "$LLAMA_ARCHIVE" "$LLAMA_URL" "$LLAMA_SHA256"
fetch "$GGML_ARCHIVE" "$GGML_URL" "$GGML_SHA256"

# A work folder and a log of its own for each run: two at the same time do not disturb each other.
WORK_DIR="${CACHE_DIR}/work/${KEY}-$$"
if [[ "$WORK_DIR" =~ [[:space:]] ]]; then
  fail "the build folder ${WORK_DIR} has a space in its name, which the compiler options cannot carry: set WRITERIGHT_RUNTIME_CACHE to a folder without one."
fi
STAGE_DIR="${WORK_DIR}/out"
LOG="${CACHE_DIR}/${KEY}-$$.log"
trap 'rm -rf "$WORK_DIR"' EXIT
trap 'exit 130' INT TERM
rm -rf "$WORK_DIR"
mkdir -p "${WORK_DIR}/src" "${STAGE_DIR}/Runtime" "${STAGE_DIR}/licenses"
: > "$LOG"

tar -xzf "${DOWNLOADS_DIR}/${LLAMA_ARCHIVE}" -C "${WORK_DIR}/src"
tar -xzf "${DOWNLOADS_DIR}/${GGML_ARCHIVE}" -C "${WORK_DIR}/src"
LLAMA_SRC="${WORK_DIR}/src/llama.cpp-${LLAMA_VERSION}"
GGML_SRC="${WORK_DIR}/src/ggml-${GGML_VERSION}"
GGML_PREFIX="${WORK_DIR}/ggml"
[[ -f "${LLAMA_SRC}/CMakeLists.txt" && -f "${GGML_SRC}/CMakeLists.txt" ]] \
  || fail "the source archives do not unpack to ${LLAMA_SRC} and ${GGML_SRC}."

# The compiler writes source file names into the program (they appear in its error messages).
# Without the mapping they would be the folders of the build machine, in a public file.
PATH_FLAGS="-ffile-prefix-map=${WORK_DIR}/="

# run_logged <what it is> <command...>: output goes to the log; a failure shows its end.
run_logged() {
  local WHAT="$1"
  shift
  echo "    ${WHAT}..."
  # A plain environment: no compiler or linker settings of the person building, only the system's
  # own tools (a different sed or make earlier on PATH must not change what is built), and git
  # kept from reading this repository's commit into the sources unpacked inside it.
  if ! env -i HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" LANG=C LC_ALL=C \
        PATH="/usr/bin:/bin:/usr/sbin:/sbin" DEVELOPER_DIR="$DEVELOPER_DIR" \
        GIT_CEILING_DIRECTORIES="${WORK_DIR}/src" ZERO_AR_DATE=1 \
        "$@" >> "$LOG" 2>&1; then
    echo "----- the last lines of ${LOG} -----" >&2
    tail -40 "$LOG" >&2
    fail "${WHAT} failed; the whole output is in ${LOG}."
  fi
}

# options_of <function>: its lines as arguments (bash 3.2 has no readarray).
CONFIGURE_ARGS=()
options_of() {
  local LINE
  CONFIGURE_ARGS=()
  while IFS= read -r LINE; do
    [[ -n "$LINE" ]] && CONFIGURE_ARGS+=("$LINE")
  done < <(shared_options; "$1")
}

options_of ggml_options
run_logged "Configuring ggml ${GGML_VERSION}" \
  "$CMAKE_BIN" -S "$GGML_SRC" -B "${WORK_DIR}/build-ggml" -G "Unix Makefiles" -Wno-dev \
    "-DCMAKE_C_COMPILER=${CC_BIN}" "-DCMAKE_CXX_COMPILER=${CXX_BIN}" "-DCMAKE_OSX_SYSROOT=${SDK_PATH}" \
    "-DCMAKE_C_FLAGS=${PATH_FLAGS}" "-DCMAKE_CXX_FLAGS=${PATH_FLAGS}" \
    "-DCMAKE_INSTALL_PREFIX=${GGML_PREFIX}" "${CONFIGURE_ARGS[@]}"
run_logged "Building ggml (${JOBS} jobs)" "$CMAKE_BIN" --build "${WORK_DIR}/build-ggml" --parallel "$JOBS"
run_logged "Installing ggml into the work folder" "$CMAKE_BIN" --install "${WORK_DIR}/build-ggml"

options_of llama_options
run_logged "Configuring llama.cpp ${LLAMA_VERSION}" \
  "$CMAKE_BIN" -S "$LLAMA_SRC" -B "${WORK_DIR}/build-llama" -G "Unix Makefiles" -Wno-dev \
    "-DCMAKE_C_COMPILER=${CC_BIN}" "-DCMAKE_CXX_COMPILER=${CXX_BIN}" "-DCMAKE_OSX_SYSROOT=${SDK_PATH}" \
    "-DCMAKE_C_FLAGS=${PATH_FLAGS}" "-DCMAKE_CXX_FLAGS=${PATH_FLAGS}" \
    "-Dggml_DIR=${GGML_PREFIX}/lib/cmake/ggml" "${CONFIGURE_ARGS[@]}"
run_logged "Building llama-server (${JOBS} jobs)" \
  "$CMAKE_BIN" --build "${WORK_DIR}/build-llama" --target llama-server --parallel "$JOBS"

BUILT="${WORK_DIR}/build-llama/bin/llama-server"
[[ -x "$BUILT" ]] || fail "the build finished without ${BUILT}."
SERVER="${STAGE_DIR}/Runtime/llama-server"
cp "$BUILT" "$SERVER"
chmod 755 "$SERVER"

echo "    Checking the program..."
# 1. It is built for exactly the macOS that was asked for.
BUILT_FOR="$(xcrun vtool -show-build "$SERVER" | awk '$1 == "minos" {print $2}' | sort -u | tr '\n' ' ' | sed 's/ $//')"
[[ "$BUILT_FOR" == "$MIN_MACOS" ]] \
  || fail "llama-server was built for macOS \"${BUILT_FOR}\", not ${MIN_MACOS}."
# 2. It loads nothing but macOS itself.
while IFS= read -r DEPENDENCY; do
  case "$DEPENDENCY" in
    /usr/lib/*|/System/*) ;;
    *) fail "llama-server would load ${DEPENDENCY}, which is not part of macOS." ;;
  esac
done < <(otool -L "$SERVER" | tail -n +2 | awk '{print $1}')
if otool -l "$SERVER" | grep -q "LC_RPATH"; then
  fail "llama-server has a library search path of its own; a program that needs no library must not."
fi
# 3. No folder of the build machine, of Homebrew or of /usr/local is written into it.
for FORBIDDEN in "$WORK_DIR" "$ROOT_DIR" "$HOME" "/opt/homebrew" "/usr/local"; do
  if LC_ALL=C grep -qaF -- "$FORBIDDEN" "$SERVER"; then
    fail "llama-server contains the text \"${FORBIDDEN}\"; it must not name folders of the build machine."
  fi
done
# 4. It starts, and is the version that was asked for.
REPORTS="$("$SERVER" --version 2>&1 || true)"
[[ "$REPORTS" == *"version: ${LLAMA_VERSION} "* ]] \
  || fail "llama-server does not report version ${LLAMA_VERSION}: ${REPORTS}"
# 5. The web interface is not in it. Its npm packages would need their notices in the app
#    (licenses/llama.cpp-THIRD-PARTY-NOTICES.txt says they are not there).
grep -q "UI: embedded 0 assets" "$LOG" \
  || fail "the build does not say that it left the web interface out (\"UI: embedded 0 assets\" in ${LOG})."

cp "${LLAMA_SRC}/LICENSE" "${STAGE_DIR}/licenses/llama.cpp-LICENSE.txt"
cp "${GGML_SRC}/LICENSE" "${STAGE_DIR}/licenses/ggml-LICENSE.txt"
{
  echo "Runtime components bundled in this build (built from their release sources by"
  echo "scripts/build_llama_runtime.sh, for macOS ${MIN_MACOS} or later):"
  echo "llama.cpp ${LLAMA_VERSION}"
  echo "ggml ${GGML_VERSION}"
  echo
  echo "llama-server reports:"
  printf '%s\n' "$REPORTS" | head -2
} > "${STAGE_DIR}/licenses/THIRD_PARTY_VERSIONS.txt"

{
  echo "llama.cpp: ${LLAMA_VERSION}"
  echo "llama.cpp commit: ${LLAMA_COMMIT}"
  echo "llama.cpp source: ${LLAMA_URL}"
  echo "llama.cpp source sha256: ${LLAMA_SHA256}"
  echo "ggml: ${GGML_VERSION}"
  echo "ggml source: ${GGML_URL}"
  echo "ggml source sha256: ${GGML_SHA256}"
  echo "deployment target: ${MIN_MACOS}"
  echo "shape: one program; Metal, CPU and Accelerate backends inside; no web interface, HTTPS or OpenMP"
  echo "compiler: ${COMPILER_VERSION}"
  echo "sdk: macOS ${SDK_VERSION}"
  echo "cmake: ${CMAKE_VERSION}"
  echo "recipe: ${RECIPE_HASH}"
  echo "llama-server sha256: $(sha256_of "$SERVER")"
  files_in "$STAGE_DIR" | while IFS= read -r NAME; do
    echo "file: $(sha256_of "${STAGE_DIR}/${NAME}") ${NAME}"
  done
} > "${WORK_DIR}/RUNTIME_INFO.txt"
mv "${WORK_DIR}/RUNTIME_INFO.txt" "${STAGE_DIR}/RUNTIME_INFO.txt"

# Another run may have finished the same build in the meantime; its result is as good.
if ! is_finished "$OUT_DIR"; then
  rm -rf "$OUT_DIR"
  mv "$STAGE_DIR" "$OUT_DIR"
fi
mv "$LOG" "${CACHE_DIR}/${KEY}.log"
rm -rf "$WORK_DIR"
rmdir "${CACHE_DIR}/work" 2>/dev/null || true
is_finished "$OUT_DIR" || fail "the finished runtime in ${OUT_DIR} does not match its own record."

echo "==> Model runtime built: ${OUT_DIR}/Runtime/llama-server ($(du -h "${OUT_DIR}/Runtime/llama-server" | awk '{print $1}'), macOS ${MIN_MACOS} or later)"
echo "$OUT_DIR" >&3
