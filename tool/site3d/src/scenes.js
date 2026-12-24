// The 3D scenes of the site. Each one costs something only while it is seen.
import {
  BoxGeometry, CanvasTexture, CatmullRomCurve3, Color, ExtrudeGeometry, Group, InstancedMesh, MathUtils, Matrix4,
  Mesh, MeshBasicMaterial, MeshStandardMaterial, NeutralToneMapping, Object3D, PerspectiveCamera, PMREMGenerator, Quaternion,
  Scene, ShaderMaterial, Shape, SRGBColorSpace, TubeGeometry, Vector3, WebGLRenderer,
} from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';

const SNOW = 0xf7f4ff, VIOLET = 0x6a3bf5, LILAC = 0xc8b5ff, NIGHT = 0x181127;
const { clamp, lerp } = MathUtils;
const ease = (x) => (x < 0.5 ? 4 * x * x * x : 1 - (-2 * x + 2) ** 3 / 2);
/** Moves `from` towards `to` at the same pace on every screen. */
const follow = (from, to, speed, dt) => lerp(from, to, 1 - Math.exp(-speed * dt));

/**
 * A canvas inside `host` with one scene. `build` returns { update(dt, time), resize(aspect) }.
 * With `still` nothing moves by itself: a frame is drawn only when asked for.
 */
function stage(host, { fov, still, onLost }, build) {
  const renderer = new WebGLRenderer({ alpha: true, antialias: true, powerPreference: 'low-power', failIfMajorPerformanceCaveat: true });
  renderer.toneMapping = NeutralToneMapping;
  const canvas = renderer.domElement;
  canvas.className = 'scene-canvas';
  const scene = new Scene(), camera = new PerspectiveCamera(fov, 1, 0.1, 80);
  const pmrem = new PMREMGenerator(renderer);
  scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.03).texture;
  pmrem.dispose();
  const pointer = { x: 0, y: 0 };
  const view = build({ scene, camera, pointer, still, host, redraw: () => still && draw(0) });
  let level = 0, time = 0, frame = 0, last = 0, seen = false, dead = false, late = [];
  const draw = (dt) => { time += dt; view.update(dt, time); renderer.render(scene, camera); };
  const resize = () => {
    const { clientWidth: w, clientHeight: h } = host;
    if (!w || !h) return;
    renderer.setPixelRatio(level ? 1 : Math.min(devicePixelRatio || 1, 2));
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    view.resize?.(w / h);
    camera.updateProjectionMatrix();
    draw(0);
  };
  // A device that cannot keep up gets fewer pixels, then the plain picture.
  const judge = (gap) => {
    if (gap > 400 || late.push(gap) < 90) return;
    const typical = late.sort((a, b) => a - b)[45];
    late = [];
    if (!level && typical > 26) { level = 1; resize(); } else if (level && typical > 70) { dispose(); onLost?.(); }
  };
  const tick = (now) => {
    frame = requestAnimationFrame(tick);
    if (now - last < (level ? 31 : 15)) return;
    if (last) judge(now - last);
    draw(last ? Math.min((now - last) / 1000, 0.1) : 0);
    last = now;
  };
  const sync = () => {
    const run = seen && !still && !document.hidden && !dead;
    if (run && !frame) { last = 0; late = []; frame = requestAnimationFrame(tick); }
    if (!run && frame) { cancelAnimationFrame(frame); frame = 0; }
  };
  const inView = new IntersectionObserver(([e]) => { seen = e.isIntersecting; sync(); }), sized = new ResizeObserver(resize);
  const move = (e) => { pointer.x = (e.clientX / innerWidth) * 2 - 1; pointer.y = (e.clientY / innerHeight) * 2 - 1; };
  function dispose() {
    if (dead) return;
    dead = true; sync();
    inView.disconnect(); sized.disconnect();
    removeEventListener('pointermove', move);
    document.removeEventListener('visibilitychange', sync);
    canvas.remove(); renderer.dispose();
  }
  canvas.addEventListener('webglcontextlost', () => { dispose(); onLost?.(); });
  if (!still) addEventListener('pointermove', move, { passive: true });
  document.addEventListener('visibilitychange', sync);
  host.append(canvas);
  resize();
  inView.observe(host); sized.observe(host);
  return { ...view, canvas, dispose, get running() { return !!frame; }, get level() { return level; }, draw, info: renderer.info };
}

