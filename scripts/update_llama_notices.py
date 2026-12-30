#!/usr/bin/env python3
"""Write licenses/llama.cpp-THIRD-PARTY-NOTICES.txt for one llama.cpp release.

The llama.cpp runtime bundled into WriteRight contains third-party code of its own: C/C++ libraries
kept in its `vendor/` folder, and the web interface that is compiled into llama-server. Their
licences ask for their notices to travel with every copy, so they are shipped inside the app.

The notices belong to one llama.cpp version. scripts/package_dmg.sh refuses to package a build whose
bundled llama.cpp is a different version than the notices were written for. When that happens:

    ./scripts/update_llama_notices.py v1.2.0        # the tag of the bundled version

and read the result before committing it. The script stops when llama.cpp's `vendor/` folder contains
something it does not know, so that a newly vendored library gets looked at by a person.

Only public project names, package names and versions are sent to github.com and jsdelivr.net.
"""
import concurrent.futures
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

# Packages of the web interface that only build, test or lint it and are not part of what is served.
TOOLING = re.compile(
    r"^(eslint|@eslint/|eslint-|typescript|prettier|storybook$|@storybook/|@chromatic-com/|vitest|@vitest/"
    r"|playwright|@playwright/|vite$|vite-plugin-|@sveltejs/(adapter-static|vite-plugin-svelte|load-config)$"
    r"|svelte-check$|sass$|@types/|globals$|http-server$|mdsvex$|@vite-pwa/|@tailwindcss/vite$)"
)
# Native add-ons for Node: they cannot be part of files a browser loads.
NOT_IN_A_BROWSER = re.compile(r"^@napi-rs/")
LICENCE_FILE = re.compile(r"^/(licen[cs]e|copying|unlicense|notice)([-._][^/]*)?$", re.I)
# A package under several licences ("A AND B") keeps the others next to the parts they cover, and may
# add a usage permission: take those too.
NESTED_LICENCE_FILE = re.compile(r"^/([^/]+/)?(licen[cs]e[^/]*|copying[^/]*|ofl\.txt|brand-usage\.md)$", re.I)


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


def web_packages(tag: str) -> list[tuple[str, str, str]]:
    """Every npm package the web interface can contain: (name, version, licence id)."""
    app = "ui/apps/chat"
    manifest = json.loads(source(tag, f"{app}/package.json"))
    packages = json.loads(source(tag, f"{app}/package-lock.json"))["packages"]
    direct = list(manifest.get("dependencies", {})) + list(manifest.get("devDependencies", {}))

    def resolve(from_path: str, name: str):
        base = from_path
        while True:
            candidate = f"{base}/node_modules/{name}" if base else f"node_modules/{name}"
            if candidate in packages:
                return candidate
            if not base:
                return None
            cut = base.rfind("/node_modules/")
            base = base[:cut] if cut >= 0 else ""

    seen: dict[str, dict] = {}
    todo = [("", name) for name in direct if not TOOLING.search(name)]
    while todo:
        from_path, name = todo.pop()
        path = resolve(from_path, name)
        if path is None or path in seen:
            continue
        seen[path] = packages[path]
        for dep in list(packages[path].get("dependencies", {})) + list(packages[path].get("optionalDependencies", {})):
            todo.append((path, dep))

    result = set()
    for path, meta in seen.items():
        name = path.split("node_modules/")[-1]
        if meta.get("link") or NOT_IN_A_BROWSER.search(name):
            continue
        result.add((name, meta.get("version", "?"), str(meta.get("license", "see package"))))
    return sorted(result)


def npm_licence(package: tuple[str, str, str]) -> str:
    name, version, licence = package
    base = f"https://cdn.jsdelivr.net/npm/{name}@{version}"
    listing = json.loads(fetch(f"https://data.jsdelivr.com/v1/packages/npm/{name}@{version}?structure=flat"))
    names = [f["name"] for f in listing.get("files", [])]
    if " AND " in licence:
        files = sorted((f for f in names if NESTED_LICENCE_FILE.match(f)), key=lambda f: (f.count("/"), f.lower()))
        repository = json.loads(fetch(f"{base}/package.json")).get("repository", "")
        if isinstance(repository, dict):
            repository = repository.get("url", "")
        parts = [f"Repository: {repository}"] if repository else []
        parts += [f"[{f.lstrip('/')}]\n{fetch(base + f).strip()}" for f in files[:8]]
        return "\n\n".join(parts)
    files = [f for f in names if LICENCE_FILE.match(f)]
    files.sort(key=lambda f: (not f.lower().startswith("/licen"), len(f)))
    texts = [fetch(f"{base}{f}").strip() for f in files[:3]]
    return "\n\n".join(texts)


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
        "WriteRight bundles llama-server and its libraries from llama.cpp, which is MIT licensed",
        "(see llama.cpp-LICENSE.txt). Those files contain the third-party software listed here.",
        "Each part keeps its own licence; the notices below are reproduced from the llama.cpp",
        "sources and from the npm packages named.",
        "",
        "",
        "PART 1. Libraries compiled into llama-server and its libraries",
        RULE,
    ]
    for entries in VENDORED.values():
        for title, licence, path, read in entries:
            out += ["", f"{title}  [{licence}]", f"Source: {path}", THIN, read(source(tag, path)), ""]

    packages = web_packages(tag)
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        texts = list(pool.map(npm_licence, packages))

    # Packages by the same authors carry the same notice: print each notice once.
    by_text: "OrderedDict[str, list]" = OrderedDict()
    without_file = []
    for package, text in zip(packages, texts):
        if text:
            by_text.setdefault(text, []).append(package)
        else:
            without_file.append(package)

    out += [
        "",
        "PART 2. Web interface compiled into llama-server",
        RULE,
        "",
        "WriteRight starts llama-server with its web interface switched off, but the files of that",
        "interface are part of the library. It is built from the npm packages below. This is every",
        "package the interface can draw on; not all of them end up in the built files.",
        "",
    ]
    for name, version_, licence in packages:
        out.append(f"  {name} {version_}  [{licence}]")
    out.append("")
    for text, group in by_text.items():
        out += ["", THIN, "Notice of: " + ", ".join(f"{n} {v}" for n, v, _ in group), THIN, text, ""]
    if without_file:
        out += [
            "",
            THIN,
            "These packages ship no separate licence file; their package.json states the licence",
            "shown, and their sources are at https://www.npmjs.com/package/<name>:",
        ]
        out += [f"  {n} {v}  [{licence}]" for n, v, licence in without_file]
        out.append("")

    OUT.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")
    print(f"Wrote {OUT} ({OUT.stat().st_size // 1024} KB): {sum(len(e) for e in VENDORED.values())} libraries, "
          f"{len(packages)} npm packages ({len(by_text)} distinct notices, {len(without_file)} without a licence file).")


if __name__ == "__main__":
    main()
