# Changes

The section of a version is copied into its release notes by `scripts/publish_release.sh`.

## 1.3.9

**Grammar that is certain is put right by itself.** WriteRight had the answer for "the old lamp doe snot work", "the key it not in the box" and "we drove to fast", and only offered it: with an underline, or a small badge and a key to press that nobody sees while typing fast, least of all in a terminal. Now what the model is certain of goes in without being asked, a word or two later or when you press Return, before the message is sent.

- **Only what is certain.** Each kind of change has a limit of its own, and everything below it stays an offer, as before. By itself WriteRight never adds or takes away a "not", changes a number or puts one person for another (but it does mend "doe snot", where only the space is in the wrong place).
- **`⌫` right after it puts your words back,** and behind the same word that change is not made again until you quit. What Return sent cannot be taken back; the same line sent once more stays as you typed it.
- The word you are typing is never touched. Keys you press while a change goes in wait and arrive in order.
- **What it does.** In 2,097 lines people really typed, kept aside from the fitting, 96 of these changes are right and 4 are wrong, and none of the 899 lines without a mistake was changed (with the larger model 166 and 3, and one of 914). Of 739 other lines with a mistake, 277 were right at the end without a key to press, and now 304 are (with the larger model 292, and now 337). In a terminal it is about half as much, 241 and now 257: a terminal takes the keys one by one, and what would take longer than half a second is left. So most grammar is still offered and not put right: of that the model is not certain enough.
- **Two words with the space in the wrong place** ("doe snot", "wa slate") have a limit of their own. In 360 lines with such a slip put into them, 60 changes were right and none was wrong (with the larger model 58 and 1).
- **Return waits 0.15 seconds for the answer, no longer:** mostly not at all in an ordinary app, and about 0.05 in a terminal (with the larger model up to 0.1; M3 Ultra). In a terminal the keys of a change can take up to half a second more.
- It stays out of commands, paths and code in a terminal, password fields, paused apps and code editors, and of lines that were changed by a paste, an arrow key or a shortcut. Text that stood in the field before you typed is not changed.
- The switch is **Settings → Fix grammar as I type**, and it is on at first. The model is now asked after every word you finish, and not only when you pause: that is more work for a Mac on its battery. Nothing of it leaves your Mac.

**A second look at a word it was not sure about.** At the end of "compnies" the words in front often do not say enough, and the word stayed for good. Now the model is asked once more when the next word is finished, and a last time after the one behind that: what was meant here, with the words behind it in view? If it is sure, the word is put right and the one or two words behind it are typed again. `⌫` right after that puts the word back, as after any instant fix.

- It looks only at a word in small letters that no dictionary knows, and never at a name of a company, a technical word, a word of your dictionary or one you put back, nor in a command line, a code editor or a password field. At most 25 characters are taken back, and in a terminal at most 25 keys are pressed for it.
- What keeps the instant fixer from a word keeps this look from it too: a letter in front of a word makes a name ("vnext", "dtype"), and a slip in a British word does not come out American ("favourte" becomes "favourite", and "neighbur" stays as it is).
- In a terminal the first word of a line is left alone: it may be a command ("whatis grep"). And the word is changed there only where the terminal shows it in one piece with what was typed behind it, so not where an editor has begun a new line between them, and not in a terminal that does not let other apps read its text.
- In front of Return it looks too, and may then change a word one or two places back in what is sent. `⌫` cannot take that back.
- In 2,400 lines people really typed, kept aside from the fitting, it adds 54 right changes and 2 wrong ones to the 287 and 37 of the instant fixer (with the larger model 60 and 4 to 293 and 28). In 666 made-up sentences with one of 111 less common first names, typed small, it changed one name (with the larger model two).
- An answer is waited for until 75 ms after the key, the first question included. On a Mac that takes longer to answer, the word stays as it is.
- A word you put back stays, however long the text in front of it is, and also when this look then changes the word in front of it.
- To save looking them up again, the last eight words that no dictionary knew are kept, in memory only. They go when you switch WriteRight or the instant fixer off and when Secure Input begins, and nothing typed where a terminal does not show it gets among them.
- The Playground looks a second time as well.

**In a terminal a word is corrected behind its mark too.** "did we do this befroe?" and "see you tommorow, then" stayed as they were typed, because there only a space ends a word and the last piece was then "befroe?" and no word. Everywhere else the mark itself ends the word. Now the word is corrected when the space or Return follows, and the mark is typed again behind it.

- File names, hosts, addresses, versions, flags, "e.g.", "etc.", "..." and smileys stay as they are, and a line that reads as a command is left alone as before. In front of a comma, a colon or a semicolon a sentence has to stand, because lists of names and code have those as well; only a slip that can mean nothing else ("thansk, that is fine") is corrected at the beginning of a line too. (A line with a `;` in it counts as a command, as before, so nothing is corrected there unless **Leave terminal commands alone** is off.)
- In 6,435 lines people really typed, this puts 55 more words right and changes 6 wrongly, 3 of them words that were wrong before as well (with the larger model 58 and 5); in about 20 others only a capital changes ("lebanon?" becomes "Lebanon?"). Nothing that was put right before is lost, and in other apps not one of the lines comes out differently. Half of these corrections take 12 keys or fewer, a quarter of a second in a terminal, and none takes more than 25.

**A capital no longer goes over from "I" to another word.** In "he left his keys I the kitchen" the suggestion was "In the kitchen", with the capital of the "I" that had stood there. It is "in the kitchen" now, and "a", "it" or "me" the same way, unless the word begins a sentence. So it is for a single "A" ("it was A apple") and for "I'll" ("he felt I'll").

