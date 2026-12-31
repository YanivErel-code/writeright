#!/usr/bin/env python3
"""Records what a local model answers to the cases of the grammar benchmark.

The model is asked exactly as the app asks it (LocalGrammarLLM.proofread): the system prompt and
the three examples are read from the app's source, the temperature is 0, and the texts and token
limits come from a file written by the test GrammarBaselineTests.testPrepareWhatTheAppWouldSend.
Every case is asked in both of the app's ways:

  examples  the text as it is, with the three examples (every local model but the app's own)
  shipped   the text after the instant typo fixer, without examples (the app's own fine-tuned model)

Start a llama-server of your own first, with the flags LlamaServerManager uses, for example

  LLAMA_API_KEY=... llama-server -m MODEL.gguf --host 127.0.0.1 --port PORT -c 2048 -np 1 \
      --no-webui --no-slots --reasoning-budget 0 --swa-full -ngl 99

Never point this at the port of a running WriteRight: that server belongs to the app.

  swift test --disable-keychain --filter testPrepareWhatTheAppWouldSend     (with the two variables set)
  python3 scripts/record_grammar_replies.py --port PORT --key-file KEYFILE \
      --prepared prepared.json --model MODEL.gguf --server "llama-server VERSION" --out replies.json
"""
import argparse
import datetime
import json
import os
import re
import sys
import urllib.request


def prompt_from_source(path):
    source = open(path, encoding="utf-8").read()
    block = re.search(r'let systemPrompt = """\n(.*?)\n(\s*)"""', source, re.S)
    if not block:
        sys.exit("system prompt not found in " + path)
    indent = block.group(2)
    lines = [line[len(indent):] if line.startswith(indent) else line for line in block.group(1).split("\n")]
    system = "\n".join(lines)
    users = re.findall(r'\["role": "user", "content": "<text_to_proofread>(.*?)</text_to_proofread>"\]', source)
    answers = re.findall(r'\["role": "assistant", "content": "(.*?)"\]', source)
    users = [u for u in users if "\\(" not in u]
    if len(users) != 3 or len(answers) != 3:
        sys.exit("expected three examples in " + path)
    return system, [list(pair) for pair in zip(users, answers)]


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--key-file", help="file with the server's API key")
    parser.add_argument("--prepared", required=True)
    parser.add_argument("--model", required=True, help="name of the model file, written into the recording")
    parser.add_argument("--server", required=True, help="server name and version, written into the recording")
    parser.add_argument("--out", required=True)
    parser.add_argument("--source", default=os.path.join(here, "..", "Sources", "WriteRightCore", "LocalGrammarLLM.swift"))
    args = parser.parse_args()

    system, examples = prompt_from_source(args.source)
    key = open(args.key_file, encoding="utf-8").read().strip() if args.key_file else None
    url = "http://127.0.0.1:%d/v1/chat/completions" % args.port
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))  # loopback only, never a proxy

    def ask(text, max_tokens, with_examples):
        messages = [{"role": "system", "content": system}]
        if with_examples:
            for user, answer in examples:
                messages.append({"role": "user", "content": "<text_to_proofread>%s</text_to_proofread>" % user})
                messages.append({"role": "assistant", "content": answer})
        messages.append({"role": "user", "content": "<text_to_proofread>%s</text_to_proofread>" % text})
        body = json.dumps({"model": "local-gemma", "temperature": 0.0, "max_tokens": max_tokens,
                           "stream": False, "messages": messages}).encode("utf-8")
        headers = {"Content-Type": "application/json"}
        if key:
            headers["Authorization"] = "Bearer " + key
        request = urllib.request.Request(url, data=body, headers=headers)
        choice = json.load(opener.open(request, timeout=120))["choices"][0]
        return {"sent": text, "reply": choice["message"].get("content") or "",
                "finish": choice.get("finish_reason") or ""}

    prepared = json.load(open(args.prepared, encoding="utf-8"))
    replies = []
    for number, entry in enumerate(prepared["requests"], 1):
        replies.append({
            "id": entry["id"],
            "examples": ask(entry["examples"]["sent"], entry["examples"]["max_tokens"], True),
            "shipped": ask(entry["shipped"]["sent"], entry["shipped"]["max_tokens"], False),
        })
        if number % 50 == 0:
            print("%d of %d" % (number, len(prepared["requests"])), file=sys.stderr)

    recording = {
        "model": args.model,
        "server": args.server,
        "recorded": datetime.date.today().isoformat(),
        "asked": {"system": system, "examples": examples, "temperature": 0.0},
        "replies": replies,
    }
    with open(args.out, "w", encoding="utf-8") as out:
        json.dump(recording, out, ensure_ascii=False, indent=1)
        out.write("\n")
    print("%d cases recorded to %s" % (len(replies), args.out), file=sys.stderr)


if __name__ == "__main__":
    main()
