// Two independent buses (effects, voice) behind one limiter. Nothing is
// loaded or played before the visitor's first click, as browsers require.
const STORE = 'zetti-audio';
const VARIANTS = { tap: ['tap_1', 'tap_2', 'tap_3'], move: ['move_1', 'move_2', 'move_3'], step: ['step_1', 'step_2'], key: ['key_1', 'key_2', 'key_3'] };
const COOLDOWN = { tap: 0.12, move: 2.5, step: 0.1, key: 0.05, impact: 0.25, snore: 3, whoosh: 0.3 };
const MAX_EFFECTS = 3;
const QUIET = new Set(['move', 'step', 'key', 'snore']); // dropped first, never interrupt

export class ZettiAudio {
  constructor({ sfxUrl, voiceUrl, voice = null, volume }) {
    Object.assign(this, { sfxUrl, voiceUrl, voice });
    this.settings = { muted: false, sfx: 0.8, voice: 1, ...volume };
    try { Object.assign(this.settings, JSON.parse(localStorage.getItem(STORE))); } catch { /* private mode */ }
    this.buffers = new Map();
    this.live = [];
    this.lastAt = {};
    this.turn = {};
    this.speaking = null;
    this.request = 0;
    this.loading = 0;
    this.onLine = () => {}; // (line or null): for captions
  }

  /** Call from a click or tap handler. */
  unlock() {
    if (!this.ctx) {
      const ctx = this.ctx = new (window.AudioContext || window.webkitAudioContext)();
      this.master = ctx.createGain();
      const limiter = ctx.createDynamicsCompressor();
      Object.assign(limiter.threshold, { value: -8 }); limiter.ratio.value = 12; limiter.attack.value = 0.003; limiter.release.value = 0.15;
      this.duck = ctx.createGain(); this.sfxBus = ctx.createGain(); this.voiceBus = ctx.createGain();
      this.sfxBus.connect(this.duck).connect(this.master); this.voiceBus.connect(this.master);
      this.master.connect(limiter).connect(ctx.destination);
      this.applySettings();
      document.addEventListener('visibilitychange', () => (document.hidden ? ctx.suspend() : ctx.resume()));
    }
    return this.ctx.resume();
  }

  set(patch) {
    Object.assign(this.settings, patch);
    try { localStorage.setItem(STORE, JSON.stringify(this.settings)); } catch { /* private mode */ }
    if (this.ctx) this.applySettings();
  }

  applySettings() {
    const t = this.ctx.currentTime, { muted, sfx, voice } = this.settings;
    this.master.gain.setTargetAtTime(muted ? 0 : 1, t, 0.02);
    this.sfxBus.gain.setTargetAtTime(sfx, t, 0.02);
    this.voiceBus.gain.setTargetAtTime(voice, t, 0.02);
  }

  buffer(url) {
    if (!this.buffers.has(url)) {
      const p = fetch(url).then((r) => { if (!r.ok) throw new Error(url); return r.arrayBuffer(); }).then((b) => this.ctx.decodeAudioData(b));
      p.catch(() => this.buffers.delete(url));
      this.buffers.set(url, p);
    }
    return this.buffers.get(url);
  }

  source(buffer, bus, gain = 1, rate = 1) {
    const node = this.ctx.createBufferSource(), g = this.ctx.createGain();
    node.buffer = buffer; node.playbackRate.value = rate; g.gain.value = gain;
    node.connect(g).connect(bus);
    const s = { node, stop: (fade = 0.04) => { g.gain.setTargetAtTime(0, this.ctx.currentTime, fade / 3); node.stop(this.ctx.currentTime + fade); } };
    node.start();
    return s;
  }

  /** Resolves to true if the effect was really started. */
  async effect(name) {
    if (!this.ctx || this.ctx.state !== 'running' || this.settings.muted) return false;
    const now = this.ctx.currentTime;
    if (now - (this.lastAt[name] ?? -9) < (COOLDOWN[name] ?? 0.2)) return false;
    if (QUIET.has(name) && (this.live.length >= MAX_EFFECTS || this.speaking)) return false;
    this.lastAt[name] = now;
    const set = VARIANTS[name];
    const file = set ? set[(this.turn[name] = (this.turn[name] ?? -1) + 1) % set.length] : name;
    let buffer;
    try { buffer = await this.buffer(this.sfxUrl(file)); } catch { return false; }
    if (this.ctx.currentTime - now > 0.35) return false; // too late to match the motion
    const old = this.live.find((l) => l.name === name) ?? (this.live.length >= MAX_EFFECTS ? this.live[0] : null);
    if (old) { old.stop(); this.live = this.live.filter((l) => l !== old); }
    const s = this.source(buffer, this.sfxBus, 1, set ? 0.97 + Math.random() * 0.06 : 1);
    s.name = name;
    this.live.push(s);
    s.node.onended = () => { this.live = this.live.filter((l) => l !== s); };
    return true;
  }

