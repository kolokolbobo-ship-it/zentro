// Zetti on the Zentro site: one robot for the whole page. He moves between the
// `.perch` places, reacts to the interface (events "zentro:*" from app.js), and
// talks only after the visitor has touched him or switched his sound on.
// Without WebGL, with data saving or reduced motion his picture stays instead.
import { loadZettiAudio, ZettiReactions, CUES } from './assets/zetti/zetti-audio.js?v=6';

const KIT = './assets/zetti/';
const $ = (id) => document.getElementById(id);
const zetti = $('zetti'), body = $('zetti-body'), hit = $('zetti-hit'), caption = $('zetti-caption');
const shadow = zetti.querySelector('.zetti-shadow'), picture = $('zetti-picture'), jingle = $('mock-audio');
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
const calm = new Set(['idle', 'look_around', 'blink']);
const asleep = (a) => a.current.startsWith('sleep');

let robot = null, audio = null, react = null, captions = {}, demo = null;
delete CUES.look_around; // his idle glances stay silent here

/* ---------- Sound ---------- */
const ready = loadZettiAudio(KIT + 'zetti-audio.json').then((kit) => {
  audio = kit.audio;
  // The same voice in two languages, and captions that match what is said.
  const russian = window.zentroLang !== 'en';
  captions = russian ? kit.config.captions : kit.config.lines;
  audio.voice = russian ? 'ru' : 'en';
  audio.voiceUrl = (language, line) => `${KIT}voice/${language === 'ru' ? 'ru/' : ''}${line}.mp3`;
  react = new ZettiReactions(audio, kit.config.reactions);
  audio.onLine = (line) => {
    if (line) say(demo ? kit.config[demo === 'ru' ? 'captions' : 'lines'][line] : captions[line]); else hideCaption();
    if (jingle) jingle.volume = line ? 0.25 : 1;
  };
  setUpSoundPanel();
}).catch((error) => console.warn('Zetti is silent:', error));

const soundOn = () => !!audio?.ctx && !audio.settings.muted;
async function unlock() { // only from a click, a tap or a key
  if (!audio) return;
  await audio.unlock();
  showSound();
}
function showSound() {
  $('sound').classList.toggle('is-on', soundOn());
  $('sound-panel').classList.toggle('is-off', !soundOn());
  $('sound-on').checked = soundOn();
}
function setUpSoundPanel() {
  const panel = $('sound-panel'), button = $('sound-button');
  const open = (on) => { panel.hidden = !on; button.setAttribute('aria-expanded', on); };
  $('sound').hidden = false;
  $('sound-voice').value = audio.settings.voice;
  $('sound-sfx').value = audio.settings.sfx;
  showSound();
  button.onclick = () => open(panel.hidden);
  document.addEventListener('pointerdown', (e) => { if (!$('sound').contains(e.target)) open(false); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !panel.hidden) { open(false); button.focus(); } });
  $('sound-on').onchange = async (e) => {
    audio.set({ muted: !e.target.checked });
    if (e.target.checked) { await unlock(); greet(); } else audio.hush();
    showSound();
  };
  // Let the visitor hear the level they have just chosen.
  $('sound-voice').onchange = (e) => { audio.set({ voice: +e.target.value }); audio.say('hey', { priority: 4 }); };
  $('sound-sfx').onchange = (e) => { audio.set({ sfx: +e.target.value }); audio.effect('tap'); };
}

/* ---------- Words above his head ---------- */
let captionTimer = 0;
function say(text, ms) {
  clearTimeout(captionTimer);
  caption.textContent = text;
  caption.classList.add('is-shown');
  if (ms) captionTimer = setTimeout(hideCaption, ms);
}
function hideCaption() { clearTimeout(captionTimer); caption.classList.remove('is-shown'); }

