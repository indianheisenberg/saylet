// The demo's worker: Saylet's own speech engine (website/demo), compiled for browsers. The sound it is given stays
// here. The network is used only to fetch the engine and the models.
const PACKS = { en: 'en-ru-uk.tzf.gz', hi: 'hi-mr-ur.tzf.gz' };
const SHARED = ['silero_vad.onnx.gz', 'tinypar.tpar.gz'];
const CACHE = 'saylet-demo-1'; // change it when the models change
let wasm;
const models = {};

// Kept by the browser, so that a second visit doesn't download it again.
async function get(file, progress) {
  const url = new URL(`demo/${file}`, location.href).href;
  const cache = await self.caches?.open(CACHE).catch(() => null);
  const kept = await cache?.match(url);
  const answer = kept ?? await fetch(url);
  if (!answer.ok) throw new Error(`${file}: ${answer.status}`);
  const parts = [];
  for (let r = answer.body.getReader(), x; !(x = await r.read()).done;) {
    parts.push(x.value);
    progress(x.value.length);
  }
  const blob = new Blob(parts);
  if (!kept) await cache?.put(url, new Response(blob)).catch(() => {});
  return blob;
}

const unpack = async blob => new Uint8Array(await new Response(blob.stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer());

function put(bytes) {
  const at = wasm.room(bytes.byteLength);
  new Uint8Array(wasm.memory.buffer, at, bytes.byteLength).set(new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength));
  return at;
}

const answer = () => new TextDecoder().decode(new Uint8Array(wasm.memory.buffer, wasm.answer(), wasm.answer_len()));

async function load(lang) {
  if (models[lang]) return;
  let done = 0;
  const progress = n => postMessage({ lang, bytes: done += n });
  if (!wasm) {
    const code = await (await fetch('demo/engine.wasm')).arrayBuffer();
    wasm = (await WebAssembly.instantiate(code, {})).instance.exports;
  }
  const files = await Promise.all([PACKS[lang], ...SHARED].map(async f => unpack(await get(f, progress))));
  models[lang] = wasm.load_models(...files.flatMap(f => [put(f), f.length]));
  if (!models[lang]) throw new Error(answer());
}

// From the microphone's rate to the 16 kHz of the models: a windowed sinc.
let step, held, at;
function resample(input) {
  const reach = 16 * Math.max(1, step), cut = Math.min(1, 1 / step) * 0.95;
  const all = new Float32Array(held.length + input.length);
  all.set(held);
  all.set(input, held.length);
  const out = [];
  for (; at + reach < all.length; at += step) {
    let sum = 0;
    for (let i = Math.max(0, Math.ceil(at - reach)); i <= at + reach; i++) {
      const d = i - at, x = Math.PI * d * cut;
      sum += all[i] * (x ? Math.sin(x) / x : 1) * (0.5 + 0.5 * Math.cos(Math.PI * d / reach));
    }
    out.push(sum * cut);
  }
  const gone = Math.max(0, Math.floor(at - reach));
  held = all.slice(gone);
  at -= gone;
  return new Float32Array(out);
}

function push(sound) {
  const pcm = resample(sound);
  if (pcm.length) wasm.push(put(pcm), pcm.length);
}

let going = false;

async function handle(m) {
  try {
    if (m.load) {
      await load(m.load);
    } else if (m.begin) {
      going = false;
      if (!models[m.begin]) throw new Error('not loaded');
      [step, held, at] = [m.rate / 16000, new Float32Array(0), 0];
      if (!wasm.begin(models[m.begin], m.begin === 'hi')) throw new Error(answer());
      going = true;
    } else if (!going) {
      // the rest of a dictation that failed
    } else if (m.sound) {
      push(m.sound);
    } else if (m.finish) {
      going = false;
      push(new Float32Array(Math.ceil(step * 32)));
      wasm.finish();
      postMessage({ text: answer() });
    }
  } catch (e) {
    postMessage({ error: String(e?.message ?? e), lang: m.load ?? m.begin });
  }
}

// One after the other: sound that comes while the model loads waits for it.
let turn = Promise.resolve();
onmessage = ({ data }) => { turn = turn.then(() => handle(data)); };
