// "You ramble. It tidies.": a spoken sentence as loose blocks, one a word, that fall into place.
import { gsap } from 'gsap';
import { AmbientLight, CanvasTexture, DirectionalLight, Group, LinearFilter, Mesh, MeshBasicMaterial, MeshStandardMaterial, PCFShadowMap, PlaneGeometry, ShadowMaterial, SRGBColorSpace } from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { calm, play, stage } from './stage.js';

const FONT = '"EB Garamond", Georgia, serif';
const pen = document.createElement('canvas').getContext('2d');
const random = (seed => () => (seed = (seed * 16807) % 2147483647) / 2147483647)(11);

export async function ramble(section) {
  const box = section.querySelector('.air'), button = section.querySelector('#tidier');
  await document.fonts.load(`100px ${FONT}`);

  // the words come from the page: <s> as spoken, <ins> as typed, plain text when both are the same
  const words = [];
  for (const node of box.querySelector('.speech').childNodes) {
    for (const word of node.textContent.split(/\s+/).filter(Boolean)) {
      if (node.nodeName === 'INS') {
        const from = words.findLast(w => !w.filler && w.raw.toLowerCase() === word.toLowerCase().replace(/[.,]/g, ''));
        from.clean = word;
      } else words.push({ raw: word, clean: word, filler: node.nodeName === 'S' && /^(um|uh)$/.test(word) });
    }
  }

  const paper = new MeshStandardMaterial({ color: '#ffffff', roughness: 0.75 });
  const amber = new MeshStandardMaterial({ color: '#f3ad5a', roughness: 0.75 });
  const view = stage(box, { tick, resize: build, shadows: true });
  const { scene, renderer } = view;
  renderer.shadowMap.type = PCFShadowMap;
  const sun = new DirectionalLight('#ffffff', 1.7);
  sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 1024);
  sun.shadow.radius = 7;
  const wall = new Mesh(new PlaneGeometry(60, 30), new ShadowMaterial({ color: '#4a2179', opacity: 0.2 }));
  wall.position.z = -0.85;
  wall.receiveShadow = true;
  const all = new Group();
  scene.add(new AmbientLight('#fbf3ff', 2.1), sun, sun.target, wall, all);

  let tidy = false, show, size;
  const loose = { by: calm ? 0 : 1 };

  function face(text, width, height) {
    const canvas = document.createElement('canvas'), k = 300;
    canvas.width = width * k;
    canvas.height = height * k;
    const c = canvas.getContext('2d');
    c.font = `${size * k}px ${FONT}`;
    c.textAlign = 'center';
    c.fillStyle = '#4a2179';
    c.fillText(text, canvas.width / 2, canvas.height * 0.67);
    const map = new CanvasTexture(canvas);
    map.colorSpace = SRGBColorSpace;
    map.minFilter = LinearFilter;
    map.generateMipmaps = false;
    return new MeshBasicMaterial({ map, transparent: true });
  }
  const measure = text => { pen.font = `100px ${FONT}`; return pen.measureText(text).width / 100 * size; };

  // Where each block goes when the words are set in lines.
  function lines(list, width, gap, leading) {
    const rows = [[]];
    let x = 0;
    for (const w of list) {
      if (x && x + w.width > width) { rows.push([]); x = 0; }
      rows.at(-1).push(w);
      x += w.width + gap;
    }
    const spots = new Map();
    rows.forEach((row, i) => {
      let at = -(row.reduce((a, w) => a + w.width + gap, -gap)) / 2;
      for (const w of row) {
        spots.set(w, { x: at + w.width / 2, y: ((rows.length - 1) / 2 - i) * leading });
        at += w.width + gap;
      }
    });
    return { spots, height: rows.length * leading };
  }

  function build() {
    show?.kill();
    all.traverse(o => { o.geometry?.dispose(); o.material?.map?.dispose(); });
    all.clear();
    const width = Math.min(view.w - 0.5, 11);
    let neat, wild;
    for (size = 0.56; size > 0.18; size -= 0.02) {
      for (const w of words) w.width = Math.max(measure(w.raw), measure(w.clean)) + size * 0.62;
      neat = lines(words.filter(w => !w.filler), width, size * 0.16, size * 1.62);
      wild = lines(words, width * 0.94, size * 0.4, size * 1.95);
      if (wild.height < view.h - 0.5) break;
    }
    // the narrowest setting with as many lines, so that no word is left alone on the last one
    const rest = words.filter(w => !w.filler);
    for (let w = width, next; w > 1 && (next = lines(rest, w, size * 0.16, size * 1.62)).height <= neat.height; w -= 0.1) neat = next;
    const height = size * 1.4;
    for (const w of words) {
      const block = new Mesh(new RoundedBoxGeometry(w.width, height, size * 0.5, 4, size * 0.17), w.filler ? amber : paper);
      block.castShadow = true;
      const plane = new PlaneGeometry(w.width, height);
      w.faces = [w.raw, w.clean].map((text, i) => {
        const front = new Mesh(plane, face(text, w.width, height));
        front.position.z = size * 0.255;
        front.visible = !i;
        block.add(front);
        return front;
      });
      const spot = wild.spots.get(w);
      w.block = block;
      w.phase = random() * 6.3;
      w.loose = {
        x: spot.x + (random() - 0.5) * size * 0.5, y: spot.y + (random() - 0.5) * size * 0.9, z: (random() - 0.35) * size * 2.2,
        rx: (random() - 0.5) * 0.7, ry: (random() - 0.5) * 0.9, rz: (random() - 0.5) * 0.55,
      };
      w.neat = w.filler ? { ...w.loose, y: -view.h / 2 - 1.5, z: 1.5, rz: (random() - 0.5) * 5, rx: 3 } : { ...neat.spots.get(w), z: 0, rx: 0, ry: 0, rz: 0 };
      w.at = { ...(tidy ? w.neat : w.loose) };
      w.push = { x: 0, y: 0 };
      turn(w, tidy);
      all.add(block);
    }
    sun.position.set(-2.5, 4, 7);
    const half = Math.max(view.w, view.h) / 2 + 1;
    Object.assign(sun.shadow.camera, { left: -half, right: half, top: half, bottom: -half, near: 0.5, far: 20 });
    sun.shadow.camera.updateProjectionMatrix();
  }
  const turn = (w, clean) => w.faces.forEach((f, i) => { f.visible = !!i === clean; });

  function tick(now, dt) {
    const { pointer } = view, soft = Math.min(1, dt * 6);
    all.rotation.y += (pointer.x * 0.025 - all.rotation.y) * soft;
    all.rotation.x += (-pointer.y * 0.04 - all.rotation.x) * soft;
    for (const w of words) {
      const { at, block, phase, push } = w, by = loose.by;
      let px = 0, py = 0;
      if (pointer.on && by > 0.5) {
        const dx = at.x - pointer.x, dy = at.y - pointer.y, far = Math.hypot(dx, dy) || 1;
        const shove = Math.max(0, 1 - far / 1.5) * 0.5;
        px = dx / far * shove;
        py = dy / far * shove;
      }
      push.x += (px - push.x) * soft;
      push.y += (py - push.y) * soft;
      block.position.set(at.x + push.x + Math.sin(now * 0.7 + phase) * 0.05 * by, at.y + push.y + Math.sin(now * 0.9 + phase * 2) * 0.09 * by, at.z);
      block.rotation.set(at.rx + Math.sin(now * 0.8 + phase) * 0.09 * by, at.ry + Math.cos(now * 0.6 + phase) * 0.12 * by, at.rz + Math.sin(now * 0.5 + phase) * 0.05 * by);
    }
  }

  function change(next) {
    tidy = next;
    show?.kill();
    show = gsap.timeline();
    show.to(loose, { by: tidy || calm ? 0 : 1, duration: 0.8 }, tidy ? 0.5 : 0.3);
    let kept = 0, dropped = 0;
    for (const w of words) {
      if (w.filler && tidy) {
        const at = 0.13 * dropped++;
        show.to(w.at, { z: 1.4, rz: '+=0.5', duration: 0.28, ease: 'back.out(3)' }, at)
          .to(w.at, { y: w.neat.y, rz: w.neat.rz, rx: w.neat.rx, duration: 0.75, ease: 'power2.in' }, at + 0.3);
      } else if (w.filler) {
        show.set(w.at, { ...w.loose, y: view.h / 2 + 1.5 }, 0).to(w.at, { y: w.loose.y, duration: 1, ease: 'bounce.out' }, 0.25 + 0.16 * dropped++);
      } else {
        const at = (tidy ? 0.55 : 0) + 0.035 * kept++, spins = w.raw !== w.clean;
        show.to(w.at, { ...(tidy ? w.neat : w.loose), duration: 1, ease: tidy ? 'back.inOut(1.3)' : 'elastic.out(0.8, 0.7)' }, at);
        if (spins && tidy) show.fromTo(w.at, { rx: w.loose.rx }, { rx: Math.PI * 2, duration: 1, ease: 'power2.inOut', overwrite: false }, at).set(w.at, { rx: 0 }, at + 1);
        if (spins) show.call(turn, [w, tidy], at + (tidy ? 0.5 : 0.05));
      }
    }
    play(show);
    if (calm) for (const w of words) turn(w, tidy);
  }

  view.start();
  box.classList.add('three');
  section.addEventListener('tidy', e => change(e.detail));
  if (!section.classList.contains('raw')) button.click();
}
