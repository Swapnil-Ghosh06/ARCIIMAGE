import * as THREE from 'three';
import { cloneSkinned, grade, fitHeight } from './assets.js';

const FADE = 0.16;

/** A skinned, animated character with health, stamina and an action layer on top of locomotion. */
export class Actor {
  constructor(gltf, { name, height = 1.85, hp = 100, team = 'hero', rimColor = 0x4a5a80, keep = null, headScale = 0.82 }) {
    this.name = name;
    this.team = team;
    this.root = new THREE.Group();
    this.model = cloneSkinned(gltf);
    this.rim = { value: new THREE.Color(rimColor) };
    grade(this.model, { rim: this.rim, dark: team === 'enemy' ? 0.65 : 0.8, desat: team === 'enemy' ? 0.5 : 0.3 });
    if (keep) this.model.traverse((o) => { if (o.isMesh && /Sword|Axe|Wand|Spellbook|Crossbow|Knife|Shield|Blade|Staff/i.test(o.name) && !keep.includes(o.name)) o.visible = false; });
    // Drop the novelty hats: helmets stay, the bear head and wizard cone go.
    this.model.traverse((o) => { if (o.isMesh && /Barbarian_Hat|Mage_Hat/.test(o.name)) o.visible = false; });
    // Smaller heads read as heroic rather than toy-like.
    this.model.traverse((o) => { if (o.isBone && o.name === 'head') o.scale.setScalar(headScale); });
    fitHeight(this.model, height);
    this.root.add(this.model);
    this.mixer = new THREE.AnimationMixer(this.model);
    this.clips = {};
    for (const c of gltf.animations) this.clips[c.name.split('|').pop()] = c;
    this.actions = {};
    this.base = null;
    this.oneShot = null;
    this.hp = this.maxHp = hp;
    this.stamina = 100;
    this.alive = true;
    this.vel = new THREE.Vector3();
    this.yaw = 0;
    this.radius = 0.45;
    this.flash = 0;
    this.iframes = 0;
    this.stagger = 0;
    this.mats = [];
    this.model.traverse((o) => { if (o.isMesh) (Array.isArray(o.material) ? o.material : [o.material]).forEach((m) => { if (!this.mats.includes(m)) this.mats.push(m); }); });
    this.mixer.addEventListener('finished', (e) => {
      if (this.oneShot && e.action === this.oneShot.action) {
        const cb = this.oneShot.onEnd;
        if (!this.oneShot.hold) { this.oneShot.action.fadeOut(FADE); this.oneShot = null; if (this.base) this.base.reset().fadeIn(FADE).play(); }
        cb && cb();
      }
    });
  }

  get pos() { return this.root.position; }
  has(name) { return !!this.clips[name]; }

  action(name) {
    if (!this.actions[name]) {
      const c = this.clips[name];
      if (!c) { console.warn('missing clip', this.name, name); return null; }
      this.actions[name] = this.mixer.clipAction(c);
    }
    return this.actions[name];
  }

  /** Looping locomotion layer (idle/walk/run/strafe). */
  loop(name, timeScale = 1) {
    const a = this.action(name);
    if (!a) return;
    a.timeScale = timeScale;
    if (this.base === a) return;
    a.reset().setLoop(THREE.LoopRepeat, Infinity);
    if (!this.oneShot) { a.fadeIn(FADE).play(); if (this.base) this.base.fadeOut(FADE); }
    else a.play().setEffectiveWeight(0);
    this.base = a;
  }

  /** One-shot action (attack, dodge, hit, death). Returns clip duration in seconds. */
  play(name, { speed = 1, hold = false, onEnd = null, fade = 0.1 } = {}) {
    const a = this.action(name);
    if (!a) return 0;
    if (this.oneShot && this.oneShot.action !== a) this.oneShot.action.fadeOut(fade);
    a.reset();
    a.setLoop(THREE.LoopOnce, 1);
    a.clampWhenFinished = true;
    a.timeScale = speed;
    a.fadeIn(fade).play();
    if (this.base && this.base !== a) this.base.fadeOut(fade);
    this.oneShot = { action: a, onEnd, hold, name };
    return a.getClip().duration / speed;
  }

  busy() { return !!this.oneShot; }
  /** Progress 0..1 of the current one-shot, or -1. */
  progress() {
    if (!this.oneShot) return -1;
    const a = this.oneShot.action;
    return a.time / a.getClip().duration;
  }
  cancel() {
    if (this.oneShot) { this.oneShot.action.fadeOut(0.08); this.oneShot = null; if (this.base) this.base.reset().fadeIn(0.08).play(); }
  }

  face(yaw, rate, dt) {
    let d = yaw - this.yaw;
    while (d > Math.PI) d -= Math.PI * 2;
    while (d < -Math.PI) d += Math.PI * 2;
    this.yaw += Math.sign(d) * Math.min(Math.abs(d), rate * dt);
  }
  faceToward(p, rate, dt) { this.face(Math.atan2(p.x - this.pos.x, p.z - this.pos.z), rate, dt); }

  update(dt, timeScale = 1) {
    this.mixer.update(dt * timeScale);
    this.root.rotation.y = this.yaw;
    this.iframes = Math.max(0, this.iframes - dt);
    this.flash = Math.max(0, this.flash - dt * 6);
    this.stagger = Math.max(0, this.stagger - dt);
    for (const m of this.mats) if (m.emissive) { m.emissive.setScalar(this.flash * 0.5); }
  }
}