/* ---------- What he does ---------- */
let touched = false, tricks = 0;
/** `talk: false` is for things he does by himself: no voice out of nowhere. */
function act(name, { talk = false, ...options } = {}) {
  if (react) react.quiet = !talk;
  if (robot) return robot.animator.play(name, options);
  if (!reduced) { picture.classList.remove('hop'); void picture.offsetWidth; picture.classList.add('hop'); }
  if (talk) react?.start(name), react?.update(9);
  return true;
}
function greet() {
  touched = true;
  hideCaption();
  let met = false;
  try { met = sessionStorage.getItem('zetti-met'); sessionStorage.setItem('zetti-met', '1'); } catch { /* private mode */ }
  act('wave', { talk: true, force: !robot || !asleep(robot.animator) });
  if (!met) audio?.say('intro', { priority: 2 });
}
let taps = [];
async function tap() {
  tricks = 0;
  const first = !touched;
  await unlock();
  if (first) return greet();
  const now = performance.now();
  taps = [...taps.filter((t) => now - t < 3000), now];
  if (robot && asleep(robot.animator)) return act('wake_up', { talk: true });
  if (taps.length >= 5) { taps = []; return act('angry', { force: true }); }
  act('tap_reaction', { talk: true });
}
function pet() { touched = true; tricks = 0; hideCaption(); act('pet_reaction', { talk: true }); }

/* ---------- Reactions to the page ---------- */
const on = (name, fn) => document.addEventListener('zentro:' + name, (e) => fn(e.detail));
const isCalm = () => !robot || calm.has(robot.animator.current);
let lastMood = 0;
const moodAllowed = () => performance.now() - lastMood > 2500 && (lastMood = performance.now());

on('show', ({ phase }) => {
  if (!robot || perch.dataset.perch !== 'hero' || held) return;
  const { animator } = robot;
  if (phase === 'typing') act('typing');
  else if (phase === 'playing') act('dance');
  else if (phase === 'leaving') act('happy');
  else if (phase === 'idle' && ['typing', 'dance'].includes(animator.current)) animator.rest();
});
on('category', ({ topic }) => {
  tricks = 0;
  act({ all: 'happy', music: 'excited', sport: 'football', science: 'curious' }[topic], { force: isCalm() });
});
on('topic', ({ on: shown }) => { tricks = 0; if (moodAllowed()) act(shown ? 'happy' : 'sad'); });
for (const link of document.querySelectorAll('a[data-asset]')) {
  link.addEventListener('click', () => {
    if (link.getAttribute('href')?.startsWith('#')) return;
    act('celebrate');
    if (soundOn()) audio.say('see_you_later', { priority: 3 });
  });
}
// Now and then he does something by himself; after two tricks he dozes off.
setInterval(() => {
  if (!robot?.running || tricks >= 2 || held || !calm.has(robot.animator.current)) return;
  if (robot.animator.quiet < 26) return;
  tricks++;
  act(['curious', 'happy', 'football'][Math.floor(Math.random() * 3)]);
}, 4000);

