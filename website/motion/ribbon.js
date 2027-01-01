// The voice, as a ribbon of silk that runs through the page. It lies under the words and over the sections' colors.
// While someone talks to the demo, the loudness of their voice travels along it from the demo outwards.
import { CatmullRomCurve3, Color, DataTexture, DoubleSide, FloatType, Mesh, PerspectiveCamera, PlaneGeometry, RGBAFormat, Scene, ShaderMaterial, Vector3, WebGLRenderer } from 'three';
import { calm } from './stage.js';

const POINTS = 512, DENSE = 1400, MEMORY = 180;

const vertex = `
  uniform sampler2D path; uniform float time, layer, spread;
  varying vec3 n; varying vec3 at; varying float v, s, loud, front, there;
  void main() {
    float u = clamp(position.x + .5, 0., 1.);
    vec4 a = texture2D(path, vec2(u * (511. / 512.) + .5 / 512., .25)), b = texture2D(path, vec2(u * (511. / 512.) + .5 / 512., .75));
    vec3 c = vec3(a.xy, 0.); there = a.z; s = a.w; loud = b.w; front = b.z;
    vec2 t = b.xy; vec3 side = vec3(-t.y, t.x, 0.);
    v = position.y * 2.;
    float turn = s * .42 + layer * .9 + time * .12 + sin(s * .33 - time * .21 + layer) * .8;
    float width = spread * (.62 + .24 * sin(s * .55 + layer * 2. + time * .17)) * (1. + loud * .4) * smoothstep(0., 1., front) * (.5 + .5 * there);
    vec3 across = side * cos(turn) + vec3(0., 0., 1.) * sin(turn);
    float wave = sin(s * .8 - time * .5 + layer * 1.7) * .16 + loud * sin(s * 4.2 - time * 12. + layer * .8) * .36;
    vec3 p = c + across * v * width + side * (wave + (layer - 1.) * .13) + vec3(0., 0., wave * 1.4 - layer * .25);
    p += side * sin(v * 2.4 + s * 1.3 - time * .7) * .07 + vec3(0., 0., .16 * cos(v * 2. + s - time * .6));
    n = normalize(vec3(0., 0., 1.) * cos(turn) - side * sin(turn) + across * .35 * sin(v * 2. + s - time * .6));
    vec4 m = viewMatrix * vec4(p, 1.);
    at = m.xyz;
    gl_Position = projectionMatrix * m;
  }`;
const fragment = `
  uniform vec3 warm, pale, deep, cool; uniform float layer, strength;
  varying vec3 n; varying vec3 at; varying float v, s, loud, front, there;
  void main() {
    vec3 eye = normalize(-at), m = normalize(n);
    float face = dot(m, eye), lit = abs(face);
    float back = smoothstep(.12, -.12, face);
    vec3 c = mix(mix(deep, warm, smoothstep(.05, .6, lit)), pale, pow(lit, 5.) * .55);
    c = mix(c, mix(cool * .72, cool, smoothstep(.1, .8, lit)), clamp(back * .85 + .3 * smoothstep(.2, .9, sin(s * .21 + layer * 2.)), 0., 1.));
    float shine = pow(max(0., dot(reflect(-normalize(vec3(-.4, .8, .7)), m), eye)), 22.);
    c += shine * .45;
    float line = v * 34. + sin(s * .9 + layer) * 1.5, soft = fwidth(line);
    float thread = mix(.5 + .5 * sin(line * 3.1416), .5, smoothstep(.35, 1., soft));
    c *= .9 + .16 * thread;
    c += loud * .12;
    float edge = 1. - abs(v);
    float a = smoothstep(0., .05 + soft * .02, edge) * mix(1., .35 + .65 * thread, smoothstep(.55, .0, edge));
    gl_FragColor = vec4(c, a * strength * there * smoothstep(0., .25, front));
    #include <colorspace_fragment>
  }`;

