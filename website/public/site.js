const $ = id => document.getElementById(id);

// Downloads: the newest GitHub release that has a file for each platform.
const REPO = 'indianheisenberg/saylet';
const FILES = {
  macos: [/\.dmg$/i, /mac.*\.zip$/i],
  windows: [/\.msi$/i, /\.exe$/i, /(^|[-_.])win.*\.zip$/i],
  android: [/\.apk$/i],
};
const NAMES = { macos: 'Mac', windows: 'Windows', android: 'Android' };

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
  const get = link(text, href, 'amber');
  $(os).querySelector('.get').replaceChildren(get, small);
  // the download starts, and the page shows what to do with it
  const buttons = os === mine() ? [get, ...document.querySelectorAll('.main')] : [get];
  for (const a of buttons) {
    a.href = href;
    a.addEventListener('click', () => {
      for (const other in FILES) $(`${other}-steps`).open = other === os;
      $(`${os}-steps`).scrollIntoView({ block: 'center' });
    });
  }
}

const SOON = 'Coming soon to iPhone. Made for Mac, Windows and Android.';

async function downloads() {
  const os = mine();
  if (os) {
    $(os).classList.add('mine');
    if (os === 'ios') $('also').textContent = SOON;
    else {
      $(os).parentNode.prepend($(os));
      for (const a of document.querySelectorAll('.main')) a.textContent = `Download for ${NAMES[os]}`;
      const others = Object.keys(NAMES).filter(n => n !== os).map(n => NAMES[n]);
      $('also').replaceChildren('Also for ', link(`${others[0]} and ${others[1]}`, '#download'), '. iPhone is coming soon.');
    }
  }

  let releases;
  try {
    const answer = await fetch(`https://api.github.com/repos/${REPO}/releases?per_page=50`);
    if (!answer.ok) throw new Error(answer.status);
    releases = await answer.json();
  } catch {
    for (const os in FILES) $(os).querySelector('.get').replaceChildren(link('See versions on GitHub', `https://github.com/${REPO}/releases`));
    return;
  }

  let any = false;
  for (const os in FILES) {
    const found = pick(releases, FILES[os]);
    if (!found) {
      $(os).querySelector('.get').textContent = 'Coming soon';
      if (os === mine()) $('also').textContent = `Coming soon to ${NAMES[os]}`;
      continue;
    }
    any = true;
    $(`${os}-steps`).hidden = false;
    if (os === mine()) $(`${os}-steps`).open = true;
    const { file, release } = found;
    const size = `${Math.max(1, Math.round(file.size / 1e6))} MB`;
    offer(os, 'Download', file.browser_download_url, `${release.prerelease ? 'Test version' : 'Version'} ${release.tag_name.replace(/^\D+/, '')}, ${size}`);
  }
  if (!any) $('state').replaceChildren(
    'The first version is almost here. ', link('Follow it on GitHub', `https://github.com/${REPO}`), ' to hear when it’s out.');
}
downloads();

// The demo in the hero: Saylet's own engine, in this browser (see engine.js).
const MEGABYTES = { en: 36, hi: 34 };
const talk = $('fn'), page = $('page');
let lang = 'en', state = 'ready'; // ready, listening, working
let worker, mic, starting, since = 0, idle, limit;
const asked = new Set(); // the languages whose model is loading or loaded

const say = text => { $('heard').textContent = text; };

function become(next, text) {
  state = next;
  talk.textContent = next === 'listening' ? 'Listening' : next === 'working' ? 'Writing' : 'Hold to talk';
  talk.classList.toggle('down', next === 'listening');
  talk.setAttribute('aria-disabled', next === 'working');
  $('lang').setAttribute('aria-disabled', next !== 'ready');
  if (next !== 'listening') for (const bar of $('pill').children) bar.style.transform = '';
  say(text);
}

const HOW = 'Or tap once to start, and again to stop.';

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
    dispatchEvent(new CustomEvent('voice', { detail: level })); // for motion/voice.js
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
  become('ready', why);
}

function fromWorker({ data: m }) {
  if (m.bytes) {
    // only someone quicker than their connection sees this
    if (state === 'working' && m.lang === lang) say(`Getting the speech engine ready: ${Math.min(99, Math.round(m.bytes / MEGABYTES[lang] / 1e4))}%`);
  } else if (m.error) {
    console.error(m.error);
    asked.delete(m.lang);
    if (state !== 'ready') become('ready', 'The speech engine couldn’t start. Please try again.');
  } else if ('text' in m) {
    idle = setTimeout(closeMic, 60000);
    become('ready', m.text ? 'Written on your device. Try another.' : 'Didn’t catch that. Try again, a little closer to the microphone.');
    if (m.text) { insert(m.text); dispatchEvent(new Event('written')); }
  }
}

// At the cursor, as the app does it.
function insert(text) {
  const [from, to] = [page.selectionStart, page.selectionEnd];
  const space = from && !/\s/.test(page.value[from - 1]) ? ' ' : '';
  page.setRangeText(space + text, from, to, 'end');
  page.scrollTop = page.scrollHeight;
  $('said').textContent = text;
}

