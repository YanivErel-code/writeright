# The model

WriteRight comes with one language model, `writeright-qwen3-0.6b-gec-Q4_K_M.gguf` (TO FILL IN MB). It does two things, both on your Mac: it writes the corrected form of a sentence, and it tells the instant typo fixer which of several words fits the sentence so far and whether an unusual word was meant as it was typed.

## What it is

[Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B), an open model with 0.6 billion parameters by Alibaba Cloud, trained further for WriteRight and made smaller (GGUF, Q4_K_M). It is not the original. Licence: Apache License 2.0, in [`licenses/QWEN3_LICENSE.txt`](licenses/QWEN3_LICENSE.txt).

It is asked in one way only: the text to be corrected is the whole message, without instructions. Of a longer text every paragraph, and every line of a list, is a message of its own; code between fences (three backticks) is not sent. The answer is the corrected text, and with it how likely each piece of it was. WriteRight uses that to decide about every change (see **What a suggestion may change** in the [README](README.md#what-a-suggestion-may-change)). It was trained for nothing else and is of no use as a chat model.

## What it was trained on

| | Rows | Licence of the source |
|---|---|---|
| Lines people typed to public chat assistants, released for reuse (WildChat-4.8M, OpenAssistant oasst2), corrected by two large open models | TO FILL IN | ODC-BY; Apache 2.0 |
| Right sentences with slips put in for this app, made the way people make them in those lines: everyday sentences from Tatoeba, the corrected chat lines, sentences from C4_200M | TO FILL IN | CC BY 2.0 FR (Tatoeba); as in the other rows |
| Texts of people learning English, corrected by teachers (W&I+LOCNESS and FCE, as given out for the BEA-2019 shared task) | TO FILL IN | **non-commercial use only** |
| Sentences from the web with mistakes put in (C4_200M) | TO FILL IN | CC BY 4.0 (the mistakes), ODC-BY (the text) |
| Sentences written for WriteRight | TO FILL IN | this repository's |

**The BEA-2019 texts are for non-commercial use.** WriteRight is free, and they are used on that ground. Whoever wants to use this model or a version of it commercially has to take that into account.

From the chat lines everything that holds an address, a telephone number or a mail address was left out, with conversations marked as toxic or redacted. Nothing typed in WriteRight is in the training: the app sends nothing to anybody.

## How good it is

On texts kept aside from the training, through the whole app: TO FILL IN (the table is in the [README](README.md#features)).

What it does not do: it corrects English only, it leaves commas and style to you, and it misses mistakes. A small model can be sure and wrong; the check in the app stops much of that and not all.

## The earlier models

Up to version 1.3.6 the app came with a version of Google's Gemma 3 270M and offered a version of Gemma 3 1B for download. A copy that has one of them can keep it. They are under the Gemma Terms of Use; see [NOTICE](NOTICE).