const solid = (color, more) => new MeshStandardMaterial({ color, roughness: 0.3, metalness: 0.05, ...more });

function plate(points, depth, bevel) {
  const shape = new Shape();
  points.forEach(([x, y], i) => (i ? shape.lineTo(x, y) : shape.moveTo(x, y)));
  shape.closePath();
  const g = new ExtrudeGeometry(shape, { depth, bevelSize: bevel, bevelThickness: bevel, bevelOffset: -bevel, bevelSegments: 4 });
  return g.translate(0, 0, -depth / 2);
}
function card(w, h, r, depth) {
  const s = new Shape(), x = w / 2, y = h / 2;
  s.moveTo(-x + r, -y).lineTo(x - r, -y).quadraticCurveTo(x, -y, x, -y + r).lineTo(x, y - r).quadraticCurveTo(x, y, x - r, y)
    .lineTo(-x + r, y).quadraticCurveTo(-x, y, -x, y - r).lineTo(-x, -y + r).quadraticCurveTo(-x, -y, -x + r, -y);
  return new ExtrudeGeometry(s, { depth, bevelSize: 0.02, bevelThickness: 0.02, bevelSegments: 3, curveSegments: 10 }).translate(0, 0, -depth / 2);
}

/** The mark, one unit wide: the same outline as tool/brand/generate.mjs. */
function mark(second = VIOLET) {
  const top = [[0, 0], [100, 0], [0, 91.2], [0, 66.5], [43.2, 27.1], [0, 27.1]].map(([x, y]) => [x / 100 - 0.5, 0.5 - y / 100]);
  const g = new Group();
  g.top = new Mesh(plate(top, 0.17, 0.016), solid(SNOW));
  g.bottom = new Mesh(plate(top.map(([x, y]) => [-x, -y]), 0.17, 0.016), solid(second));
  g.add(g.top, g.bottom);
  // The halves slide along the cut between them.
  g.part = (by) => { g.top.position.set(by * 0.74, by * 0.675, by * 0.3); g.bottom.position.set(-by * 0.74, -by * 0.675, -by * 0.3); };
  return g;
}

/* ---------- The mark behind the devices ---------- */
export function heroMark(host, options) {
  return stage(host, { fov: 26, ...options }, ({ scene, camera, pointer }) => {
    const z = mark(0x07030f); // on violet the second half is black, as on Zetti's hat
    scene.add(z);
    camera.position.z = 3.1;
    let rx = 0, ry = 0;
    return {
      resize(aspect) { camera.position.z = 3.1 / Math.min(1, aspect); },
      update(dt, time) {
        rx = follow(rx, pointer.y * 0.28, 4, dt); ry = follow(ry, pointer.x * 0.5, 4, dt);
        z.rotation.set(0.16 + rx + Math.sin(time * 0.6) * 0.05, -0.5 + ry + Math.sin(time * 0.45) * 0.16, 0);
        z.position.y = Math.sin(time * 0.8) * 0.025;
        z.part(0.028 + 0.028 * Math.sin(time * 0.9));
      },
    };
  });
}

