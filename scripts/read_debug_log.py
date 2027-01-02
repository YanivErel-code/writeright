#!/usr/bin/env python3
"""Tells the debug log of WriteRight as a short story: when, in which app, what was typed, what happened and why.

    scripts/read_debug_log.py                      all of it
    scripts/read_debug_log.py --minutes 10         the last ten minutes that are in it
    scripts/read_debug_log.py --app notes          only one app (a part of its name or identifier)
    scripts/read_debug_log.py --kind check,fix     only these kinds of lines

The log is off unless it was switched on in the settings of WriteRight, under Troubleshooting. It holds what was typed, so look at what is
in it before you give it to anybody.
"""
import argparse
import datetime
import json
import os
import sys

FOLDER = os.path.expanduser("~/Library/Logs/WriteRight")
# A word that waited until it was seen on screen, and a check, are written later than lines that came after them: the story goes by the time.
NAMES = ("debug-older.jsonl", "debug.jsonl")
KINDS = ("start", "word", "second look", "check", "no check", "sign", "fix", "put back", "by itself", "left", "end")
# Of what was not seen on screen, and of checks that were given up, it is not written how many there were: that would tell how long a password is.
COUNTS = (
    ("plainWords", "plain words: {}"),
    ("wordsNotSeenOnScreen", "words that were never seen on screen"),
    ("checksGivenUpBefore", "checks that the next key gave up before anything was sent"),
    ("linesLeftOut", "lines left out because the disk was too slow: {}"),
)


def quoted(text):
    """Nothing is there where WriteRight could not know whether the text shows on screen."""
    return "(not written)" if text is None else "“" + str(text).replace("\n", "⏎") + "”"


def numbers(line):
    """How sure the model was, how sure it had to be, and how long it took."""
    parts = []
    if "sure" in line:
        parts.append("sure %s" % round(line["sure"], 4) + (", needed %s" % line["needed"] if "needed" in line else ""))
    if "modelMs" in line:
        parts.append("%.0f ms" % line["modelMs"])
    return " (" + ", ".join(parts) + ")" if parts else ""


def start(line):
    off = [name for key, name in (
        ("accessibility", "no Accessibility permission"), ("isEnabled", "WriteRight is off"), ("fixesTypos", "typo fixes are off"),
        ("checksSentences", "checks of sentences are off"), ("fixesSentences", "fixes of sentences by themselves are off"),
    ) if line.get(key) is False]
    yield "--- %s: WriteRight %s, %s (%s), macOS %s%s" % (
        line.get("why", ""), line.get("version", "?"), line.get("model", "?"), line.get("modelState", "?"), line.get("macOS", "?"),
        "; " + ", ".join(off) if off else "",
    )


def word(line):
    typed = "%s + %s" % (quoted(line.get("word")), line["endedBy"])
    asked = ""
    if "model" in line:
        asked = "; could be %s; the model: %s%s" % (", ".join(line.get("couldBe", [])), line["model"], numbers(line))
    if line["done"] == "fixed":
        yield "%s fixed to %s%s%s" % (typed, quoted(line.get("to")), ": " + line["why"] if "why" in line else "", asked)
    else:
        yield "%s left: %s%s" % (typed, line.get("why", ""), asked)


def second_look(line):
    said = "; the model wrote %s%s" % (quoted(line["reply"]), numbers(line)) if "reply" in line else ""
    result = "fixed to " + quoted(line.get("model", "")) if line["done"] == "fixed" else "left: " + line.get("why", "")
    yield "second look at %s in front of %s: %s%s" % (quoted(line["word"]), quoted(line["behindIt"]), result, said)


def check(line):
    yield "%s %s: %s%s" % (
        "asked to check" if line.get("askedFor") else "checked", quoted(line.get("text")), line["done"],
        ", after %d ms" % line["tookMs"] if "tookMs" in line else "",
    )
    if "sent" in line:
        yield "    sent as %s" % quoted(line["sent"])
    if "reply" in line:
        yield "    the model wrote %s%s" % (quoted(line["reply"]) if line["reply"] != "the same text" else line["reply"], numbers(line))
    if "why" in line:
        yield "    %s" % line["why"]
    for change in line.get("changes", []):
        yield "    %s → %s: %s, %s%s" % (
            quoted(change["from"]) if change["from"] else "nothing", quoted(change["to"]) if change["to"] else "nothing",
            change["done"], change["why"], numbers(change),
        )
    if "offered" in line:
        yield "    offered %s" % quoted(line["offered"])
    if "problem" in line:
        yield "    problem: %s" % line["problem"]


