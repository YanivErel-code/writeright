# Changes

The section of a version is copied into its release notes by `scripts/publish_release.sh`.

## 1.3.0

**A new look, and a first window that says what the permission is for.**

- **The window is rebuilt around one status card.** It says in one place whether WriteRight is checking your typing, which language model it uses, and whether a new version is waiting, each with at most one button. Playground, Settings, Dictionary and History are tabs below it. A long error message is shown in three lines, with **Details** for the rest.
- **A first window before the permission.** Until you have allowed WriteRight in System Settings, it opens on a page that says what the permission allows an app to do, what WriteRight does with it, what it never does, and where to read the source. The page names the list in System Settings for your version of macOS. **Not Now** opens the app without it, so that you can try the Playground first.
- **A new app icon and menu-bar picture:** a check with the text cursor after it. In the menu bar a warning sign appears on it while WriteRight still needs the permission, and a pause sign while it is switched off.
- **The suggestion card** shows what goes struck through and what comes in bold, with a space between them, and has two buttons, **Dismiss** and **Apply**. A very long sentence scrolls inside the card. The badge and the short messages are quieter.
- **Settings** reads like System Settings: short names with a line of explanation, paused apps by name and icon, and the apps that are not on this Mac folded into one row.
- **History** shows both lists in one scrolling page; the change is readable without colour.
- The question about downloading the language model (Lite build) no longer says the model is the only thing WriteRight downloads: since 1.2.0 it also downloads its own updates.
- Plain words throughout: "language model" where it said "Local AI", "Needs Permission", "4 typos · 2 sentences fixed this session".

## 1.2.1

- **WriteRight says so when macOS hides your typing from it.** With **Secure Keyboard Entry** switched on in Terminal or iTerm (the app's own menu), macOS shows what you type there to no other app. WriteRight then corrected nothing in the terminal and gave no reason, while its window said "Active Everywhere". Now the window and the menu-bar menu name the app and the setting, and **History → Not Corrected** gets a row. Switching the setting off is your decision: it also protects passwords typed in the terminal from other apps.
- The same notice appears when another app keeps secure keyboard entry on for longer than a password field needs, which stops corrections in every app.

## 1.2.0

**WriteRight now updates itself.**

- **Settings → Updates** and the menu-bar menu have an **Update** button: one click downloads the new version, checks it, replaces the app and reopens it. No file to download, nothing to drag.
- You choose once how updates are handled: **install automatically** (downloaded in the background and installed while you are not typing and no terminal line is half written), **tell me** (a line in the window and the menu, you press Update), or **only when I ask**. Until you have chosen, WriteRight connects to nothing.
- An update is installed only when it carries the signature of the project's update key. The check asks GitHub for one small file and sends nothing about you or your Mac.
- Builds you sign yourself (no Developer ID certificate) are made without the updater.

**Typing sentences in a terminal.**

- A line that starts with a word that is also a command name ("go publish when ready", "make it faster", "open the file and check") was skipped as a shell command. Such a line is now corrected once it reads like a sentence. A line with a pipe, `&&`, `;` or a redirection is always a command, and words inside quotes (a commit message, a query) never count towards a sentence.
- After a keyboard shortcut, an arrow key, Tab or a paste, the rest of the line was never corrected. It is corrected again once a few ordinary words follow, unless the line had already begun as a command.
- A short line such as "ok i" can now be checked against what the terminal shows. Short code tokens ("x = i", "if i") are not.
- If macOS switches the key listener off, WriteRight switches it back on by itself and says so.
- **History** has a new list, **Not Corrected**: when WriteRight held back, it shows where and why (a command line, a code editor, a password prompt, a field it could not read). It keeps reasons and app names only, never what you typed, and only until you quit.

**Smaller things**

- About shows the real version number.
- The **Recent Fixes** tab is now called **History**: it holds two lists, Recent Fixes and Not Corrected.
