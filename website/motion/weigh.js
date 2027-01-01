// TinyASR on a seesaw with one larger model after another. The blocks' volumes are in proportion to their downloads.
import { gsap } from 'gsap';
import { AmbientLight, CanvasTexture, ConeGeometry, DirectionalLight, Group, Mesh, MeshBasicMaterial, MeshStandardMaterial, PCFShadowMap, PlaneGeometry, ShadowMaterial, SRGBColorSpace } from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { calm, play, stage } from './stage.js';

// Megabytes to download: ours for English, the others from https://handy.computer/docs/models on 1 January 2027.
const TINY = 33.4, SMALL = 0.66;
const MODELS = [['Parakeet V3', 478], ['Canary 1B', 692], ['Whisper Large', 1100], ['Whisper Turbo', 1600], ['Cohere Transcribe', 1800]];

export async function weigh(section) {
  const box = section.querySelector('.scale'), button = section.querySelector('#weigh'), caption = section.querySelector('#weight');
  await Promise.all([document.fonts.load('100px "EB Garamond"'), document.fonts.load('600 100px Figtree')]);
  const world = new Group(), plank = new Group();
  const view = stage(box, { tick, shadows: true, resize: () => world.scale.setScalar(Math.min(view.w / 6.1, view.h / 4.5)) });
  view.renderer.shadowMap.type = PCFShadowMap;
  const sun = new DirectionalLight('#ffffff', 2);
  sun.position.set(-3, 7, 5);
  sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024);
  sun.shadow.radius = 6;
  Object.assign(sun.shadow.camera, { left: -6, right: 6, top: 6, bottom: -6 });
  view.scene.add(new AmbientLight('#fff8ee', 1.9), sun, world);

  const solid = (geometry, color, parent) => {
    const mesh = new Mesh(geometry, new MeshStandardMaterial({ color, roughness: 0.7 }));
    mesh.castShadow = mesh.receiveShadow = true;
    parent.add(mesh);
    return mesh;
  };
  const floor = new Mesh(new PlaneGeometry(40, 20), new ShadowMaterial({ opacity: 0.13 }));
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = -1.75;
  floor.receiveShadow = true;
  const foot = solid(new ConeGeometry(0.42, 0.72, 4), '#1a1a1a', world);
  foot.rotation.y = Math.PI / 4;
  foot.position.y = -1.39;
  plank.position.y = -0.98;
  solid(new RoundedBoxGeometry(4.7, 0.12, 1.3, 3, 0.05), '#1a1a1a', plank);
  world.add(floor, plank);
  world.rotation.x = 0.16;

  function block(side, color, name, size, x) {
    const mesh = solid(new RoundedBoxGeometry(side, side, side, 5, side * 0.09), color, plank);
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 512;
    const c = canvas.getContext('2d');
    c.fillStyle = '#1a1a1a';
    c.textAlign = 'center';
    c.font = `600 ${side < 1 ? 104 : 72}px Figtree`;
    c.fillText(name, 256, 200, 440);
    c.font = `${side < 1 ? 168 : 150}px "EB Garamond"`;
    c.fillText(size, 256, 365);
    const map = new CanvasTexture(canvas);
    map.colorSpace = SRGBColorSpace;
    map.anisotropy = 8;
    const label = new Mesh(new PlaneGeometry(side, side), new MeshBasicMaterial({ map, transparent: true }));
    label.position.z = side / 2 + 0.005;
    mesh.add(label);
    return { mesh, x, rest: side / 2 + 0.06, lift: 0, turn: 0 };
  }
  const small = block(SMALL, '#f3ad5a', 'TinyASR', '33 MB', -1.85);
  const others = MODELS.map(([name, mb], i) => {
    const side = SMALL * Math.cbrt(mb / TINY);
    const b = block(side, ['#e3ddd0', '#e6d6f5'][i % 2], name, mb < 1000 ? `${mb} MB` : `${mb / 1000} GB`, 2.3 - side / 2);
    b.mesh.visible = !i;
    return b;
  });
  let which = 0, big = others[0];
  const tilt = { by: -0.155 };
  function tick(now, dt) {
    for (const b of [small, big]) {
      b.mesh.position.set(b.x, b.rest + b.lift, 0);
      b.mesh.rotation.set(0, 0, b.turn);
    }
    plank.rotation.z = tilt.by;
    const soft = Math.min(1, dt * 4);
    world.rotation.y += (-0.3 + view.pointer.x * 0.1 - world.rotation.y) * (calm ? 1 : soft);
  }

  const tell = () => { caption.textContent = `Over ${Math.floor(MODELS[which][1] / TINY)} times the size of TinyASR`; };
  let show, seen = false, left = MODELS.length - 1;
  // the heavy block leaves, and the next one lands
  function swap() {
    const last = big;
    which = (which + 1) % others.length;
    const next = others[which];
    Object.assign(small, { lift: 0, turn: 0 });
    show = gsap.timeline({ onComplete: lap })
      .to(last, { lift: 5, duration: 0.45, ease: 'power2.in' }, 0)
      .to(tilt, { by: 0.155, duration: 0.7, ease: 'bounce.out' }, 0.35)
      .to(caption, { opacity: 0, duration: 0.2 }, 0)
      .call(() => { last.mesh.visible = false; next.mesh.visible = true; big = next; next.lift = 5; }, null, 1)
      .to(next, { lift: 0, duration: 0.5, ease: 'power2.in' }, 1.2)
      .call(tell, null, 1.68).to(caption, { opacity: 1, duration: 0.3 }, 1.7)
      .to(tilt, { by: -0.155, duration: 0.16, ease: 'power2.in' }, 1.68)
      .to(tilt, { by: -0.125, duration: 0.1, yoyo: true, repeat: 1 }, 1.84)
      .to(small, { lift: 1.5 + which * 0.12, duration: 0.5, ease: 'power2.out' }, 1.76)
      .to(small, { lift: 0, duration: 0.9, ease: 'bounce.out' }, 2.26)
      .fromTo(small, { turn: 0 }, { turn: -Math.PI * 2, duration: 0.85, ease: 'power1.inOut' }, 1.76);
    play(show);
  }
  // by itself it goes through the models once; after that, or after a press, it waits for the button
  let timer;
  function lap() {
    timer?.kill();
    if (!calm && seen && left > 0) timer = gsap.delayedCall(1.6, () => { left--; swap(); });
  }
  view.start();
  box.classList.add('three');
  button.hidden = false;
  button.addEventListener('click', () => {
    if (show?.isActive()) return;
    left = 0;
    timer?.kill();
    swap();
  });
  new IntersectionObserver(([e]) => {
    seen = e.isIntersecting;
    if (!show?.isActive()) lap();
  }, { threshold: 0.6 }).observe(box);
}