**Corrections in a terminal are there at once.** WriteRight waited 0.02 seconds after every key it pressed in a terminal, because some programs there lose a Backspace that comes sooner. For a fix of ten keys that was 0.2 seconds, longer than the model needed for its answer.

- Most programs do not need that pause. Measured with at least 700 fixes each without any pause, 150 of them on a very busy Mac: zsh, bash, fish, vim, nvim, nano, and the newest `claude`, `codex` and `gemini`; and zsh, `claude` and `codex` with tmux in between. Not one key was lost, doubled or put in the wrong place, with up to 75 Backspaces in a row. There the whole fix now goes in at once. With the pauses, in 52 fixes of version 1.3.8 recorded in Terminal on a virtual Mac, the corrected word stood there 228 ms after Space in the middle, and 333 in the slowest tenth.
- Every other program, and every one on another computer (`ssh`), keeps the pause. So does a chat in a version that was not measured, or that WriteRight cannot tell: `claude` up to 2.1.86 lost nearly every word without the pause, so it is fast from 2.1.101, and `codex` from 0.143. (One of these from npm does not show its version, and goes the slow way, except `claude` from 2.1.119.) `gemini` took every key in each of five versions, from 0.1.6 to the newest. A shell counts while you type in it, not while it runs a script. And the first word after a click, a switch of apps or a shortcut with Command goes the slow way, because another tab may be in front. In Terminal the letters of a fix go there in one piece instead of one by one, which takes fewer pauses.
- **How it knows the program:** when a word ends in a terminal, WriteRight asks macOS which terminal line was read from since the word before, and for the name, the file path and the arguments of the program in front on it. macOS hands over its environment variables with the arguments; WriteRight does not look at those. It reads nothing that stands in the terminal, keeps nothing, and sends nothing.
- **Return keeps its distance.** Some of these programs take a Return right behind letters that came together for part of a pasted text, make a new line of it and send nothing. So Return follows 0.06 seconds after a fix, as before, and 0.24 in `codex`, which was seen to need more than 0.12 behind letters that come together, in `gemini`, where 3 of 641 messages went wrong after 0.06 on a very busy Mac and none of 623 after 0.24, and behind letters that went to an unknown program in one piece. This now also holds when you press Return yourself right after a word was put right.

**The first word of a message is corrected too.** "openning this now" was put right and "Openning this now" was not: a word with a capital was taken for a name, and macOS gives every first word one. At the start of a text or a line and behind a full stop, a question mark or an exclamation mark a capital says nothing any more. Such a word gets the second look when the next word is finished, and keeps its capital.

- Names begin messages as well ("Saskia is here", "Bulgogi tonight?"). A word a dictionary or the list of companies knows is not touched, the model sees the capital, and where the letters leave much open it has to be 98 % sure, and 95 % that the word is two ("Younghusband" stays, "Thankyou" does not). Of 724 made-up beginnings with names of people, places, brands, dishes and pets, none was changed, with either model.
- In 6,435 lines people typed, each given a capital at the start, 80 misspelt first words are now put right and not 42 (with the larger model 91), and none more is changed wrongly.
- In front of Return and of a mark it stays as typed: a name stands there as often ("Thanks for the help. Persson"), and nothing behind it tells which it is.

**Short lines get suggestions,** as people write them in a chat.

- **A single misspelt word** ("awsome", "Yesterdya") was not checked at all. Now it is, if it is one slip away from a word. By itself it may be a name or a login, so "buildbox", "Solveig" and "bulgogi" stay, and a name the dictionary knows is never changed when it stands alone. Nor are the usual logins, a name with an initial ("johnb", "wsmith"): of 265 made-up ones, one gets a suggestion ("johns"), and none with the larger model. For that, "beautifull" and "hapy" stay as well when they stand alone.
- **Words that are mixed up** ("see you than", "to late") need less certainty in a line of up to four words.
- "gg everyoen" gets its suggestion: short forms like "gg" and "lol" no longer count as words of another language. "yeahh", "heyyy" and "soooo" are meant so, and stay.
- In 693 made-up lines of one to four words, typed small and with a capital in front, that had no part in the fitting, 277 of 362 mistakes now get the right suggestion and not 244, none gets a wrong one, and 2 of 331 right lines get one they do not need, as before (with the larger model 297 and not 265, one wrong, none in right lines).
- What it still leaves: the small model writes "sounds good" for "sounds god", but is not sure enough of it, and wrong changes stand at the same height.
- The Playground checks such short texts as well.

**Suggestions in a terminal show up where you type.** A suggestion for a line in a terminal had only the badge, in the title bar at the top right of the window, far from the line at the bottom. It was easy to think that sentences are not checked there at all. Now the wrong words get the red underline, as in other apps, and the badge stands right beside the line.

- **The badge** goes to the right of what you typed, else just below or above it or a row or two further, and only where nothing is written and not over the cursor. Where there is no such place it goes into the title bar, as before.
- **The underline** lies under the word, and nothing red lies on or behind your text. It is drawn only when WriteRight has found your whole line on the screen, letter by letter, also where it goes over several rows or stands in a box that a program draws around it. If the same line is there twice and the cursor does not say which one is yours, or anything is different, there is no underline and the badge is in the title bar.
- **Both go when the text moves:** with the next key, when you scroll, and when new output pushes the line away or comes under the badge. WriteRight looks for that about three times a second while they are on the screen, which takes one to two thousandths of a second as long as nothing has changed, and brings them back at the line's new place. When a program writes on and on and moves the line again and again (twice within five seconds), the badge goes into the title bar instead of coming and going, and underline and badge return to the line once it has been still for five seconds.
- **What is read for it:** everything the terminal shows at that moment, up to 6,000 characters, because your line can only be found in it. It is read again at each of those looks and not kept. README and SECURITY.md say so.
- **Passwords:** nothing of this begins before the terminal has been seen to show what you typed, which it does not do at a password prompt.
- **In all apps** the underlines and the badge are now gone at once with the next key. Until now they faded out over a fifth of a second.
- This was measured with Terminal. A terminal that does not tell other apps where its letters are keeps the badge in the title bar.