/* ---------- The voice around Zetti ---------- */
export function voiceRing(host, options) {
  const COUNT = 84, RADIUS = 2.7;
  return stage(host, { fov: 30, ...options }, ({ scene, camera, still }) => {
    const bars = new InstancedMesh(new BoxGeometry(0.1, 1, 0.1).translate(0, 0.5, 0), solid(0xffffff, { roughness: 0.4 }), COUNT);
    const low = new Color(VIOLET), high = new Color(SNOW), color = new Color(), o = new Object3D();
    scene.add(bars);
    camera.position.set(0, 3.5, 9.4);
    const levels = new Float32Array(COUNT), foot = new Vector3();
    let read = null, wave = 9, spin = 0, turn = 0;
    return {
      /** `source` fills an array of 0..1 loudnesses, or is null for silence. */
      listen(source) { read = source; },
      /** Another language: a wave runs round the ring. */
      change() { wave = still ? 9 : 0; turn += Math.PI / 3; },
      resize(aspect) {
        const k = Math.max(1, 1.32 / aspect);
        camera.position.set(0, 3.5 * k, 9.4 * k);
        camera.lookAt(0, 0.75, 0);
        camera.updateMatrixWorld(); camera.updateProjectionMatrix();
        foot.set(0, 0, 0).project(camera);
        host.parentElement.style.setProperty('--floor', `${(foot.y * 0.5 + 0.5) * 100}%`);
      },
      update(dt, time) {
        wave += dt * 1.5; spin = follow(spin, turn + time * 0.06, 3, dt || 1);
        const loud = read?.();
        for (let i = 0; i < COUNT; i++) {
          const half = i < COUNT / 2 ? i : COUNT - 1 - i; // the same on both sides
          const quiet = 0.16 + 0.12 * (1 + Math.sin(i * 0.45 + time * 1.7)) + 0.05 * Math.sin(i * 1.7 - time);
          const from = Math.abs(half / (COUNT / 2) - wave);
          const goal = Math.max(quiet, loud ? 1.5 * loud[Math.floor((half / (COUNT / 2)) * loud.length)] : 0, from < 0.16 ? 1.3 * (1 - from / 0.16) : 0);
          levels[i] = still ? goal : follow(levels[i], goal, goal > levels[i] ? 26 : 8, dt);
          const a = (i / COUNT) * Math.PI * 2 + spin;
          o.position.set(Math.sin(a) * RADIUS, 0, Math.cos(a) * RADIUS);
          o.rotation.y = a;
          o.scale.set(1, Math.max(levels[i], 0.05), 1);
          o.updateMatrix();
          bars.setMatrixAt(i, o.matrix);
          bars.setColorAt(i, color.lerpColors(low, high, clamp(levels[i] / 1.1, 0, 1)));
        }
        bars.instanceMatrix.needsUpdate = true; bars.instanceColor.needsUpdate = true;
      },
    };
  });
}

/* ---------- The engine to come ---------- */
const FLOW = {
  vertexShader: 'varying vec2 at; void main() { at = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
  // Light runs from `tail` to `head`; a cut stream drains instead of vanishing.
  fragmentShader: `
    uniform float time, head, tail, length, soft; varying vec2 at;
    void main() {
      float alive = smoothstep(tail - 0.04, tail, at.x) * (1.0 - smoothstep(head - 0.04, head, at.x)) * step(0.001, head);
      float beat = pow(0.5 + 0.5 * sin((at.x * length - time * 2.6) * 6.2832), 5.0);
      vec3 violet = vec3(0.48, 0.30, 1.0), snow = vec3(0.97, 0.955, 1.0);
      float a = soft > 0.0 ? alive * (0.10 + 0.22 * beat) : mix(0.20, 0.75 + 0.25 * beat, alive);
      gl_FragColor = vec4(mix(violet, snow, alive * beat * (1.0 - soft * 0.6)), a);
    }`,
};

