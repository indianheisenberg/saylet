"""usage: score.py <list.tsv with reference texts> <result.tsv>...   prints word error rate and waiting time"""
import random, statistics, sys
import jiwer
from whisper_normalizer.basic import BasicTextNormalizer
from whisper_normalizer.english import EnglishTextNormalizer

ref = dict(l.rstrip("\n").split("\t")[:2] for l in open(sys.argv[1], encoding="utf-8"))
hindi = "hi_in" in sys.argv[1]
if hindi:
    import re, unicodedata
    # vowel signs must survive: drop punctuation only
    norm = lambda s: " ".join(re.sub(r"[^\w\u0900-\u0963\u0966-\u097F]+", " ", unicodedata.normalize("NFC", s.lower())).split())
else:
    norm = EnglishTextNormalizer()
for p in sys.argv[2:]:
    rows = [l.rstrip("\n").split("\t") for l in open(p, encoding="utf-8")]
    errs = []
    for r in rows:
        want = norm(ref[r[0]]); o = jiwer.process_words(want, norm(r[4]) or "-")
        errs.append((o.substitutions + o.deletions + o.insertions, len(want.split())))
    wer = lambda e: 100 * sum(a for a, _ in e) / sum(b for _, b in e)
    rnd = random.Random(1)
    boot = sorted(wer([rnd.choice(errs) for _ in errs]) for _ in range(1000))
    ms = sorted(float(r[2]) for r in rows)
    print(f"{p.split('/')[-1]:32} n={len(rows)} WER {wer(errs):5.1f}% (95% {boot[25]:.1f} to {boot[975]:.1f})  "
          f"median {statistics.median(ms):.0f} ms  p95 {ms[int(.95*len(ms))]:.0f} ms  mean audio {statistics.mean(float(r[1]) for r in rows):.1f} s")
