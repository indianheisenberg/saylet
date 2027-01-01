const $ = id => document.getElementById(id);

// Downloads: the newest GitHub release that has a file for each platform.
const REPO = 'indianheisenberg/saylet';
const FILES = {
  macos: [/\.dmg$/i, /mac.*\.zip$/i],
  windows: [/\.msi$/i, /\.exe$/i, /(^|[-_.])win.*\.zip$/i],
  android: [/\.apk$/i],
};
const NAMES = { macos: 'macOS', windows: 'Windows', android: 'Android', ios: 'iPhone' };

function mine() {
  const ua = navigator.userAgent;
  if (/iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'ios';
  if (/Android/.test(ua)) return 'android';
  if (/Windows/.test(ua)) return 'windows';
  if (/Macintosh/.test(ua)) return 'macos';
}

function pick(releases, patterns) {
  const usable = releases.filter(r => !r.draft);
  for (const list of [usable.filter(r => !r.prerelease), usable.filter(r => r.prerelease)])
    for (const release of list)
      for (const pattern of patterns) {
        const files = release.assets.filter(a => pattern.test(a.name));
        // the ordinary PC build before the one for ARM
        const file = files.find(a => !/arm64|aarch64/i.test(a.name)) || files[0];
        if (file) return { file, release };
      }
}

function link(text, href, className) {
  const a = document.createElement('a');
  a.textContent = text;
  a.href = href;
  if (className) a.className = className;
  return a;
}

function offer(os, text, href, detail) {
  const small = document.createElement('small');
  small.textContent = detail;
  $(os).querySelector('.get').replaceChildren(link(text, href, 'amber'), small);
  if (os === mine()) for (const a of document.querySelectorAll('.main')) a.href = href;
}

async function downloads() {
  const os = mine();
  if (os) {
    $(os).classList.add('mine');
    $(os).parentNode.prepend($(os));
    for (const a of document.querySelectorAll('.main')) a.textContent = `Download for ${NAMES[os]}`;
    const others = Object.keys(NAMES).filter(n => n !== os).map(n => NAMES[n]);
    $('also').replaceChildren('Also for ', link(`${others[0]}, ${others[1]} and ${others[2]}`, '#download'), '.');
  }
  const store = $('ios').dataset.store;
  if (store) offer('ios', 'Get the app', store, /testflight/.test(store) ? 'Test version, through TestFlight' : 'On the App Store');

  let releases;
  try {
    const answer = await fetch(`https://api.github.com/repos/${REPO}/releases?per_page=50`);
    if (!answer.ok) throw new Error(answer.status);
    releases = await answer.json();
  } catch {
    for (const os in FILES) $(os).querySelector('.get').replaceChildren(link('See versions on GitHub', `https://github.com/${REPO}/releases`));
    if (!store) $('ios').querySelector('.get').textContent = 'Not on the App Store yet';
    return;
  }

  let any = !!store;
  for (const os in FILES) {
    const found = pick(releases, FILES[os]);
    if (!found) {
      $(os).querySelector('.get').textContent = 'Not ready yet';
      continue;
    }
    any = true;
    const { file, release } = found;
    const size = `${Math.max(1, Math.round(file.size / 1e6))} MB`;
    offer(os, 'Download', file.browser_download_url, `${release.prerelease ? 'Test version' : 'Version'} ${release.tag_name.replace(/^\D+/, '')}, ${size}`);
  }
  if (!store) $('ios').querySelector('.get').textContent = 'Not ready yet';
  if (!any) $('state').replaceChildren(
    'The first versions are being built now, so there’s nothing to download yet. ',
    link('Follow the project on GitHub', `https://github.com/${REPO}`), ' to hear when they’re out.');
}
downloads();

// The demo in the hero: Saylet's own engine, in this browser (see engine.js).
const NOTES = { notes: ['Saturday', 'Things to sort out before the trip. '], mail: ['To: Priya', 'Hi Priya,\n'], chat: ['Weekend plans', ''] };
const MEGABYTES = { en: 36, hi: 34 };
const talk = $('fn'), page = $('page');
let app = 'notes', lang = 'en', state = 'off'; // off, loading, ready, listening, working
let worker, mic, starting, since = 0, idle, limit;
const loaded = new Set();

const say = text => { $('heard').textContent = text; };

function become(next, text) {
  state = next;
  talk.textContent = next === 'off' ? 'Try it with your voice' : next === 'loading' ? 'Getting ready' : next === 'listening' ? 'Listening' : next === 'working' ? 'Writing' : 'Hold to talk';
  talk.classList.toggle('down', next === 'listening');
  talk.setAttribute('aria-disabled', next === 'loading' || next === 'working');
  if (next !== 'listening') for (const bar of $('pill').children) bar.style.transform = '';
  say(text);
}

const invite = () => become('off', `The first time, this downloads the speech model (${MEGABYTES[lang]} MB).`);
const HOW = 'Hold the button while you speak, or tap it to start and stop.';

async function openMic() {
  clearTimeout(idle);
  if (mic) return mic;
  const stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
  const context = new AudioContext();
  await context.audioWorklet.addModule('mic.js');
  const node = new AudioWorkletNode(context, 'mic', { numberOfOutputs: 0, channelCount: 1, channelCountMode: 'explicit' });
  context.createMediaStreamSource(stream).connect(node);
  await context.resume();
  node.port.onmessage = ({ data: sound }) => {
    if (state !== 'listening' || starting) return;
    worker.postMessage({ sound });
    const level = Math.min(1, Math.sqrt(sound.reduce((a, x) => a + x * x, 0) / sound.length) * 9);
    [...$('pill').children].forEach((bar, i) => { bar.style.transform = `scaleY(${0.2 + 0.8 * level * (0.45 + 0.55 * Math.random()) * (1 - Math.abs(i - 3) / 6)})`; });
  };
  return mic = { stream, context };
}

function closeMic() {
  clearTimeout(idle);
  mic?.stream.getTracks().forEach(t => t.stop());
  mic?.context.close();
  mic = null;
}

function micTrouble(e) {
  closeMic();
  const why = e?.name === 'NotAllowedError' ? 'The microphone is blocked. Allow it for this site in your browser, then try again.'
    : e?.name === 'NotFoundError' ? 'No microphone was found.' : 'The microphone couldn’t be opened here.';
  become(loaded.has(lang) ? 'ready' : 'off', why);
}

function fromWorker({ data: m }) {
  if (m.bytes && state === 'loading' && m.lang === lang) {
    say(`Downloading the speech model: ${Math.min(99, Math.round(m.bytes / MEGABYTES[lang] / 1e4))}%`);
  } else if (m.ready) {
    loaded.add(m.ready);
    if (state === 'loading' && m.ready === lang) become('ready', HOW);
  } else if (m.error) {
    console.error(m.error);
    if (!m.lang || m.lang === lang) become(loaded.has(lang) ? 'ready' : 'off', m.lang ? 'The speech model couldn’t be loaded. Please try again.' : 'Something went wrong. Please try again.');
  } else if ('text' in m) {
    idle = setTimeout(closeMic, 60000);
    become('ready', m.text ? 'That was written on your device. Your voice wasn’t uploaded.' : 'Didn’t catch that. Try again, a little closer to the microphone.');
    if (m.text) insert(m.text);
  }
}

// At the cursor, as the app does it.
function insert(text) {
  const [from, to] = [page.selectionStart, page.selectionEnd];
  const space = from && !/\s/.test(page.value[from - 1]) ? ' ' : '';
  page.setRangeText(space + text, from, to, 'end');
  page.scrollTop = page.scrollHeight;
  $('said').textContent = text;
  remember(text);
}

function remember(text) {
  const row = document.createElement('li'), time = document.createElement('span'), p = document.createElement('p');
  time.textContent = new Date().toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }).replace(/\s/, '').toLowerCase();
  p.textContent = text;
  row.append(time, p);
  $('history').prepend(row);
  while ($('history').children.length > 3) $('history').lastChild.remove();
}