export function ribbon() {
  const renderer = new WebGLRenderer({ alpha: true, antialias: true, powerPreference: 'high-performance' });
  const canvas = renderer.domElement;
  canvas.className = 'ribbon';
  canvas.setAttribute('aria-hidden', 'true');
  document.body.prepend(canvas);
  const scene = new Scene(), camera = new PerspectiveCamera(28, 1, 0.1, 100);
  const phone = matchMedia('(max-width: 860px)');
  const color = c => new Color(c);
  const silks = {
    page: { warm: color('#f3a548'), pale: color('#ffdca8'), deep: color('#c9702a'), cool: color('#b98ae6') },
    end: { warm: color('#fff3e0'), pale: color('#ffffff'), deep: color('#e9c08c'), cool: color('#7b46b4') },
  };

  // One length of ribbon: where it goes in the document, and the stretch of it that is on screen.
  function length(silk, route) {
    const data = new Float32Array(POINTS * 2 * 4);
    const path = new DataTexture(data, POINTS, 2, RGBAFormat, FloatType);
    const geometry = new PlaneGeometry(1, 1, phone.matches ? 300 : POINTS - 1, phone.matches ? 10 : 16);
    const layers = [2, 1, 0].map(layer => {
      const mesh = new Mesh(geometry, new ShaderMaterial({
        vertexShader: vertex, fragmentShader: fragment, side: DoubleSide, transparent: true, depthWrite: false, depthTest: false,
        uniforms: { path: { value: path }, time: { value: 0 }, layer: { value: layer }, spread: { value: 1 }, strength: { value: [1, 0.8, 0.55][layer] }, ...Object.fromEntries(Object.entries(silk).map(([k, value]) => [k, { value }])) },
      }));
      mesh.frustumCulled = false;
      mesh.renderOrder = 2 - layer;
      scene.add(mesh);
      return mesh;
    });
    return { data, path, layers, route, dense: null, drawn: 0 };
  }

  const box = el => { const r = el.getBoundingClientRect(); return { l: r.left / 100, r: r.right / 100, t: (r.top + scrollY) / 100, b: (r.bottom + scrollY) / 100, w: r.width / 100, h: r.height / 100 }; };
  const $ = q => box(document.querySelector(q));
  const lengths = [
    length(silks.page, (w, small) => {
      const card = $('.window'), pitch = $('.pitch'), facts = $('.facts'), tidy = $('#tidy'), tiny = $('#tinyasr'), scale = $('.scale'), features = $('#features'), speed = $('.speed'), orbit = $('.orbit');
      const middle = [(orbit.l + orbit.r) / 2, (orbit.t + orbit.b) / 2];
      // x, y, and how present it is there: less under text that has to be read
      const hero = small
        ? [[w + 1, pitch.t - 0.9], [w * 0.84, pitch.t + 0.3], [w + 0.45, pitch.t + 1.9, 0.6], [w + 0.35, pitch.b - 0.4, 0.5], [w * 0.55, card.t + 0.15, 0.9], [-0.35, card.t + 1.3], [w * 0.5, card.b - 0.9], [w + 0.1, card.b - 0.1], [w * 0.45, card.b + 0.75, 0.7]]
        : [[w + 2, card.t - 1.4], [card.r - card.w * 0.3, card.t - 0.2], [card.l - 0.3, card.t + card.h * 0.3], [card.l + card.w * 0.5, card.t + card.h * 0.62], [card.r + 0.45, card.b - 0.6], [card.l + card.w * 0.5, card.b + 0.3], [card.l - 1, card.b - 0.75], [card.l - 2, facts.t - 0.1, 0.6], [w * 0.27, facts.b + 0.1, 0.35]];
      return [...hero,
        [-0.5, tidy.t + 0.6, 0.7], [w * 0.3, tidy.t + tidy.h * 0.55], [w * 0.75, tidy.t + tidy.h * 0.62], [w + 0.6, tidy.b - 0.3],
        ...small ? [[w + 0.5, tiny.t + 1, 0.3], [w + 0.5, scale.t - 1, 0.3], [w * 0.5, scale.t + 0.6], [-0.3, scale.t + scale.h * 0.6], [w * 0.5, scale.b - 0.3, 0.7]]
          : [[w * 0.66, tiny.t + 0.8], [scale.l + scale.w * 0.06, scale.t + scale.h * 0.4], [scale.l + scale.w * 0.5, scale.t + scale.h * 0.7], [w + 0.5, scale.b - 0.6]],
        [w + 0.4, features.t - 0.2, 0.8], ...small ? [[w * 0.9, features.t + 0.6, 0.5], [-0.3, features.t + features.h * 0.3, 0.6], [w + 0.3, features.t + features.h * 0.6, 0.6]] : [[w * 0.96, features.t + 1.5], [w * 0.86, features.t + 3], [w * 0.5, features.t + features.h * 0.5, 0.8], [w * 0.7, features.b - 1]],
        [w + 0.5, features.b],
        [w * 0.55, speed.t - (small ? 2.6 : 2.3), 0.35], [-0.3, speed.t + 0.2, 0.7], [w * 0.5, speed.t + speed.h * 0.5], [w + 0.2, speed.b - 0.4], [w + 0.3, speed.b + 3, 0.6],
        [w * 0.75, orbit.t - 1.2], [middle[0] - 1, middle[1] - 0.6], [middle[0] + 0.5, middle[1] + 0.4], middle];
    }),
    length(silks.end, (w, small) => {
      const d = $('#download');
      return [[w + 1.5, d.t - 0.2], [w * 0.85, d.t + 0.9], [w * 0.6, d.t + (small ? 0.5 : 1)], [w * 0.7, d.t + d.h * 0.55], [w * 0.3, d.b - 1], [-1.5, d.b - 0.2]];
    }),
  ];
  const source = { s: 0 };

  let w = 0, h = 0, head = 0, at = scrollY / 100, ratio = Math.min(phone.matches ? 1.5 : 1.75, devicePixelRatio);
  function lay() {
    w = document.documentElement.clientWidth / 100;
    h = canvas.clientHeight / 100;
    renderer.setPixelRatio(ratio);
    renderer.setSize(w * 100, h * 100, false);
    camera.aspect = w / h;
    camera.position.z = h / 2 / Math.tan(camera.fov * Math.PI / 360);
    camera.updateProjectionMatrix();
    head = canvas.getBoundingClientRect().top / 100;
    for (const one of lengths) {
      const route = one.route(w, phone.matches), curve = new CatmullRomCurve3(route.map(([x, y]) => new Vector3(x, y, 0)), false, 'centripetal');
      curve.arcLengthDivisions = 3000;
      const total = curve.getLength();
      one.dense = Array.from({ length: DENSE }, (_, i) => { const u = i / (DENSE - 1), p = curve.getPointAt(u), t = curve.getUtoTmapping(u) * (route.length - 1), a = Math.min(route.length - 2, Math.floor(t)), one = route[a][2] ?? 1, two = route[a + 1][2] ?? 1;
        return { x: p.x - w / 2, y: p.y, s: total * u, there: one + (two - one) * (t - a) };
      });
      one.total = total;
      for (const l of one.layers) l.material.uniforms.spread.value = phone.matches ? 0.5 : 0.78;
    }
    const card = $('.window'), middle = { x: (card.l + card.r) / 2 - w / 2, y: (card.t + card.b) / 2 };
    source.s = lengths[0].dense.slice(0, DENSE / 2).reduce((a, p) => Math.hypot(p.x - middle.x, p.y - middle.y) < Math.hypot(a.x - middle.x, a.y - middle.y) ? p : a).s;
  }

  // The last seconds of the voice, newest first. Further along the ribbon is longer ago.
  const heard = new Float32Array(MEMORY);
  let level = 0;
  addEventListener('voice', e => { level = Math.max(level, e.detail); });

  function place(one, now, dt) {
    const { dense, data } = one, top = at - 2.5, bottom = at + h + 2.5;
    let from = -1, to = -1, reach = 0;
    for (let i = 0; i < DENSE; i++) {
      const y = dense[i].y;
      if (y > top && y < bottom) { if (from < 0) from = i; to = i; }
      if (y < at + h * 0.96) reach = i;
    }
    const seen = from >= 0 && to > from;
    for (const l of one.layers) l.visible = seen;
    if (!seen) return;
    // it is drawn ahead of the reader, and never taken back
    const goal = dense[reach].s + 1.5;
    if (one.drawn < dense[from].s) one.drawn = dense[from].s;
    one.drawn = calm ? one.total + 2 : Math.max(one.drawn, one.drawn + (goal - one.drawn) * Math.min(1, dt * 2.2));
    for (let i = 0; i < POINTS; i++) {
      const f = from + (to - from) * i / (POINTS - 1), a = Math.floor(f), k = f - a, p = dense[a], q = dense[Math.min(DENSE - 1, a + 1)];
      const before = dense[Math.max(0, a - 9)], after = dense[Math.min(DENSE - 1, a + 10)];
      const tx = after.x - before.x, ty = -(after.y - before.y), long = Math.hypot(tx, ty) || 1;
      const s = p.s + (q.s - p.s) * k;
      const ago = Math.abs(s - source.s) * 6, old = Math.min(MEMORY - 2, Math.floor(ago));
      const loud = one === lengths[0] ? (heard[old] + (heard[old + 1] - heard[old]) * (ago - old)) * Math.exp(-ago / 110) : 0;
      data.set([p.x + (q.x - p.x) * k, at + h / 2 - (p.y + (q.y - p.y) * k), p.there, s], i * 4);
      data.set([tx / long, ty / long, Math.min(1, Math.max(0, (one.drawn - s) / 2)) * Math.min(1, (one.total - s) / 1.5 + 0.02), loud], (POINTS + i) * 4);
    }
    one.path.needsUpdate = true;
    for (const l of one.layers) l.material.uniforms.time.value = now;
  }

  let last = 0, slow = 0, counted = 0, beat = 0;
  function draw(ms) {
    const dt = Math.min(0.05, (ms - last) / 1000);
    // a device that can't keep up gets a softer picture, not a jerky one
    if (last && ms - last < 200 && ++counted > 20) {
      slow = slow * 0.95 + (ms - last) * 0.05;
      if (slow > 24 && ratio > 0.8 && counted > 60) { ratio = Math.max(0.75, ratio - 0.25); counted = 0; slow = 0; renderer.setPixelRatio(ratio); renderer.setSize(w * 100, h * 100, false); }
    }
    last = ms;
    const goal = scrollY / 100 + head;
    at += (goal - at) * (calm || Math.abs(goal - at) > h * 1.5 ? 1 : 1 - Math.exp(-dt * 14));
    for (beat += dt * 60; beat >= 1; beat--) { heard.copyWithin(1, 0); heard[0] += (level - heard[0]) * 0.35; level *= 0.9; }
    for (const one of lengths) place(one, calm ? 4 : ms / 1000, dt);
    renderer.render(scene, camera);
  }
  const loop = () => renderer.setAnimationLoop(document.hidden || calm ? null : draw);
  const relay = () => { lay(); draw(performance.now()); };
  lay();
  new ResizeObserver(relay).observe(document.body);
  addEventListener('resize', relay);
  if (calm) addEventListener('scroll', () => draw(performance.now()), { passive: true });
  document.addEventListener('visibilitychange', loop);
  loop();
  document.documentElement.classList.add('silk');
}
