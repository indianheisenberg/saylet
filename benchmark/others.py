"""Recognizes the same WAV files with the models that other offline dictation apps offer.
usage: others.py <folder of sherpa-onnx models> <whisper-tiny.en|whisper-base.en|whisper-small|whisper-turbo|parakeet> <language> <list.tsv>
Prints the same columns as saylet-benchmark. The models are the 8-bit versions published by sherpa-onnx."""
import glob, resource, sys, time, wave
import numpy as np, sherpa_onnx

root, name, lang, tsv = sys.argv[1:]
if name == "parakeet":
    d = f"{root}/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/"
    r = sherpa_onnx.OfflineRecognizer.from_transducer(
        d + "encoder.int8.onnx", d + "decoder.int8.onnx", d + "joiner.int8.onnx", d + "tokens.txt",
        num_threads=4, model_type="nemo_transducer")
else:
    d = f"{root}/sherpa-onnx-{name}/"
    f = lambda p: glob.glob(d + p)[0]
    r = sherpa_onnx.OfflineRecognizer.from_whisper(
        f("*-encoder.int8.onnx"), f("*-decoder.int8.onnx"), f("*-tokens.txt"), language=lang, num_threads=4)

def hear(pcm):
    s = r.create_stream()
    if name != "parakeet":
        s.set_option("max_tokens_per_second", "100")  # Whisper's own limit of 224 tokens remains; Hindi needs many
    s.accept_waveform(16000, pcm); r.decode_stream(s); return s.result.text

hear(np.zeros(16000, np.float32))  # warm up
for line in open(tsv):
    path = line.split("\t")[0]
    with wave.open(path) as w:
        pcm = np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float32) / 32768
    t = time.perf_counter(); text = hear(pcm); ms = (time.perf_counter() - t) * 1000
    print(path, f"{len(pcm)/16000:.2f}", round(ms), lang, text.strip().replace("\n", " "), sep="\t", flush=True)
print("peak MB", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024, file=sys.stderr)