**Messages, and other apps that were made for the iPad.** Their text boxes work in another way than those of a Mac app, and that went wrong in four places. WriteRight now knows such an app by its own description.

- **Return no longer cuts a message in two.** Such a box takes letters and Backspaces one after the other, and Return at once. So when Return fixed the last word, the message went out in the middle of it: "on my way ho" was sent, and the "me" of "home" stood in front of the next message. Now Return waits until the fix is in the text, which takes about 0.06 seconds, and it never waits longer than 0.3. The same goes for Return pressed right behind a fix at the last space.
- **A suggestion leaves the rest of the message alone.** With `⌥Tab` or a click on **Apply**, the whole text was put in again as plain letters: a mention was no mention any more, a link no link, and a picture was gone. Now only the words that change are typed over, and `⌘Z` takes them back. A suggestion that would take a picture away is not made.
- **The first word gets its capital.** The box of Messages calls itself a field of one line, like a search or an address, and there WriteRight adds none. When it fixed the first word, macOS did not give it a capital either, so "tomorow works for me" became "tomorrow works for me".
- **The grey words macOS proposes are not your text.** "On my way h" stands in the box as "On my way home", with the end in grey, and was checked like that.

To see it, 40 made-up messages, 31 of them with a slip, were typed six times each into a box built like that of Messages: at 60, 100 and 130 words a minute, with the corrections of macOS on and off. Of these 240 messages 37 went out cut, or with letters of the one before, and now 2 do (one pair, in a second in which the whole test Mac stood still). Right to the last capital were 70, and now 190 are. 36 still go out with their slip: nearly all have it in the last word, with too little in front of it for Return to change it.

**A debug log, for finding out why.** Was a word or a sentence not fixed, or fixed wrongly? **Settings → Troubleshooting → Debug log** writes down what WriteRight looks at while you type, what the model said, what was fixed or offered, and the reason for everything that was left.

- It is off unless you switch it on, and it switches itself off after seven days. While it is on, the menu of WriteRight says so, and a click there switches it off.
- It writes what you type in the sentences WriteRight checks to a file on your Mac, `~/Library/Logs/WriteRight/debug.jsonl`. Nothing is sent anywhere. The file is for your user account only, takes about 10 MB at most, is left out of Time Machine, and is deleted with **Delete log** or by itself seven days after the log was switched off.
- Never in it: anything in a password field, under Secure Input, at a hidden prompt in a terminal, in an app you paused, or while WriteRight is off. Words get into it only where they are known to stand on your screen; of all others it says when, where and why, and nothing about the words.
- `scripts/read_debug_log.py` tells the file as a short story.

## 1.3.8

**A small model inside again: a third of the memory, a quarter of the download.**

- **Why.** The model of 1.3.7 (Qwen3 1.7B) found more than any before it, and its process took 1,450 MB of memory for it, all day. What it found more was not worth that much. The model that comes inside now is made from Qwen3 0.6B: a file of 265 MB and not 1,056 MB, and a process that takes about 510 MB of memory while you write. (That is **Real Memory** in Activity Monitor, with the file of the model in it. The column **Memory** leaves the file out: it says about 370 MB while you write and 190 MB a few seconds later, where it said 500 and 320.)
- **What it finds,** on the same 3,431 lines people really typed: of the 1,644 with mistakes it puts every mistake right in 916 (1.3.7: 1,044; 1.3.6: 635). Of the 1,787 without one it changes 29 (1.3.7: 22; 1.3.6: 53), and in about half of those the change does harm. So it is a good deal better than the model of 1.3.6, and finds about an eighth less than that of 1.3.7.
- **What it misses and the larger one finds:** mostly mistakes that only the sentence shows, such as a wrong word that is spelt right, a wrong form of a verb or a missing word. It finds about four of those where the larger one finds five. With misspelt words, apostrophes and capitals the two are nearly alike.
- **It is faster:** a check of a line of ten words takes about 55 ms on an M4 Max, and not 85, and one of forty words about 95 and not 160.
- **The larger model is there for whoever wants it:** **Settings → Language Model → Larger model → Download** (1,056 MB). It is the one of 1.3.7, and takes about 1,340 MB of memory.

**What the update does.** There is nothing to choose. The full version goes on with the model inside it, also where the smaller model of 1.3.7 was downloaded, or where the Lite version had loaded the larger one before. If you want the larger one again, download it in Settings (or take it from the list, if it is there already), and it stays. The Lite version keeps the model it has, and Settings offers the small one. A model that was downloaded is never deleted: it is in the folder `~/Library/Application Support/WriteRight/models`.

**Less memory beside that.**

- The model's process kept room for texts twice as long as the longest one it is ever given. Without that it takes 110 MB less, with either model, and the suggestions are the same to the letter.
- When nobody has written for ten minutes, the small model is given back: about 130 MB are left of 510 (80 MB in the column **Memory**). The first key after that loads it again, in 0.1 to 0.2 seconds on an M4 Max, and it is there before the first word is finished. On an M4 Max no correction came too late for that in more than 200 tries. On a slower or a very busy Mac it can: the first word then goes by its letters (see below), and the next one is asked about again.
- The first answer after a shorter rest took longer as well: 45 ms after ten seconds without a key on an M3 Ultra, where it takes 27 while you type. Now the first key after two seconds or more gives the model something small to do, with nothing of your text in it, and the answer about the first word comes after 27 ms there too.

