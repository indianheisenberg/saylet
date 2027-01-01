# How Saylet compares

Measured on 1 January 2027. Prices and facts are from each product's own pages on that day. Other companies' names are
theirs; none of them took part in this.

## The wait after you stop speaking

On an Apple M4, from the last sound to the finished text, for short dictations:

| | Median wait | Where speech is recognized | Measured by |
| --- | --- | --- | --- |
| Parakeet V3, a model offered in Superwhisper, VoiceInk and Handy | 0.07 s | on the device | [Superwhisper](https://superwhisper.com/benchmarks/parakeet-v3) |
| **Saylet, English** | **0.10 s** | on the device | us, with this folder |
| **Saylet, Hindi** | **0.19 s** | on the device | us, with this folder |
| Aqua Voice | about 0.3 s | cloud | [Aqua Voice](https://aquavoice.com/faq) |
| Whisper Large V3 Turbo, a model offered in Superwhisper and Handy | 1.23 s | on the device | [Superwhisper](https://superwhisper.com/benchmarks/whisper-large-v3-turbo) |
| Wispr Flow | 1.28 s | [cloud](https://wisprflow.ai/data-usage) | [Superwhisper](https://superwhisper.com/benchmarks/wispr-flow-raw), a competitor |

Read it with care: these are different tests on different recordings, not one race. Wispr Flow gives no measured time of
its own, only a [target of under 0.7 s](https://wisprflow.ai/canto-1-results); Superwhisper ran it with its cleanup
turned off, and a cloud app's wait also depends on the connection. Aqua Voice's figure runs from releasing the key to
the text being in place. Saylet's is its engine alone, without typing the text into an app, on a MacBook Air (M4,
16 GB, macOS 26.4.1) in Low Power Mode. Saylet recognizes while you speak, so little is left to do at the end.

## The same recordings, the same computer

The models that offline dictation apps offer, against Saylet's engine, on 200 English and 50 Hindi recordings that none
of us made. A 4-core cloud computer (Intel Xeon, 2.3 GHz), no graphics chip, the whole recording handed over at once.
The mean recording is 9.8 s long in English.

| | English errors | English wait | Hindi errors | Hindi wait |
| --- | --- | --- | --- | --- |
| **Saylet** | 9.1% (7.6 to 10.8) | **0.18 s** | **11.3%** (7.9 to 15.5) | **0.26 s** |
| Parakeet V3 | 6.7% (5.4 to 8.1) | 0.44 s | no Hindi | |
| Whisper Tiny, English only | 11.8% (10.0 to 13.8) | 0.46 s | no Hindi | |
| Whisper Base, English only | 8.6% (7.1 to 10.3) | 0.73 s | no Hindi | |
| Whisper Small | 8.0% (6.6 to 9.7) | 2.43 s | 59.7% (53.4 to 67.3) | 10.2 s |
| Whisper Large V3 Turbo | **6.5%** (5.2 to 7.8) | 1.90 s | 31.9% (28.9 to 35.0) | 6.5 s |

- Word error rate: of 100 words, how many were wrong, missing or added. Lower is better. In brackets, the range that
  another set of recordings like these would likely give (95%): where ranges overlap, call it a tie.
- This is the model alone. The apps add their own cleanup, and on a Mac they can run these models on the graphics chip or
  Neural Engine, where they are much faster than here: see the table above.
- The models are sherpa-onnx's 8-bit versions. In a trial on 8 recordings with versions of the Whisper files rewritten
  to use less processor time, Tiny took 0.28 s and Small 1.1 s: still slower than Saylet, by less.
- In Hindi, another accepted spelling of a word counts as an error, for every model.
- Wispr Flow, Aqua Voice and Apple Dictation are missing because they can't be run this way.
- The recordings are people reading sentences aloud in quiet rooms. Whispering, noise, and mixed Hindi and English are
  not tested here.

**Where Saylet is behind:** Parakeet V3 and Whisper Large V3 Turbo made fewer mistakes in English. In Voice
Arena's test of whole Mac apps, which Saylet has not been part of, Wispr Flow and Aqua Voice are at the top, as
[Aqua Voice](https://aquavoice.com/vs/wispr-flow) and [Wispr](https://wisprflow.ai/research/voice-arena) report. We have no evidence that Saylet is as accurate as they are.

## What you get

| | Saylet | Wispr Flow | Aqua Voice | Superwhisper | VoiceInk | Handy | Apple Dictation |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Speech stays on your device | always | [no](https://wisprflow.ai/data-usage) | [no](https://aquavoice.com/vs/resonant) | [with local models](https://superwhisper.com/docs/billing/plans) | [with local models](https://tryvoiceink.com/) | [always](https://github.com/cjpais/Handy) | [depends; see Keyboard settings](https://support.apple.com/guide/mac-help/mh40584) |
| Works offline | yes | [no](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) | [no](https://aquavoice.com/vs/resonant) | with local models | with local models | yes | depends |
| Account | none | [needed](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) | [needed](https://aquavoice.com/guide) | [none](https://superwhisper.com/llms-full.txt) | not stated | not stated | not stated |
| Price | free | [$15 a month](https://wisprflow.ai/pricing) | [$12 a month](https://aquavoice.com/pricing) | [$8.49 a month, or $249.99 once](https://superwhisper.com/docs/billing/plans) | [from $25 once](https://tryvoiceink.com/) | free | comes with the Mac |
| Free use | no limit | [2,000 words a week on a computer, blocked at 5,000](https://docs.wisprflow.ai/articles/4760791189-free-tier-weekly-word-cap-and-bonus-words-remove-desktop-trial-experiment) | [2,000 words in all](https://aquavoice.com/pricing) | unlimited with local Whisper models | trial | no limit | no limit |
| Open source | yes, Apache 2.0 | no | no | no | [yes, GPL 3.0](https://github.com/Beingpax/VoiceInk) | [yes, MIT](https://github.com/cjpais/Handy) | no |
| Size on a Mac | 92 MB, English and Hindi included | 623 MB | not measured | not measured | not measured | app, plus [478 MB for its recommended model](https://handy.computer/docs/models) | part of macOS |
| Languages | 23 | 100+ | not compared | 100+ | not compared | 25 with its recommended model | not compared |

Monthly prices are without the discount for paying yearly. Sizes of Saylet and Wispr Flow are the installed apps on one
Mac.

## Repeat it

    benchmark/run.sh          # Saylet: speed on your computer, results in benchmark/out/
    python3 benchmark/score.py benchmark/en_us.tsv benchmark/out/en_us_saylet.tsv     # word error rate

`score.py` needs `pip install jiwer whisper-normalizer`. For the other models, `pip install sherpa-onnx numpy`, unpack
them from sherpa-onnx's [releases](https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models), and run `others.py`
inside `benchmark/audio`. `results/` has what every model wrote for every recording.

The recordings are from the test part of [FLEURS](https://arxiv.org/abs/2205.12446) by Google (CC BY 4.0), picked at
random once (`en_us.tsv`, `hi_in.tsv`); `fetch.py` downloads them. English is scored with Whisper's text normalizer,
Hindi after removing punctuation.
