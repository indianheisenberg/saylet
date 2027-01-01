// What your voice looks like, above the demo. site.js sends its loudness ('voice') and says when the words are written ('written').
import { Color, CylinderGeometry, DirectionalLight, Group, InstancedMesh, MathUtils, MeshPhysicalMaterial, Object3D, PMREMGenerator, SphereGeometry } from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { calm, stage } from './stage.js';

const MEMORY = 120;

// The last two seconds of the voice, newest first, at 60 a second whatever the screen does.
function ear() {
  const heard = new Float32Array(MEMORY);
  let level = 0, beat = 0;
  addEventListener('voice', e => { level = Math.max(level, e.detail); });
  return {
    tick(dt) {
      for (beat += dt * 60; beat >= 1; beat--) { heard.copyWithin(1, 0); heard[0] += (level - heard[0]) * (level > heard[0] ? 0.5 : 0.16); level *= 0.86; }
    },
    ago(frames) { const a = Math.min(MEMORY - 2, Math.floor(frames)); return heard[a] + (heard[a + 1] - heard[a]) * Math.min(1, frames - a); },
  };
}

const light = (view, strength) => {
  const maker = new PMREMGenerator(view.renderer);
  view.scene.environment = maker.fromScene(new RoomEnvironment(), 0.04).texture;
  view.scene.environmentIntensity = strength;
};

// Saylet's logo, standing in the middle of a quiet line of sound. The voice opens it up from the center outwards.
export function bars(box) {
  const LOGO = [0.28, 0.67, 1, 0.52, 1], own = ear();
  const view = stage(box, { tick, resize });
  const { scene } = view;
  light(view, 0.55);
  const key = new DirectionalLight('#ffffff', 2.2);
  key.position.set(-3, 5, 6);
  const rim = new DirectionalLight('#b78cf0', 2.5);
  rim.position.set(4, -2, -3);
  scene.add(key, rim);
  const row = new Group();
  scene.add(row);

  let N = 0, SIDE = 0, step = 0.24, parts = [], tall, now = 0, wrote = -9;
  const at = new Object3D(), color = new Color(), cream = new Color('#fffaf0'), amber = new Color('#f3a13f'), violet = new Color('#9a63dc'), dark = new Color('#3b2a52'), bright = new Color('#dcc0ff');
  function resize() {
    parts.forEach(p => { row.remove(p); p.geometry.dispose(); });
    step = view.w < 4.5 ? 0.25 : 0.285;
    SIDE = Math.floor((view.w / 2 + 0.9) / step);
    N = SIDE * 2 + 1;
    tall = new Float32Array(N).fill(0);
    const skin = new MeshPhysicalMaterial({ roughness: 0.32, metalness: 0, clearcoat: 0.7, clearcoatRoughness: 0.25 });
    parts = [new InstancedMesh(new SphereGeometry(1, 24, 12, 0, Math.PI * 2, 0, Math.PI / 2), skin, N), new InstancedMesh(new CylinderGeometry(1, 1, 1, 24, 1, true), skin, N), new InstancedMesh(new SphereGeometry(1, 24, 12, 0, Math.PI * 2, Math.PI / 2, Math.PI / 2), skin, N)];
    parts.forEach(p => { p.frustumCulled = false; row.add(p); });
    row.position.y = 0;
  }
  addEventListener('written', () => { wrote = now; });

  function tick(t, dt) {
    now = t;
    own.tick(dt);
    const top = view.h * 0.8, since = t - wrote;
    row.rotation.y += ((calm ? 0 : Math.sin(t * 0.45) * 0.07) + view.pointer.x * 0.05 - row.rotation.y) * Math.min(1, dt * 3);
    row.rotation.x = 0.1;
    const loud = own.ago(2);
    box.style.setProperty('--loud', loud.toFixed(3));
    for (let i = 0; i < N; i++) {
      const d = i - SIDE, far = Math.abs(d) / SIDE, logo = LOGO[d + 2], isCursor = d === 2;
      const wide = (isCursor ? 0.062 : 0.102) * (1 - far * 0.3);
      const voice = own.ago(Math.abs(d) * 1.9) * (1 - far * 0.35);
      const shape = 0.55 + 0.45 * Math.sin(d * 2.4 + t * 5.3) * Math.sin(d * 1.1 - t * 3.1);
      const rest = logo ? logo * 0.9 * top * (1 - Math.min(0.55, loud * 1.1)) : 0;
      let goal = Math.max(wide * 2, rest + voice * shape * top * 1.5);
      if (!calm && !logo) goal += 0.05 * (1 - far) * (1 + Math.sin(t * 1.4 - Math.abs(d) * 0.55));
      // once it is written, the line goes flat from left to right, and the logo stands up again behind the cursor
      if (since < 1.5 && !calm) goal = MathUtils.lerp(wide * 2, goal, MathUtils.smoothstep(since - (d + SIDE) / N * 0.5, 0.15, 0.75));
      tall[i] = calm || !tall[i] ? goal : tall[i] + (goal - tall[i]) * Math.min(1, dt * (goal > tall[i] ? 24 : 11));
      const half = Math.max(0, Math.min(top, tall[i]) / 2 - wide), x = d * step, z = -far * far * 0.9;
      const warm = MathUtils.clamp(voice * 1.5, 0, 1);
      color.copy(logo ? (isCursor ? amber : cream) : violet).lerp(dark, logo ? 0 : far * 0.85).lerp(bright, logo ? 0 : warm * (1 - far * 0.4));
      at.scale.set(wide, wide, wide);
      at.position.set(x, half, z); at.updateMatrix(); parts[0].setMatrixAt(i, at.matrix);
      at.position.set(x, -half, z); at.updateMatrix(); parts[2].setMatrixAt(i, at.matrix);
      at.position.set(x, 0, z); at.scale.y = Math.max(0.0001, half * 2); at.updateMatrix(); parts[1].setMatrixAt(i, at.matrix);
      for (const p of parts) p.setColorAt(i, color);
    }
    for (const p of parts) { p.instanceMatrix.needsUpdate = true; p.instanceColor.needsUpdate = true; }
  }
  view.start();
}
