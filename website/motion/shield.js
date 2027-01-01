// "What you say stays with you": words circle a phone, and a shield sends back any that try to leave.
import { gsap } from 'gsap';
import { AdditiveBlending, AmbientLight, Color, DirectionalLight, Group, IcosahedronGeometry, InstancedMesh, LineSegments, Matrix4, Mesh, MeshBasicMaterial, MeshStandardMaterial, PointLight, Quaternion, ShaderMaterial, SphereGeometry, Vector3, WireframeGeometry } from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { calm, play, stage } from './stage.js';

const COUNT = 260, SHELL = 2;
const random = (seed => () => (seed = (seed * 16807) % 2147483647) / 2147483647)(5);

export function shield(section) {
  const box = section.querySelector('.orbit'), button = section.querySelector('#leave'), status = section.querySelector('#kept');
  const world = new Group(), phone = new Group();
  const view = stage(box, { tick, resize: () => world.scale.setScalar(Math.min(view.w, view.h) / 2 / (SHELL + 0.25)) });
  const { scene } = view;
  const light = new DirectionalLight('#ffffff', 2.2);
  light.position.set(-3, 4, 5);
  const warm = new PointLight('#f3ad5a', 3, 8);
  warm.position.set(0, 0, 1.3);
  scene.add(new AmbientLight('#ffffff', 0.7), light, world);
  world.add(phone, warm);

  // the phone, with the sound bars of Saylet's logo
  const part = (w, h, d, r, material, z = 0) => {
    const mesh = new Mesh(new RoundedBoxGeometry(w, h, d, 5, r), material);
    mesh.position.z = z;
    phone.add(mesh);
    return mesh;
  };
  part(0.98, 1.9, 0.15, 0.07, new MeshStandardMaterial({ color: '#4b4945', roughness: 0.35, metalness: 0.5 }));
  part(0.88, 1.8, 0.04, 0.02, new MeshStandardMaterial({ color: '#f5f4f1', roughness: 0.6 }), 0.066);
  const bars = [0.24, 0.5, 0.8, 0.42, 0.62].map((tall, i) => {
    const bar = part(0.075, tall, 0.05, 0.024, new MeshBasicMaterial({ color: i === 4 ? '#f3ad5a' : '#1a1a1a' }), 0.1);
    bar.position.x = (i - 2) * 0.14;
    return bar;
  });

  const beads = new InstancedMesh(new SphereGeometry(0.026, 10, 8), new MeshBasicMaterial(), COUNT);
  const tints = ['#f3ad5a', '#f3ad5a', '#ffd9a6', '#f1e2fd'].map(c => new Color(c));
  const dots = Array.from({ length: COUNT }, (_, i) => {
    beads.setColorAt(i, tints[i % 4]);
    const axis = new Vector3(random() - 0.5, 1.6, random() - 0.5).normalize();
    const start = new Vector3().randomDirection().cross(axis).normalize();
    return { axis, start, r: 0.95 + random() * 0.55, lift: (random() - 0.5) * 1.3, speed: 0.25 + random() * 0.45, out: 0, size: 0.6 + random() * 0.9, wait: random() };
  });
  world.add(beads);

  const shell = new LineSegments(new WireframeGeometry(new IcosahedronGeometry(SHELL, 5)), new ShaderMaterial({
    transparent: true, depthWrite: false, blending: AdditiveBlending,
    uniforms: { hit: { value: 0 }, glow: { value: 0 } },
    vertexShader: 'varying vec3 p; varying vec3 n; varying vec3 v; void main(){p=normalize(position);n=normalize(normalMatrix*p);vec4 m=modelViewMatrix*vec4(position,1.);v=normalize(-m.xyz);gl_Position=projectionMatrix*m;}',
    fragmentShader: `varying vec3 p; varying vec3 n; varying vec3 v; uniform float hit; uniform float glow;
      void main(){ float rim=pow(1.-abs(dot(n,v)),2.5);
        float wave=sin(p.x*9.+hit*14.)*sin(p.y*8.-hit*11.)*sin(p.z*9.+hit*9.);
        float lit=glow*smoothstep(-.1,.7,wave);
        gl_FragColor=vec4(mix(vec3(.95,.89,.99),vec3(.95,.68,.35),lit),.05+rim*.28+lit*.75); }`,
  }));
  world.add(shell);

  const spot = new Vector3(), turn = new Quaternion(), matrix = new Matrix4(), size = new Vector3();
  const time = { at: 3 };
  function tick(now, dt) {
    if (!calm) time.at += dt;
    const t = time.at;
    dots.forEach((d, i) => {
      turn.setFromAxisAngle(d.axis, t * d.speed);
      spot.copy(d.start).applyQuaternion(turn).multiplyScalar(d.r);
      spot.y += d.lift * (1 - Math.abs(d.out));
      if (d.out > 0) spot.setLength(spot.length() + (SHELL - 0.05 - spot.length()) * d.out); // towards the shield
      else if (d.out < 0) spot.multiplyScalar(1 + d.out); // back into the phone
      matrix.compose(spot, turn, size.setScalar(d.size * (d.out < 0 ? 1 + d.out * 0.8 : 1)));
      beads.setMatrixAt(i, matrix);
    });
    beads.instanceMatrix.needsUpdate = true;
    if (!calm) bars.forEach((b, i) => { b.scale.y = 0.72 + 0.28 * Math.sin(t * 5 + i * 1.7); });
    const soft = Math.min(1, dt * 4);
    phone.rotation.y += (Math.sin(t * 0.5) * 0.35 - 0.25 + view.pointer.x * 0.12 - phone.rotation.y) * soft;
    phone.rotation.x += (0.08 - view.pointer.y * 0.08 - phone.rotation.x) * soft;
    shell.rotation.y = t * 0.06;
  }

  let show;
  button.addEventListener('click', () => {
    if (show?.isActive()) return;
    status.textContent = '';
    const { hit, glow } = shell.material.uniforms;
    hit.value = 0;
    show = gsap.timeline();
    for (const d of dots) {
      show.to(d, { out: 1, duration: 0.42, ease: 'power3.in' }, d.wait * 0.5)
        .to(d, { out: -0.95, duration: 0.7, ease: 'power2.out' }, d.wait * 0.5 + 0.42)
        .to(d, { out: 0, duration: 1.3, ease: 'power2.inOut' }, 2 + d.wait * 0.5);
    }
    show.to(glow, { value: 1, duration: 0.25 }, 0.4).to(glow, { value: 0, duration: 1.1 }, 1)
      .to(hit, { value: 1, duration: 1.7, ease: 'power1.out' }, 0.4)
      .fromTo(world.rotation, { z: 0 }, { z: 0.05, duration: 0.07, repeat: 5, yoyo: true }, 0.45)
      .call(() => { status.textContent = 'Nothing got out.'; }, null, 1.3);
    play(show);
    if (calm) status.textContent = 'Nothing got out.';
  });
  view.start();
  box.classList.add('three');
  button.hidden = false;
}
