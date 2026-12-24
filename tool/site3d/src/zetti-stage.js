import {
  AnimationMixer, Color, DoubleSide, NumberKeyframeTrack, PerspectiveCamera, Scene, ShaderMaterial,
  Vector3, WebGLRenderer, LoopOnce, NeutralToneMapping,
} from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { ZettiAnimator } from './animator.js';

const VERTEX = `
  #include <common>
  #include <morphtarget_pars_vertex>
  #include <skinning_pars_vertex>
  varying vec3 vN; varying vec3 vV; varying vec2 vUv0;
  void main() {
    vUv0 = uv;
    #include <beginnormal_vertex>
    #include <morphinstance_vertex>
    #include <morphnormal_vertex>
    #include <skinbase_vertex>
    #include <skinnormal_vertex>
    #include <begin_vertex>
    #include <morphtarget_vertex>
    #include <skinning_vertex>
    vec4 world = modelMatrix * vec4(transformed, 1.0);
    vN = mat3(modelMatrix) * objectNormal;
    vV = cameraPosition - world.xyz;
    gl_Position = projectionMatrix * viewMatrix * world;
  }`;

// The approved studio light, the same closed form the app uses (zetti.fmat).
const FRAGMENT = `
  uniform vec3 baseColor, emissive; uniform float glow, metallic, roughness; uniform sampler2D map; uniform bool hasMap;
  uniform float opacity;
  varying vec3 vN; varying vec3 vV; varying vec2 vUv0;
  float softbox(vec3 r, vec3 d, float s, float b) { return smoothstep(s - b, s + b, dot(r, d)); }
  void main() {
    vec4 tex = hasMap ? texture2D(map, vUv0) : vec4(1.0);
    #ifdef HALO
      gl_FragColor = vec4(baseColor * tex.rgb + emissive * glow * tex.rgb, tex.a * opacity);
    #else
    vec3 n = normalize(vN), v = normalize(vV);
    if (dot(n, v) < 0.0) n = -n;
    vec3 albedo = baseColor * tex.rgb, r = reflect(-v, n);
    vec3 key = normalize(vec3(-0.55, 0.75, 0.75)), fill = normalize(vec3(0.85, 0.25, 0.60));
    float diffuse = 0.95 * max(dot(n, key) * 0.8 + 0.2, 0.0) + 0.45 * max(dot(n, fill), 0.0) + 0.36 + 0.24 * n.y;
    float blur = 0.03 + 0.5 * roughness * roughness, gloss = 1.0 - 0.75 * roughness;
    float env = 0.16 + 0.34 * smoothstep(-0.5, 0.9, r.y)
      + 2.4 * gloss * softbox(r, key, 0.90, blur) + 0.9 * gloss * softbox(r, fill, 0.94, blur);
    float fresnel = pow(1.0 - max(dot(n, v), 0.0), 4.0);
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    vec3 spec = (f0 + (1.0 - f0) * fresnel * gloss * 0.55) * env;
    vec3 rim = vec3(0.55, 0.62, 0.95) * 0.10 * gloss * fresnel * (0.4 + 0.6 * max(n.y, 0.0));
    gl_FragColor = vec4(albedo * (1.0 - metallic) * diffuse + spec + rim + emissive * glow, 1.0);
    #endif
    #include <tonemapping_fragment>
    #include <colorspace_fragment>
  }`;

function toy(m) {
  const halo = m.transparent;
  const out = new ShaderMaterial({
    vertexShader: VERTEX, fragmentShader: FRAGMENT, side: DoubleSide,
    transparent: halo, depthWrite: !halo, defines: halo ? { HALO: 1 } : {},
    uniforms: {
      baseColor: { value: m.color ?? new Color(1, 1, 1) }, emissive: { value: m.emissive ?? new Color(0) },
      glow: { value: m.emissiveIntensity ?? 1 }, metallic: { value: m.metalness ?? 0 },
      roughness: { value: m.roughness ?? 0.5 }, opacity: { value: m.opacity },
      map: { value: m.map ?? m.emissiveMap ?? null }, hasMap: { value: !!(m.map ?? m.emissiveMap) },
    },
  });
  out.name = m.name;
  // The mixer animates a plain property; the uniform follows it.
  Object.defineProperty(out, 'emissiveIntensity', {
    get() { return out.uniforms.glow.value; }, set(v) { out.uniforms.glow.value = v; },
  });
  return out;
}

