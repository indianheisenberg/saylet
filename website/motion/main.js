// The page's moving parts. site.js loads this once the page is up; without it, or without WebGL, the page still says it all.
import { gsap } from 'gsap';
import { ramble } from './ramble.js';
import { shield } from './shield.js';
import { bars } from './voice.js';
import { weigh } from './weigh.js';
import { calm } from './stage.js';

const $ = id => document.getElementById(id);
const near = (el, run, margin = '600px') => {
  const o = new IntersectionObserver(([e]) => { if (e.isIntersecting) { o.disconnect(); run(); } }, { rootMargin: margin });
  o.observe(el);
};
const scene = (make, el) => near(el, async () => { try { await make(el); } catch (e) { console.warn('No 3D here:', e.message); el.querySelector('.orbit, .scale')?.classList.add('off'); } });
try { bars(document.querySelector('.sky')); } catch (e) { console.warn('No 3D here:', e.message); document.documentElement.classList.add('mute'); }
scene(ramble, $('tidy'));
scene(weigh, $('tinyasr'));
scene(shield, $('privacy'));

// The waits in the comparison, each as long as it really is.
const race = $('race'), lanes = [...document.querySelectorAll('.bars li')].map(li => ({ bar: li.querySelector('i'), time: li.querySelector('b'), text: li.querySelector('b').textContent, s: +li.dataset.s }));
let running;
function run() {
  if (running?.isActive()) return;
  running = gsap.timeline({ onComplete: () => { race.textContent = 'Race them again'; } });
  race.textContent = 'Go';
  for (const { bar, time, text, s } of lanes) {
    const clock = { t: 0 };
    running.set(bar, { scaleX: 0 }, 0).call(() => { time.textContent = '0.00 s'; }, null, 0)
      .to(bar, { scaleX: 1, duration: s, ease: 'none' }, 0.6)
      .to(clock, { t: s, duration: s, ease: 'none', onUpdate: () => { time.textContent = `${clock.t.toFixed(2)} s`; }, onComplete: () => { time.textContent = text; } }, 0.6)
      .fromTo(time, { scale: 1.25 }, { scale: 1, duration: 0.4, ease: 'back.out(3)' }, 0.6 + s);
  }
}
if (!calm) {
  race.hidden = false;
  race.addEventListener('click', run);
  near($('race'), run, '-25% 0px');
}

// Each moment acts itself out: the words as spoken, then the text in the app. On wide screens the apps are a deck.
function perform(f) {
  const t = gsap.timeline(), q = f.querySelector('q'), bars = f.querySelectorAll('.pill i'), out = f.querySelectorAll('.out');
  const words = (q.dataset.text ??= q.textContent), n = { n: 0 }, long = Math.min(2.6, 0.5 + words.length * 0.032);
  t.set(out, { autoAlpha: 0 }, 0).call(() => { q.textContent = ''; }, null, 0)
    .to(n, { n: words.length, duration: long, ease: 'none', onUpdate: () => { q.textContent = words.slice(0, words.lastIndexOf(' ', Math.round(n.n)) > 0 && n.n < words.length ? words.lastIndexOf(' ', Math.round(n.n)) : Math.round(n.n)); } }, 0.45)
    .to(bars, { scaleY: () => 0.3 + Math.random() * 0.7, duration: 0.11, repeat: Math.round(long / 0.11), repeatRefresh: true, stagger: 0.02, ease: 'none' }, 0.45)
    .fromTo(out, { y: 14, scale: 0.96 }, { autoAlpha: 1, y: 0, scale: 1, duration: 0.4, ease: 'back.out(2)', stagger: 0.07 }, 0.6 + long);
  const marks = f.querySelectorAll('mark');
  if (marks.length) t.fromTo(marks, { backgroundSize: '0% 100%' }, { backgroundSize: '100% 100%', duration: 0.45, stagger: 0.15 }, 1.1 + long);
  return t;
}
{
  const tour = $('tour'), all = [...tour.children], wide = matchMedia('(min-width: 861px)').matches;
  let act, on = 0;
  if (wide) {
    tour.classList.add('deck');
    gsap.set(tour.querySelectorAll('.show'), { transformPerspective: 1300, transformOrigin: '50% 100%' });
    const deal = (next, now) => {
      all.forEach((f, i) => {
        const d = (i - next + all.length) % all.length, show = f.querySelector('.show');
        const to = { x: d * 10, y: d * -56, z: d * -95, rotationY: -9 + d * 1.5, rotationX: 3, opacity: 1 - d * 0.14, duration: 0.75, ease: 'power3.inOut' };
        gsap.killTweensOf(show);
        if (now || calm) { const { duration, ease, ...still } = to; return gsap.set(show, { ...still, zIndex: 9 - d }); }
        // the one in front leaves to the side and goes to the back of the deck
        if (i === on && next !== on) gsap.timeline().to(show, { x: '-38%', y: 60, z: 90, rotationY: -38, opacity: 0, duration: 0.42, ease: 'power2.in' }).set(show, { zIndex: 9 - d, x: 90, y: to.y, z: to.z - 150 }).to(show, { ...to, duration: 0.45, ease: 'power2.out' });
        else { gsap.set(show, { zIndex: 9 - d }); gsap.to(show, { ...to, delay: 0.12 }); }
      });
      on = next;
    };
    deal(0, true);
    all.forEach((f, i) => f.querySelector('.show').addEventListener('click', () => { if (i !== on) f.querySelector('button').click(); }));
    tour.addEventListener('feature', e => {
      act?.progress(1);
      deal(all.indexOf(e.detail));
      if (!calm) act = perform(e.detail);
    });
    if (!calm) near(tour, () => { act ??= perform(all[on]); }, '-30% 0px');
  } else if (!calm) for (const f of all) near(f, () => perform(f), '-25% 0px');
}
