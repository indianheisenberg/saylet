// The page's moving parts. site.js loads this once the page is up; without it, or without WebGL, the page still says it all.
import { gsap } from 'gsap';
import { ramble } from './ramble.js';
import { shield } from './shield.js';
import { weigh } from './weigh.js';
import { calm } from './stage.js';

const $ = id => document.getElementById(id);
const near = (el, run, margin = '600px') => {
  const o = new IntersectionObserver(([e]) => { if (e.isIntersecting) { o.disconnect(); run(); } }, { rootMargin: margin });
  o.observe(el);
};
const scene = (make, el) => near(el, async () => { try { await make(el); } catch (e) { console.warn('No 3D here:', e.message); el.querySelector('.orbit, .scale')?.classList.add('off'); } });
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

// Each feature acts itself out when it is chosen.
const typed = (t, el, at, each = 0.035) => {
  const text = el.dataset.text ??= el.textContent;
  const n = { n: 0 };
  return t.call(() => { el.textContent = ''; }, null, 0).to(n, { n: text.length, duration: text.length * each, ease: 'none', onUpdate: () => { el.textContent = text.slice(0, Math.round(n.n)); } }, at);
};
const pop = (t, el, at) => t.fromTo(el, { scale: 0.3, autoAlpha: 0, rotation: -6 }, { scale: 1, autoAlpha: 1, rotation: 0, duration: 0.55, ease: 'back.out(2.2)', transformOrigin: '0 100%' }, at);
const acts = {
  'f-snip': (t, $) => typed(pop(t, $('q'), 0.15), $('b'), 0.9),
  'f-dict': (t, $) => $('.show', true).forEach(show => [...show.children].forEach((li, i) => {
    const right = li.dataset.text ??= li.textContent;
    t.call(() => { li.textContent = li.dataset.heard; }, null, 0)
      .fromTo(li, { rotationX: 0, autoAlpha: 0, y: 30 }, { autoAlpha: 1, y: 0, duration: 0.4 }, 0.1 * i)
      .to(li, { rotationX: 90, duration: 0.22, ease: 'power2.in' }, 1 + 0.35 * i)
      .call(() => { li.textContent = right; }, null, 1.22 + 0.35 * i)
      .fromTo(li, { rotationX: -90 }, { rotationX: 0, duration: 0.5, ease: 'back.out(2.5)', immediateRender: false }, 1.23 + 0.35 * i);
  })),
  'f-cmd': (t, $) => {
    typed(t, $('.first'), 0.2);
    t.fromTo($('.first'), { '--cut': '0%', opacity: 1 }, { '--cut': '100%', duration: 0.35 }, 1.7).to($('.first'), { opacity: 0.45, duration: 0.3 }, 1.9);
    pop(t, $('q'), 1.15);
    typed(t, $('.second'), 2.3);
  },
  'f-hist': (t, $) => {
    const rows = $('li', true);
    t.fromTo(rows, { autoAlpha: 0, y: 24 }, { autoAlpha: 1, y: 0, duration: 0.4, stagger: 0.08 }, 0);
    typed(t, $('.search b'), 0.7, 0.07);
    t.to(rows.slice(1), { autoAlpha: 0.22, duration: 0.3 }, 1.2).fromTo($('mark'), { backgroundSize: '0% 100%' }, { backgroundSize: '100% 100%', duration: 0.4 }, 1.25);
  },
};
if (!calm) {
  let act;
  const tour = $('tour'), wide = matchMedia('(min-width: 861px)');
  const perform = f => {
    const t = gsap.timeline(), name = f.classList[0];
    acts[name](t, (q, all) => all ? [...f.querySelectorAll(q)] : f.querySelector(q));
    return t;
  };
  tour.addEventListener('feature', e => { act?.progress(1); act = perform(e.detail); });
  if (wide.matches) near(tour, () => { act ??= perform(tour.querySelector('.on')); }, '-30% 0px');
  else for (const f of tour.children) near(f, () => perform(f), '-20% 0px');

  // the picture leans towards the pointer
  for (const show of wide.matches && matchMedia('(hover: hover)').matches ? tour.querySelectorAll('.show') : []) {
    gsap.set(show, { transformPerspective: 900 });
    const x = gsap.quickTo(show, 'rotationY', { duration: 0.5 }), y = gsap.quickTo(show, 'rotationX', { duration: 0.5 });
    show.addEventListener('pointermove', e => {
      const r = show.getBoundingClientRect();
      x(((e.clientX - r.left) / r.width - 0.5) * 12);
      y(((e.clientY - r.top) / r.height - 0.5) * -12);
    });
    show.addEventListener('pointerleave', () => { x(0); y(0); });
  }
}
