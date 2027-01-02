#!/usr/bin/env python3
"""Finds the limits in Sources/WriteRightCore/SureFixes.swift: how sure a model has to be before a change goes in without being asked.

    fit.py <log of the lines to fit on> [<log of other lines to prove it on> ...] [--slips <log> [<log to prove it on>]] [--right <file>]

The logs are written by main.swift (see fit.sh). --slips: lines with a slipped space put into them (slip_spaces.py), for the limit of that
kind, which is too rare in the other lines. --right: pieces that do put the line right although the line that is taken for right has
something else there, one {"id", "typed", "meant"} a line. They count as right for the fit, and never where something is proved.

A piece of a suggestion is right when it brings the line nearer to the right one by all it changes. It counts once, the first time it
would go in. The kinds of change are fitted in groups, because there are few examples of each, and the moments share one rule:

  - with nothing behind the word yet, nothing goes in: the sentence can still go on in too many ways;
  - with one word behind it, and at Return, the model may be unsure by 0.7 of what is allowed later.

A slipped space is different: both words are off, and what follows behind the next word adds nothing. Only Return asks for more there.

For each group the limit is chosen for which (right) - 20 * (wrong + right lines changed) is greatest, with each wrong piece counted as if
the model had been surer of it than it was (MARGIN): other lines have other mistakes. How much that helps is seen in the cross-check: five
times fitted on four fifths of the lines and tried on the last fifth. That figure, and not the one of the lines it was fitted on, says what to expect.
"""
import json, random, re, sys

GROUPS = {"spelling": ["unknownToKnown", "apostrophe", "joined", "split"], "meaningTurner": ["meaningTurner"], "otherWord": ["otherWord"],
          "wordForm": ["wordForm"], "wordsMore": ["wordAdded", "wordRemoved"]}
SLIP = "slippedSpace"
# Not even tried. Added and removed words met the bar on the lines they were fitted on, and on others only 8 were right for each wrong one.
LEFT_OUT = {"wordsMore"}
GROUP = {kind: group for group, kinds in GROUPS.items() for kind in kinds} | {SLIP: SLIP}
SHARE = {"atOnce": 0, "oneBehind": .7, "later": 1, "beforeReturn": .7}
SHARE_OF_A_SLIP = {"atOnce": 0, "oneBehind": 1, "later": 1, "beforeReturn": .85}
UNSURE = [0, .0005, .001, .002, .003, .005, .0075, .01, .015, .02, .03, .05]
UNSURE_OF_A_SLIP = UNSURE + [.075, .1, .15, .2, .3]
WEIGHT, MARGIN, FURTHEST_BACK = 20, 1.5, 40


def share_of(kind, moment):
    return (SHARE_OF_A_SLIP if kind == SLIP else SHARE)[moment]


def words(text):
    return [w for w in (re.sub(r"^[^\w']+|[^\w']+$", "", w) for w in text.replace("\u2019", "'").lower().split()) if w]


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        new = [i]
        for j, y in enumerate(b, 1):
            new.append(min(row[j] + 1, new[-1] + 1, row[j - 1] + (x != y)))
        row = new
    return row[-1]


def only_slips(lines):
    return [(was_right, [p for p in pieces if p[1][0][0] == SLIP], line) for was_right, pieces, line in lines]


def load(path, right=frozenset()):
    """For each line: whether it was right as typed, and its pieces, (moment, changes, place, typed, meant, is it right)."""
    lines = []
    for text in open(path):
        line = json.loads(text)
        typed, wanted, pieces = line["typed"], words(line["output"]), []
        for moment in line["moments"]:
            for p in moment["pieces"]:
                at, end = moment["start"] + p["place"], moment["start"] + p["end"]
                same = next((i for i, (x, y) in enumerate(zip(p["typed"], p["meant"])) if x != y), min(len(p["typed"]), len(p["meant"])))
                # Turned round, a word more or less, perhaps a name, too far back, or mended in the meantime
                if p["turns"] or not p["changes"] or p["end"] - p["place"] - same + moment["length"] - p["end"] > FURTHEST_BACK or typed[at:end] != p["typed"]:
                    continue
                was, now = words(typed), words(typed[:at] + p["meant"] + typed[end:])
                if was == now:
                    continue
                is_right = distance(now, wanted) == distance(was, wanted) - distance(was, now) or (str(line["id"]), p["typed"], p["meant"]) in right
                name = "beforeReturn" if moment["atReturn"] else ["atOnce", "oneBehind", "later"][min(p["behind"], 2)]
                pieces.append((name, [(SLIP if p["slipped"] else c["kind"], c["sure"]) for c in p["changes"]], at, p["typed"], p["meant"], is_right))
        lines.append((words(typed) == wanted, pieces, line))
    return lines


