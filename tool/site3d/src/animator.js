// Same rules as the app's ZettiAnimator: one current clip, short cross-fades,
// priorities, and a lively idle to come back to.
const BACKGROUND = 0, MOOD = 1, REACTION = 2, PHYSICAL = 3;

export const CLIPS = {
  idle: [BACKGROUND, true], look_around: [BACKGROUND], blink: [BACKGROUND],
  sleep: [BACKGROUND], sleep_loop: [BACKGROUND, true], wake_up: [REACTION],
  happy: [MOOD], excited: [MOOD, true], sad: [MOOD], angry: [MOOD], curious: [MOOD],
  dance: [MOOD, true], wave: [MOOD], celebrate: [MOOD], football: [MOOD], typing: [MOOD, true],
  tap_reaction: [REACTION], pet_reaction: [REACTION],
  drag_reaction: [PHYSICAL, true], fall: [PHYSICAL], impact: [PHYSICAL], get_up: [PHYSICAL],
  edge_reaction: [PHYSICAL], edge_reaction_left: [PHYSICAL],
};
const CONTINUES = { sleep: 'sleep_loop', fall: 'get_up' };
const FADE = 0.22;

export class ZettiAnimator {
  /** @param actions map of clip name -> {duration, set(time, weight)} */
  constructor(actions, { ambient = true, sleepAfter = 0, onStart = () => {}, onLoop = () => {} } = {}) {
    Object.assign(this, { actions, ambient, sleepAfter, onStart, onLoop });
    this.track = { name: 'idle', loop: true, time: 0, weight: 1, from: 1 };
    this.tracks = [this.track];
    this.queued = null;
    this.fade = 1;
    this.quiet = 0;
    this.untilAmbient = 6;
    this.apply();
  }

  get current() { return this.track.name; }

  play(name, { loop = !!CLIPS[name][1], force = false } = {}) {
    const rank = CLIPS[name][0];
    if (!force && rank < CLIPS[this.current][0]) return false;
    if (rank !== BACKGROUND) this.quiet = 0;
    if (!force && rank < PHYSICAL && /^sleep/.test(this.current)) {
      if (rank === BACKGROUND) return false;
      if (name !== 'wake_up') this.queued = [name, loop];
      this.start('wake_up', false);
      return true;
    }
    if (name === this.current) {
      this.track.loop = loop;
      if (!loop) this.queued = [name, false];
      return true;
    }
    this.queued = null;
    this.start(name, loop);
    return true;
  }

  rest() { this.queued = null; this.start('idle', true); }

  advance(seconds) {
    const dt = Math.min(Math.max(seconds, 0), 0.1);
    for (const t of this.tracks) {
      const length = this.actions[t.name].duration;
      t.time += dt;
      if (t.time >= length) {
        t.time = t.loop ? t.time % length : length;
        if (t.loop && t === this.track) this.onLoop(t.name);
      }
    }
    if (this.fade < 1) {
      this.fade = Math.min(1, this.fade + dt / FADE);
      const e = this.fade * this.fade * (3 - 2 * this.fade);
      for (const t of this.tracks) t.weight = t.from + ((t === this.track ? 1 : 0) - t.from) * e;
    }
    this.apply();
    if (this.fade === 1) this.tracks = [this.track];
    if (!this.track.loop && this.track.time >= this.actions[this.current].duration) this.finish();
    else if (this.current === 'idle') this.idle(dt);
  }

  finish() {
    const { queued } = this, next = CONTINUES[this.current];
    this.queued = null;
    if (next) { this.start(next, !!CLIPS[next][1], true); this.queued = queued; }
    else if (queued) this.start(queued[0], queued[1], queued[0] === this.current);
    else this.start('idle', true);
  }

  idle(dt) {
    this.quiet += dt;
    if (this.sleepAfter && this.quiet >= this.sleepAfter) { this.quiet = 0; this.start('sleep', false); return; }
    if (!this.ambient || (this.untilAmbient -= dt) > 0) return;
    this.untilAmbient = 5 + Math.random() * 6;
    this.start(['look_around', 'blink', 'look_around'][Math.floor(Math.random() * 3)], false);
  }

  start(name, loop, seamless = false) {
    if (name === this.current && this.track.loop && loop) return;
    let next = this.tracks.find((t) => t.name === name);
    if (!next) this.tracks.push(next = { name, time: 0, weight: 0, from: 0 });
    else if (next === this.track || (!loop && next.weight < 0.05)) next.time = 0;
    next.loop = loop;
    this.track = next;
    if (seamless) {
      for (const t of this.tracks) t.weight = t === next ? 1 : 0;
      this.fade = 1;
      this.apply();
      this.tracks = [next];
    } else {
      for (const t of this.tracks) t.from = t.weight;
      this.fade = 0;
    }
    this.onStart(name);
  }

  apply() { for (const t of this.tracks) this.actions[t.name].set(t.time, t.weight); }
}