export function engine(host, { picture, onCut, ...options } = {}) {
  const SOURCES = 5, SHARDS = 18;
  return stage(host, { fov: 28, ...options }, ({ scene, camera, pointer, still, redraw }) => {
    const world = new Group();
    scene.add(world);
    const upright = []; // what must not lie down on a tall screen

    const z = mark();
    z.scale.setScalar(1.75);
    world.add(z);

    const tube = (points) => {
      const curve = new CatmullRomCurve3(points.map((p) => new Vector3(...p)));
      const uniforms = { time: { value: 0 }, head: { value: 0 }, tail: { value: 0 }, length: { value: curve.getLength() * 0.55 } };
      for (const [radius, soft] of [[0.035, 0], [0.13, 1]]) {
        world.add(new Mesh(new TubeGeometry(curve, 90, radius, 10), new ShaderMaterial({ ...FLOW, transparent: true, depthWrite: false, uniforms: { ...uniforms, soft: { value: soft } } })));
      }
      return uniforms;
    };

    const face = card(1.3, 0.76, 0.12, 0.08), triangle = plate([[-0.11, 0.15], [0.16, 0], [-0.11, -0.15]], 0.04, 0.01);
    const lit = new Color(VIOLET), dark = new Color(NIGHT), off = new Color(0x0a0612);
    const sources = Array.from({ length: SOURCES }, (_, i) => {
      const y = (2 - i) * 1.18, depth = [-0.9, 0.35, -0.2, 0.7, -0.7][i], x = -5.1 + Math.abs(2 - i) * 0.35;
      const node = new Group(), body = new Mesh(face, solid(NIGHT, { roughness: 0.85, metalness: 0 })), sign = new Mesh(triangle, solid(LILAC));
      sign.position.z = 0.09;
      node.add(body, sign); node.position.set(x, y, depth);
      world.add(node); upright.push(node);
      return { node, body, sign, home: node.position.clone(), flow: tube([[x + 0.66, y, depth], [x + 1.7, y * 0.96, depth], [-1.75, y * 0.22, depth * 0.3], [-0.55, 0, 0], [0, 0, 0]]), light: 0, broken: 0, back: 0 };
    });
    const out = tube([[0, 0, 0], [1.2, 0, 0], [2.4, 0.06, 0], [3.5, 0, 0]]);
    out.head.value = 1.1;

    // What the viewer sees: it never stops.
    const paper = Object.assign(document.createElement('canvas'), { width: 640, height: 360 }), pen = paper.getContext('2d');
    const texture = new CanvasTexture(paper);
    texture.colorSpace = SRGBColorSpace; texture.anisotropy = 4;
    const photo = new Image();
    photo.onload = redraw; photo.src = picture;
    let clock = 12 * 60 + 48, painted = -1;
    const paint = () => {
      const now = Math.floor(clock * 15);
      if (now === painted && !still) return;
      painted = now;
      pen.fillStyle = '#181127'; pen.fillRect(0, 0, 640, 360);
      if (photo.naturalWidth) pen.drawImage(photo, -24 + 20 * Math.sin(clock * 0.25), -14, 688, 387);
      const shade = pen.createLinearGradient(0, 240, 0, 360);
      shade.addColorStop(0, 'rgba(0,0,0,0)'); shade.addColorStop(1, 'rgba(0,0,0,.85)');
      pen.fillStyle = shade; pen.fillRect(0, 240, 640, 120);
      pen.fillStyle = 'rgba(255,255,255,.3)'; pen.fillRect(26, 326, 588, 8);
      const done = 0.2 + ((clock - 768) % 300) / 420;
      pen.fillStyle = '#8a5bff'; pen.fillRect(26, 326, 588 * done, 8);
      pen.fillStyle = '#fff'; pen.beginPath(); pen.arc(26 + 588 * done, 330, 10, 0, 7); pen.fill();
      pen.font = "700 26px 'Wix Madefor Text', sans-serif";
      pen.fillText(`${Math.floor(clock / 60)}:${String(Math.floor(clock % 60)).padStart(2, '0')}`, 26, 306);
      texture.needsUpdate = true;
    };
    const screen = new Group(), glass = new Mesh(new BoxGeometry(3.36, 1.89, 0.001), new MeshBasicMaterial({ map: texture, toneMapped: false }));
    glass.position.z = 0.09;
    screen.add(new Mesh(card(3.5, 2.03, 0.1, 0.1), solid(NIGHT, { roughness: 0.25 })), glass);
    screen.position.set(5.15, 0, 0.1);
    world.add(screen); upright.push(screen);

    const shards = new InstancedMesh(new BoxGeometry(0.09, 0.05, 0.05), solid(LILAC), SHARDS);
    const pieces = Array.from({ length: SHARDS }, () => ({ at: new Vector3(), speed: new Vector3(), life: 0 }));
    shards.frustumCulled = false;
    world.add(shards);

    let active = 2, turn = 0, turned = 0, rx = 0, ry = 0, tall = false;
    sources[active].flow.head.value = 1.1; sources[active].light = 1;
    const m = new Matrix4(), q = new Quaternion(), axis = new Vector3(0.6, 0.6, 0.5).normalize(), size = new Vector3(), down = new Vector3();

    function cut() {
      const old = sources[active], from = active;
      const free = sources.map((_, i) => i).filter((i) => i !== from && sources[i].back <= 0);
      if (!free.length) return false;
      active = free[Math.floor(Math.random() * free.length)];
      const next = sources[active];
      old.back = 5; old.flow.tail.value = 0.001;
      next.flow.tail.value = 0; next.flow.head.value = 0.001;
      turn += Math.PI;
      if (still) {
        old.flow.head.value = old.flow.tail.value = 0; old.light = 0; old.back = 0;
        next.flow.head.value = 1.1; next.light = 1; turned = turn;
        redraw();
      } else {
        for (const p of pieces) {
          p.at.copy(old.home).add({ x: 0.75, y: 0, z: 0 });
          p.speed.set(Math.random() * 2.4 - 0.5, Math.random() * 2.4 - 0.7, Math.random() * 2.4 - 0.8);
          p.life = 0.7 + Math.random() * 0.5;
        }
      }
      onCut?.(from + 1, active + 1);
      return true;
    }

    return {
      cut,
      resize(aspect) {
        tall = aspect < 1.05;
        world.rotation.z = tall ? -Math.PI / 2 : 0;
        for (const o of upright) o.rotation.z = tall ? Math.PI / 2 : 0;
        screen.position.x = tall ? 4.35 : 5.15;
        const half = Math.tan(MathUtils.degToRad(camera.fov / 2));
        // Everything fits: about 13.8 by 6 units, or the other way round.
        camera.position.z = tall ? Math.max(5.9 / half, 3.3 / (half * aspect)) : Math.max(3.25 / half, 7.35 / (half * aspect));
        world.position.x = tall ? 0 : -0.45; world.position.y = tall ? -0.2 : 0;
      },
      update(dt, time) {
        clock += dt; paint();
        rx = follow(rx, pointer.y * 0.12, 3, dt); ry = follow(ry, pointer.x * 0.22, 3, dt);
        scene.rotation.set(0.05 + rx, (tall ? 0 : -0.1) + ry, 0);
        turned = follow(turned, turn, 6, dt);
        z.rotation.set(0, Math.sin(time * 0.5) * 0.22 + (tall ? 0 : -0.15), turned + (tall ? Math.PI / 2 : 0));
        z.part(0.02 + 0.2 * Math.abs(Math.sin(turned)) * (Math.abs(turn - turned) > 0.01 ? 1 : 0));
        out.time.value = time;
        sources.forEach((s, i) => {
          s.flow.time.value = time;
          const on = i === active;
          if (on) s.flow.head.value = Math.min(1.1, s.flow.head.value + dt * 2.1);
          else if (s.flow.head.value > 0) {
            s.flow.tail.value += dt * 1.25;
            if (s.flow.tail.value > 1.1) s.flow.head.value = s.flow.tail.value = 0;
          }
          s.back = Math.max(0, s.back - dt);
          s.broken = follow(s.broken, s.back > 0.6 ? 1 : 0, s.back > 0.6 ? 7 : 3, dt);
          s.light = follow(s.light, on ? 1 : 0, 9, dt);
          s.body.material.color.lerpColors(dark, lit, s.light).lerp(off, s.broken * 0.8);
          s.sign.material.color.set(on ? SNOW : LILAC).lerp(off, s.broken * 0.75);
          s.node.position.copy(s.home);
          s.node.position.z -= s.broken * 0.7;
          s.node.position[tall ? 'x' : 'y'] += (tall ? 1 : -1) * s.broken * 0.22 + Math.sin(time * 0.9 + i * 2) * 0.04;
          s.node.rotation.x = s.broken * 0.5; s.node.rotation.y = 0.22 - s.broken * 0.55;
          s.node.scale.setScalar((tall ? 0.78 : 1) * (1 + s.light * 0.12));
        });
        screen.rotation.y = tall ? 0 : -0.3 + Math.sin(time * 0.4) * 0.03;
        down.set(tall ? 5 : 0, tall ? 0 : -5, 0);
        pieces.forEach((p, i) => {
          if (p.life > 0) { p.life -= dt; p.speed.addScaledVector(down, dt); p.at.addScaledVector(p.speed, dt); }
          q.setFromAxisAngle(axis, i + p.life * 9);
          shards.setMatrixAt(i, m.compose(p.at, q, size.setScalar(Math.max(0, Math.min(1, p.life * 2.5)))));
        });
        shards.instanceMatrix.needsUpdate = true;
      },
      get active() { return active + 1; }, get clock() { return clock; },
    };
  });
}