/* ---------- Touching, petting, throwing ---------- */
let x = 0, y = 0, vx = 0, vy = 0, held = null, air = false, pressTimer = 0, homeTimer = 0, bounds = null;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
function place() {
  const tilt = held?.drag ? clamp(vx * 0.02, -14, 14) : 0;
  body.style.transform = x || y || tilt ? `translate(${x}px, ${-y}px) rotate(${tilt}deg)` : '';
  shadow.style.transform = x || y ? `translateX(${x}px) scale(${1 / (1 + y / 260)})` : '';
  shadow.style.opacity = 1 / (1 + y / 160);
}
function measure() {
  const p = perch.getBoundingClientRect(), a = perch.closest('[data-zetti-area]').getBoundingClientRect();
  const side = p.width * 0.18; // the empty margin around his body
  return {
    left: Math.min(0, Math.max(a.left, 0) - p.left - side), right: Math.max(0, Math.min(a.right, innerWidth) - p.right + side),
    top: clamp(p.top - 76, 0, 420),
  };
}
function land() {
  air = false; y = 0;
  act(vy < -1150 ? 'fall' : 'impact', { talk: true, force: true });
  vx = vy = 0;
  clearTimeout(homeTimer);
  homeTimer = setTimeout(goHome, 7000);
}
function goHome() {
  if (held || air || !x) return;
  body.classList.add('is-returning');
  x = 0; place();
  setTimeout(() => body.classList.remove('is-returning'), 600);
}
function physics(dt) {
  if (held || !air || !dt) return;
  vy -= 2600 * dt; x += vx * dt; y += vy * dt;
  if (y > bounds.top) { y = bounds.top; vy = Math.min(vy, 0); }
  if (x < bounds.left || x > bounds.right) {
    if (Math.abs(vx) > 150) act(vx > 0 ? 'edge_reaction' : 'edge_reaction_left', { talk: true, force: true });
    x = clamp(x, bounds.left, bounds.right); vx *= -0.35;
  }
  if (y <= 0) land();
  place();
}
hit.addEventListener('pointerdown', (e) => {
  if (e.button) return;
  if (robot) hit.setPointerCapture(e.pointerId);
  held = { x: e.clientX - x, y: e.clientY + y, px: e.clientX, py: e.clientY, sx: e.clientX, sy: e.clientY, t: e.timeStamp };
  clearTimeout(homeTimer);
  pressTimer = setTimeout(() => { if (held && !held.drag) { held.pet = true; unlock(); pet(); } }, 450);
});
hit.addEventListener('pointermove', (e) => {
  if (!held) { if (e.pointerType === 'mouse') stroke(e); return; }
  if (held.pet || !robot) return;
  if (!held.drag) {
    if (Math.hypot(e.clientX - held.sx, e.clientY - held.sy) < 8) return;
    held.drag = air = touched = true;
    clearTimeout(pressTimer);
    hideCaption();
    bounds = measure();
    vx = vy = 0;
    act('drag_reaction', { force: true });
  }
  const dt = Math.max(e.timeStamp - held.t, 1) / 1000;
  vx += ((e.clientX - held.px) / dt - vx) * 0.35;
  vy += (-(e.clientY - held.py) / dt - vy) * 0.35;
  Object.assign(held, { px: e.clientX, py: e.clientY, t: e.timeStamp });
  x = clamp(e.clientX - held.x, bounds.left, bounds.right);
  y = clamp(held.y - e.clientY, 0, bounds.top);
  place();
});
function release(e) {
  clearTimeout(pressTimer);
  const h = held;
  held = null;
  if (!h) return;
  if (h.drag) {
    unlock();
    vx = clamp(vx, -1600, 1600); vy = clamp(vy, -1600, 1600);
    if (e.timeStamp - h.t > 80) vx = vy = 0;
    if (Math.hypot(vx, vy) > 700) audio?.effect('whoosh');
    tricks = 0;
  }
  // The click that follows a drag or a long press is not a tap.
  if (h.drag || h.pet) { skipClick = true; setTimeout(() => { skipClick = false; }, 60); }
}
let skipClick = false;
hit.addEventListener('pointerup', release);
hit.addEventListener('pointercancel', release);
hit.addEventListener('click', () => { if (!skipClick) tap(); }); // Enter and Space land here too
hit.addEventListener('contextmenu', (e) => { if (e.pointerType !== 'mouse') e.preventDefault(); });

// A look back at the cursor, and petting by stroking his head with the mouse.
let lookedAt = -1e9, strokes = [], direction = 0;
hit.addEventListener('pointerenter', (e) => {
  if (e.pointerType !== 'mouse' || performance.now() - lookedAt < 12000 || !robot || !calm.has(robot.animator.current)) return;
  lookedAt = performance.now();
  act('curious');
});
function stroke(e) {
  const d = Math.sign(e.movementX);
  if (!d || d === direction) return;
  direction = d;
  const now = performance.now();
  strokes = [...strokes.filter((t) => now - t < 1400), now];
  if (strokes.length >= 5) { strokes = []; pet(); }
}

