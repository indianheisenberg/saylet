// A three.js canvas that fills `box`, where one unit is 100 CSS pixels at z = 0. It draws only while it can be seen.
import { PerspectiveCamera, Scene, WebGLRenderer } from 'three';

export const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;

export function stage(box, { tick, resize, shadows = false }) {
  const renderer = new WebGLRenderer({ alpha: true, antialias: true, powerPreference: 'low-power' });
  renderer.shadowMap.enabled = shadows;
  renderer.domElement.setAttribute('aria-hidden', 'true');
  box.prepend(renderer.domElement);
  const scene = new Scene();
  const camera = new PerspectiveCamera(32, 1, 0.1, 100);
  const view = { scene, camera, renderer, w: 0, h: 0, pointer: { x: 0, y: 0, on: false } };

  let seen = false, last = 0;
  const draw = now => {
    const dt = Math.min(0.05, (now - last) / 1000);
    last = now;
    tick(now / 1000, dt);
    renderer.render(scene, camera);
  };
  const size = () => {
    const { clientWidth: w, clientHeight: h } = box;
    if (!w || !h || (w === view.w * 100 && h === view.h * 100)) return;
    view.w = w / 100;
    view.h = h / 100;
    renderer.setPixelRatio(Math.min(2, devicePixelRatio));
    renderer.setSize(w, h);
    camera.aspect = w / h;
    camera.position.z = view.h / 2 / Math.tan(camera.fov * Math.PI / 360);
    camera.updateProjectionMatrix();
    resize?.();
    draw(performance.now());
  };
  const loop = () => renderer.setAnimationLoop(seen && !document.hidden ? draw : null);
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; loop(); }, { rootMargin: '80px' }).observe(box);
  document.addEventListener('visibilitychange', loop);
  if (!calm && matchMedia('(hover: hover)').matches) {
    box.addEventListener('pointermove', e => {
      const r = box.getBoundingClientRect();
      view.pointer = { on: true, x: (e.clientX - r.left - r.width / 2) / 100, y: -(e.clientY - r.top - r.height / 2) / 100 };
    });
    box.addEventListener('pointerleave', () => { view.pointer = { x: 0, y: 0, on: false }; });
  }
  view.start = () => { size(); new ResizeObserver(size).observe(box); };
  return view;
}

// Ends at once for people who asked for less motion.
export const play = timeline => calm ? timeline.progress(1) : timeline;