def play(lines, unsure, margin=1.0):
    """What goes in with these limits: right pieces, wrong ones, right lines changed, and all of it."""
    right = wrong = changed = 0
    made = []
    for was_right, pieces, line in lines:
        taken, harm = [], False
        for moment, changes, at, typed, meant, is_right in pieces:
            if any(at < b and a < at + len(typed) for a, b in taken):
                continue
            share = 1 if is_right else 1 / margin
            allowed = [(sure, unsure[GROUP[kind]] * share_of(kind, moment)) for kind, sure in changes]
            if all(limit > 0 and (1 - sure) * share <= limit + 1e-12 for sure, limit in allowed):
                taken.append((at, at + len(typed)))
                made.append((moment, changes, typed, meant, is_right, line, at))
                right += is_right
                wrong += not is_right
                harm |= not is_right
        changed += harm and was_right
    return right, wrong, changed, made


def fit(lines):
    unsure = {group: 0 for group in [*GROUPS, SLIP]}

    def value():
        right, wrong, changed, _ = play(lines, unsure, MARGIN)
        return right - WEIGHT * (wrong + changed)

    best = value()
    for _ in range(4):
        before = best
        for group in (g for g in GROUPS if g not in LEFT_OUT):
            tried = []
            for unsure[group] in UNSURE:
                tried.append((value(), -unsure[group]))
            best, chosen = max(tried)
            unsure[group] = -chosen
        if best == before:
            break
    return unsure


def fit_slips(lines, slips, unsure):
    """The limit for slipped spaces: on the lines with one in them, and on all the others, where hardly one is right."""
    both = only_slips(lines) + only_slips(slips)

    def value(limit):
        right, wrong, changed, _ = play(both, {**unsure, SLIP: limit}, MARGIN)
        return right - WEIGHT * (wrong + changed), -limit

    return max(UNSURE_OF_A_SLIP, key=value)


def say(name, lines, result):
    right, wrong, changed, made = result
    good = sum(line[0] for line in lines)
    print(f"{name}: {len(lines)} lines, {good} of them right: {right} right pieces and {wrong} wrong ones ({right / max(wrong, 1):.0f} to 1), "
          f"{changed} right lines changed" + (f" (1 in {good / changed:.0f})" if changed else ""))
    for moment, changes, typed, meant, is_right, line, at in made:
        if not is_right:
            print(f"    {line['id']} {moment} {typed} > {meant} {[(k, round(s, 4)) for k, s in changes]} | {line['output'][max(0, at - 40):at + 50]}")


if __name__ == "__main__":
    files, right, slips = sys.argv[1:], set(), []
    if "--right" in files:
        k = files.index("--right")
        right = {(str(r["id"]), r["typed"], r["meant"]) for r in map(json.loads, open(files[k + 1]))}
        del files[k:k + 2]
    if "--slips" in files:
        k = files.index("--slips")
        slips = files[k + 1:]
        del files[k:]
    lines = load(files[0], right)
    order = list(range(len(lines)))
    random.Random(1).shuffle(order)
    parts = [[lines[i] for i in order[k::5]] for k in range(5)]
    total = [0, 0, 0, []]
    for k in range(5):
        result = play(parts[k], fit([line for j in range(5) if j != k for line in parts[j]]))
        total = [a + b for a, b in zip(total, result)]
    say("cross-check", lines, total)
    unsure = fit(lines)
    say("fitted on", lines, play(lines, unsure))
    for path in files[1:]:
        others = load(path)
        say("proved on " + path, others, play(others, unsure))
    if slips:
        made = load(slips[0])
        unsure[SLIP] = fit_slips(lines, made, unsure)
        say("slipped spaces, fitted on", made, play(only_slips(made), unsure))
        for path in slips[1:]:
            others = load(path)
            say("slipped spaces, proved on " + path, others, play(only_slips(others), unsure))
        for path in files:
            others = load(path)
            say("slipped spaces in " + path, others, play(only_slips(others), unsure))
    print("\nFor SureFixes.swift:")
    for group, kinds in {**GROUPS, SLIP: [SLIP]}.items():
        for kind in kinds:
            if unsure[group]:
                limit = {m: f"{1 - unsure[group] * s:.5g}" if s else "never" for m, s in ((m, share_of(kind, m)) for m in SHARE)}
                print(f"        .{kind}: Limits({limit['atOnce']}, {limit['oneBehind']}, {limit['later']}, beforeReturn: {limit['beforeReturn']}),")
