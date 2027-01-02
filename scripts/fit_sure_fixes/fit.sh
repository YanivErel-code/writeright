#!/bin/bash
# The limits for fixes that go in by themselves (Sources/WriteRightCore/SureFixes.swift), for a model that is new.
#
#   scripts/fit_sure_fixes/fit.sh <model.gguf> <compact|large> <llama-server> <lines to fit on.jsonl> <other lines to prove it on.jsonl> [<working folder>]
#
# A line is {"id", "input": as it was typed, "output": put right}. Lines people really typed, several thousand of each, and none that the model
# was trained on. Takes about 14 questions a line: 4,000 lines are an hour on a Mac with nothing else to do. It can be stopped and started again.
# The other limits of the new model come first (GrammarGuardConfidence.swift, WordAsking): these ones are fitted to what the check lets through.
set -euo pipefail
cd "$(dirname "$0")/../.."
MODEL="$1"; KIND="$2"; SERVER="$3"; FIT="$4"; PROVE="$5"; W="${6:-.build/fit_sure_fixes}"; PORT=18799
mkdir -p "$W"
xcrun swiftc -O -wmo -swift-version 5 -o "$W/log" scripts/fit_sure_fixes/main.swift Sources/WriteRightCore/*.swift
(umask 077; openssl rand -hex 16 | tr -d '\n' > "$W/key")
# As the app starts it (LlamaServerManager)
LLAMA_API_KEY="$(cat "$W/key")" "$SERVER" -m "$MODEL" --host 127.0.0.1 --port $PORT -c 1024 -np 1 --no-webui --no-slots --reasoning-budget 0 --swa-full \
  --cache-ram 0 -ngl 99 --spec-type ngram-simple --spec-ngram-simple-size-n 2 --spec-ngram-simple-size-m 8 --spec-ngram-simple-min-hits 1 > "$W/server.log" 2>&1 &
trap 'kill %1' EXIT
until curl -sf "http://127.0.0.1:$PORT/health" > /dev/null; do kill -0 %1; sleep 0.2; done
"$W/log" $PORT "$W/key" "$KIND" "$FIT" "$W/fit-$KIND.jsonl"
"$W/log" $PORT "$W/key" "$KIND" "$PROVE" "$W/prove-$KIND.jsonl"
# Lines with a slipped space, made from right ones of both files
for part in "fit $FIT" "prove $PROVE"; do
  name="${part%% *}"
  python3 scripts/fit_sure_fixes/slip_spaces.py "${part#* }" 360 "$W/slips-$name.jsonl"
  "$W/log" $PORT "$W/key" "$KIND" "$W/slips-$name.jsonl" "$W/slips-$name-$KIND.jsonl"
done
python3 scripts/fit_sure_fixes/fit.py "$W/fit-$KIND.jsonl" "$W/prove-$KIND.jsonl" --slips "$W/slips-fit-$KIND.jsonl" "$W/slips-prove-$KIND.jsonl"
