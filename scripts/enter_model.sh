#!/usr/bin/env bash
# Enters a file of the language model of WriteRight, a Qwen3 0.6B whose table of words was cut: its size, the
# checksum over its samples and the SHA-256 of the whole file, in the one place that holds them,
# Sources/WriteRightCore/MeasuredModel.swift. The download and scripts/package_dmg.sh take them from there.
#
#   scripts/enter_model.sh <model.gguf>             enters the file
#   scripts/enter_model.sh --print <model.gguf>     only prints the two lines
#   scripts/enter_model.sh --replace <model.gguf>   puts it in the place of one that was never published
#   scripts/enter_model.sh --add <model.gguf>       enters it after a published one, which stays known: a Lite copy
#                                                   goes on with that until somebody clicks Download
#
# A released file is never replaced. So give the next one a name and a release of its own first, in `filename` and
# `release` in MeasuredModel.swift. It is entered under the case that `newest` names there.
#
# For the other scripts:
#   scripts/enter_model.sh --name                   prints its file name
#   scripts/enter_model.sh --checksum               prints the SHA-256 that is entered; fails without one
#   scripts/enter_model.sh --download               prints name, bytes, SHA-256 and release of it; fails without its numbers
#
# Only for a file that was measured: with its lines in place the app trusts it. Afterwards the tests must
# pass (swift test --disable-keychain), and the live ones with the file. What else belongs to a file, the
# script lists when it has entered one.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# Another file to write to, for the test of this script.
SOURCE="${WRITERIGHT_MARKS_FILE:-${ROOT_DIR}/Sources/WriteRightCore/MeasuredModel.swift}"

MODE="enter"
case "${1:-}" in
  --print | --replace | --add | --name | --checksum | --download) MODE="${1#--}"; shift ;;
esac
MODEL="${1:-}"
case "$MODE" in
  name | checksum | download) ;;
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

found = re.search(r"static let newest: MeasuredModel = \.(\w+)\n", text)
case = found.group(1) if found else stop(f"{source} does not say which model is the newest.")

def of_the_model(what):
    """What the source says about it in `var <what>: String`."""
    body = re.search(r"\n    var " + what + r": String \{\n(.*?)\n    \}\n", text, re.S)
    line = body and re.search(r"case \." + case + r': return "([^"]+)"', body.group(1))
    return line.group(1) if line else stop(f"{source} does not look as this script knows it: no {what} for .{case}.")

name, release = of_the_model("filename"), of_the_model("release")
marks = re.search(r"(static let marks:.*?\n        \." + case + r": \[\n)(.*?)(        \],\n)", text, re.S)
whole = re.search(r"static let wholeFile:.*?\n    \]\n", text, re.S)
if not marks or not whole:
    stop(f"{source} does not look as this script knows it: no lines for .{case}.")
line = re.search(r"\n        \." + case + r': "([0-9a-f]{64})",', whole.group(0))
entered_sha256 = line.group(1) if line else None
entered = re.findall(r'Mark\(name: "([^"]+)", bytes: ([0-9_]+),', marks.group(2))
if (entered_sha256 is None) != (not entered) and mode != "replace":
    stop(f"{source} has only one of the two lines of .{case}. Enter the model again with --replace.")

if mode in ("name", "checksum", "download"):
    if mode == "name":
        print(name)
        sys.exit()
    if not entered_sha256:
        stop(f"{name} is not entered yet. Run scripts/enter_model.sh <model.gguf> with the file that was measured.")
    if entered[-1][0] != name:
        stop(f"the file that was entered last is {entered[-1][0]}, and `filename` says {name}.")
    print(entered_sha256 if mode == "checksum" else f"{name} {int(entered[-1][1])} {entered_sha256} {release}")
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
    # The app asks it in the format of Qwen3 (WordAsking)
    kind = header.values.get("general.architecture")
    if kind != "qwen3":
        stop(f"{model} is a {kind} model and no Qwen3.")
    # The 0.6B has 28 layers of 1,024 numbers, and its table of words was cut: the original has 151,936 entries
    shape = header.values.get("qwen3.block_count"), header.values.get("qwen3.embedding_length")
    if shape != (28, 1024):
        stop(f"{model} is a Qwen3 of another size than 0.6B (layers, width: {shape[0]}, {shape[1]}).")
    if len(header.values.get("tokenizer.ggml.tokens", [])) >= 100_000:
        stop(f"{model} has the whole table of words. The model of WriteRight has the one for English.")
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

mark = f'            Mark(name: "{name}", bytes: {size:_}, samples: "{samples.hexdigest()}"),\n'
line = f'        .{case}: "{everything.hexdigest()}",\n'
print(f"{os.path.basename(model)}: {size:,} bytes ({round(size / 1048576)} MB), to be published as {name} in the release {release}")
print(f"in MeasuredModel.marks, under .{case}:\n" + mark + "in MeasuredModel.wholeFile:\n" + line, end="")
if mode == "print":
    sys.exit()

known = marks.group(2)
if mode != "replace" and mark in known and entered_sha256 == everything.hexdigest():
    print("It is entered already.")
    sys.exit()
if known.strip() and mode == "enter":
    stop(f"another file is entered as .{case}. --replace puts this one in its place (the other was never published), "
         "--add keeps the other one known as well (somebody may have it).")
if mode == "add" and any(name == other for other, _ in entered):
    stop(f"{name} is the name of a file that was published. Give this one a name and a release of its own first, in {source}.")
new = text[:marks.start(2)] + (known if mode == "add" else "") + mark + text[marks.end(2):]
old_whole = whole.group(0)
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
