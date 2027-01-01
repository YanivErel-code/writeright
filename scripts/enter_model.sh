#!/usr/bin/env bash
# Enters the model that comes with the app (MeasuredModel.reader): its size, the checksum over its
# samples and the SHA-256 of the whole file, in the one place that holds them,
# Sources/WriteRightCore/MeasuredModel.swift. The download of the Lite copies, the names in Settings and
# scripts/package_dmg.sh take them from there.
#
#   scripts/enter_model.sh <model.gguf>             enters the file
#   scripts/enter_model.sh --print <model.gguf>     only prints the two lines
#   scripts/enter_model.sh --replace <model.gguf>   puts it in the place of one that was never published
#   scripts/enter_model.sh --add <model.gguf>       enters it after a published one, which stays known
#   scripts/enter_model.sh --checksum               prints the SHA-256 that is entered; fails without one
#
# Only for a file that was measured: with its lines in place the app trusts it. Afterwards the tests must
# pass (swift test --disable-keychain), and the live ones with the file (see "TO FILL IN" below).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# Another file to write to, for the test of this script.
SOURCE="${WRITERIGHT_MARKS_FILE:-${ROOT_DIR}/Sources/WriteRightCore/MeasuredModel.swift}"

MODE="enter"
case "${1:-}" in
  --print | --replace | --add | --checksum) MODE="${1#--}"; shift ;;
esac
MODEL="${1:-}"
if [[ "$MODE" != "checksum" && ( -z "$MODEL" || "$MODEL" == -* ) ]]; then
  sed -n '2,15s/^# \{0,1\}//p' "$0" >&2
  exit 2
fi

python3 -I - "$MODE" "$SOURCE" "$MODEL" <<'PY'
import hashlib, os, re, sys

mode, source, model = sys.argv[1:]

def stop(text):
    sys.exit("ERROR: " + text)

text = open(source, encoding="utf-8").read()
marks = re.search(r"(static let marks:.*?\n        \.reader: \[\n)(.*?)(        \],\n)", text, re.S)
whole = re.search(r"static let wholeFile:.*?\n    \]\n", text, re.S)
if not marks or not whole:
    stop(f"{source} does not look as this script knows it: no lines for the reader.")
entered = re.search(r'\n        \.reader: "([0-9a-f]{64})",', whole.group(0))
if bool(entered) != bool(marks.group(2).strip()) and mode != "replace":
    stop(f"{source} has only one of the two lines of the reader. Enter the model again with --replace.")

if mode == "checksum":
    if not entered:
        stop("no model is entered yet. Run scripts/enter_model.sh <model.gguf> with the file that was measured.")
    print(entered.group(1))
    sys.exit()

if not os.path.isfile(model):
    stop(f"there is no file {model}.")
size = os.path.getsize(model)
# The same as MeasuredModel.sampleChecksum: 64 pieces of 64 KB, spread evenly, the first and the last bytes among them
COUNT, PIECE = 64, 64 * 1024
samples = hashlib.sha256(f"{size}\n".encode())
last = max(0, size - PIECE)
with open(model, "rb") as file:
    head = file.read(1 << 16)
    kind = re.search(rb"general\.architecture\x08\0{3}.{8}([a-z0-9_-]+)", head, re.S)
    if head[:4] != b"GGUF" or not kind:
        stop(f"{model} is no GGUF model.")
    # The app asks it in the format of Qwen3 (WordAsking.inReply)
    if not kind.group(1).startswith(b"qwen3"):
        stop(f"{model} is a {kind.group(1).decode()} model and no Qwen3.")
    for k in range(COUNT):
        file.seek(last // (COUNT - 1) * k + (last % (COUNT - 1) if k == COUNT - 1 else 0))
        samples.update(file.read(PIECE))
    file.seek(0)
    everything = hashlib.sha256()
    while chunk := file.read(1 << 22):
        everything.update(chunk)

mark = f'            Mark(bytes: {size:_}, samples: "{samples.hexdigest()}"),\n'
line = f'        .reader: "{everything.hexdigest()}",\n'
print(f"{os.path.basename(model)}: {size:,} bytes ({round(size / 1048576)} MB)")
print("in MeasuredModel.marks, under .reader:\n" + mark + "in MeasuredModel.wholeFile:\n" + line, end="")
if mode == "print":
    sys.exit()

known = marks.group(2)
if mode != "replace" and mark in known and entered and entered.group(1) == everything.hexdigest():
    print("It is entered already.")
    sys.exit()
if known.strip() and mode == "enter":
    stop("another file is entered. --replace puts this one in its place (the other was never published), "
         "--add keeps the other one known as well (somebody may have it).")
kept = known if mode == "add" else ""
new = text[:marks.start(2)] + kept.replace(mark, "") + mark + text[marks.end(2):]
old_whole = whole.group(0)
new_whole = re.sub(r'\n        \.reader: "[0-9a-f]{64}",', "", old_whole)
new_whole = new_whole[: -len("    ]\n")] + line + "    ]\n"
new = new.replace(old_whole, new_whole)
temporary = source + ".new"
with open(temporary, "w", encoding="utf-8") as file:
    file.write(new)
os.replace(temporary, source)
print(f"Entered in {source}.")
PY

[[ "$MODE" == "enter" || "$MODE" == "replace" || "$MODE" == "add" ]] || exit 0
[[ -z "${WRITERIGHT_MARKS_FILE:-}" ]] || exit 0
echo
echo "Still to be written by hand, TO FILL IN:"
(cd "$ROOT_DIR" && grep -n "TO FILL IN" README.md MODEL.md NOTICE SECURITY.md scripts/publish_release.sh | cut -c1-150) || echo "  nothing"
