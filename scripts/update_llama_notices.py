#!/usr/bin/env python3
"""Write licenses/llama.cpp-THIRD-PARTY-NOTICES.txt for one llama.cpp release.

The llama.cpp runtime bundled into WriteRight contains third-party code of its own: the C/C++
libraries kept in llama.cpp's `vendor/` folder. Their licences ask for their notices to travel
with every copy, so they are shipped inside the app.

llama.cpp can also build a web interface into llama-server, which is made of npm packages.
WriteRight's runtime is built without it (scripts/build_llama_runtime.sh checks that it is), so
those packages are not in the app and have no notices here.

The notices belong to one llama.cpp version. scripts/package_dmg.sh refuses to package a build whose
bundled llama.cpp is a different version than the notices were written for. When that happens:

    ./scripts/update_llama_notices.py v1.2.0        # the tag of the bundled version

and read the result before committing it. The script stops when llama.cpp's `vendor/` folder contains
something it does not know, so that a newly vendored library gets looked at by a person.

Only public project names and versions are sent to github.com.
"""
import json
import re
import subprocess
import sys
from collections import OrderedDict
from pathlib import Path

REPO = "ggml-org/llama.cpp"
OUT = Path(__file__).resolve().parent.parent / "licenses" / "llama.cpp-THIRD-PARTY-NOTICES.txt"
RULE = "=" * 78
THIN = "-" * 78


def fetch(url: str) -> str:
    result = subprocess.run(["curl", "-sfL", "--max-time", "120", "-A", "curl", url], capture_output=True)
    if result.returncode != 0:
        raise SystemExit(f"Could not fetch {url} (curl exit {result.returncode})")
    return result.stdout.decode("utf-8", "replace").replace("\r\n", "\n")


def source(tag: str, path: str) -> str:
    return fetch(f"https://raw.githubusercontent.com/{REPO}/{tag}/{path}")


def whole(text: str) -> str:
    return text.strip()


def first_comment(text: str) -> str:
    """The licence comment at the top of a single-header library."""
    blocks = re.findall(r"/\*.*?\*/", text[:8000], flags=re.S)
    for block in blocks:
        if re.search(r"public domain|permission is hereby granted|licen[cs]e", block, flags=re.I):
            return re.sub(r"^/\*+\s*|\s*\*+/$", "", block).strip()
    raise SystemExit("No licence comment found at the top of the file")


def last_comment(text: str) -> str:
    """The licence comment at the end of a single-header library."""
    start = text.rfind("/*")
    block = text[start:]
    if not re.search(r"public domain|permission is hereby granted|licen[cs]e", block, flags=re.I):
        raise SystemExit("No licence comment found at the end of the file")
    return re.sub(r"^/\*+\s*|\s*\*+/\s*$", "", block).strip()


# name in vendor/ -> list of (title, licence, path in the llama.cpp sources, how to read the notice)
VENDORED = OrderedDict([
    ("nlohmann", [("JSON for Modern C++ (nlohmann/json)", "MIT", "licenses/LICENSE-jsonhpp", whole)]),
    ("cpp-httplib", [("cpp-httplib", "MIT", "vendor/cpp-httplib/LICENSE", whole)]),
    ("wuffs", [("Wuffs", "Apache-2.0 or MIT", "vendor/wuffs/LICENSE", whole)]),
    ("miniaudio", [("miniaudio (with the dr_libs decoders)", "Public domain or MIT No Attribution",
                   "vendor/miniaudio/miniaudio.h", last_comment)]),
    ("sheredom", [("subprocess.h", "Public domain (Unlicense)", "vendor/sheredom/subprocess.h", first_comment)]),
    ("hash", [
        ("xxHash", "BSD-2-Clause", "vendor/hash/xxhash/LICENSE", whole),
        ("rotate-bits", "MIT", "vendor/hash/rotate-bits/LICENSE.md", whole),
        ("SHA-256", "Public domain", "vendor/hash/sha256/LICENSE", whole),
        ("SHA-1", "Public domain", "vendor/hash/sha1/sha1.c", first_comment),
    ]),
])


def check_vendor_folder(tag: str) -> None:
    listing = json.loads(fetch(f"https://api.github.com/repos/{REPO}/contents/vendor?ref={tag}"))
    found = {entry["name"] for entry in listing if entry["type"] == "dir"}
    unknown = sorted(found - set(VENDORED))
    gone = sorted(set(VENDORED) - found)
    if unknown or gone:
        raise SystemExit(
            f"llama.cpp {tag} vendors a different set of libraries than this script knows.\n"
            f"  new: {unknown}\n  gone: {gone}\nUpdate VENDORED in {Path(__file__).name} after looking at them."
        )


def main() -> None:
    if len(sys.argv) != 2 or not re.fullmatch(r"v\d+(\.\d+)+", sys.argv[1]):
        raise SystemExit(f"Usage: {Path(sys.argv[0]).name} <llama.cpp tag, e.g. v1.2.0>")
    tag = sys.argv[1]
    version = tag[1:]
    check_vendor_folder(tag)

    out = [
        "Third-party software inside the bundled llama.cpp runtime",
        RULE,
        "",
        f"Prepared for llama.cpp {version} (https://github.com/{REPO}, tag {tag}).",
        "",
        "WriteRight bundles llama-server, built from the llama.cpp sources, which are MIT licensed",
        "(see llama.cpp-LICENSE.txt). Those sources hold third-party libraries in their vendor/",
        "folder. All of them are listed here, whether or not a part of each ends up in",
        "llama-server. Each keeps its own licence; the notices below are reproduced from the",
        "llama.cpp sources.",
        "",
        "llama.cpp's web interface is not part of WriteRight's llama-server: it is left out when the",
        "runtime is built, and with it the npm packages it is made of.",
        "",
        "",
        "Libraries in the llama.cpp sources",
        RULE,
    ]
    count = 0
    for entries in VENDORED.values():
        for title, licence, path, read in entries:
            out += ["", f"{title}  [{licence}]", f"Source: {path}", THIN, read(source(tag, path)), ""]
            count += 1

    OUT.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")
    print(f"Wrote {OUT} ({OUT.stat().st_size // 1024} KB): {count} libraries.")


if __name__ == "__main__":
    main()
