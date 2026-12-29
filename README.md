# WriteRight

**Designed and built by Yaniv Erel.**

100% local, privacy-first macOS menu-bar and hover-to-pop writing assistant — instant live typo correction plus local AI grammar & sentence proofreading across browsers (Chrome/Gmail, Safari), Electron apps (Slack, WhatsApp, Claude, VS Code), native Mac apps (Notes, Mail, Messages), and Terminal/CLIs (`agy`, `codex`).

## 1-Click Download & Install (macOS 15+, Apple Silicon)

1. **Download:**
   - **[WriteRight.dmg (245 MB — Recommended All-in-One Offline)](https://github.com/YanivErel-code/writeright/releases/latest/download/WriteRight.dmg)** — bundles our fine-tuned **WriteRight Gemma 3 270M GEC v2** model (~44 ms median on Metal GPU) and standalone `llama.cpp` runtime. Zero Homebrew or internet required.
   - *(Optional)* **[WriteRight-Lite.dmg (15 MB)](https://github.com/YanivErel-code/writeright/releases/latest/download/WriteRight-Lite.dmg)** — standalone `llama.cpp` runtime without an embedded model (downloads Gemma 3 1B on first launch, or switch to built-in Apple Intelligence 0 MB in Settings).
2. **Install:** Open `WriteRight.dmg` and drag **WriteRight** into **Applications**.
3. **Launch & Enable Accessibility:** Open **WriteRight** from **Applications** and enable **WriteRight** in **System Settings → Privacy & Security → Accessibility**.

## Features

- **Tier 1 — Instant Live Typo Auto-Correct (<2 ms):** Fixes common typing slips and 1-edit misspellings on Space/punctuation while skipping shell commands, `/slash` commands, code identifiers, paths, password fields, and non-ASCII scripts (e.g. Hebrew). Press **`⌫` (Backspace)** right after an auto-fix to undo it and ignore the word for the session.
- **Tier 2 — Inline Red Underlines + Hover-to-Pop Grammar Card (100% Local AI):**
  - Defaults to our bundled standalone **`llama.cpp` Metal runtime** (zero Homebrew required!) running our fine-tuned **WriteRight Gemma 3 270M GEC v2 (`241 MB`, `44 ms` median, `424 MB` RAM, `16/17` Hybrid — beating built-in Apple Intelligence `14/17` at `10.7×` the speed)**, with an optional switch in Settings to **Apple Intelligence (`FoundationModels`, 0 MB, prewarmed `~470 ms`)** and an optional 1-click **`Gemma 3 1B` (`769 MB`)** download.
  - Draws click-through red underlines + subtle pink sentence tint directly over mistakes (including Chromium/Gmail `contenteditable` fields via `AXStaticText` leaf bounds).
  - Shows a compact **`[✦ 1]`** badge alongside the active line/field.
  - Hovering any red-underlined word or the **`[✦ 1]`** badge pops open the `"Correct the sentence"` diff card — click the diff sentence (or press **`⌥Tab`**) to apply in place, or click **Dismiss**.
- **Works Everywhere Including Terminal:** Uses minimal-suffix backspace + insertion for Terminal/CLI prompts (`agy`, `codex`) and Accessibility / verified-selection replacement for Chrome/Gmail and Cocoa apps.
- **Built-in Live Playground & Settings:** Test live typo fixes and hover-to-pop cards directly inside the app, keep our fast bundled local model as the default or switch to Apple Intelligence (0 MB) in Settings, manage your personal dictionary, pause per app, and toggle Launch at Login.

## Build, Test & Standalone `.dmg` Packaging

```bash
# Run unit tests + live local grammar integration tests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# Build self-contained DMGs (embeds llama-server + Metal/CPU backends — zero Homebrew required!)
# Produces dist/WriteRight.dmg (244 MB all-in-one offline) + dist/WriteRight-Lite.dmg (15 MB + auto-downloader)
# and installs /Applications/WriteRight.app
./scripts/package_dmg.sh
```

On first launch, grant **Accessibility** permission in **System Settings → Privacy & Security → Accessibility** for **WriteRight**.

## Shortcuts

- **Hover red underline or `[✦ 1]` badge** — pop the grammar suggestion card
- **`⌥Tab`** (or click the diff sentence) — apply the active suggestion in place
- **`⌥⇧Space`** — check/fix selected text or the current line on demand anywhere
- **`⌫` right after a live typo fix** — undo the auto-fix and ignore that word for the session
- **`Esc`** — close the popped card (passes `Esc` through to your active app)

## License & Third-Party Notices

- WriteRight source code is licensed under the **[MIT License](LICENSE)** (`Copyright (c) 2026 Yaniv Erel`).
- Distributed binaries include **`llama.cpp` / `ggml`** (MIT License) and fine-tuned **Google Gemma 3** model weights governed by the **[Gemma Terms of Use](https://ai.google.dev/gemma/terms)** — see **[NOTICE](NOTICE)** for full details.
