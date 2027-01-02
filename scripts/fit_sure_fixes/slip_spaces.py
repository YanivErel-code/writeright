#!/usr/bin/env python3
"""Puts a slipped space into right lines, for the limit of that kind: it is too rare in what people sent to fit it on.

    slip_spaces.py <lines.jsonl> <how many> <out.jsonl>

A line is {"id", "input", "output"}; taken are those that were right as typed. In one place of each the space is hit a letter too early
("doe snot"), a letter too late ("doesn ot"), or too early with the next letter lost ("wa sot"), each as often as the others.
"""
import json, random, re, sys

lines = [r for r in map(json.loads, open(sys.argv[1])) if r["input"] == r["output"] and "\n" not in r["input"]]
random.Random(7).shuffle(lines)
made = []
for r in lines:
    words = r["input"].split(" ")
    places = [i for i in range(1, len(words) - 1) if all(re.fullmatch(r"[a-z]{2,10}", w) for w in words[i:i + 2]) and len(words[i]) > 2]
    if len(places) < 2 or len(words) > 40:
        continue
    i, how = random.Random(r["id"]).choice(places), len(made) % 3
    a, b = words[i], words[i + 1]
    if how == 0:
        a, b = a[:-1], a[-1] + b
    elif how == 1:
        a, b = a + b[0], b[1:]
    else:
        a, b = a[:-1], a[-1] + b[1:]
    made.append({"id": "slip-" + r["id"], "input": " ".join(words[:i] + [a, b] + words[i + 2:]), "output": r["output"]})
    if len(made) == int(sys.argv[2]):
        break
with open(sys.argv[3], "w") as out:
    for r in made:
        out.write(json.dumps(r, ensure_ascii=False) + "\n")
print(len(made), "lines")