/* ---------- Where he stands ---------- */
let perch = zetti.parentElement, moving = false;
const perches = [...document.querySelectorAll('.perch')], visible = new Map(), visited = new Set(['hero']);
function choosePerch() {
  if (moving || held || air) return;
  const best = perches.reduce((a, b) => ((visible.get(b) ?? 0) > (visible.get(a) ?? 0) ? b : a), perch);
  if (best === perch || (visible.get(best) ?? 0) < 0.6 || (visible.get(perch) ?? 0) > 0.2) return;
  moving = true;
  zetti.classList.add('is-away');
  setTimeout(() => {
    perch = best;
    x = y = 0; place(); hideCaption();
    perch.append(zetti);
    if (robot && !asleep(robot.animator)) robot.animator.rest();
    requestAnimationFrame(() => zetti.classList.remove('is-away'));
    moving = false;
    const name = perch.dataset.perch;
    if (!visited.has(name)) {
      visited.add(name);
      act({ download: 'excited', engine: 'curious' }[name] ?? 'wave', { loop: false });
      if (name === 'engine') say(t('Вот о чём я молчал!'), 5000);
    }
    choosePerch();
  }, 180);
}
const watch = new IntersectionObserver((entries) => {
  for (const e of entries) visible.set(e.target, e.intersectionRatio);
  choosePerch();
}, { threshold: [0, 0.2, 0.6, 1] });
perches.forEach((p) => watch.observe(p));
addEventListener('resize', () => { if (!held && !air && x) { x = 0; place(); } });

/* ---------- Loading: after the page itself ---------- */
const invite = () => { if (!touched) say(t('Нажми на меня, я поздороваюсь'), 7000); };
// Asked first, so a device without 3D never downloads the 3D code.
function hasWebGL() {
  const gl = document.createElement('canvas').getContext('webgl2', { failIfMajorPerformanceCaveat: true });
  gl?.getExtension('WEBGL_lose_context')?.loseContext();
  return !!gl;
}
function showMode() {
  zetti.classList.toggle('is-picture', !robot);
  zetti.dataset.mode = robot ? '3d' : 'picture';
}
async function bringToLife() {
  // The 3D model wears the winter beanie; in the cap season the picture stays.
  const can = document.documentElement.dataset.zettiSeason !== 'cap' && !reduced && !navigator.connection?.saveData && hasWebGL();
  if (can) {
    try {
      const { createZetti } = await import('./assets/3d/zetti-stage.js?v=6');
      robot = await createZetti(body, {
        model: KIT + 'zetti.glb?v=6', sleepAfter: 60,
        onStart: (clip) => react?.start(clip),
        onLoop: (clip) => react?.loop(clip),
        onFrame: (dt) => { react?.update(robot?.animator.track.time ?? 0); physics(dt); },
        onLost: () => { robot = null; x = y = 0; air = false; held = null; place(); showMode(); },
      });
    } catch (error) { console.warn('Zetti 3D is off, the picture stays:', error); }
  }
  showMode();
  await ready;
  if (robot && !touched) act('wave');
  setTimeout(invite, 1800);
}
const start = () => (window.requestIdleCallback ?? setTimeout)(bringToLife, { timeout: 1500 });
if (document.readyState === 'complete') start(); else addEventListener('load', start, { once: true });