def sign(line):
    if "went" in line:
        yield "%s went away%s" % (line["went"], ", after %.1f s" % (line["shownMs"] / 1000) if "shownMs" in line else "")
    elif "underlined" in line:
        yield "on screen: %s, badge: %s" % ("underlined" if line["underlined"] else "no underline", line["badge"])
    else:
        yield "on screen: %s" % line["came"] + "".join(
            ": %s" % (quoted(line[key]) if key == "message" else line[key]) for key in ("badge", "message") if line.get(key)
        )


def fix(line):
    yield "%s put in %s for %s%s%s%s" % (
        line["by"], quoted(line.get("to")), quoted(line.get("from")), " at " + line["at"] if "at" in line else "",
        ", the key waited %d ms" % line["keyWaitedMs"] if "keyWaitedMs" in line else "", "; " + line["done"] if "done" in line else "",
    )
    if "typed" in line:
        yield "    took back %s, typed %s" % tuple(quoted(line[key]) if line[key] else "nothing" for key in ("takenBack", "typed"))


def by_itself(line):
    if line["done"] == "fixed":
        yield "the sentence was fixed by itself: %s, was %s" % (quoted(line.get("to")), quoted(line.get("from")))
    else:
        yield "the sentence was not fixed by itself, %s: %s, could be %s" % (line.get("why", ""), quoted(line.get("from")), quoted(line.get("to")))


STORIES = {
    "start": start, "word": word, "second look": second_look, "check": check, "sign": sign, "fix": fix, "by itself": by_itself,
    "no check": lambda line: ["no check: " + line["why"]],
    "put back": lambda line: ["Delete put %s back in place of %s" % (quoted(line.get("to")), quoted(line.get("from")))],
    "left": lambda line: ["nothing is looked at: " + line["why"]],
    "end": lambda line: ["--- " + line["why"]],
}


def read(paths):
    lines, broken = [], 0
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as file:
            for text in file:
                try:
                    line = json.loads(text)
                    line["when"] = datetime.datetime.fromisoformat(line["time"])
                    lines.append(line)
                except (ValueError, KeyError, TypeError, AttributeError):
                    broken += 1
    lines.sort(key=lambda line: line["when"])
    return lines, broken


def story(line):
    try:
        told = list(STORIES[line["kind"]](line))
    except (KeyError, TypeError, ValueError):
        # A later version may write something this script does not know
        told = [json.dumps({key: value for key, value in line.items() if key != "when"}, ensure_ascii=False)]
    if "note" in line:
        told.append("    (" + line["note"] + ")")
    counts = [text.format(line[key]) for key, text in COUNTS if key in line]
    if counts:
        told.append("    (before this: " + ", ".join(counts) + ")")
    return told


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("file", nargs="*", help="the log; without it the one in " + FOLDER)
    options.add_argument("--app", help="a part of the name or identifier of the app")
    options.add_argument("--kind", help="one or several of: " + ", ".join(KINDS))
    options.add_argument("--minutes", type=float, help="only what was written in this many minutes before the last line")
    asked = options.parse_args()

    kinds = [kind.strip() for kind in asked.kind.split(",")] if asked.kind else None
    if kinds and not set(kinds) <= set(KINDS):
        options.error("--kind is one or several of: " + ", ".join(KINDS))
    paths = asked.file or [path for path in (os.path.join(FOLDER, name) for name in NAMES) if os.path.exists(path)]
    if not paths:
        sys.exit("There is no debug log. Switch it on in the settings of WriteRight, under Troubleshooting.")
    try:
        lines, broken = read(paths)
    except OSError as problem:
        sys.exit("The log cannot be read: %s" % problem)

    if asked.minutes is not None and lines:
        since = lines[-1]["when"] - datetime.timedelta(minutes=asked.minutes)
        lines = [line for line in lines if line["when"] >= since]
    if asked.app:
        name = asked.app.lower()
        lines = [line for line in lines if name in (line.get("app", "") + " " + line.get("id", "")).lower()]
    if kinds:
        lines = [line for line in lines if line["kind"] in kinds]

    day = None
    for line in lines:
        if line["when"].date() != day:
            day = line["when"].date()
            print(line["when"].strftime("\n%A, %d %B %Y").rstrip())
        told = story(line)
        app = line.get("app", "")
        print("%s  %-12s %s" % (line["when"].strftime("%H:%M:%S.%f")[:-3], app[:12], told[0]))
        for more in told[1:]:
            print(" " * 27 + more)
    if broken:
        print("\n(Lines that could not be read: %d)" % broken)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        sys.stderr.close()
