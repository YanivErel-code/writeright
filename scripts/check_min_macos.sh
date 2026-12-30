#!/usr/bin/env bash
# Checks that everything inside an app runs on a given macOS.
#
#   ./scripts/check_min_macos.sh [--table] <WriteRight.app or a folder> <macOS version, e.g. 26.0>
#
# Every program and library in the folder (the app's executable, the model runtime, the updater
# framework and its helpers) states the oldest macOS it was built for. This reads that from each
# of them, every architecture of a universal file included, and fails, naming the files, if one
# asks for a newer macOS than the version given, or states none. --table prints one row per file.
# It also fails on what it could not vouch for: a link that leads out of the folder, and a static
# library (a file for building with, which has no place in an app).
#
# scripts/package_dmg.sh runs it on each app it builds: the app promises a minimum macOS in its
# Info.plist, and a single bundled file built for a newer system would break that promise only
# when somebody on the older system opens the app.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

TABLE=0
if [[ "${1:-}" == "--table" ]]; then
  TABLE=1
  shift
fi
if [[ $# -ne 2 || ! -d "$1" || ! "$2" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo "Usage: $(basename "$0") [--table] <app or folder> <macOS version, e.g. 26.0>" >&2
  exit 2
fi
TARGET="${1%/}"
FLOOR="$2"

# version_above A B: true when version A is newer than version B.
version_above() {
  local IFS=.
  local A=($1) B=($2) I X Y
  for I in 0 1 2; do
    X="${A[$I]:-0}"
    Y="${B[$I]:-0}"
    if (( 10#$X > 10#$Y )); then return 0; fi
    if (( 10#$X < 10#$Y )); then return 1; fi
  done
  return 1
}

# minimums_of <file>: the macOS each architecture of the file was built for, one per line.
# (Files built for macOS 10.13 or older carry it in another load command than newer ones.)
minimums_of() {
  xcrun vtool -show-build "$1" 2>/dev/null | awk '
    $1 == "cmd" { command = $2 }
    command == "LC_BUILD_VERSION" && $1 == "minos" { print $2 }
    command == "LC_VERSION_MIN_MACOSX" && $1 == "version" { print $2 }
  '
}

CHECKED=0
NEWEST="0"
PROBLEMS=()
REAL_TARGET="$(cd "$TARGET" && pwd -P)"
while IFS= read -r -d '' FILE; do
  NAME="${FILE#"${TARGET}/"}"
  if [[ -L "$FILE" ]]; then
    POINTS_TO="$(realpath "$FILE" 2>/dev/null || true)"
    if [[ "$POINTS_TO" != "$REAL_TARGET" && "$POINTS_TO" != "$REAL_TARGET"/* ]]; then
      PROBLEMS+=("${NAME} is a link that leads outside (to $(readlink "$FILE"))")
    fi
    continue
  fi
  KIND="$(file -b "$FILE")"
  if [[ "$KIND" == *"ar archive"* ]]; then
    PROBLEMS+=("${NAME} is a static library")
    continue
  fi
  [[ "$KIND" == *"Mach-O"* ]] || continue
  CHECKED=$((CHECKED + 1))
  MINIMUMS="$(minimums_of "$FILE" | sort -u | tr '\n' ' ' | sed 's/ $//')"
  if [[ "$TABLE" == "1" ]]; then
    printf '%-8s %s\n' "${MINIMUMS:-none}" "$NAME"
  fi
  if [[ -z "$MINIMUMS" ]]; then
    PROBLEMS+=("${NAME} does not state a minimum macOS")
    continue
  fi
  for MINIMUM in $MINIMUMS; do
    if version_above "$MINIMUM" "$NEWEST"; then
      NEWEST="$MINIMUM"
    fi
    if version_above "$MINIMUM" "$FLOOR"; then
      PROBLEMS+=("${NAME} needs macOS ${MINIMUM}")
    fi
  done
done < <(find "$TARGET" \( -type f -o -type l \) -print0)

if [[ "$CHECKED" == "0" && ${#PROBLEMS[@]} -eq 0 ]]; then
  echo "ERROR: no program or library found in ${TARGET}." >&2
  exit 1
fi
if [[ ${#PROBLEMS[@]} -gt 0 ]]; then
  echo "ERROR: ${TARGET} is meant to run on macOS ${FLOOR}, but:" >&2
  for PROBLEM in "${PROBLEMS[@]}"; do
    echo "       ${PROBLEM}" >&2
  done
  if [[ "${PROBLEMS[*]}" == *" needs macOS "* ]]; then
    echo "       Build those files for macOS ${FLOOR}, or raise the minimum (WRITERIGHT_MIN_MACOS)." >&2
  fi
  exit 1
fi
echo "    Minimum macOS ${FLOOR}: ${CHECKED} programs and libraries checked, the newest requirement among them is macOS ${NEWEST}."