/* ---------- The other 3D scenes: each is made when it comes near ---------- */
const scenes = {};
let glasses = null; // whether this device can draw them, asked once
function when(host, make) {
  const near = new IntersectionObserver(async ([e]) => {
    if (!e.isIntersecting) return;
    near.disconnect();
    if (navigator.connection?.saveData || !(glasses ??= hasWebGL())) return;
    try {
      const kit = await import('./assets/3d/scenes.js?v=6');
      const lost = () => { delete scenes[host.id]; host.classList.remove('is-live'); };
      scenes[host.id] = make(kit, { still: reduced, onLost: lost });
      host.classList.add('is-live');
    } catch (error) { console.warn('A 3D scene is off, its picture stays:', error); }
  }, { rootMargin: '500px' });
  near.observe(host);
}
const afterLoad = () => {
  when($('hero-mark'), (kit, o) => kit.heroMark($('hero-mark'), o));
  when($('voice-ring'), (kit, o) => kit.voiceRing($('voice-ring'), o));
  when($('engine-scene'), (kit, o) => {
    // The app's own order; Piped is off there until the visitor turns it on.
    const names = [t('Движок Zentro'), 'Invidious', t('Прямой доступ'), 'Piped'], on = [true, true, true, false];
    const status = $('engine-status'), boxes = names.map((name, i) => {
      const row = document.createElement('label'), text = document.createElement('span'), box = document.createElement('input');
      row.className = 'switch-row'; text.textContent = name;
      Object.assign(box, { type: 'checkbox', className: 'switch', checked: on[i], onchange: () => scene.turnSource(i, box.checked) });
      box.setAttribute('role', 'switch');
      row.append(box, text);
      return box;
    });
    $('sources').replaceChildren(...boxes.map((box) => box.parentElement));
    const tell = ({ from, to, on: now }) => {
      now.forEach((value, i) => { boxes[i].checked = value; boxes[i].parentElement.classList.toggle('is-active', i === to); });
      status.textContent = to < 0
        ? now.some(Boolean) ? t('Сейчас ни один источник не отвечает. Ждём первый, который вернётся.') : t('Все источники выключены. Включите любой, и видео продолжится.')
        : from >= 0 && from !== to ? t('«{a}» замолчал, видео продолжает «{b}».').replace('{a}', names[from]).replace('{b}', names[to]) : t('Видео идёт через «{b}».').replace('{b}', names[to]);
      $('engine-cut').disabled = to < 0;
      if (from !== to && perch.dataset.perch === 'engine') act(to < 0 ? 'sad' : 'happy');
    };
    const scene = kit.engine($('engine-scene'), {
      ...o, names, on, picture: 'assets/scenes/train.svg', stopped: t('Видео остановлено'), onChange: tell,
      onLost: () => { o.onLost(); $('engine-controls').hidden = true; },
    });
    tell({ from: 0, to: 0, on });
    $('engine-controls').hidden = false;
    $('engine-cut').onclick = () => scene.cut();
    return scene;
  });
  // Medians of the app's own measurements (Windows, 1080p, ten videos), in milliseconds.
  const OLD = 1431, NEW = 532, READY = 365;
  when($('race-scene'), (kit, o) => {
    const fields = [$('race-old'), $('race-new')], button = $('race-run'), status = $('race-status'), name = $('race-new-name');
    let need = NEW, timer = 0;
    const scene = kit.race($('race-scene'), {
      ...o, picture: 'assets/scenes/sea.svg',
      onTime(which, ms, done) {
        fields[which].textContent = ms + t(' мс');
        if (which || !done) return;
        button.disabled = false; button.textContent = t('Ещё раз');
        const times = (OLD / need).toFixed(1);
        status.textContent = t('Движок показал первый кадр в {n} раза раньше.').replace('{n}', window.zentroLang === 'en' ? times : times.replace('.', ','));
      },
    });
    // The app waits a quarter of a second too, so that a passing pointer loads nothing.
    const rest = () => { clearTimeout(timer); if (!button.disabled) timer = setTimeout(() => { scene.prepare(true); status.textContent = t('Начало готово. Нажимайте.'); }, 250); };
    const leave = () => { clearTimeout(timer); scene.prepare(false); if (!scene.racing) status.textContent = ''; };
    button.addEventListener('pointerenter', (e) => { if (e.pointerType === 'mouse') rest(); });
    button.addEventListener('pointerleave', (e) => { if (e.pointerType === 'mouse') leave(); });
    button.addEventListener('focus', () => { if (button.matches(':focus-visible')) rest(); });
    button.addEventListener('blur', leave);
    button.addEventListener('click', () => {
      clearTimeout(timer);
      need = scene.prepared ? READY : NEW;
      name.textContent = need === READY ? t('Движок, начало готово') : t('Движок Zentro');
      status.textContent = '';
      button.disabled = !o.still;
      scene.run(OLD, need);
    });
    return scene;
  });
  // Without 3D the measured numbers stay, and what only moves a scene goes away.
  const flat = !!navigator.connection?.saveData || !(glasses ??= hasWebGL());
  $('shelf-box').hidden = flat;
  if (flat) for (const el of [$('race-scene'), $('race-run'), $('race-status'), document.querySelector('.race .try')]) el.hidden = true;
  when($('shelf-scene'), (kit, o) => {
    const films = [['vinyl', 'Вечер с винилом: джаз без рекламы'], ['sea', 'Маяки северного берега'], ['rocket', 'Как проходит запуск: 10 минут до старта'], ['ramen', 'Рамен дома, без спешки'], ['pitch', 'Разбор атаки за три минуты'], ['train', 'Ночной поезд через горы']];
    const scene = kit.shelf($('shelf-scene'), {
      ...o, pictures: films.map(([file]) => `assets/scenes/${file}.svg`),
      onFront: (i) => { $('shelf-title').textContent = t(films[i][1]); },
      onLost: () => { o.onLost(); $('shelf-box').hidden = true; },
    });
    $('shelf-back').onclick = () => scene.step(-1);
    $('shelf-next').onclick = () => scene.step(1);
    return scene;
  });
  // Without a pointer that can rest on a button there is nothing to hover.
  if (!matchMedia('(hover: hover)').matches) document.querySelector('.race .try').textContent = t('Попробуйте: нажмите и сравните.');
};
if (document.readyState === 'complete') afterLoad(); else addEventListener('load', afterLoad, { once: true });

