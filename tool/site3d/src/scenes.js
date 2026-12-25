// The 3D scenes of the site. Each one costs something only while it is seen.
import {
  BoxGeometry, CanvasTexture, CatmullRomCurve3, Color, ExtrudeGeometry, Group, InstancedMesh, MathUtils, Matrix4,
  Mesh, MeshBasicMaterial, MeshStandardMaterial, NeutralToneMapping, Object3D, PerspectiveCamera, PlaneGeometry, PMREMGenerator, Quaternion,
  Raycaster, Scene, ShaderMaterial, Shape, SRGBColorSpace, TubeGeometry, Vector2, Vector3, WebGLRenderer,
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
  const view = build({ scene, camera, pointer, still, host, canvas, redraw: () => still && draw(0) });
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
  // Not a spread: that would read the getters of `view` once and freeze them.
  return Object.defineProperties(view, Object.getOwnPropertyDescriptors({ canvas, dispose, get running() { return !!frame; }, get level() { return level; }, draw, info: renderer.info }));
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

/**
 * Lets the visitor take hold of a scene. `drag(dx, dy)` gets shares of the canvas, `tap(at)` and `hover(at)`
 * a point for the raycaster. Sideways drags are ours, a vertical swipe still scrolls the page.
 */
function touchable(canvas, { drag, tap, hover, let_go }) {
  let held = null;
  const at = (e) => { const r = canvas.getBoundingClientRect(); return new Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2); };
  canvas.style.touchAction = 'pan-y'; canvas.style.userSelect = canvas.style.webkitUserSelect = 'none';
  canvas.addEventListener('mousedown', (e) => e.preventDefault()); // a drag must not select the text around
  if (drag) canvas.style.cursor = 'grab';
  canvas.addEventListener('pointerdown', (e) => {
    if (e.button) return;
    held = { x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, moved: false };
    canvas.setPointerCapture(e.pointerId);
  });
  canvas.addEventListener('pointermove', (e) => {
    if (!held) { if (hover && e.pointerType === 'mouse') canvas.style.cursor = hover(at(e)) ? 'pointer' : drag ? 'grab' : ''; return; }
    if (!held.moved && Math.hypot(e.clientX - held.sx, e.clientY - held.sy) < 6) return;
    held.moved = true;
    if (drag) { canvas.style.cursor = 'grabbing'; drag((e.clientX - held.x) / canvas.clientWidth, (e.clientY - held.y) / canvas.clientHeight); }
    held.x = e.clientX; held.y = e.clientY;
  });
  const end = (e) => {
    if (!held) return;
    const { moved } = held;
    held = null;
    if (drag) canvas.style.cursor = 'grab';
    if (moved) let_go?.(); else if (e.type === 'pointerup') tap?.(at(e));
  };
  canvas.addEventListener('pointerup', end);
  canvas.addEventListener('pointercancel', end);
}
/** A picture as a texture. SVG covers have no size of their own, so they are drawn at a known one. */
function cover(src, done) {
  const paper = Object.assign(document.createElement('canvas'), { width: 640, height: 360 }), texture = new CanvasTexture(paper), photo = new Image();
  texture.colorSpace = SRGBColorSpace; texture.anisotropy = 4;
  photo.onload = () => { paper.getContext('2d').drawImage(photo, 0, 0, 640, 360); texture.needsUpdate = true; done?.(); };
  photo.src = src;
  return texture;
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
  return stage(host, { fov: 26, ...options }, ({ scene, camera, pointer, canvas, redraw }) => {
    const z = mark(0x07030f); // on violet the second half is black, as on Zetti's hat
    scene.add(z);
    let rx = 0, ry = 0, spin = 0, speed = 0, lean = 0, holding = false, open = 0, opened = 0;
    touchable(canvas, {
      drag(dx, dy) { holding = true; speed = clamp(dx * 9 * 40, -14, 14); spin += dx * 9; lean = clamp(lean + dy * 3, -0.9, 0.9); redraw(); },
      let_go() { holding = false; },
      tap() { open = 1; }, // the halves jump apart and come back
    });
    return {
      resize(aspect) { camera.position.z = 3.1 / Math.min(1, aspect); },
      update(dt, time) {
        rx = follow(rx, pointer.y * 0.28, 4, dt); ry = follow(ry, pointer.x * 0.5, 4, dt);
        if (!holding) {
          spin += speed * dt; speed = follow(speed, 0, 1.5, dt); lean = follow(lean, 0, 2, dt);
          // Once slow, it settles facing the page again.
          if (Math.abs(speed) < 1.2) spin = follow(spin, Math.round(spin / (Math.PI * 2)) * Math.PI * 2, 2.2, dt);
        }
        open = follow(open, 0, 2.4, dt); opened = follow(opened, open, 14, dt);
        z.rotation.set(0.16 + rx + lean + Math.sin(time * 0.6) * 0.05, -0.5 + ry + spin + Math.sin(time * 0.45) * 0.16, 0);
        z.position.y = Math.sin(time * 0.8) * 0.025;
        z.part(0.028 + 0.028 * Math.sin(time * 0.9) + opened * 0.3);
      },
    };
  });
}

