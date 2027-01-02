# The model

WriteRight has one language model, `writeright-qwen3-0.6b-v2.gguf` (265 MB). The full version has it inside, and the Lite version downloads it. While you write it takes about 510 MB of memory, the file included. It does two things, both on your Mac: it writes the corrected form of a sentence, and it tells the instant typo fixer which of several words fits the sentence so far and whether an unusual word was meant as it was typed.

## What it is

[Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B), an open model with 0.6 billion parameters by Alibaba Cloud, trained further for WriteRight and made smaller (GGUF, Q4_0). It is not the original. Licence: Apache License 2.0, in [`licenses/QWEN3_LICENSE.txt`](licenses/QWEN3_LICENSE.txt).

It is asked in one way only: the text to be corrected is the whole message, without instructions. Of a longer text every paragraph, and every line of a list, is a message of its own; code between fences (three backticks) is not sent. The answer is the corrected text, and with it how likely each piece of it was. WriteRight uses that to decide about every change (see **What a suggestion may change** in the [README](README.md#what-a-suggestion-may-change)). It was trained for nothing else and is of no use as a chat model.

It has a shorter table of words than the original: the 48,000 entries that English text needs, of 151,936. The others are for other languages, and were a large part of the file and of the memory. English is read and written as before. Of other languages it knows even less than before, and a sentence in another script (Hebrew, Russian, Japanese...) is not sent to it.

## What it was trained on

| | Rows | Licence of the source |
|---|---|---|
| Lines people typed to public chat assistants, released for reuse (WildChat-4.8M, OpenAssistant oasst2), corrected by two large open models | 87,634, then 125,164 lines, each twice | ODC-BY; Apache 2.0 |
| Right sentences with slips put in for this app, made the way people make them in those lines: everyday sentences from Tatoeba, the corrected chat lines, sentences from C4_200M | 372,910, then 245,875 | CC BY 2.0 FR (Tatoeba); as in the other rows |
| Texts of people learning English, corrected by teachers (W&I+LOCNESS and FCE, as given out for the BEA-2019 shared task) | 34,689, then 16,733 | **non-commercial use only** |
| Sentences from the web with mistakes put in (C4_200M) | 130,223, then 16,848 | CC BY 4.0 (the mistakes), ODC-BY (the text) |
| Sentences written for WriteRight | 59,983, then 27,936 | this repository's |
| Two to five of these together, as one text | 38,448, then 29,831 | as in the other rows |

It was trained in two rounds, and its table of words was cut afterwards.

**The BEA-2019 texts are for non-commercial use.** WriteRight is free, and they are used on that ground. Whoever wants to use this model or a version of it commercially has to take that into account.

From the chat lines everything that holds an address, a telephone number or a mail address was left out, with conversations marked as toxic or redacted. Nothing typed in WriteRight is in the training: the app sends nothing to anybody.

## How good it is

On 1,644 lines with mistakes that people really typed, kept aside from the training, the app's check puts every mistake right in 916. Of 1,787 right lines it changes 29. 1,031 of these lines had no part in any decision; on them alone it is 496 of 905.

What it does not do: it corrects English only, it leaves commas and style to you, and it misses mistakes. A small model can be sure and wrong; the check in the app stops much of that and not all.

## The models of earlier versions

Version 1.3.7 came with a model made from Qwen3-1.7B (`writeright-qwen3-1.7b-gec-Q4_K_M.gguf`, 1,056 MB), which 1.3.8 and 1.3.9 offered for download, and offered an earlier 0.6B (`writeright-qwen3-0.6b-gec-Q4_K_M.gguf`, 378 MB, with the whole table of words). Up to version 1.3.6 the app came with a version of Google's Gemma 3 270M and offered one of Gemma 3 1B (`writeright-gemma3-1b-gec-Q4_K_M.gguf`, 769 MB), both under the Gemma Terms of Use; see [NOTICE](NOTICE).

No version from 1.3.10 on uses any of them, and the ones that were downloaded are deleted with the update.