// The voice-over: Zetti introduces himself in the chosen language, and the
// ring moves with what is really heard.
$('voices').addEventListener('click', async (e) => {
  const button = e.target.closest('button');
  await ready;
  if (!button || !audio) return;
  touched = true;
  audio.set({ muted: false });
  await unlock();
  const ring = scenes['voice-ring'];
  if (ring && !ring.ear) {
    const ear = ring.ear = audio.ctx.createAnalyser(), raw = new Uint8Array(256), loud = new Float32Array(28);
    ear.fftSize = 512; ear.smoothingTimeConstant = 0.6;
    audio.voiceBus.connect(ear);
    ring.listen(() => {
      if (!demo) return null;
      ear.getByteFrequencyData(raw);
      for (let i = 0; i < loud.length; i++) loud[i] = (raw[2 + i * 2] / 255) ** 3.2;
      return loud;
    });
  }
  audio.hush();
  const language = demo = button.value;
  for (const b of $('voices').children) b.setAttribute('aria-pressed', b === button);
  ring?.change();
  act('wave', { force: true, loop: false });
  const mine = audio.say('intro', { priority: 5, voice: language });
  await mine;
  if (demo !== language || audio.speaking) return;
  demo = null;
  for (const b of $('voices').children) b.setAttribute('aria-pressed', false);
});

// The devices turn a little after the mouse; their thickness is real depth.
const rig = $('rig');
for (const device of rig.querySelectorAll('.solid')) {
  for (let i = 1; i <= 7; i++) {
    const layer = document.createElement('span');
    layer.className = 'layer'; layer.style.setProperty('--n', i);
    device.prepend(layer);
  }
}
if (!reduced && matchMedia('(hover: hover)').matches) {
  let tx = 0, ty = 0, cx = 0, cy = 0, moving3d = 0;
  const step = () => {
    cx += (tx - cx) * 0.09; cy += (ty - cy) * 0.09;
    rig.style.setProperty('--mx', cx.toFixed(4)); rig.style.setProperty('--my', cy.toFixed(4));
    moving3d = Math.abs(tx - cx) + Math.abs(ty - cy) > 0.002 ? requestAnimationFrame(step) : 0;
  };
  document.querySelector('.hero').addEventListener('pointermove', (e) => {
    tx = (e.clientX / innerWidth) * 2 - 1; ty = (e.clientY / innerHeight) * 2 - 1;
    if (!moving3d) moving3d = requestAnimationFrame(step);
  }, { passive: true });
}

// For tests and the console only.
window.zettiSite = { scenes, get robot() { return robot; }, get audio() { return audio; }, get perch() { return perch.dataset.perch; }, act };