/** The .gz copy is 3x smaller and needs no extra decoder library. */
async function fetchModel(url) {
  const packed = url.startsWith('data:application/gzip') || (!url.startsWith('data:') && typeof DecompressionStream !== 'undefined');
  const res = await fetch(packed && !url.startsWith('data:') ? url.replace(/(?=\?|$)/, '.gz') : url);
  if (!res.ok) throw new Error('model ' + res.status);
  return packed ? new Response(res.body.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer() : res.arrayBuffer();
}

/** Core glow is stored as KHR_animation_pointer, which three.js does not read. */
async function addGlow(gltf, meshes) {
  const { json } = gltf.parser;
  for (const [i, anim] of json.animations.entries()) {
    for (const channel of anim.channels) {
      const pointer = channel.target.extensions?.KHR_animation_pointer?.pointer;
      const index = /materials\/(\d+)\//.exec(pointer ?? '')?.[1];
      if (index === undefined) continue;
      const mesh = meshes.find((m) => m.material.name === json.materials[index].name);
      const s = anim.samplers[channel.sampler];
      const [t, v] = await Promise.all([s.input, s.output].map((a) => gltf.parser.getDependency('accessor', a)));
      gltf.animations[i].tracks.push(new NumberKeyframeTrack(`${mesh.uuid}.material.emissiveIntensity`, [...t.array], [...v.array]));
      mesh.name = mesh.name || mesh.uuid;
    }
  }
}

export function canRender3D() {
  if (navigator.connection?.saveData) return false;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return false;
  try { return !!document.createElement('canvas').getContext('webgl2'); } catch { return false; }
}

/**
 * Puts a live Zetti into `host`. The markup already inside `host` (the picture)
 * stays as the fallback and is hidden only once the first 3D frame is drawn.
 */
export async function createZetti(host, { model, sleepAfter = 60, ambient = true, onStart, onLoop, onLost, onFrame } = {}) {
  if (!canRender3D()) return null;
  const canvas = document.createElement('canvas');
  Object.assign(canvas.style, { position: 'absolute', inset: '-25%', width: '150%', height: '150%', pointerEvents: 'none', opacity: 0, transition: 'opacity .25s' });
  let renderer;
  try {
    renderer = new WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'low-power', failIfMajorPerformanceCaveat: true });
  } catch { return null; }
  try {
    renderer.toneMapping = NeutralToneMapping;
    const gltf = await new GLTFLoader().parseAsync(await fetchModel(model), '');
    const meshes = [];
    gltf.scene.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; meshes.push(o); } });
    await addGlow(gltf, meshes);
    const made = new Map();
    for (const m of meshes) {
      if (!made.has(m.material)) made.set(m.material, toy(m.material));
      m.material = made.get(m.material);
    }
    const scene = new Scene().add(gltf.scene);
    const camera = new PerspectiveCamera((0.383 * 180) / Math.PI, 1, 0.1, 20);
    camera.position.set(0, 0.585, 4); // feet rest on the bottom edge of the host
    camera.lookAt(new Vector3(0, 0.51, 0));
    const mixer = new AnimationMixer(gltf.scene);
    const ball = gltf.scene.getObjectByName('Zetti_Ball');
    const actions = {};
    for (const clip of gltf.animations) {
      const action = mixer.clipAction(clip);
      action.setLoop(LoopOnce);
      action.clampWhenFinished = true;
      actions[clip.name] = {
        duration: clip.duration,
        set(time, weight) {
          if (weight <= 0) { action.stop(); return; }
          if (!action.isScheduled()) action.play();
          action.paused = true;
          action.enabled = true;
          action.time = Math.min(time, clip.duration);
          action.weight = weight;
        },
      };
    }
    const animator = new ZettiAnimator(actions, { ambient, sleepAfter, onStart, onLoop });

    // 0: full quality; 1: a weak GPU gets one pixel per point and 30 fps.
    let level = 0;
    const resize = () => {
      const size = Math.round(host.clientWidth * 1.5);
      renderer.setPixelRatio(level ? 1 : Math.min(devicePixelRatio || 1, 2));
      if (size) renderer.setSize(size, size, false);
    };
    resize();
    host.append(canvas);
    const draw = (dt) => {
      animator.advance(dt);
      onFrame?.(dt);
      mixer.update(0);
      if (ball) ball.visible = animator.current === 'football';
      renderer.render(scene, camera);
    };
    await renderer.compileAsync(scene, camera);
    draw(0);
    canvas.style.opacity = 1;
    const picture = host.querySelectorAll(':scope > img');
    for (const p of picture) p.style.visibility = 'hidden';

    // He only costs anything while he can actually be seen.
    let frame = 0, last = 0, seen = true, dead = false;
    const stats = { frames: 0, cpu: 0, worst: 0, get level() { return level; } };
    let late = [];
    // Steps down, and finally back to the picture, if the device cannot keep up.
    const judge = (gap) => {
      if (gap > 400 || late.push(gap) < 90) return;
      const typical = late.sort((a, b) => a - b)[45];
      late = [];
      if (!level && typical > 26) { level = 1; resize(); }
      else if (level && typical > 70) { dispose(); onLost?.(); }
    };
    const tick = (now) => {
      frame = requestAnimationFrame(tick);
      const asleep = animator.current === 'sleep_loop';
      if (now - last < (asleep ? 45 : level ? 31 : 15)) return; // 60 fps is enough on 120 Hz screens
      if (last && !asleep) judge(now - last);
      const t0 = performance.now();
      draw(last ? (now - last) / 1000 : 0);
      const ms = performance.now() - t0;
      stats.frames++; stats.cpu += ms; stats.worst = Math.max(stats.worst, ms);
      last = now;
    };
    const sync = () => {
      const run = seen && !document.hidden && !dead;
      if (run && !frame) { last = 0; late = []; frame = requestAnimationFrame(tick); }
      if (!run && frame) { cancelAnimationFrame(frame); frame = 0; }
    };
    const inView = new IntersectionObserver(([e]) => { seen = e.isIntersecting; sync(); }, { rootMargin: '80px' });
    const sized = new ResizeObserver(resize);
    inView.observe(host); sized.observe(host);
    document.addEventListener('visibilitychange', sync);
    const dispose = () => {
      if (dead) return;
      dead = true; sync();
      inView.disconnect(); sized.disconnect();
      document.removeEventListener('visibilitychange', sync);
      for (const p of picture) p.style.visibility = '';
      canvas.remove(); renderer.dispose();
    };
    canvas.addEventListener('webglcontextlost', () => { dispose(); onLost?.(); });
    sync();
    return { animator, canvas, dispose, stats, get running() { return !!frame; }, info: renderer.info };
  } catch (error) {
    renderer.dispose();
    console.warn('Zetti 3D is off, the picture stays:', error);
    return null;
  }
}
