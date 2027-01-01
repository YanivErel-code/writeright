# Security

WriteRight holds the macOS Accessibility permission, watches the keyboard and types into other apps. Problems in it matter, and reports are very welcome.

## Reporting a problem

Please report privately, not in a public issue:

1. Open the repository's **Security** tab on GitHub.
2. Choose **Report a vulnerability** and describe what you found.

Include which release you are running (the file `Contents/Resources/BUILD_INFO.txt` inside the app names the exact build), your macOS version, and the steps to reproduce. You will get an answer as soon as possible; please allow time for a fix before publishing details.

## What counts

Anything that lets someone other than the user benefit from WriteRight's permissions or see what it handles, for example:

- another process, user account or web page reading text that WriteRight read or sent to its model;
- another process getting WriteRight to type, delete or paste text it chose;
- WriteRight changing or deleting text the user did not ask it to change (a wrong word is a bug; lost or corrupted text, or a changed password or command, is a security problem);
- text typed into a password prompt being read, corrected, shown or sent to the model;
- a tampered model file or runtime being loaded;
- an update being installed that was not published by this project, or an older version being installed over a newer one;
- anything that leaves the Mac other than the model download and the update check described in the README.

## How it is built to be safe

The README's **Privacy & safety** section describes the behaviour. In short:

- Text is only ever sent to a model server that WriteRight started itself, on `127.0.0.1`, with a random key created for each start and passed to the server through its environment. A server that was already listening is never used, and requests never go through a proxy.
- The live typo fixer sends text to that server in one case only: a mistyped word that is close to one or more real words. It then sends the current sentence up to that word (at most its last 24 words), as the beginning of a reply of which one token at a time is asked for, and, each by itself, the words that could be meant and the word as it was typed (with the small model of versions up to 1.3.6: as a plain prompt), and only after the checks of the next point have passed (or for a sentence that is being sent to the same server to be proofread). Nothing is asked while grammar suggestions are switched off, except for such a sentence. The wait for the answer is given up after 80 ms and the request is cancelled, and an answer that names anything but the words asked about is discarded. With the first key after a rest, and every few minutes while you write, the server gets one more question, which keeps the model loaded: it holds no text.
- A live correction is made only after reading the word back from an editable text field through Accessibility, or, in a terminal, after confirming the line is echoed on screen. A terminal that does not expose its text through Accessibility cannot be checked that way: there WriteRight holds back only after a command that commonly asks for a password (see Known limits).
- Typed text is kept in memory only, with one exception: a word whose correction the user rejected is saved in the app's settings. A learned word is in the personal dictionary, with the day, the time and the way it was learned, and is listed under **Dictionary**, where it can be removed. A word that was rejected, but not clearly or often enough to be learned yet, is kept with a count and the day and time of the first rejection for at most a week (at most 64 words; these are not listed in the app). Only a word is ever saved: letters, with an apostrophe or a hyphen, at most 30 characters, so not an address, a path or a key. To notice a rejection, the last instant fixes are remembered (the word, its replacement, the app, the time, and a fingerprint of the text in front, not that text): at most 20, for three minutes each, in memory only, never logged, and dropped once secure keyboard entry is seen to be on (it is looked for every 1.5 seconds, and no key arrives while it is on). A change of capital letters, a single letter, anything typed under secure keyboard entry and anything typed in a terminal whose text cannot be read (see Known limits) is never learned or counted.
- To place its badge, card and messages beside the text field, WriteRight asks the app in front for the positions, sizes and kinds of the elements around the field, and for a notice when the window moves or changes size. While something of WriteRight stands at a field, it also reads that field's position, size and number of characters a few times a second, to notice when the field moves or grows. It reads none of their text for that, and each question has a time limit.
- The model's reply is treated as untrusted: it must be a recognisable rewrite of the original sentence, without added line breaks or control characters, and not cut off. It is then never offered as it came: every change in it is judged by itself, and only repairs are kept (see **What a suggestion may change** in the README). Words with a digit, addresses, paths, command flags and identifiers with capitals or signs inside come back exactly as typed (a code of small letters only is treated as a word), and a text that consists only of them is not sent to the model. The model that comes with the app also says how likely it held each word, and a correctly spelt word is exchanged only where that is high enough for the kind of change; with other models only for another form of itself or inside a fixed list of confused words.
- The models are versions of Qwen3-0.6B and Qwen3-1.7B (Apache License 2.0). They were trained on lines people typed to public chat assistants, released for reuse and corrected by two large open models; on sentences with slips made for this app; on the learner texts of the BEA-2019 shared task, which are for non-commercial use; and on the C4_200M set (see [MODEL.md](MODEL.md)). Nothing typed in WriteRight is in them. A model can repeat pieces of what it was trained on; what it says is only ever used as changes to your own sentence, as above, and a reply that is not a corrected version of it is thrown away.
- A model that can be downloaded is one of two fixed files, verified by size and SHA-256 before it is installed. The one inside the full app is one of the same files: packaging refuses any other (`scripts/package_dmg.sh`), and the signature of the app covers it.
- Released builds are signed with the hardened runtime and only run the `llama.cpp` runtime shipped inside the app. That runtime is built for the release from the published sources of llama.cpp and ggml, which are fetched by version and refused if their SHA-256 is not the one written in `scripts/build_llama_runtime.sh`. It is a single program that loads only libraries of macOS itself, and it is built without llama.cpp's web interface and without HTTPS support.
- Updates (from 1.2.0) are fetched from this project's GitHub releases by [Sparkle](https://sparkle-project.org). The list of versions and every download must carry an EdDSA signature of the project's update key; the app holds the public half, and the private half is neither in this repository nor on GitHub. A changed list is ignored, a changed download is refused, and an older version is not installed: `scripts/test_update_flow.sh` proves each of these on a real build before a release. The app turns a list with a failed signature down by itself and does not rely on the updater's fallback for lists that keep failing. The address of the list is the one in the signed app; one written into the app's settings is not used. The list is checked before anything in it is used, and a link in it is never opened. No system profile is sent. Nothing is fetched until the user has chosen how updates are handled.
- An automatic install restarts WriteRight, which forgets what it knew about the terminal line in front. So it waits while a terminal line is half typed, and after every start it treats the line it finds in a terminal as changed, and the prompt as one that may be asking for a password, until Return.

## Known limits

- While an app holds secure keyboard entry (any password field; Terminal and iTerm for as long as their **Secure Keyboard Entry** setting is on), macOS delivers no key press to WriteRight. That is the protection working as intended, and WriteRight does not try to get around it: it shows a notice that names the app.
- **Terminals that do not expose their text through Accessibility.** WriteRight cannot see there whether what you type is shown on screen. A hidden prompt (password, token) started by a program that is not on its list of commands that ask for secrets is treated as ordinary typing: it can be corrected, sent to the local model and shown in a suggestion card. It is never learned, so no word of it is saved in the dictionary or shown in the message about a learned word. The README says so and advises pausing WriteRight in such a terminal. A report of the same thing in a terminal that does expose its text, or after a command on the list, is very welcome.
- **English only.** Words of other languages written in Latin letters can be changed by the live typo fixer. That is a known limit, not a security problem.

- **The update key.** Whoever has the private update key and can also publish a file under this project's GitHub releases can ship an update to every copy that checks for updates. The key exists so that access to the GitHub account alone is not enough. If you believe either was compromised, report it as above.
- **Version 1.1.0 and earlier have no updater** and do not learn about fixes by themselves.

## Supported versions

Only the latest release receives fixes.