**Return and Enter fix the word in front of them,** as a space does. The last word of a message has no space behind it, and so it was sent as you typed it. The correction goes first and Return follows it, in a terminal 0.06 seconds later, because programs there can take a Return right behind a letter for part of a pasted text.

- It only looks at a word of letters with a sentence in front of it: two ordinary words on the same line, one of them such as "the", "is" or "to". A name, a search or an answer of a word or two, a line that reads as a command, and everything in a search field stay as they are, and Return adds no capital.
- `⌫` cannot take back what was sent. So a word you have put back is not changed by Return, also when it was Return that changed it and you went back and typed it again, and without an answer of the model it changes only what the letters leave no doubt about.
- Of 3,310 lines people typed that end with a word, Return now puts the last one right in 82 and changes it wrongly in 9 (with the larger model 81 and 4, without a model 48 and 4).

**An answer that comes too late no longer leaves a clear typo behind.** When a Mac was busy and the model did not answer within 80 ms, the word stayed as typed, also one like "temprature". Now it goes by the letters there, where they leave no doubt. With every answer too late, 499 silent changes in 6,435 lines are right and 56 are wrong; before, they were 182 and 29.

**WriteRight knows the names of companies.** "ramp card" had become "ram card": Ramp is a company with a card, and no dictionary of English says so. A list of more than 6,000 companies, products and shops is now part of the app: banks, cards and payments, software, shops, food, travel, cars, electronics, media, insurance, medicine, telephone, and the companies of the large stock indexes. A name that is no English word ("brex", "klarna", "zillow") is left alone like a word of your own dictionary, by the instant fixer and in suggestions, also typed small, with "'s" and with marks around it.

- **Names that are words as well** ("ramp", "chase", "square", "shell") are not turned into another word where they can be the name: beside a card, an account, an invoice or an app, behind "with", "from" or "use", at the start of a sentence. Real mistakes in these words are still repaired: "shell be there" becomes "she'll be there", "i bill be late" becomes "i will be late".
- Names one slip away from an everyday word ("chanel", "amd", "bilt") are left alone beside what belongs to a company ("the amd processor") and are repaired elsewhere as before ("salt amd pepper").
- **Dictionary → Company Names** shows the list and searches it. Adding a word of your own works as before, also for a name that is in the list.
- On 7,371 lines people really typed, no right repair was lost to the list, with either model. Few wrong changes went there, because those lines name few companies: one in suggestions with each model, and one to five in the instant fixer. In 1,034 made-up lines with one name each, a name had been changed in 15 with the larger model and in 17 with the smaller one; now that happens in two with each.

**Sentences in another script are not given to the model any more.** In a paragraph with a sentence in Hebrew, Russian or Japanese a small model loses its way, and then the English sentences beside it get no corrections either. Now those are checked by themselves, and the other ones stay as they are, as before.

## 1.3.7

**A new language model that finds far more mistakes, in the way people really type.**

