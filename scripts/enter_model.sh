#!/usr/bin/env bash
# Enters one of the two models of WriteRight, the Qwen3 0.6B (MeasuredModel.reader) or the 1.7B
# (MeasuredModel.largeReader): its size, the checksum over its samples and the SHA-256 of the whole file, in
# the one place that holds them, Sources/WriteRightCore/MeasuredModel.swift. The downloads, the names in
# Settings and scripts/package_dmg.sh take them from there. Which of the two a file is, it says itself.
#
#   scripts/enter_model.sh <model.gguf>             enters the file
#   scripts/enter_model.sh --print <model.gguf>     only prints the two lines
#   scripts/enter_model.sh --replace <model.gguf>   puts it in the place of one that was never published
#   scripts/enter_model.sh --add <model.gguf>       enters it after a published one, which stays known
#
# About the one that comes inside the app (LargerModelPlan.current), for the other scripts:
#   scripts/enter_model.sh --name                   prints its file name
#   scripts/enter_model.sh --checksum               prints the SHA-256 that is entered; fails without one
#   scripts/enter_model.sh --downloads              prints name, bytes and SHA-256 of every file the app can
#                                                   download, that one first; fails without its numbers
#
# Only for a file that was measured: with its lines in place the app trusts it. Afterwards the tests must
# pass (swift test --disable-keychain), and the live ones with the file (see "TO FILL IN" below).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# Another file to write to, for the test of this script. The plan is read from the same folder.
SOURCE="${WRITERIGHT_MARKS_FILE:-${ROOT_DIR}/Sources/WriteRightCore/MeasuredModel.swift}"

MODE="enter"
case "${1:-}" in
  --print | --replace | --add | --name | --checksum | --downloads) MODE="${1#--}"; shift ;;
esac
MODEL="${1:-}"
case "$MODE" in
  name | checksum | downloads) ;;
  *)
    if [[ -z "$MODEL" || "$MODEL" == -* ]]; then
      sed -n '2,/^set -/s/^# \{0,1\}//p' "$0" >&2
      exit 2
    fi
    ;;
esac

python3 -I - "$MODE" "$SOURCE" "$MODEL" <<'PY'
import hashlib, os, re, sys

mode, source, model = sys.argv[1:]

def stop(text):
    sys.exit("ERROR: " + text)

text = open(source, encoding="utf-8").read()

class Entered:
    """What the source says about one of the two: its lines in `marks`, and its checksum in `wholeFile`."""
    def __init__(self, case):
        self.case = case
        self.marks = re.search(r"(static let marks:.*?\n        \." + case + r": \[\n)(.*?)(        \],\n)", text, re.S)
        self.whole = re.search(r"static let wholeFile:.*?\n    \]\n", text, re.S)
        name = re.search(r"case \." + case + r': return "([^"]+)"', text)
        if not self.marks or not self.whole or not name:
            stop(f"{source} does not look as this script knows it: no lines for .{case}.")
        self.name = name.group(1) + "-Q4_K_M.gguf"
        line = re.search(r"\n        \." + case + r': "([0-9a-f]{64})",', self.whole.group(0))
        self.sha256 = line.group(1) if line else None
        sizes = re.findall(r"Mark\(bytes: ([0-9_]+),", self.marks.group(2))
        self.bytes = int(sizes[-1]) if sizes else None
        if (self.sha256 is None) != (self.bytes is None) and mode != "replace":
            stop(f"{source} has only one of the two lines of .{case}. Enter the model again with --replace.")

if mode in ("name", "checksum", "downloads"):
    plan_file = os.path.join(os.path.dirname(source), "LargerModelPlan.swift")
    plan = re.search(r"static let current: LargerModelPlan = \.(\w+)\n", open(plan_file, encoding="utf-8").read())
    # The same as LargerModelPlan.modelInside
    order = {"offered": ("reader", "largeReader"), "inside": ("largeReader", "reader")}.get(plan.group(1) if plan else "")
    if not order:
        stop(f"{plan_file} does not say which model comes inside the app.")
    inside, other = map(Entered, order)
    if mode == "name":
        print(inside.name)
        sys.exit()
    if not inside.sha256:
        stop(f"{inside.name} comes inside the app and is not entered yet. Run scripts/enter_model.sh <model.gguf> with the file that was measured.")
    if mode == "checksum":
        print(inside.sha256)
    else:
        # One without numbers is not offered (ModelDownloader.readerModel)
        for entered in (inside, other):
            if entered.sha256:
                print(entered.name, entered.bytes, entered.sha256)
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
    if kind.group(1) != b"qwen3":
        stop(f"{model} is a {kind.group(1).decode()} model and no Qwen3.")
    # Both have 28 layers. The numbers in each of them tell the two apart
    def number(key):
        found = re.search(rb"qwen3\." + key + rb"\x04\0{3}(.{4})", head, re.S)
        return int.from_bytes(found.group(1), "little") if found else None
    shape = number(b"block_count"), number(b"embedding_length")
    case = {(28, 1024): "reader", (28, 2048): "largeReader"}.get(shape)
    if not case:
        stop(f"{model} is a Qwen3 of another size than 0.6B and 1.7B (layers, width: {shape[0]}, {shape[1]}).")
    for k in range(COUNT):
        file.seek(last // (COUNT - 1) * k + (last % (COUNT - 1) if k == COUNT - 1 else 0))
        samples.update(file.read(PIECE))
    file.seek(0)
    everything = hashlib.sha256()
    while chunk := file.read(1 << 22):
        everything.update(chunk)

entered = Entered(case)
mark = f'            Mark(bytes: {size:_}, samples: "{samples.hexdigest()}"),\n'
line = f'        .{case}: "{everything.hexdigest()}",\n'
print(f"{os.path.basename(model)}: {size:,} bytes ({round(size / 1048576)} MB), to be published as {entered.name}")
print(f"in MeasuredModel.marks, under .{case}:\n" + mark + "in MeasuredModel.wholeFile:\n" + line, end="")
if mode == "print":
    sys.exit()

known = entered.marks.group(2)
if mode != "replace" and mark in known and entered.sha256 == everything.hexdigest():
    print("It is entered already.")
    sys.exit()
if known.strip() and mode == "enter":
    stop(f"another file is entered as .{case}. --replace puts this one in its place (the other was never published), "
         "--add keeps the other one known as well (somebody may have it).")
kept = known if mode == "add" else ""
new = text[:entered.marks.start(2)] + kept.replace(mark, "") + mark + text[entered.marks.end(2):]
old_whole = entered.whole.group(0)
new_whole = re.sub(r"\n        \." + case + r': "[0-9a-f]{64}",', "", old_whole)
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
