#!/usr/bin/env bash
# Enters one of the models of WriteRight, the Qwen3 0.6B (MeasuredModel.compactReader, and .reader for the one of
# version 1.3.7 with its whole table of words) or the 1.7B (MeasuredModel.largeReader): its size, the checksum over
# its samples and the SHA-256 of the whole file, in the one place that holds them,
# Sources/WriteRightCore/MeasuredModel.swift. The downloads, the names in Settings and scripts/package_dmg.sh take
# them from there. Which of them a file is, it says itself.
#
#   scripts/enter_model.sh <model.gguf>             enters the file
#   scripts/enter_model.sh --print <model.gguf>     only prints the two lines
#   scripts/enter_model.sh --replace <model.gguf>   puts it in the place of one that was never published
#   scripts/enter_model.sh --add <model.gguf>       enters it after a published one, which stays known
#
# About the one that comes inside the app (LargerModelPlan.current), for the other scripts:
#   scripts/enter_model.sh --name                   prints its file name
#   scripts/enter_model.sh --checksum               prints the SHA-256 that is entered; fails without one
#   scripts/enter_model.sh --downloads              prints name, bytes, SHA-256 and release of every file the app
#                                                   can download, that one first; fails without its numbers
#
# Only for a file that was measured: with its lines in place the app trusts it. Afterwards the tests must
# pass (swift test --disable-keychain), and the live ones with the file. What else belongs to a file, the
# script lists when it has entered one.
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
import hashlib, math, os, re, struct, sys

mode, source, model = sys.argv[1:]

def stop(text):
    sys.exit("ERROR: " + text)

text = open(source, encoding="utf-8").read()

class Entered:
    """What the source says about one of them: its lines in `marks`, its checksum in `wholeFile`, and its release."""
    def __init__(self, case):
        self.case = case
        self.marks = re.search(r"(static let marks:.*?\n        \." + case + r": \[\n)(.*?)(        \],\n)", text, re.S)
        self.whole = re.search(r"static let wholeFile:.*?\n    \]\n", text, re.S)
        name = re.search(r"case \." + case + r': return "([^"]+)"', text)
        release = re.search(r"\n    var release: String\? \{\n(.*?)\n    \}\n", text, re.S)
        if not self.marks or not self.whole or not name or not release:
            stop(f"{source} does not look as this script knows it: no lines for .{case}.")
        # The same as ModelDownloader.readerFilename
        self.name = name.group(1) + ("" if case == "compactReader" else "-Q4_K_M") + ".gguf"
        tag = re.search(r"case \." + case + r': return "([^"]+)"', release.group(1))
        self.release = tag.group(1) if tag else None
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
    order = {"offered": ("compactReader", "largeReader"), "inside": ("largeReader", "compactReader")}.get(plan.group(1) if plan else "")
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
            if entered.sha256 and entered.release:
                print(entered.name, entered.bytes, entered.sha256, entered.release)
    sys.exit()

class Header:
    """What a GGUF says about itself at its beginning: its values, and where the last one of its tensors ends."""
    NUMBERS = dict(enumerate("BbHhIif?")) | {10: "Q", 11: "q", 12: "d"}
    # How many numbers of a tensor are kept together, and in how many bytes: what a Q4_0 and a Q4_K_M are made of, and their relatives
    # of two to eight bits
    BLOCKS = {0: (1, 4), 1: (1, 2), 2: (32, 18), 3: (32, 20), 6: (32, 22), 7: (32, 24), 8: (32, 34), 10: (256, 84),
              11: (256, 110), 12: (256, 144), 13: (256, 176), 14: (256, 210), 16: (256, 66), 17: (256, 74), 18: (256, 104),
              20: (32, 18), 21: (256, 110), 22: (256, 82), 23: (256, 136), 30: (1, 2)}

    def __init__(self, file):
        self.file = file
        if file.read(4) != b"GGUF":
            raise ValueError("it does not begin as one")
        _, tensors, values = self.number("I"), self.number("Q"), self.number("Q")
        self.values = {self.text(): self.value(self.number("I")) for _ in range(values)}
        end = 0
        for _ in range(tensors):
            name, shape = self.text(), [self.number("Q") for _ in range(self.number("I"))]
            kind, start = self.number("I"), self.number("Q")
            if kind not in self.BLOCKS:
                raise ValueError(f"{name} is of the kind {kind}, which this script does not know")
            numbers, size = self.BLOCKS[kind]
            end = max(end, start + math.prod(shape) // numbers * size)
        step = self.values.get("general.alignment", 32)
        self.end = (file.tell() + step - 1) // step * step + end

    def number(self, kind):
        return struct.unpack("<" + kind, self.file.read(struct.calcsize("<" + kind)))[0]

    def text(self):
        return self.file.read(self.number("Q")).decode("utf-8", "replace")

    def value(self, kind):
        if kind == 8:
            return self.text()
        if kind == 9:
            kind, count = self.number("I"), self.number("Q")
            return [self.value(kind) for _ in range(count)]
        return self.number(self.NUMBERS[kind])

if not os.path.isfile(model):
    stop(f"there is no file {model}.")
size = os.path.getsize(model)
# The same as MeasuredModel.sampleChecksum: 64 pieces of 64 KB, spread evenly, the first and the last bytes among them
COUNT, PIECE = 64, 64 * 1024
samples = hashlib.sha256(f"{size}\n".encode())
last = max(0, size - PIECE)
with open(model, "rb") as file:
    try:
        header = Header(file)
    except (ValueError, KeyError, struct.error) as problem:
        stop(f"{model} is no whole GGUF model ({problem}).")
    # The app asks it in the format of Qwen3 (WordAsking.inReply)
    kind = header.values.get("general.architecture")
    if kind != "qwen3":
        stop(f"{model} is a {kind} model and no Qwen3.")
    # All of them have 28 layers. The numbers in each layer tell the sizes apart, and the table of words the two of 0.6B: the original
    # has 151,936 entries
    shape = header.values.get("qwen3.block_count"), header.values.get("qwen3.embedding_length")
    case = {(28, 1024): "reader", (28, 2048): "largeReader"}.get(shape)
    if case == "reader" and len(header.values.get("tokenizer.ggml.tokens", [])) < 100_000:
        case = "compactReader"
    if not case:
        stop(f"{model} is a Qwen3 of another size than 0.6B and 1.7B (layers, width: {shape[0]}, {shape[1]}).")
    # A copy that is still on its way has the whole header too
    if size < header.end:
        stop(f"{model} is only a part of a model: it has {size:,} bytes, and its tensors need {header.end:,}.")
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
echo "Measured with the file before, and to be looked at again:"
(cd "$ROOT_DIR" && grep -rn "WITH ANOTHER FILE: " Sources Tests scripts/publish_release.sh 2>/dev/null | sed 's/WITH ANOTHER FILE: //') || true