/* ---------- The voice around Zetti ---------- */
export function voiceRing(host, options) {
  const COUNT = 84, RADIUS = 2.7;
  return stage(host, { fov: 30, ...options }, ({ scene, camera, still, canvas, redraw }) => {
    const bars = new InstancedMesh(new BoxGeometry(0.1, 1, 0.1).translate(0, 0.5, 0), solid(0xffffff, { roughness: 0.4 }), COUNT);
    const low = new Color(VIOLET), high = new Color(SNOW), color = new Color(), o = new Object3D();
    scene.add(bars);
    camera.position.set(0, 3.5, 9.4);
    const levels = new Float32Array(COUNT), foot = new Vector3();
    let read = null, wave = 9, spin = 0, turn = 0, push = 0;
    touchable(canvas, { drag(dx) { turn += dx * 4.5; push = clamp(dx * 60, -5, 5); redraw(); }, tap() { wave = still ? 9 : 0; } });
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
        wave += dt * 1.5; turn += push * dt; push = follow(push, 0, 2, dt); spin = follow(spin, turn + time * 0.06, 9, dt || 1);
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

/* ---------- The source engine ---------- */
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

/**
 * `names` are the app's sources in the order it tries them, `on` says which are switched on.
 * `onChange({ from, to, on })`: the stream moved (indexes, -1 for none) or a switch was turned.
 */
export function engine(host, { picture, names, on, stopped, onChange, ...options } = {}) {
  const SOURCES = names.length, SHARDS = 18;
  return stage(host, { fov: 28, ...options }, ({ scene, camera, pointer, still, redraw, canvas }) => {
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

    const face = card(2.3, 0.86, 0.16, 0.08), front = new PlaneGeometry(2.3, 0.8625);
    const lit = new Color(VIOLET), dark = new Color(NIGHT), off = new Color(0x0a0612);
    const label = (text) => {
      const paper = Object.assign(document.createElement('canvas'), { width: 512, height: 192 }), pen = paper.getContext('2d'), map = new CanvasTexture(paper);
      map.colorSpace = SRGBColorSpace; map.anisotropy = 8;
      const write = () => {
        pen.clearRect(0, 0, 512, 192);
        pen.fillStyle = '#fff'; pen.textAlign = 'center'; pen.textBaseline = 'middle'; pen.font = "700 58px 'Wix Madefor Text', sans-serif";
        pen.fillText(text, 256, 100, 460);
        map.needsUpdate = true; redraw();
      };
      write();
      document.fonts?.load("700 58px 'Wix Madefor Text'", text).then(write, () => {});
      return map;
    };
    const sources = names.map((name, i) => {
      const y = ((SOURCES - 1) / 2 - i) * 1.5, depth = [0.35, -0.6, 0.5, -0.5][i % 4], x = -4.6 + (i % 2 ? -0.45 : 0.45);
      const node = new Group(), body = new Mesh(face, solid(NIGHT, { roughness: 0.85, metalness: 0 }));
      const sign = new Mesh(front, new MeshBasicMaterial({ map: label(name), transparent: true, toneMapped: false }));
      sign.position.z = 0.075;
      node.add(body, sign); node.position.set(x, y, depth + 0.3); // in front of the glow of its own stream
      body.source = sign.source = i;
      world.add(node); upright.push(node);
      return { node, body, sign, home: node.position.clone(), flow: tube([[x, y, depth], [x + 1.9, y * 0.96, depth], [-1.75, y * 0.22, depth * 0.3], [-0.55, 0, 0], [0, 0, 0]]), light: 0, broken: 0, back: 0, on: on[i] };
    });
    const out = tube([[0, 0, 0], [1.2, 0, 0], [2.4, 0.06, 0], [3.5, 0, 0]]);
    out.head.value = 1.1;

    // What the viewer sees: it never stops.
    const paper = Object.assign(document.createElement('canvas'), { width: 640, height: 360 }), pen = paper.getContext('2d');
    const texture = new CanvasTexture(paper);
    texture.colorSpace = SRGBColorSpace; texture.anisotropy = 4;
    const photo = new Image();
    photo.onload = redraw; photo.src = picture;
    let clock = 12 * 60 + 48, painted = -1, active = Math.max(0, on.indexOf(true));
    const paint = () => {
      const now = Math.floor(clock * 15) * (active < 0 ? -1 : 1);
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
      if (active < 0) {
        pen.fillStyle = 'rgba(8,4,18,.78)'; pen.fillRect(0, 0, 640, 360);
        pen.fillStyle = '#fff'; pen.textAlign = 'center'; pen.font = "700 34px 'Wix Madefor Text', sans-serif";
        pen.fillText(stopped, 320, 190, 580); pen.textAlign = 'left';
      }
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

    let flowing = 1, turn = 0, turned = 0, rx = 0, ry = 0, tall = false;
    sources[active].flow.head.value = 1.1; sources[active].light = 1;
    const m = new Matrix4(), q = new Quaternion(), axis = new Vector3(0.6, 0.6, 0.5).normalize(), size = new Vector3(), down = new Vector3();

    const report = (from) => onChange?.({ from, to: active, on: sources.map((s) => s.on) });
    /** Lets the stream go from the active source and gives it to the next one that can carry it. */
    function move() {
      const from = active, old = sources[from];
      if (old) { old.flow.tail.value = 0.001; if (still) { old.flow.head.value = old.flow.tail.value = 0; old.light = 0; } }
      active = sources.findIndex((s) => s.on && s.back <= 0);
      const next = sources[active];
      if (next) {
        next.flow.tail.value = 0; next.flow.head.value = still ? 1.1 : 0.001;
        turn += Math.PI;
        if (still) { next.light = 1; turned = turn; }
      }
      painted = -1;
      report(from);
      redraw();
    }
    function shatter(source) {
      if (still) return;
      for (const p of pieces) {
        p.at.copy(source.home).add({ x: 1.1, y: 0, z: 0 });
        p.speed.set(Math.random() * 2.4 - 0.5, Math.random() * 2.4 - 0.7, Math.random() * 2.4 - 0.8);
        p.life = 0.7 + Math.random() * 0.5;
      }
    }
    /** The source that carries the video breaks; it is mended a few seconds later. */
    function cut() {
      const old = sources[active];
      if (!old) return false;
      old.back = still ? 0.01 : 6;
      shatter(old); move();
      return true;
    }
    function turnSource(i, value = !sources[i].on) {
      const s = sources[i];
      if (s.on === value) return;
      s.on = value; s.back = 0;
      if (!value && i === active) { shatter(s); move(); } else if (value && active < 0) move(); else { report(active); redraw(); }
    }
    const ray = new Raycaster(), targets = sources.map((s) => s.body);
    const under = (at) => { ray.setFromCamera(at, camera); return ray.intersectObjects(targets)[0]?.object.source ?? -1; };
    let near = -1;
    touchable(canvas, { hover(at) { near = under(at); return near >= 0; }, tap(at) { const i = under(at); if (i >= 0) turnSource(i); } });
    canvas.addEventListener('pointerleave', () => { near = -1; });

    return {
      cut, turnSource,
      resize(aspect) {
        tall = aspect < 1.05;
        world.rotation.z = tall ? -Math.PI / 2 : 0;
        for (const o of upright) o.rotation.z = tall ? Math.PI / 2 : 0;
        screen.position.x = tall ? 4.35 : 5.15;
        const half = Math.tan(MathUtils.degToRad(camera.fov / 2));
        // Everything fits: about 13.8 by 6 units, or the other way round.
        camera.position.z = tall ? Math.max(6 / half, 3.7 / (half * aspect)) : Math.max(3.25 / half, 7.35 / (half * aspect));
        world.position.x = tall ? 0 : -0.45; world.position.y = tall ? -0.2 : 0;
      },
      update(dt, time) {
        if (active < 0 && sources.some((s) => s.on && s.back <= 0)) move();
        if (active >= 0) clock += dt;
        paint();
        rx = follow(rx, pointer.y * 0.12, 3, dt); ry = follow(ry, pointer.x * 0.22, 3, dt);
        scene.rotation.set(0.05 + rx, (tall ? 0 : -0.1) + ry, 0);
        turned = follow(turned, turn, 6, dt);
        z.rotation.set(0, Math.sin(time * 0.5) * 0.22 + (tall ? 0 : -0.15), turned + (tall ? Math.PI / 2 : 0));
        z.part(0.02 + 0.2 * Math.abs(Math.sin(turned)) * (Math.abs(turn - turned) > 0.01 ? 1 : 0));
        out.time.value = time;
        flowing = still ? +(active >= 0) : clamp(flowing + (active >= 0 ? 1.6 : -1.2) * dt, 0, 1);
        out.head.value = 1.1 * flowing;
        sources.forEach((s, i) => {
          s.flow.time.value = time;
          const on = i === active, dim = s.on ? 0 : 1;
          if (on) s.flow.head.value = Math.min(1.1, s.flow.head.value + dt * 2.1);
          else if (s.flow.head.value > 0) {
            s.flow.tail.value += dt * 1.25;
            if (s.flow.tail.value > 1.1) s.flow.head.value = s.flow.tail.value = 0;
          }
          s.back = Math.max(0, s.back - dt);
          s.broken = follow(s.broken, s.back > 0.6 ? 1 : 0, s.back > 0.6 ? 7 : 3, dt);
          s.light = follow(s.light, on ? 1 : 0, 9, dt);
          s.body.material.color.lerpColors(dark, lit, s.light).lerp(off, Math.max(dim, s.broken) * 0.8);
          s.sign.material.color.set(on ? SNOW : LILAC).lerp(off, Math.max(dim * 0.6, s.broken * 0.75));
          s.node.position.copy(s.home);
          s.node.position.z -= s.broken * 0.7;
          s.node.position[tall ? 'x' : 'y'] += (tall ? 1 : -1) * s.broken * 0.22 + Math.sin(time * 0.9 + i * 2) * 0.04;
          s.node.rotation.x = s.broken * 0.5; s.node.rotation.y = 0.22 - s.broken * 0.55;
          s.grown = follow(s.grown ?? 0, i === near ? 1 : 0, 12, dt);
          s.node.scale.setScalar((tall ? 0.8 : 1) * (1 + s.light * 0.1 + s.grown * 0.07 - dim * 0.12));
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

/* ---------- The first frame: the old way and the engine, in real time ---------- */
/**
 * Two screens put together from pieces. The last piece lands exactly when the app showed its first frame.
 * `prepare(true)`: the engine fetches the beginning before the click. `run(old, now)`: both start, in milliseconds.
 */
export function race(host, { picture, onTime, ...options } = {}) {
  const COLS = 8, ROWS = 5, W = 3.2, H = 1.8, N = COLS * ROWS, AHEAD = 14;
  return stage(host, { fov: 28, ...options }, ({ scene, camera, pointer, still, redraw }) => {
    const map = cover(picture, redraw), world = new Group();
    scene.add(world);
    const side = solid(0x4a2bb0), back = solid(NIGHT, { roughness: 0.4 });
    const random = (seed) => { const v = Math.sin(seed * 127.1) * 43758.5453; return v - Math.floor(v); };
    const screens = [0, 1].map((which) => {
      const group = new Group();
      const frame = new Mesh(card(W + 0.16, H + 0.16, 0.1, 0.06), back);
      frame.position.z = -0.1;
      group.add(frame);
      world.add(group);
      // From the middle outwards, so that the picture is guessed early.
      const order = Array.from({ length: N }, (_, i) => i).sort((a, b) => { const d = (i) => Math.hypot((i % COLS) - 3.5, (Math.floor(i / COLS) - 2) * 1.4) + random(i + 5) * 1.2; return d(a) - d(b); });
      const tiles = order.map((cell, rank) => {
        const c = cell % COLS, r = Math.floor(cell / COLS), g = new BoxGeometry(W / COLS, H / ROWS, 0.09), uv = g.attributes.uv;
        for (let k = 0; k < uv.count; k++) uv.setXY(k, (c + uv.getX(k)) / COLS, 1 - (r + 1 - uv.getY(k)) / ROWS);
        const mesh = new Mesh(g, [side, side, side, side, new MeshBasicMaterial({ map, toneMapped: false }), side]);
        const home = new Vector3((c + 0.5) * (W / COLS) - W / 2, H / 2 - (r + 0.5) * (H / ROWS), 0);
        const a = random(rank + which * 50) * Math.PI * 2, far = 0.7 + random(rank * 3 + which) * 0.9;
        const away = new Vector3(Math.cos(a) * far * 1.15, Math.sin(a) * far * 0.7, 0.5 + random(rank * 7 + which) * 1.9);
        group.add(mesh);
        return { mesh, home, away, tilt: new Vector3(random(rank + 1) * 3 - 1.5, random(rank + 2) * 3 - 1.5, random(rank + 3) * 3 - 1.5), in: 0, start: 0 };
      });
      return { group, tiles, need: 0, done: false };
    });
    let ahead = 0, wanted = 0, since = -1, delay = 0, rx = 0, ry = 0;
    const point = new Vector3();
    return {
      prepare(value) { if (since < 0) wanted = value ? 1 : 0; },
      get prepared() { return ahead > 0.9; },
      get racing() { return since >= 0 && !screens.every((s) => s.done); },
      run(old, now) {
        screens[0].need = old; screens[1].need = now;
        // Pieces of the last run fly apart first.
        delay = screens[0].done && !still ? 0.45 : 0;
        for (const s of screens) { s.done = false; for (const t of s.tiles) t.start = t.in; }
        since = still ? 99 : 0;
        redraw();
      },
      resize(aspect) {
        const tall = aspect < 1.25, half = Math.tan(MathUtils.degToRad(camera.fov / 2));
        screens[0].group.position.set(tall ? 0 : -2.05, tall ? 1.25 : 0, 0);
        screens[1].group.position.set(tall ? 0 : 2.05, tall ? -1.25 : 0, 0);
        camera.position.z = tall ? Math.max(3.1 / half, 2.45 / (half * aspect)) : Math.max(2 / half, 4.75 / (half * aspect));
      },
      update(dt, time) {
        rx = follow(rx, pointer.y * 0.1, 3, dt); ry = follow(ry, pointer.x * 0.16, 3, dt);
        world.rotation.set(rx, ry, 0);
        ahead = still ? wanted : clamp(ahead + (wanted ? 2.2 : -2.5) * dt, 0, 1);
        if (since >= 0) since += dt;
        const run = since - delay;
        screens.forEach((s, which) => {
          s.tiles.forEach((t, i) => {
            let into = 0;
            if (since < 0) into = which && i < AHEAD ? ease(clamp(ahead * 1.6 - (i / AHEAD) * 0.6, 0, 1)) * 0.86 : 0;
            else if (run < 0) into = t.start * ease(1 - since / delay);
            else {
              const T = s.need / 1000, begin = T * 0.62 * (i / (N - 1)), long = T * 0.38;
              const from = delay ? 0 : t.start;
              into = lerp(from, 1, ease(clamp((run - begin) / long, 0, 1)));
            }
            t.in = into;
            const loose = 1 - into;
            point.copy(t.away).multiplyScalar(loose);
            t.mesh.position.copy(t.home).add(point);
            t.mesh.position.y += loose * Math.sin(time * 0.8 + i) * 0.08;
            t.mesh.rotation.set(t.tilt.x * loose, t.tilt.y * loose + Math.sin(time * 0.5 + i) * 0.12 * loose, t.tilt.z * loose);
            t.mesh.scale.setScalar(s.done ? 1 : 0.97 - loose * 0.32); // the seams close with the last piece
          });
          if (since >= 0 && !s.done) {
            const ms = clamp(run * 1000, 0, s.need);
            if (ms >= s.need) s.done = true;
            onTime?.(which, Math.round(ms), s.done);
          }
          // The finished picture answers with one short nod.
          const after = since >= 0 ? run - s.need / 1000 : -1;
          s.group.scale.setScalar(after > 0 && after < 0.5 ? 1 + 0.05 * Math.sin((after / 0.5) * Math.PI) : 1);
        });
        if (since >= 0 && screens.every((s) => s.done)) { wanted = 0; ahead = 0; }
      },
    };
  });
}

/* ---------- The shelf: what is kept on the device ---------- */
/** `pictures` stand in a ring that can be turned. `onFront(i)` tells which one looks at the visitor. */
export function shelf(host, { pictures, onFront, ...options } = {}) {
  const N = pictures.length, STEP = (Math.PI * 2) / N, RADIUS = 2.25;
  return stage(host, { fov: 30, ...options }, ({ scene, camera, pointer, still, canvas, redraw }) => {
    const ring = new Group(), body = card(2.02, 1.2, 0.12, 0.1), glass = new PlaneGeometry(1.94, 1.0912), targets = [];
    scene.add(ring);
    pictures.forEach((src, i) => {
      const node = new Group(), slab = new Mesh(body, solid(VIOLET, { roughness: 0.45 }));
      const map = cover(src, redraw);
      const face = new Mesh(glass, new MeshBasicMaterial({ map, toneMapped: false }));
      const rear = new Mesh(glass, new MeshBasicMaterial({ map, toneMapped: false, color: 0x4d3d80 }));
      face.position.z = 0.075; rear.position.z = -0.075; rear.rotation.y = Math.PI;
      node.add(slab, face, rear);
      node.position.set(Math.sin(i * STEP) * RADIUS, 0, Math.cos(i * STEP) * RADIUS);
      node.rotation.y = i * STEP;
      slab.card = face.card = rear.card = i;
      targets.push(slab);
      ring.add(node);
    });
    let turn = 0, speed = 0, goal = null, holding = false, front = -1, tilt = 0;
    const ray = new Raycaster();
    const under = (at) => { ray.setFromCamera(at, camera); return ray.intersectObjects(targets)[0]?.object.card ?? -1; };
    const show = (i) => { goal = -i * STEP; goal += Math.round((turn - goal) / (Math.PI * 2)) * Math.PI * 2; if (still) { turn = goal; redraw(); } };
    touchable(canvas, {
      drag(dx) { holding = true; goal = null; turn += dx * 4; speed = clamp(speed * 0.6 + dx * 4 * 60 * 0.4, -7, 7); redraw(); },
      let_go() { holding = false; if (still) show(front); },
      hover: (at) => under(at) >= 0,
      tap(at) { const i = under(at); if (i >= 0) show(i); },
    });
    return {
      /** One picture further, for the buttons. */
      step(by) { speed = 0; show((front + by + N) % N); },
      resize(aspect) { const k = Math.max(1, 1.35 / aspect); camera.position.set(0, 1.5 * k, 8.6 * k); camera.lookAt(0, -0.05, 0); },
      update(dt, time) {
        if (!holding && goal === null) {
          turn += speed * dt; speed = follow(speed, 0, 1.8, dt);
          if (!still && Math.abs(speed) < 0.5) show(Math.round(-turn / STEP));
        }
        if (goal !== null) turn = follow(turn, goal, 6, dt);
        tilt = follow(tilt, pointer.y * 0.08, 3, dt);
        ring.rotation.set(tilt, turn + (holding ? 0 : Math.sin(time * 0.5) * 0.05), 0);
        ring.children.forEach((node, i) => {
          const facing = Math.cos(i * STEP + turn);
          node.scale.setScalar(1 + 0.22 * Math.max(0, facing) ** 3);
          node.position.y = Math.sin(time * 0.9 + i * 1.7) * 0.035;
        });
        const now = ((Math.round(-turn / STEP) % N) + N) % N;
        if (now !== front) { front = now; onFront?.(front); }
      },
    };
  });
}