// Fetches the engine and the model, ahead of the first words if possible. What is said meanwhile waits in the worker.
function warm() {
  if (!worker) {
    worker = new Worker('engine.js');
    worker.onmessage = fromWorker;
    worker.onerror = () => {
      worker = null;
      asked.clear();
      if (state !== 'ready') become('ready', 'The speech engine couldn’t start. Please try again.');
    };
  }
  if (!asked.has(lang)) {
    asked.add(lang);
    worker.postMessage({ load: lang });
  }
}

async function start() {
  if (!navigator.mediaDevices?.getUserMedia || !self.AudioWorkletNode || !self.DecompressionStream) return become('ready', 'This browser can’t run the demo. A current Chrome, Edge, Firefox or Safari can.');
  become('listening', 'Opening the microphone');
  warm();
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
    become('working', 'One moment');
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
  // a tap keeps it listening until the next one, and so does letting go to answer the microphone question
  const held = pressed && !starting && performance.now() - since > 350;
  if (held) stop();
  else if (pressed && state === 'listening' && !starting) say('Press the button again when you’re done.');
  pressed = false;
}

// The language menu. Focus stays on the button, and `at` is the choice the arrow keys have reached.
const menu = $('langs'), choices = [...menu.children];
let at = 0;
const reach = i => {
  at = (i + choices.length) % choices.length;
  choices.forEach((c, n) => c.classList.toggle('at', n === at));
  $('lang').setAttribute('aria-activedescendant', choices[at].id);
};
const open = yes => {
  if (yes && state !== 'ready') return;
  menu.hidden = !yes;
  $('lang').setAttribute('aria-expanded', yes);
  if (yes) reach(choices.findIndex(c => c.dataset.lang === lang));
  else $('lang').removeAttribute('aria-activedescendant');
};
const choose = choice => {
  open(false);
  if (state !== 'ready' || choice.dataset.lang === lang) return;
  lang = choice.dataset.lang;
  choices.forEach(c => c.setAttribute('aria-selected', c === choice));
  $('lang').firstElementChild.textContent = choice.firstElementChild.textContent;
  if (worker) warm();
};
$('lang').addEventListener('click', () => open(menu.hidden));
$('lang').addEventListener('keydown', e => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (menu.hidden ? step : step || ['Enter', ' ', 'Escape', 'Home', 'End'].includes(e.key)) e.preventDefault();
  else return void (e.key === 'Tab' && open(false));
  if (menu.hidden) open(true);
  else if (step) reach(at + step);
  else if (e.key === 'Home') reach(0);
  else if (e.key === 'End') reach(-1);
  else if (e.key === 'Escape') open(false);
  else choose(choices[at]);
});
choices.forEach((c, i) => {
  c.addEventListener('click', () => choose(c));
  c.addEventListener('pointermove', () => reach(i));
});
addEventListener('pointerdown', e => { if (!$('pick').contains(e.target)) open(false); });

talk.addEventListener('click', e => {
  if (e.detail === 0 && !e.pointerType) press(); // screen readers send a click with no press before it
});
talk.addEventListener('pointerdown', e => { if (e.button === 0) press(); });
talk.addEventListener('pointerenter', warm);
talk.addEventListener('contextmenu', e => e.preventDefault());
talk.addEventListener('keydown', e => {
  if (e.key !== ' ' && e.key !== 'Enter') return;
  e.preventDefault();
  if (!e.repeat) press();
});
talk.addEventListener('keyup', e => { e.preventDefault(); release(); });
addEventListener('pointerup', release);
addEventListener('pointercancel', release);
addEventListener('blur', release);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) return;
  stop();
  if (state === 'ready') closeMic();
});
become('ready', HOW);

// A spoken sentence, before and after. motion/ramble.js turns it into 3D blocks.
const tidy = $('tidy');
$('tidier').addEventListener('click', () => {
  const raw = tidy.classList.toggle('raw');
  $('tidier').textContent = raw ? 'Tidy it' : 'Ramble again';
  tidy.dispatchEvent(new CustomEvent('tidy', { detail: !raw }));
});
$('tidier').click();

// One feature at a time, next to its picture.
const features = [...$('tour').children];
const feature = (on) => features.forEach((f) => {
  f.classList.toggle('on', f === on);
  f.querySelector('button').setAttribute('aria-expanded', f === on);
});
for (const f of features) f.querySelector('button').addEventListener('click', () => {
  feature(f);
  $('tour').dispatchEvent(new CustomEvent('feature', { detail: f }));
});
feature(features[0]);

// The animations come after everything else.
addEventListener('load', () => (self.requestIdleCallback ?? setTimeout)(() => import('./motion/motion.js').catch(() => { document.documentElement.classList.add('mute'); document.querySelectorAll('.orbit, .scale').forEach(el => el.classList.add('off')); })));

// The note on how the apps were compared closes like a tooltip.
const tip = document.querySelector('.tip');
addEventListener('click', e => { if (!tip.contains(e.target)) tip.open = false; });
addEventListener('keydown', e => { if (e.key === 'Escape') tip.open = false; });
