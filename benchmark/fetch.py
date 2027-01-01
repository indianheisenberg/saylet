"""Downloads the recordings named in the lists into audio/ as 16-bit WAV: clips from the test part of Google's FLEURS
(CC BY 4.0). About 400 MB are read for each language, and only the clips are kept."""
import array, io, os, struct, sys, tarfile, urllib.request, wave
os.chdir(os.path.dirname(os.path.abspath(__file__)))
os.makedirs("audio", exist_ok=True)
for lang in sys.argv[1:] or ["en_us", "hi_in"]:
    want = {l.split("\t")[0] for l in open(f"{lang}.tsv", encoding="utf-8")}
    want = {w for w in want if not os.path.exists(f"audio/{w}")}
    if not want:
        continue
    with urllib.request.urlopen(f"https://storage.googleapis.com/xtreme_translations/FLEURS102/{lang}.tar.gz") as r, \
            tarfile.open(fileobj=r, mode="r|gz") as tar:
        for m in tar:
            name = f"{lang}_{os.path.basename(m.name)}"
            if name not in want or "/test/" not in m.name:
                continue
            b = tar.extractfile(m).read()
            at = b.index(b"fmt ") + 8
            kind, channels, rate, _, _, bits = struct.unpack("<HHIIHH", b[at:at + 16])
            assert (channels, rate) == (1, 16000), name
            d = b[b.index(b"data", at) + 8:]
            if bits == 32:  # floating point
                d = d[:len(d) // 4 * 4]
                f = array.array("f", d)
                d = array.array("h", (max(-32768, min(32767, round(x * 32768))) for x in f)).tobytes()
            with wave.open(f"audio/{name}", "wb") as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(d)
            want.discard(name)
            if not want:
                break
    print(lang, "missing:", len(want))
