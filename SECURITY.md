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
- anything that leaves the Mac other than the one model download described in the README.

## How it is built to be safe

The README's **Privacy & safety** section describes the behaviour. In short:

- Text is only ever sent to a model server that WriteRight started itself, on `127.0.0.1`, with a random key created for each start and passed to the server through its environment. A server that was already listening is never used, and requests never go through a proxy.
- A live correction is made only after reading the word back from an editable text field through Accessibility, or, in a terminal, after confirming the line is echoed on screen. A terminal that does not expose its text through Accessibility cannot be checked that way: there WriteRight holds back only after a command that commonly asks for a password (see Known limits).
- The model's reply is treated as untrusted: it must be a recognisable rewrite of the original sentence, without added line breaks or control characters, and not cut off.
- The downloadable model is one fixed file, verified by size and SHA-256 before it is installed.
- Released builds are signed with the hardened runtime and only run the `llama.cpp` runtime shipped inside the app.

## Known limits

- **Terminals that do not expose their text through Accessibility.** WriteRight cannot see there whether what you type is shown on screen. A hidden prompt (password, token) started by a program that is not on its list of commands that ask for secrets is treated as ordinary typing: it can be corrected, sent to the local model and shown in a suggestion card. The README says so and advises pausing WriteRight in such a terminal. A report of the same thing in a terminal that does expose its text, or after a command on the list, is very welcome.
- **English only.** Words of other languages written in Latin letters can be changed by the live typo fixer. That is a known limit, not a security problem.

## Supported versions

Only the latest release receives fixes.
