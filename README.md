# WriteRight

**Designed and built by Yaniv Erel.**

100% local, privacy-first macOS menu-bar and hover-to-pop writing assistant — instant live typo correction plus local AI grammar & sentence proofreading across browsers (Chrome/Gmail, Safari), Electron apps (Slack, WhatsApp, Claude, VS Code), native Mac apps (Notes, Mail, Messages), and Terminal/CLIs (`agy`, `codex`).

**English only.** WriteRight corrects English. If you also write another language in Latin letters (German, French, Spanish...), switch off **Auto-fix obvious typos as I type** in Settings or pause WriteRight in that app; otherwise short words of that language can be changed into English ones.

## 1-Click Download & Install (Apple Silicon)

**Requirements:** an Apple Silicon Mac with macOS 26 or later (from version 1.3.4 on; versions up to 1.3.3 need macOS 27). On an older system macOS says so when you open the app. Building from source works on macOS 15 or later with Xcode 26 or later; an app packaged that way is made for macOS 26 or later unless you choose another version (see [The bundled runtime](#the-bundled-runtime)).

1. **Download:**
   - **[WriteRight.dmg (about 240 MB — Recommended All-in-One Offline)](https://github.com/YanivErel-code/writeright/releases/latest/download/WriteRight.dmg)** — bundles our fine-tuned **WriteRight Gemma 3 270M GEC v2** model (~44 ms median on Metal GPU) and standalone `llama.cpp` runtime. No Homebrew and no internet connection needed.
   - *(Optional)* **[WriteRight-Lite.dmg (about 10 MB)](https://github.com/YanivErel-code/writeright/releases/latest/download/WriteRight-Lite.dmg)** — standalone `llama.cpp` runtime without an embedded model. On first launch it asks before downloading Gemma 3 1B (769 MB, one fixed file from huggingface.co, checked against a SHA-256 built into the app); or switch to built-in Apple Intelligence (0 MB) in Settings.
2. **Install:** Open `WriteRight.dmg` and drag **WriteRight** into **Applications**.
3. **Launch & Allow:** Open **WriteRight** from **Applications**. Its first window says what the one permission it needs is for, and opens **System Settings → Privacy & Security**, where you allow **WriteRight**. The list is called **Accessibility** up to macOS 26; macOS 27 renamed it, and the window names the list for your system.

## Updates

From version 1.2.0 on, WriteRight updates itself. There is no file to download and nothing to drag.

- **Update button:** in **Settings → Updates** and in the menu-bar menu. **Check for Updates** looks for a new version; **Update to …** downloads it, checks it, replaces the app and reopens it.
- **Your choice, asked once:** *Install automatically* (WriteRight looks for a new version once an hour, downloads it in the background and installs it when you have not typed for half a minute; while its window is open, a suggestion is showing or a terminal line is half written, it waits until you have not typed for ten minutes. Text in the Playground is not kept; WriteRight reopens by itself, without a window), *Tell me* (a line in the window and in the menu; you press Update), or *Only when I ask*. You can change it any time under **Settings → Updates**; a version that was already downloaded is still installed the next time WriteRight restarts. Until you have chosen, WriteRight does not connect to anything.
- **What is checked:** an update is installed only when the list of versions and the download both carry the signature of this project's update key. A file that was changed on the way is refused, and an older version is never installed over a newer one.
- **Version 1.1.0 and earlier** have no updater: install 1.2.0 once by hand, as above. macOS keeps the Accessibility permission, because every release is signed by the same developer.
- **Builds you make yourself** without a Developer ID certificate have no updater; rebuild to update.

## Features

- **Tier 1 — Instant Live Typo Auto-Correct (<2 ms; about 10 ms when the local model is asked, and the wait for it is given up after 80 ms):** Fixes common typing slips and 1-edit misspellings on Space/punctuation. When a mistyped word is one letter away from several real words ("peece": piece or peace?), the local model is asked which of them fits the sentence so far, and the word is changed only if the model is sure, or leans clearly to the word the spell checker's own first guess names too; without the local model it is changed only where the spell checker's own answers agree. If the model does not answer in time, the word stays as typed. A name typed without its capital ("ann", "kim") is never turned into another word. Skips shell commands, `/slash` commands, code identifiers, paths, password fields, words typed with a capital letter (names), and non-ASCII scripts (e.g. Hebrew). It also capitalises the first word of a sentence and a lone "i", and puts a run of two or more ALL-CAPS words (Caps Lock left on) back into normal case; a single emphasised word such as "NOT" is kept. It only changes a word when it can read that word back from the text field you are typing in (the one exception is a terminal that does not let other apps read its text); see [Privacy & safety](#privacy--safety) for exactly where it stays out. Press **`⌫` (Backspace)** right after an auto-fix to undo it and ignore the word for the session.
- **Tier 2 — Inline Red Underlines + Hover-to-Pop Grammar Card (100% Local AI):**
  - Defaults to our bundled standalone **`llama.cpp` Metal runtime** (zero Homebrew required!) running our fine-tuned **WriteRight Gemma 3 270M GEC v2 (`241 MB`, `44 ms` median, `424 MB` RAM, `16/17` Hybrid vs. built-in Apple Intelligence `14/17` at `10.7×` the speed, on our own 17-sentence test set)**, with an optional switch in Settings to **Apple Intelligence (`FoundationModels`, 0 MB, prewarmed `~470 ms`)** and an optional 1-click **`Gemma 3 1B` (`769 MB`)** download.
  - Draws click-through red underlines + subtle pink sentence tint directly over mistakes (including Chromium/Gmail `contenteditable` fields via `AXStaticText` leaf bounds). They leave the screen with the next character you type, and when you scroll, and come back once the sentence has been checked again.
  - Shows a compact **`[✦ 1]`** badge **beside** the text field you are typing in, not over it: above or below the field or next to it, where the window is empty, else in the window's title bar. If no place is free, the underlines alone mark the mistake (where an app gives no positions for underlines, the badge is shown anyway, on a place without text). However large the field is, the badge does not go inside it, and in a terminal it does not go into the text below the title bar. Short messages such as "Fixed" stand beside the field too and let clicks through; they go inside only when the field fills the whole display.
  - Moving the pointer onto a red-underlined word or the **`[✦ 1]`** badge and resting there for a moment opens the `"Correct the sentence"` diff card — click the diff sentence or **Apply** (or press **`⌥Tab`**) to apply in place, or click **Dismiss**. The card never opens by itself, and not while you type. It opens outside the text field and off the badge; in a field too large to go around it opens next to the flagged line, on the side where less lies under it.
  - **The model proposes, WriteRight checks.** A suggestion is never the model's answer as it came. WriteRight lines the answer up with your text word by word and keeps only the changes that are repairs: a misspelt word turned into the word it is closest to (measured against the macOS spell checker), a missing apostrophe or capital, another form of the same word where the sentence calls for it ("show" → "shows"), a swap inside a known group of confused words (their/there, piece/peace), a few small grammar words. Every other change is dropped: a correctly spelt word is not exchanged for a different one, no word is invented or removed, and a capital or full stop is not suggested by itself. Anything that is a code and not a word (digits, web and e-mail addresses, paths, flags, @names, #tags, identifiers, abbreviations in capitals, your personal dictionary) comes back exactly as typed, and a text that is only such a code is not sent to the model. See [What a suggestion may change](#what-a-suggestion-may-change).
- **Works Everywhere Including Terminal:** Uses minimal-suffix backspace + insertion for Terminal/CLI prompts (`agy`, `codex`) and Accessibility / verified-selection replacement for Chrome/Gmail and Cocoa apps.
- **Built-in Live Playground & Settings:** Test live typo fixes and hover-to-pop cards directly inside the app, keep our fast bundled local model as the default or switch to Apple Intelligence (0 MB) in Settings, manage your personal dictionary, pause per app, and toggle Launch at Login.

## What a suggestion may change

Every grammar suggestion, from the bundled model, another local model or Apple Intelligence, passes `GrammarGuard` (`Sources/WriteRightCore/GrammarGuard.swift`) before it is shown. The rules are written at the top of that file; every list of words they use (the groups of confused words, the small grammar words, the irregular verbs) is data in `GrammarGuardData.swift`. In short:

| | |
|---|---|
| Never changed, dropped, added or given a punctuation mark | anything with a digit, web and e-mail addresses, paths, command flags, @names, #tags, identifiers with capitals inside or an underscore, words in capitals that are not plain English words, the personal dictionary |
| A word may be replaced | by a close spelling when the dictionary does not know the typed word and the spell checker has no likelier suggestion; by the same word with its apostrophe or capital; by another form of the same word where the sentence calls for it; by another member of its group of confused words. A word typed with a capital inside a sentence is taken for a name and is not replaced |
| A word may be added or removed | only from short lists of small grammar words: a doubled "the", an article before a word that takes none, "is" in "she going", "to" in "want go" |
| Capitals and punctuation | "i" → "I" and "monday" → "Monday" always; a capital at the start of a sentence and a full stop or question mark at the very end only together with a repair; no other punctuation |
| Not offered at all | a text that is only codes (it is not sent to the model), and any answer of which no repair is left |

Two limits. The check stops changes; it does not find what the model missed. And inside a group of confused words it does not always see which member the sentence needs, so a wrong swap between "their" and "there" can still be suggested.

## Privacy & safety

WriteRight needs the **Accessibility** permission because it reads the text field you are typing in and types corrections into it. That is a lot of trust, so this is exactly what it does with it.

**What it reads.** While it is enabled and not paused for the frontmost app: the keys you type (to know the current word) and the text of the focused text field (to find the current sentence). Both are kept in memory only. Nothing you type is written to disk, logged or sent over the network. The only things stored are your settings, your personal dictionary and your list of paused apps.

To place its badge beside the text field instead of over it, WriteRight also asks the app in front where the field, the text cursor and the window are, and what kind of element (a button, a piece of text, empty background) lies at a number of points around the field: positions, sizes and kinds, never their text. While a suggestion is shown, it asks to be told when that window moves or changes size, and while something of WriteRight stands at a field it looks a few times a second whether the field has moved, changed its size or holds another number of characters (the number only, not the characters).

**Where your text goes.** Sentences are proofread by a model running on your Mac: either a `llama-server` process that WriteRight starts itself, bound to `127.0.0.1`, protected by a random key created at every start and never shared with another program, or Apple's on-device model. WriteRight never uses a server it did not start, and never sends these requests through a proxy.

The instant typo fixer asks that same `llama-server` (never Apple's model) one kind of question. When a mistyped word is one letter away from several real words, it sends the current sentence up to that word, its last 24 words at most and without the word itself, and gets back how likely each of those words is to come next. This happens only where the fixer may correct the word in any case: after the word was read back from an editable text field, or after the terminal showed the line; never in a paused app, a password field, a code editor you have excluded or a command line. (The same question can be asked about a sentence that is on its way to that server to be proofread as a whole.) With grammar suggestions switched off (**Suggest Grammar Corrections** in the menu), the fixer asks nothing while you type and decides as it does without the local model. The wait for an answer is given up after 80 ms and the request is cancelled; the word then stays as typed. Like a proofread sentence, the question is not written anywhere.

**The only network connections.** WriteRight connects to the internet for two things, each only after you said yes:

- **A model file** from huggingface.co, when you ask for it. The Lite build asks before it downloads, every time: on first launch, and again if you later press **Retry** or **Start** or switch the engine back to the local model. The full build works with no connection at all and downloads only if you press **Download Gemma 3 1B** in Settings.
- **Updates** from this project's GitHub releases (see [Updates](#updates)). With *Install automatically* or *Tell me*, WriteRight fetches one small file, the list of versions, about once an hour (once a day up to version 1.3.2); **Check for Updates** fetches it at once. The request names the app and its version and carries nothing else about you or your Mac: no identifier, no system profile, not even the languages your Mac is set to. GitHub sees your IP address, as with any download. The new version itself is downloaded only when you press **Update** or chose *Install automatically*. With *Only when I ask*, and before you have chosen, nothing is fetched by itself.

Nothing you type ever leaves your Mac.

**Where it stays out.**

- Password fields, and anywhere macOS Secure Input is on.
- **Password managers, remote-desktop and virtual-machine apps: paused by default.** You can switch any app on or off from the menu bar while it is in front; the list is under Settings → Paused Apps.
- Anything that is not an editable text field: canvases, lists, games, web pages you are only reading. A key pressed there is a command, not text.
- **Code editors** (VS Code, Xcode, JetBrains, Zed...): no automatic typo fixing unless you turn it on in Settings. Grammar suggestions are still offered and applied only when you accept them.
- **Terminals:** a line is left alone when it looks like a command, and when the terminal is not showing what you type (a `sudo` or `ssh` password prompt). A terminal is as often a chat with a coding assistant as a shell, so WriteRight weighs each line:
  - **Always a command:** a line that starts with `/`, `./`, `~/` or `$`, and a line that holds a pipe, `&&`, `||`, `;` or a redirection.
  - **A command until it reads like a sentence:** a line that starts with a command name (`git`, `npm`, `go`, `make`, `open`...) or holds flags or paths, and a line that was changed by history recall, Tab completion, an arrow key, a shortcut or a paste (WriteRight then no longer knows how the line began). Such a line is corrected once it holds a few everyday words ("the", "is", "when", "please"...) outside quotes: "go publish when ready" is a sentence, `go build ./...` and `git commit -m "this is the fix"` are not.
  - After WriteRight itself starts (after an update, for instance) with a terminal in front, the line it finds counts as changed and the prompt as one that may be asking for a password, until you press Return.

  - **Secure Keyboard Entry** (a setting in the menu of Terminal and iTerm) makes macOS hide everything typed in that terminal from all other apps. WriteRight cannot check anything there while it is on; its window and menu say so. Switch it off if you want your typing in the terminal checked, and keep in mind that it also keeps other apps from seeing passwords you type there.

  Only Space ends a word there. **History → Not Corrected** lists when WriteRight held back and why (reasons and app names only, never your text, and only until you quit). This is a best effort: a command WriteRight does not recognise can still be "corrected" before you press Return. Checking what the terminal shows only works when the terminal lets other apps read its text through Accessibility. In one that does not, WriteRight cannot see a hidden prompt: it holds back only after a command that usually asks for a password (`sudo`, `ssh`, `git`...), so a hidden prompt from any other program is treated as ordinary typing, which can be corrected, proofread by the local model and shown in a suggestion card. If you type secrets or precise commands in a terminal a lot, pause WriteRight for that app, and consider turning on **Secure Keyboard Entry** in your terminal's menu.
- While an input method (Japanese, Chinese, Korean...) is active: no live typo fixing, and the keys you press are not tracked. Outside terminals the text field is still read for grammar suggestions, which change nothing unless you accept them.

**Applying a fix.** A live typo fix is typed as Backspaces plus the corrected word, and only after reading the word back from the field (see Terminals above for the one exception). An accepted grammar suggestion replaces only that sentence. When an app does not allow that through Accessibility, WriteRight pastes the sentence instead: your clipboard is restored right after, and the temporary entry is marked so clipboard managers skip it. If no way of applying the fix works, the corrected sentence is left on your clipboard for you to paste, replacing what was there, and a message says so. When **`⌥⇧Space`** cannot read your selection, it presses `⌘C` in the front app to copy it and then puts your previous clipboard back.

**Paused means off.** While paused, WriteRight passes every key through untouched and reads nothing.

Found a security problem? See [SECURITY.md](SECURITY.md).

## Build, Test & Standalone `.dmg` Packaging

Requirements: Xcode 26 or later (the sources need Swift 6.2) on an Apple Silicon Mac. Packaging also needs `cmake`: the `llama.cpp` runtime inside the app is built from source for the oldest macOS the app supports (see [The bundled runtime](#the-bundled-runtime)).

```bash
# Unit tests (no model, no network; a small script stands in for the model server)
swift test --disable-keychain

# Also run the live model tests: starts its own llama-server on a separate port.
# Needs a llama-server (Homebrew's llama.cpp, or the one named by WRITERIGHT_LIVE_SERVER, such as
# Contents/Runtime/llama-server of an app built below) and a model in
# ~/Library/Application Support/WriteRight/models/
# (the word-choice tests take another file of the fine-tuned model from WRITERIGHT_LIVE_MODEL).
# Run it while nothing else keeps the Mac busy: one test holds the model to the app's 80 ms.
WRITERIGHT_LIVE_TESTS=1 swift test --disable-keychain

# Build self-contained DMGs into dist/ (embeds llama-server with its Metal and CPU backends).
# The first run builds llama-server from source (about a minute); later runs reuse it.
# Always builds dist/WriteRight-Lite.dmg; also builds dist/WriteRight.dmg when the fine-tuned
# model file is present (pass its path as the first argument, or set WRITERIGHT_BUNDLE_MODEL).
# Writes dist/SHA256SUMS.txt and dist/BUILD_INFO.txt. Does not touch an installed copy.
./scripts/package_dmg.sh

# Build, then replace /Applications/WriteRight.app with the new build and launch it
WRITERIGHT_INSTALL=1 ./scripts/package_dmg.sh
```

The unit tests include a benchmark of the grammar path. `Tests/WriteRightTests/Fixtures/grammar-dev-cases.json` holds texts as the app sends them, each with the result a careful proofreader would leave and the codes and numbers that must come back unchanged; `grammar-dev-replies.json` holds what the model answered to each of them. `GrammarBaselineTests` judges every recorded reply, what the app offered for it without the check and what it offers with it, as fixed, partly fixed, unchanged or damaged, and prints the table; no model is started. `GrammarGuardSetTests` asserts the result over the whole set: no damaged result is offered, a text that was fine gets no suggestion, and the repairs of the model are still offered (`WRITERIGHT_GUARD_REPORT=<file>` lists every good fix the check costs, with the reason); it also measures how long the check takes. `GrammarGuardTests` has one named test for every kind of damage. The rules are written at the top of `Tests/WriteRightTests/GrammarBenchmark.swift`. To record the replies of another model, see `scripts/record_grammar_replies.py`.

The first build downloads [Sparkle](https://sparkle-project.org) 2.11.1, the updater, as a prebuilt package from its GitHub releases (the version is fixed in `Package.resolved`). `--disable-keychain` keeps SwiftPM from stopping to ask for a keychain password when it looks for a saved GitHub sign-in; without a saved sign-in you can leave it out. `WRITERIGHT_NO_UPDATER=1 swift build --disable-keychain` builds an app that does not contain or load Sparkle; SwiftPM still downloads the package.

Without a **Developer ID Application** certificate the DMGs are ad-hoc signed: fine for your own Mac, not for distribution (Gatekeeper blocks them, and every update would need Accessibility to be granted again). Such a build is made without the updater: macOS does not let a self-signed app with the hardened runtime load the updater's library, and an update could not keep the Accessibility permission anyway. With one in the keychain, the script signs everything with the hardened runtime, signs the DMG, and notarizes and staples it when notarytool credentials are stored (`WRITERIGHT_NOTARY_PROFILE`, default `WriteRightNotary`). `scripts/publish_release.sh` refuses to publish DMGs that are not notarized.

On first launch, WriteRight's window explains the one permission it needs and opens **System Settings → Privacy & Security**, where you allow **WriteRight** (in the list called **Accessibility** up to macOS 26, renamed in macOS 27).

### The bundled runtime

The app proofreads with `llama-server` from [llama.cpp](https://github.com/ggml-org/llama.cpp). A prebuilt one (Homebrew's, for instance) only runs on the macOS it was made for or a newer one, so `scripts/build_llama_runtime.sh` builds it from source instead, and `scripts/package_dmg.sh` calls that script by itself.

- **What is built:** llama.cpp 1.2.0 with ggml 1.3.0, from the two release archives on GitHub. The script names both with their SHA-256 and refuses an archive that differs. The result is one program with the Metal (GPU), CPU and Accelerate backends inside it; it loads nothing but macOS's own libraries. Left out, because the app never uses them: llama.cpp's web interface, HTTPS (the app talks plain HTTP to `127.0.0.1`) and OpenMP.
- **For which macOS:** `WRITERIGHT_MIN_MACOS` (default `26.0`). The same number goes into the app's `Info.plist`, and packaging stops with the name of the file if anything inside the app (the executable, the runtime, the updater and its helpers) was built for a newer macOS. `scripts/check_min_macos.sh --table <app> 26.0` shows it for any app. A link that leads out of the app and a static library stop it too. The app's own code is written for macOS 15 or later, so the number can go down to `15.0`; releases are made for macOS 26, which was tried as 26.6.2 in a virtual machine. Nothing older has been tried.
- **What it needs:** Xcode and `cmake` (on `PATH`, or `WRITERIGHT_CMAKE=/path/to/cmake`). One way to get cmake without installing anything system-wide: `python3 -m venv <folder> && <folder>/bin/pip install cmake`. Choose a folder that stays: every packaging run asks cmake for its version, also when the runtime is already built. Nothing is taken from Homebrew.
- **Where it is kept:** `.build/llama-runtime/`, under a name made of the versions, the minimum macOS and a hash of the build script, its options, the compiler, the SDK and cmake. It is built once and rebuilt when any of those change, or when a file in that folder is no longer the one that was built. Built twice on one Mac, in different folders, the program came out the same byte for byte. `Contents/Resources/BUILD_INFO.txt` inside the app records the archives' checksums, the macOS the runtime was built for and the SHA-256 of the program before it was signed.
- **Where it computes:** on the graphics processor. If it does not start there, the app starts it once more on the main processor and says so under the model's name. The first start on a Mac takes longer, because macOS translates the graphics code for that Mac; the app waits up to two and a half minutes for it.

## Releasing

For maintainers; you do not need this to build or use WriteRight.

Installed copies accept an update only when it is signed with the **update key**. Its public half is in `scripts/package_dmg.sh` and inside every released app. Its private half is in the maintainer's login keychain (account `writeright`, made with Sparkle's `generate_keys`) and nowhere else: not in this repository and not on GitHub. **Keep a copy of it somewhere safe** (`.build/artifacts/sparkle/Sparkle/bin/generate_keys --account writeright -x <file>`, then store the file offline and delete it from the Mac). Without the key no further update can be signed, and the copies people have installed would have to be replaced by hand.

1. Describe the version under `## <version>` in [CHANGELOG.md](CHANGELOG.md), and raise `APP_VERSION` and `APP_BUILD` in `scripts/package_dmg.sh`. The build number must go up with every release: an installed copy only takes a higher one.
2. `swift test --disable-keychain`, then `./scripts/test_update_flow.sh`. The second builds two versions of a test copy, with an identifier, settings and a signing key of its own, and has the older one update itself to the newer one from a feed served by this Mac: automatically, by the button, and not at all when the feed or the download was changed. About eight minutes; it does not touch an installed WriteRight, and its test copies open no windows (they do show a second menu-bar icon while they run).
3. Commit, then `./scripts/package_dmg.sh` (signs, notarizes and staples both DMGs). It needs `cmake`: the first run, and the first one after a change of Xcode, of cmake or of the runtime's versions, builds `llama-server` from source, which takes about a minute (see [The bundled runtime](#the-bundled-runtime)).
4. `./scripts/publish_release.sh` writes the two signed feeds (`appcast.xml` for the full build, `appcast-lite.xml` for Lite), makes small update files from the release before, creates the GitHub release with everything in one step, and then checks that the address installed copies look at serves the new feed.

## Shortcuts

- **Point at a red underline or the `[✦ 1]` badge** (move the pointer onto it and rest for a moment) — open the grammar suggestion card; a click on the badge opens it at once
- **`⌥Tab`** (or click the diff sentence) — apply the active suggestion in place; while its underlines and badge are away for your typing, the suggestion is applied as soon as the check has brought it back
- **`⌥⇧Space`** — check/fix selected text or the current line on demand anywhere
- **`⌫` right after a live typo fix** — undo the auto-fix and ignore that word for the session
- **`Esc`** — close the card (passes `Esc` through to your active app)

## License & Third-Party Notices

- WriteRight source code is licensed under the **[MIT License](LICENSE)** (`Copyright (c) 2026 Yaniv Erel`).
- Distributed binaries include **`llama.cpp` / `ggml`** (MIT), **Sparkle** (MIT, the updater), and fine-tuned **Google Gemma 3** model weights. Gemma is provided under and subject to the **[Gemma Terms of Use](https://gemma.ai/resources/terms)**, a copy of which is in [`licenses/`](licenses/GEMMA_TERMS_OF_USE.txt) and inside the app. See **[NOTICE](NOTICE)** for full details; the licence texts and exact component versions ship inside the app under `Contents/Resources/licenses/`, including the notices of the third-party code inside `llama.cpp` ([`licenses/llama.cpp-THIRD-PARTY-NOTICES.txt`](licenses/llama.cpp-THIRD-PARTY-NOTICES.txt)).
