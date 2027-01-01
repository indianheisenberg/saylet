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

// The demo in the hero.
const SCENES = {
  notes: { about: 'Saturday', before: 'Things to sort out before the trip.', says: 'Um, book the train, water the plants, and uh, ask Maya about the keys.', types: 'Book the train, water the plants, and ask Maya about the keys.' },
  mail: { about: 'To: Priya', before: 'Hi Priya,', says: 'Thanks for the draft. It reads well, um, and I only have two small changes.', types: 'Thanks for the draft. It reads well, and I only have two small changes.' },
  chat: { about: 'Weekend plans', before: 'Are we still on for lunch?', says: 'Yes! Uh, can we make it one instead of twelve?', types: 'Yes! Can we make it one instead of twelve?' },
};
const order = Object.keys(SCENES);
let scene = 'notes', state = 'idle', timers = [], since = 0;
const later = (f, ms) => timers.push(setTimeout(f, ms));

function show(name) {
  timers.forEach(clearTimeout);
  timers = [];
  scene = name;
  state = 'idle';
  for (const n of order) $(`tab-${n}`).setAttribute('aria-pressed', n === name);
  $('about').textContent = SCENES[name].about;
  $('before').textContent = SCENES[name].before;
  $('typed').textContent = '';
  $('heard').textContent = 'Hold the button to try it.';
  $('pill').classList.remove('on');
  $('fn').classList.remove('down');
}

function remember(text) {
  const row = document.createElement('li'), time = document.createElement('span'), p = document.createElement('p');
  time.textContent = new Date().toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }).replace(/\s/, '').toLowerCase();
  p.textContent = text;
  row.append(time, p);
  $('history').prepend(row);
  while ($('history').children.length > 3) $('history').lastChild.remove();
}

function press() {
  if (state === 'listening' || state === 'finishing') return;
  if (state === 'done') show(order[(order.indexOf(scene) + 1) % order.length]);
  state = 'listening';
  since = performance.now();
  $('fn').classList.add('down');
  $('pill').classList.add('on');
  $('heard').textContent = '';
  const words = SCENES[scene].says.split(' ');
  words.forEach((_, i) => later(() => { $('heard').textContent = `“${words.slice(0, i + 1).join(' ')}”`; }, 120 + i * 130));
}

function release() {
  if (state !== 'listening') return;
  state = 'finishing';
  // a short press still plays the whole sentence
  const whole = 300 + SCENES[scene].says.split(' ').length * 130;
  later(() => {
    $('fn').classList.remove('down');
    $('pill').classList.remove('on');
    later(() => {
      $('typed').textContent = SCENES[scene].types;
      remember(SCENES[scene].types);
      $('heard').textContent = 'Hold it again for another app.';
      state = 'done';
    }, 350);
  }, Math.max(0, whole - (performance.now() - since)));
}

show('notes');
for (const n of order) $(`tab-${n}`).addEventListener('click', () => show(n));
const fn = $('fn');
fn.addEventListener('pointerdown', e => { if (e.button === 0) press(); });
addEventListener('pointerup', release);
addEventListener('pointercancel', release);
addEventListener('blur', release);
fn.addEventListener('contextmenu', e => e.preventDefault());
fn.addEventListener('keydown', e => { if (!e.repeat && (e.key === ' ' || e.key === 'Enter')) { e.preventDefault(); press(); } });
fn.addEventListener('keyup', release);
fn.addEventListener('blur', release);
// screen readers send a click with no press before it
fn.addEventListener('click', e => { if (e.detail === 0) { press(); release(); } });
