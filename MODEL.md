# The models

WriteRight comes with one language model, `writeright-qwen3-0.6b-v2.gguf` (265 MB), and offers a second one for download, `writeright-qwen3-1.7b-gec-Q4_K_M.gguf` (1,056 MB), which finds more mistakes and takes longer. The second one also needs more than twice the memory: about 1,340 MB and not 510 MB, the file included. One of them is in use at a time. It does two things, both on your Mac: it writes the corrected form of a sentence, and it tells the instant typo fixer which of several words fits the sentence so far and whether an unusual word was meant as it was typed.

## What it is

[Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) and [Qwen3-1.7B](https://huggingface.co/Qwen/Qwen3-1.7B), open models with 0.6 and 1.7 billion parameters by Alibaba Cloud, trained further for WriteRight and made smaller (GGUF; the 0.6B as Q4_0, the 1.7B as Q4_K_M). They are not the originals. Licence: Apache License 2.0, in [`licenses/QWEN3_LICENSE.txt`](licenses/QWEN3_LICENSE.txt).

Both are asked in one way only: the text to be corrected is the whole message, without instructions. Of a longer text every paragraph, and every line of a list, is a message of its own; code between fences (three backticks) is not sent. The answer is the corrected text, and with it how likely each piece of it was. WriteRight uses that to decide about every change (see **What a suggestion may change** in the [README](README.md#what-a-suggestion-may-change)). They were trained for nothing else and are of no use as chat models.

The 0.6B has a shorter table of words than the original: the 48,000 entries that English text needs, of 151,936. The others are for other languages, and were a large part of the file and of the memory. English is read and written as before. Of other languages it knows even less than before, and a sentence in another script (Hebrew, Russian, Japanese...) is not sent to either model.

## What it was trained on

| | Rows, 1.7B | Rows, 0.6B | Licence of the source |
|---|---|---|---|
| Lines people typed to public chat assistants, released for reuse (WildChat-4.8M, OpenAssistant oasst2), corrected by two large open models | 125,164 lines, each twice | 87,634, then 125,164 lines, each twice | ODC-BY; Apache 2.0 |
| Right sentences with slips put in for this app, made the way people make them in those lines: everyday sentences from Tatoeba, the corrected chat lines, sentences from C4_200M | 245,875 | 372,910, then 245,875 | CC BY 2.0 FR (Tatoeba); as in the other rows |
| Texts of people learning English, corrected by teachers (W&I+LOCNESS and FCE, as given out for the BEA-2019 shared task) | 16,733 | 34,689, then 16,733 | **non-commercial use only** |
| Sentences from the web with mistakes put in (C4_200M) | 16,848 | 130,223, then 16,848 | CC BY 4.0 (the mistakes), ODC-BY (the text) |
| Sentences written for WriteRight | 27,936 | 59,983, then 27,936 | this repository's |
| Two to five of these together, as one text | 29,831 | 38,448, then 29,831 | as in the other rows |

The 0.6B was trained in two rounds, the second on the rows of the 1.7B, and its table of words was cut afterwards.

**The BEA-2019 texts are for non-commercial use.** WriteRight is free, and they are used on that ground. Whoever wants to use these models or a version of them commercially has to take that into account.

From the chat lines everything that holds an address, a telephone number or a mail address was left out, with conversations marked as toxic or redacted. Nothing typed in WriteRight is in the training: the app sends nothing to anybody.

## How good it is

On 1,644 lines with mistakes that people really typed, kept aside from the training, the app's check puts every mistake right in 916 with the 0.6B and in 1,044 with the 1.7B. Of 1,787 right lines it changes 29 and 22 (the table is in the [README](README.md#features)). 1,031 of these lines had no part in any decision; on them alone it is 496 of 905 with the 0.6B and 565 with the 1.7B.

What they do not do: they correct English only, they leave commas and style to you, and they miss mistakes. A small model can be sure and wrong; the check in the app stops much of that and not all.

## The earlier models

Version 1.3.7 came with the 1.7B inside, and offered an earlier 0.6B for download (`writeright-qwen3-0.6b-gec-Q4_K_M.gguf`, 378 MB, with the whole table of words; 915 and 25 on the lines above). The 0.6B that comes inside now takes its place, also where the earlier one was downloaded.

Up to version 1.3.6 the app came with a version of Google's Gemma 3 270M and offered a version of Gemma 3 1B for download. The 270M is replaced by the new model with the update. A copy that downloaded the 1B keeps it until you choose another. They are under the Gemma Terms of Use; see [NOTICE](NOTICE).