  /**
   * One line at a time. A higher-or-equal `priority` replaces the current line;
   * a lower one is dropped. Resolves when the line ends (true) or was cut (false).
   */
  async say(line, { priority = 1, voice = this.voice } = {}) {
    if (!voice || !this.ctx || this.ctx.state !== 'running' || this.settings.muted) return false;
    if (priority < Math.max(this.speaking?.priority ?? 0, this.loading)) return false;
    const id = ++this.request;
    this.loading = priority; // a line still on its way counts as well
    let buffer;
    try { buffer = await this.buffer(this.voiceUrl(voice, line)); } catch { if (id === this.request) this.loading = 0; return false; }
    if (id !== this.request) return false;
    this.loading = 0;
    this.speaking?.cut();
    return new Promise((resolve) => {
      const s = this.source(buffer, this.voiceBus);
      const done = (ended) => {
        if (this.speaking === entry) { this.speaking = null; this.onLine(null); this.duck.gain.setTargetAtTime(1, this.ctx.currentTime, 0.12); }
        resolve(ended);
      };
      const entry = { line, priority, cut: () => { s.node.onended = null; s.stop(0.06); done(false); } };
      s.node.onended = () => done(true);
      this.speaking = entry;
      this.onLine(line);
      this.duck.gain.setTargetAtTime(0.35, this.ctx.currentTime, 0.05);
    });
  }

  hush() { this.request++; this.loading = 0; this.speaking?.cut(); }
}

/** Which effect belongs to which moment of which clip: [seconds, effect]. */
export const CUES = {
  wave: [[0, 'greet']], happy: [[0.05, 'happy']], excited: [[0, 'excited'], [0.47, 'step'], [1.07, 'step'], [1.67, 'step'], [2.27, 'step']], sad: [[0.1, 'sad']], curious: [[0.1, 'confused']],
  celebrate: [[0.1, 'excited'], [0.98, 'land'], [1.9, 'step'], [2.5, 'step']], sleep: [[0.2, 'sleep']], sleep_loop: [[0.3, 'snore']], wake_up: [[0.1, 'wake_up']],
  tap_reaction: [[0, 'tap']], pet_reaction: [[0.1, 'pet']], drag_reaction: [[0, 'pick_up']], fall: [[0.05, 'fall']], impact: [[0, 'impact']],
  get_up: [[0.1, 'get_up']], edge_reaction: [[0, 'edge_bump']], edge_reaction_left: [[0, 'edge_bump']],
  look_around: [[0.15, 'move']], angry: [[0.87, 'step'], [1.49, 'step']], football: [[0.95, 'kick'], [1.95, 'kick']],
  typing: [0.1, 0.35, 0.55, 0.9, 1.1, 1.4, 1.75, 1.95, 2.3, 2.5, 2.8].map((t) => [t, 'key']),
  dance: [0, 1, 2, 3].map((t) => [t, 'step']),
};
const ONCE = new Set(['excited', 'pick_up']); // not repeated when the clip loops

/** Fires the cues from the animator's own clock, so sound follows the motion. */
export class CuePlayer {
  constructor(audio) { this.audio = audio; this.pending = []; }
  start(name) { this.pending = (CUES[name] ?? []).map(([t, s]) => [t, s]); this.name = name; }
  loop(name) { this.start(name); this.pending = this.pending.filter(([, s]) => !ONCE.has(s)); }
  update(time) {
    while (this.pending.length && time >= this.pending[0][0]) this.audio.effect(this.pending.shift()[1]);
  }
}

/** Reads zetti-audio.json; file paths in it are relative to the file itself. */
export async function loadZettiAudio(configUrl) {
  const base = new URL(configUrl, document.baseURI);
  const config = await (await fetch(base)).json();
  const audio = new ZettiAudio({
    sfxUrl: (name) => new URL(`${config.sfxPath}${name}.mp3`, base).href,
    voiceUrl: (_, line) => new URL(`${config.voice.path}${line}.mp3`, base).href,
    voice: config.voice.id, volume: config.volume,
  });
  return { audio, config };
}

/**
 * Effects and spoken reactions for one animator. `reactions` comes from the
 * config: clip -> {line, at, priority, every}. `every` is the pause in seconds
 * before the same reaction may talk again, so he never nags.
 */
export class ZettiReactions {
  constructor(audio, reactions) {
    Object.assign(this, { audio, reactions, cues: new CuePlayer(audio), next: null, saidAt: {} });
  }
  /** While `quiet` is on he moves and makes his sounds but does not talk. */
  start(clip) { this.cues.start(clip); this.next = this.quiet ? null : this.reactions[clip] ?? null; this.loops = 0; }
  loop(clip) {
    this.cues.loop(clip);
    if (clip === 'sleep_loop' && ++this.loops > 2) this.cues.pending = []; // nobody wants endless snoring
  }
  update(time) {
    this.cues.update(time);
    const r = this.next;
    if (!r || time < r.at) return;
    this.next = null;
    const now = performance.now() / 1000;
    if (now - (this.saidAt[r.line] ?? -1e9) < r.every) return;
    this.audio.say(r.line, { priority: r.priority }).then((ended) => { if (!ended && this.saidAt[r.line] === now) delete this.saidAt[r.line]; });
    this.saidAt[r.line] = now;
  }
}

/** Plays lines one after another; stops if anything more important cuts in. */
export async function dialogue(audio, lines, { pause = 0.35, priority = 2 } = {}) {
  for (const [i, line] of lines.entries()) {
    if (i) await new Promise((r) => setTimeout(r, pause * 1000));
    if (!(await audio.say(line, { priority }))) return false;
  }
  return true;
}