async function prepare() {
  if (!navigator.mediaDevices?.getUserMedia || !self.AudioWorkletNode || !self.DecompressionStream) return become('off', 'This browser can’t run the demo. A current Chrome, Edge, Firefox or Safari can.');
  become('loading', 'Allow the microphone to start.');
  try {
    await openMic();
  } catch (e) {
    return micTrouble(e);
  }
  if (!worker) {
    worker = new Worker('engine.js');
    worker.onmessage = fromWorker;
    worker.onerror = () => { worker = null; become('off', 'The demo couldn’t be loaded. Please try again.'); };
  }
  say('Downloading the speech model');
  worker.postMessage({ load: lang });
}

async function start() {
  become('listening', 'Opening the microphone');
  since = performance.now();
  starting = true;
  try {
    await openMic();
  } catch (e) {
    starting = false;
    return micTrouble(e);
  }
  starting = false;
  if (state !== 'listening') return;
  worker.postMessage({ begin: lang, rate: mic.context.sampleRate });
  say(pressed ? 'Let go when you’re done.' : 'Press the button again when you’re done.');
  limit = setTimeout(stop, 60000);
}

function stop() {
  if (state !== 'listening') return;
  clearTimeout(limit);
  if (starting) return become('ready', HOW);
  // the end of the last word is still on its way
  setTimeout(() => {
    if (state !== 'listening') return;
    become('working', '');
    worker.postMessage({ finish: true });
  }, 150);
}

let pressed = false;
function press() {
  if (state === 'listening') return stop();
  if (state === 'ready') {
    pressed = true;
    start();
  }
}
function release() {
  // a tap keeps it listening until the next one
  const held = pressed && performance.now() - since > 350;
  if (held) stop();
  else if (pressed && state === 'listening' && !starting) say('Press the button again when you’re done.');
  pressed = false;
}

for (const name in NOTES) $(`tab-${name}`).addEventListener('click', () => {
  NOTES[app][1] = page.value;
  app = name;
  for (const n in NOTES) $(`tab-${n}`).setAttribute('aria-pressed', n === name);
  $('about').textContent = NOTES[name][0];
  page.value = NOTES[name][1];
  page.setSelectionRange(page.value.length, page.value.length);
});
page.value = NOTES.notes[1];
page.setSelectionRange(page.value.length, page.value.length);

$('lang').addEventListener('change', e => {
  if (state === 'listening' || state === 'working') return void (e.target.value = lang);
  lang = e.target.value;
  if (loaded.has(lang)) become('ready', HOW);
  else if (loaded.size || state === 'loading') prepare();
  else invite();
});

talk.addEventListener('click', e => {
  if (state === 'off') prepare();
  else if (e.detail === 0 && !e.pointerType) press(); // screen readers send a click with no press before it
});
talk.addEventListener('pointerdown', e => { if (e.button === 0) press(); });
talk.addEventListener('contextmenu', e => e.preventDefault());
talk.addEventListener('keydown', e => {
  if (e.key !== ' ' && e.key !== 'Enter' || state === 'off') return;
  e.preventDefault();
  if (!e.repeat) press();
});
talk.addEventListener('keyup', e => { if (state !== 'off') e.preventDefault(); release(); });
addEventListener('pointerup', release);
addEventListener('pointercancel', release);
addEventListener('blur', release);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) return;
  stop();
  if (state === 'ready') closeMic();
});
invite();