- **Another model altogether.** The model inside the app is made from Qwen3 1.7B now and no longer from Gemma 3 270M. It was trained on about 590,000 examples: lines people typed to chat assistants with their corrections, slips made the way people make them, and texts of people learning English. [MODEL.md](https://github.com/YanivErel-code/writeright/blob/main/MODEL.md) says what they are.
- **Measured on lines people really typed,** 3,431 of them, kept aside from the training. Of the 1,644 with mistakes it puts every mistake right in 1,044 (1.3.6: 635, and 725 with its larger model). Of the 1,787 without one it changes 22 (1.3.6: 53 and 14), and in about one of three of those the change does harm. The figures given for 1.3.6 came from short made-up sentences; real typing is harder than those.
- **As fast as before on an M4 Max,** although the model is more than four times the size: the sentence goes to it as soon as you stop for a moment, and no longer only at the end of the wait, so the answer is usually there when the underlines are due. A check of a line of ten words takes about 85 ms. On an older Mac it takes longer; the smaller model (below) is made for that.
- **How sure the model was decides.** It says of every word how likely it held it, and a change is offered when that is enough for its kind: little for a word no dictionary knows, much for a word that turns the sentence round. The further a word is from the typed one, the more is asked, so that the name of one medicine does not become another.
- **Left as typed:** names, numbers, codes, commands, addresses and the words of your dictionary, as before. Now also British spelling beside American, words said twice on purpose ("so so good"), and words written as they are spoken ("yall", "coulda").
- **Each paragraph is checked by itself,** and so is each line of a list that has two words or more. A mistake in the last line of a long text is found as well as one in the first.

**The instant typo fixer no longer changes right words behind your back.** It replaced every word macOS does not know by the nearest one it does: "colour" by "color", names typed small, initials, product names. In 4,035 lines people really typed it made 394 wrong silent changes; now it makes 43, and 401 right ones (before: 422).

- It changes a word only when a slip is likely: the new word has to be one in common use and to fit the sentence clearly better than the word as you typed it. The model is asked about both. On a Mac that cannot answer within 80 ms it goes by the letters alone and corrects less; the check of the sentence finds the rest.
- No capital any more after a short form with a stop: "10 a.m. instead" became "10 a.m. Instead", and so did the word after "the U.S." and "Inc."
- British, Canadian and Australian spelling stays, and a slip in such a word ("favourte") comes out British.
- Common slips ("teh", "recieve") and contractions without their apostrophe ("theyll") are put right at once, as before.

**The signs under a mistake come at your own pace.** They waited 380 ms after a word for everybody. Now they wait for as long as you usually take from one word to the next, between 170 and 420 ms. Only the times of your last sixty words are kept for that, in memory.

**Two sizes.** The download is larger, and so is this update: about 1.1 GB, because the better model is inside. It uses about 1.45 GB of memory while it runs. **Settings → Language Model** offers a smaller one, made from Qwen3 0.6B (378 MB, about 780 MB of memory), for an older Mac: it puts 915 of the same 1,644 lines right. If you use the larger model of 1.3.6 (Gemma 3 1B), it stays until you press **Use It** there (in the Lite version: **Download**, 1,056 MB).

**A download of a model that breaks off says so** in Settings, and an automatic update waits for it.

**What it still misses:** nearly four of ten lines with a mistake are not put right completely, most of them because the model was not sure and the word stayed as it was. Mistakes that need the whole story ("does" where "was" was meant), a missing word and commas are the usual ones.

## 1.3.6

**New language models: more mistakes found, fewer false alarms.**

- **The model inside the app was trained anew,** on whole sentences instead of single slips, and the check behind it now knows what this model is good at. Of 1,835 wrong texts it had never seen, the app now puts 1,156 exactly right (1.3.5: 775), makes 13 worse (1.3.5: 60), and changes none of 1,170 right ones (1.3.5: 7).
- **A larger model for those who want more:** **Settings → Language Model → Larger model → Download** (769 MB). It puts 1,387 of the same texts right, and takes about 90 ms for a line instead of 40. It takes the place of Google's own Gemma 3 1B, which was offered there before; if you use that one, it stays until you choose another.
- **What is found now and was not before:** a missing space ("waitfor" → "wait for"), a small word typed twice ("at at"), "serious" and "series", words that sound alike ("stair" → "stare"), "went smooth" → "went smoothly", "my brothers jacket" → "my brother's jacket", "in august" → "in August". The larger model also turns two letters round in a short word ("ot" → "to"), exchanges an everyday word for another that is one letter away ("the kids fee tired" → "feel"), swaps small words of place ("in Tuesday" → "on Tuesday") and suggests the capital of a sentence by itself, when the sentence has its closing mark.
- **Each of these needs a reason in the sentence.** "Series" becomes "serious" before "mistake" and not in "I prefer series to films"; a word that stands twice by right ("log in in the morning", "the money he has has to last") keeps both; an uncommon word ("stye", "planing") is not exchanged for the everyday word beside it.
- **Protected as before:** numbers, codes, addresses, paths, flags, the words of your dictionary and a word you put back. Names are guarded more closely with these models: an unknown first word such as "Solveig" is not turned into "Solving", and a name typed small is left alone where a name stands ("ask daan or me", "teun has the car"). That is a guess from the sentence, not a list of all names: an unusual name in small letters, or a company written as one word ("mytax"), can still be taken for a slip.
- **Tried on more than 3,000 everyday lines** (chats, prompts, e-mails, also by people whose first language is not English), and mended where they went wrong. Now left alone, with every model: "when I ask he says no" (was "him says"), "it was cheaper then", "everyone have a great day", "I would of course pay" (was "would have course"), "you done with the car?", "for i in the list", "the lamp are you sure it works?", "were the tenant to leave" (was "we're the tenant"), and a mistyped swear word, which no longer turns into "ducking" or "batch".
- **Everyday slips that are now repaired:** "youre" and "whos" (you're or your, who's or whose, as the sentence needs), "your gonna", "its is", "tommorow works for me" and "is dinenr ready" (such a word was taken for a name), "did the package arrived?", "the house was build in 1920", "one of my friend", "I use to live there", "this weeks numbers" (→ "this week's"), "so exited about it". With the larger model also "cant", "wheres" and "lets".
- **Names of tools stay as they are:** "uvicorn" was turned into "unicorn", also inside a command. "dayjs", "hono" and about sixty others are now known.
- **Common misspellings with one meaning** ("ofline", "artical", "allready", "restaraunt" and about seventy more) are put right as you type. Where the sentence decides ("happend" is "happen" or "happened"), the model is still asked.
- **Still not repaired:** "what time is the show start" and "what he need?", where a "does" is missing. A wrong repair is worse than none.
- **A model is recognised by its file, not by its name.** Any other model, and Apple Intelligence, keeps the check it had, plus the sentences above that are now left alone.

**Fast typing no longer gets mixed up with a correction.** When you pressed the next key within a few hundredths of a second after the Space, that key could overtake the correction: "tme making" became "ttime aking", and a Return could send a message before its last word was put right. In some terminal programs parts of the old word stayed in front of the new one ("tmtime"), because the program counted several quick Backspaces as one. Now the keys you press while a word is checked and corrected wait, and follow the correction in the order you pressed them. Only the letters that differ are typed again, each as a key of its own; in terminals they are sent one at a time, 20 ms apart, so a key pressed right after a long corrected word can appear up to about a third of a second late there. If a word cannot be decided about within half a second, it stays as typed (History says so), and no key waits longer for it. A key held down, Backspace for instance, is not repeated while it waits, so it stops when you let it go. And when a password prompt comes up while keys wait, they are sent at once: from then on macOS shows WriteRight nothing of what you type, so waiting keys would arrive behind it.

- **Suggestions in terminals.** An accepted suggestion is typed there key by key, and what you type meanwhile waits for it, up to about a second and a half. A suggestion that would take longer (its first change lies more than about 75 characters before the cursor) is left on the clipboard for you to paste, with a message, and not typed. The same happens when another app comes to the front before the whole suggestion is typed: the rest is not sent to that app.
- **WriteRight taken off the Accessibility list while it runs:** no key and no click reached any app until WriteRight was quit. It now notices within about two seconds, lets go of the keyboard, reads no more text and asks for the permission again. When you put it back on the list, it goes on by itself.
- **After a click into a terminal line** the rest of a word is no longer taken for a word: "once", with a click after the "o", became "onice".
- **While WriteRight is paused**, Space, Backspace and punctuation go on without being looked at. While the question about downloading the language model was open, every click came a third of a second late; now it does not.

## 1.3.5

**Nothing of WriteRight lies over the text you write.**

- **The badge stands beside the text field, never in it.** It used to sit inside the field, at the right end of the flagged line, which in a small box, as in a chat app, is on the words themselves. It now stands above or below the field or next to it, where the window is empty, else in the window's title bar. If no place is free, the red underlines alone mark the mistake, and **⌥Tab** still applies the suggestion. However large the field is, the badge does not go inside it, and in a terminal it does not go into the text below the title bar.
- **The suggestion card no longer opens by itself.** It used to open as soon as a suggestion appeared, right below the word and over the lines that follow, and again whenever the pointer lay on the sentence. Now you point at it: move the pointer onto an underlined word or the badge and rest there for a moment, or click the badge. It does not open right after a key or while a mouse button is held. It opens outside the text field and off the badge; in a field too large to go around it opens next to the flagged line, on the side where less lies under it.
- **Typing clears the view.** With the next character the underlines, the badge and the card leave the screen, and they come back once the sentence has been checked again. So nothing stays behind when a line wraps or a box grows by a line. Press **⌥Tab** while they are away and the suggestion is applied as soon as the check has brought it back.
- **Scrolling clears it too,** with the wheel or with Page Up, Page Down, Home and End, and so does a switch to another Space or full-screen window, a change of displays, and a field that moves, grows or gets text without a key press (dictation, for one). The signs are placed again once things rest. Nothing is put on screen while a mouse button is held.
- **Short messages** ("Fixed", "Checking…") appear beside the field as well, inside it only when it fills the whole display, and let clicks through. One that stands close to the field goes when you type on, and every message goes when you click elsewhere, switch to another app or Space, or move the window. The message that a word was learned (below) comes up while you type: where there is room it keeps further off the field, and it stays for three seconds, also when you type on or press Return; when the field grows or scrolls up to it, it moves out of the way. It is never put on the text of the field you are typing in: when that field fills the whole display and has no empty spot, the message is left out.
- When you move or resize the window, the underlines and the badge go and are placed again once the window rests.
- Underlines stay within the part of the field you can see, and a word for which the app reports a rectangle of several lines gets no underline instead of a wrong one.
- The card can be reached with the pointer when it sits several lines away from the word.
- The badge is a little smaller.
- Pausing WriteRight for the app in front takes its underlines and badge off that app at once.
- To find a free place, WriteRight asks the app in front what kind of element lies at a number of points around the text field: positions, sizes and kinds, never their text. While something of WriteRight is shown at a field, it also looks a few times a second whether the field has moved, changed its size or holds another number of characters: the number only. The README's **Privacy & safety** section says so.

**WriteRight learns the words you put back.**

- **A word you put back is not changed again.** WriteRight changed a word of your own ("bnext" into "next") every time you typed it, also after you had undone the change: Delete right after a fix only kept the word away until the app quit, and typing the word again did not count at all. Now, when you reject a change to a word, the word goes into your dictionary, a short message says so once ("Will not change “bnext” again"), and it is not changed again as you type, also in capitals or with "'s". In a suggestion it comes back as you typed it, and the other repairs in the sentence are still offered.
- **It makes no difference who chose the fix.** A word that the local model picked from the sentence can be put back and learned like one the fixer changed by itself, and a word you put back in its place is left alone there without the model being asked about it again.
- **What counts as rejecting:** one clear rejection, or two smaller ones within a week. Clear: Delete right after the fix and then typing on; deleting the fix right away and typing your word again in the same place. Smaller: coming back to a fix later, or typing your word over it after a click (WriteRight then says "Left “bnext” as typed"); putting the word back with Delete twice in the same place; Return right after Delete, which never teaches a word by itself; and **Dismiss** on a suggestion that changes only that word, for words the macOS dictionary does not know. A word rejected once is remembered for a week, also when you quit in between.
- **Real typos stay typos.** The same slip in another sentence is fixed as always. Delete followed by more deleting or a punctuation mark teaches nothing, and neither does Option-Delete. A slip from the built-in list ("teh") has to be rejected with Delete, or by deleting the fix at once, on two occasions within a week. A line begun again from its first word is fixed again. Only words are learned (letters, with an apostrophe or a hyphen, 30 at most), never an address, a path or a key. A change of capital letters or a single letter is never learned, nor anything typed while Secure Input is on or in a terminal that does not let other apps read its text. Deleting a word within half a minute after it was learned, or adding a letter to it, takes the lesson back, and WriteRight says so.
- **Dictionary** has a list **Learned**, with the day and the way each word was learned. Remove a word there and it is corrected again.
- **Changed:** Delete right after a fix used to keep the word from being corrected until you quit, whatever you did next. Now it puts the word back, and what you do next decides: followed by more deleting or a punctuation mark it settles nothing, and the word is corrected the next time. To keep a word, type on after Delete.
- What is stored: a learned word is saved with your dictionary, with the day, the time and the way it was learned, and a word you rejected once is kept with a count and the day and time for up to a week; README and SECURITY.md say so. The memory of recent fixes that this needs holds at most 20 of them for three minutes, in memory only.

## 1.3.4

**Built for macOS 26 and later, not only for macOS 27.**

- Versions up to 1.3.3 open on macOS 27 only. The reason was not WriteRight's own code but the language-model runtime inside the app (`llama.cpp`): it was taken ready-made, built for the macOS of the Mac the release was made on. The app therefore had to state macOS 27 as its minimum, and macOS does not open an app that states a newer system than the one it runs on. The runtime is now built from its published source for macOS 26 while the release is made, and the app states macOS 26 or later.
- **This cannot come back unnoticed.** Before an app is signed, every program and library inside it is checked. If one of them asks for a newer macOS than the app states, packaging stops and names the file.
- **Same version of the runtime, same answers.** It is still llama.cpp 1.2.0 with ggml 1.3.0. On one Mac (M4 Max, macOS 27.3) the runtime of 1.3.3 and the new one got the same 80 sentences to proofread and the same 120 questions of the instant typo fixer (which of these close words fits the sentence): all 80 replies were the same, and so were all 120 decisions and every probability behind them. Speed did not change: a proofreading reply took about 30 ms with either.
- **One program instead of fifteen files.** The runtime was a program with fourteen libraries, 35 MB together; it is one program of 22 MB. Left out are parts WriteRight never used: llama.cpp's web interface, HTTPS support (the app talks to its model server on your Mac, and to nothing else through it) and OpenMP. Each download is about 6 MB smaller.
- **The first start of the model may take longer, and WriteRight waits for it.** The first time the model starts on a Mac, macOS translates the runtime's graphics code for that Mac, and it does so again after it has thrown the translation away. WriteRight gave up after about 25 seconds and showed an error; it now waits up to two and a half minutes, and after three seconds it says that the model is being prepared. In our virtual machine with macOS 26 the first start took about 12 seconds and every later one between one and two.
- **If the model does not start on the graphics processor, it is started once more on the main processor.** The window then says so under the model's name. Something you will not normally meet: on that path the new runtime has one version of its code for every Apple Silicon Mac, where the old one chose code made for the chip generation. Its answers there are close to the old one's but not identical (72 of the 80 replies the same, 3 of the 120 decisions with another degree of confidence), about as far apart as either is from its own answers on the graphics processor.
- **The window no longer says "Active" while the model is not running.** It says that the language model is not ready or not running, and what still works: obvious typos are fixed, sentences are not checked. When both starts fail, the message is a plain sentence, with the runtime's own words behind **Details**.
- **On macOS 26 only:** the window had a second margin beside the panes, explanations under a list were centred when they took two lines, and the suggestion card and the badge stood on a faint grey rectangle. All three are put right.
- **Playground:** **Clear** pressed during a check no longer brings the suggestion for the deleted sentence into the empty field.
- **A question word typed with the hand beside the keys is put right again:** "jgio do I turn this off?" becomes "how do I turn this off?". Letter by letter such a word looks like nothing at all, so the check of 1.3.2 refused the model's right answer. In front of "do I", "is the" and the like only a question word can stand; when the model names one and every key pressed lies on or beside its keys, it is now offered. In 181 made-up questions with slips of two and three keys, 33 are put right instead of 14, and no more wrong words are offered than before (7).
- **The Playground's Grammar Sample shows a correction again.** It was a sentence of that kind, and since 1.3.2 it ended in "No mistakes found". It is a new sentence now, with mistakes of grammar, and a test holds both samples to their result.
- **If you build WriteRight yourself:** packaging needs `cmake` and no longer Homebrew's `llama.cpp`. `WRITERIGHT_MIN_MACOS` sets the macOS that the runtime and the app are made for. See *The bundled runtime* in the README.

What stays as it was: the model and its answers, and how corrections work. What was tried: macOS 26.6.2 in a virtual machine on an M4 Max, not yet a Mac that runs macOS 26 itself, and nothing older than 26.6.2.

## 1.3.3

**"Install automatically" now does what it says.**

- **WriteRight looks for a new version once an hour.** It looked once a day, and every press of **Check for Updates** started that day again, so whoever checked by hand now and then never got an update by itself.
- **A window left open or a half-typed terminal line no longer holds an update back for good.** WriteRight still waits until you have not typed for half a minute. With its window open, a suggestion showing or a terminal line half written it waits for ten minutes without a key press, and then installs. Text in the Playground is not kept.
- **Check for Updates installs what it finds** when you have chosen *Install automatically*; there is no second button to press.

**"No mistakes found" is only said when it is true.**

- When a word is in no dictionary and WriteRight cannot tell what was meant, **Check Now** and ⌥⇧Space say so and name the word. They used to say that there was no mistake.
- **Two keys hit at once are put right in short words too**, at the start as well: "jhow" is "how", "rfor" is "for". A letter put in front on purpose ("vnext") still stays.

The hourly check is the same request as before: the name of the app and its version, nothing about you or your Mac. *Tell me* uses the same hour, and *Only when I ask* still never connects by itself. To get this version, press **Update** once more; from then on it happens by itself.

## 1.3.2

**Grammar suggestions are checked change by change before you see them.**

Until now WriteRight showed what the local model answered, as long as the answer still looked like your sentence. A small model gets things wrong in ways that matter: it lost a digit of a tracking number and put a full stop after it, turned "intenal" into "intention", made "Its my bike" out of "Its his bike", and turned "serius" into "series". From this version the model only proposes. WriteRight lines its answer up with your text word by word, keeps the changes that are repairs, drops the others, and offers what is left. When nothing is left, it offers nothing.

- **Codes, numbers and addresses stay as typed.** Anything with a digit in it, web and e-mail addresses, file paths, command flags, @names and #tags, identifiers such as `backupCount` or `NODE_ENV`, unknown abbreviations in capitals, and the words of your personal dictionary come back exactly as you typed them, with no full stop put after them. A text that is only such a code is not sent to the model at all. A code or a name made of small letters only looks like any other word to WriteRight and is treated as one; put it into the personal dictionary if it gets in the way.
- **A word becomes another word only when that is a repair.** A misspelt word becomes a word it is close to, and not one that is further away than another the macOS spell checker knows. A missing apostrophe or capital is put in ("dont", "Im", "monday"). One word of a known mix-up may be swapped for the other (their and there, then and than), and never an everyday word for its rare neighbour ("minor" stays "minor"). A word with a letter put in front, such as "vnext", is taken for a name and not cut down to "next", by a suggestion or by the instant typo fixer; when the extra letter lies next to the right key ("rdoor"), it is still repaired.
- **"Its his bike" becomes "It's his bike".** The model does not make this repair, so WriteRight makes it itself: "its" in front of "his", "my", "her", "ours" and the like can only be "it's". And the words that say whose something is are never exchanged for one another.
- **Number and tense can still change**, where the sentence calls for it: "She close at nine" becomes "She closes at nine".
- **Words are added or dropped in a few fixed places only:** a "the" or a "we" that stands twice, "she going" becomes "she is going".
- **No suggestion for style alone.** A capital at the start and a full stop at the end are offered together with a repair, not by themselves: "ok sounds good, talk tomorrow" is left as you wrote it. Where a comma goes is left to you.

What it costs and what it does not do:

- On the 341 texts the rules were written with, suggestions that harmed the text went from 110 to none, and texts repaired fully or in part from 110 to 127. On 1,500 other sentences, most of them with typos, something other than the right answer was offered for 495 before and for 34 now; the last corrections were made with these sentences in view, so expect a little more in real use. Most of the 34 are a misspelt word read as another word ("chane" as "change" where "chance" was meant).
- WriteRight offers fewer suggestions. On those 1,500 sentences, fully right repairs went from 427 to 382. Many of the others are capitals and full stops with nothing else to mend, or repairs that are now offered in part.
- The check stops bad changes; it does not find mistakes the model missed. A better trained model is in the works.
- Inside a group of words that are mixed up, the check often sees which one the sentence needs, and not always. A wrong swap of that kind can still be suggested.
- The check takes about a millisecond for a sentence, and up to about 60 milliseconds for the longest selection.

## 1.3.1

**The instant typo fixer reads the sentence before it chooses between similar words.**

- A mistyped word is often one letter away from several real words: "peece" can be "piece" or "peace". The fixer took the spell checker's first choice, and that choice does not look at the sentence, so "gave me the biggest peece" became "gave me the biggest peace". Now, when more than one word is that close, the model on your Mac is asked which of them fits the sentence so far. Your word is changed when the model is sure ("gave me the biggest piece"), or when it clearly leans to one word and the spell checker's own first guess for this sentence is the same word. Otherwise the word stays as you typed it.
- A word that stays as typed is not put right by the sentence check that follows a typing pause either. On our test sentences that check proposed the right word for about three in ten of these words and a different word for about six in ten. (Its proposals are shown for you to accept; they change nothing on their own.) The model was trained to proofread sentences, not to guess a badly mistyped word from its sentence; that would take a training run of its own, which this version does not contain.
- **Without the local model** (while it loads, with Apple Intelligence as the engine, with Gemma 3 1B, in the Lite build before a model is there, or with grammar suggestions switched off) such a word is changed only where the spell checker's two own answers agree: its first choice, and the first close word of its list, which does follow the sentence. Where they differ, the word is left alone. "gave me the biggest peece" then stays as typed; it never becomes "peace".
- **A name typed without its capital is never turned into another word.** "ann" is one letter away from "and", "kim" from "him". Where the spell checker offers the name before anything else ("france", "monday") it gets its capital as before; otherwise it gets its capital only when the model is sure of the name, and else stays as typed. This holds for names the macOS spell checker knows. A name it does not know is, as before, treated like any mistyped word.
- macOS knows swear words and some other words but never suggests them, so a typo of one was turned into its harmless neighbour. These words now count as possible answers. With the model the sentence decides; without it, a word that close to one of them is left as typed.
- **Typing does not wait.** The usual answer takes about 10 ms. The wait for the model is given up after 80 ms (it takes up to 5 ms more to notice); the word then stays as typed, because a correction made that late would land behind the keys you pressed in the meantime. After a late or failed answer the model is not asked again for 10 seconds, and it is not asked while it proofreads a sentence.
- **What is sent, and where:** the current sentence up to the word (its last 24 words at most), to the model server WriteRight runs on your Mac for proofreading, and only where the instant fixer may correct the word anyway. Nothing is stored or logged. With grammar suggestions switched off (**Suggest Grammar Corrections** in the menu), typing sends nothing to the model. See *Privacy & safety* in the README.
- On our 430 test sentences of this kind (sentences we wrote; each typo appears in sentences that ask for different words): before, 166 came out right and 262 were changed into the wrong word. Now, with the model, 278 right, 1 wrong and 151 left as typed; without it, 152 right, 8 wrong and 270 left as typed.
- Ordinary typos with one sensible answer often have a rare word just as close ("comming": coming, combing), so in a sentence of four words or more they go through the same choice. Of the 148 in the test set, 33 of them in such sentences, 147 are corrected with the model and all 148 without it. That is not the whole picture: on 141 other ordinary typos in longer sentences, 118 were corrected, 22 left as typed and 1 changed into the wrong word (before this version: 113, 17 and 11).

What stays as it was: a word with one close spelling, the built-in list of common slips ("teh"), and words typed with a capital letter. One thing to know: slips on the built-in list are still corrected without a look at the sentence.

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
