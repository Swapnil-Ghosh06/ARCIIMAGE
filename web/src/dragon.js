import * as THREE from 'three';
import { cloneSkinned, fitHeight } from './assets.js';
import { ARENA } from './level.js';

export const ATK = { BITE: 0, FIRE: 1, DIVE: 2, TAIL: 3, GUST: 4 };
const NAMES = ['Bite', 'Fire breath', 'Dive', 'Tail sweep', 'Wing gust'];
const HOVER = 1.4;

/** Varekhal. A huge animated dragon whose choices come from the Rust brain. */
export class Dragon {
  constructor(gltf, { scene, fx, audio, brain, game }) {
    Object.assign(this, { scene, fx, audio, brain, game });
    this.model = cloneSkinned(gltf);
    this.rim = { value: new THREE.Color(0x9a2a08) };
    const recolor = {
      Main: { color: 0x1b1719, rough: 0.55, metal: 0.25 }, Belly: { color: 0x3a2014, emissive: 0x2a0800 },
      Claws: { color: 0xb8ae98 }, Wings: { color: 0x3a0c0e, emissive: 0x220300 }, Eyes: { color: 0xff5a10, emissive: 0xff4000, ei: 6 },
    };
    this.mats = [];
    this.model.traverse((o) => {
      if (!o.isMesh) return;
      o.castShadow = true;
      o.material = o.material.clone();
      const r = recolor[o.material.name] || recolor.Main;
      const m = o.material;
      m.color.set(r.color); m.roughness = r.rough ?? 0.75; m.metalness = r.metal ?? 0;
      m.flatShading = true;
      if (r.emissive) { m.emissive.set(r.emissive); m.emissiveIntensity = r.ei ?? 1; }
      m.userData.baseEmissive = m.emissive.clone();
      if (o.material.name !== 'Eyes') {
        m.onBeforeCompile = (sh) => {
          sh.uniforms.rimColor = this.rim;
          sh.fragmentShader = sh.fragmentShader.replace('#include <common>', '#include <common>\nuniform vec3 rimColor;')
            .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance += rimColor * pow(1.0 - max(dot(normal, normalize(vViewPosition)), 0.0), 2.2);');
        };
      }
      m.needsUpdate = true;
      this.mats.push(m);
    });
    fitHeight(this.model, 9.5);
    this.root = new THREE.Group();
    this.root.add(this.model);
    scene.add(this.root);
    this.nose = this.model.getObjectByName('Nose_end') || this.model.getObjectByName('Head');
    this.mixer = new THREE.AnimationMixer(this.model);
    this.clips = {};
    for (const c of gltf.animations) this.clips[c.name.split('|').pop().replace('Dragon_', '')] = c;
    this.fly = this.mixer.clipAction(this.clips.Flying).play();
    this.cur = this.fly;
    this.eyeLight = new THREE.PointLight(0xff4a10, 0, 14, 2);
    scene.add(this.eyeLight);
    this.radius = 3.6;
    this.reset();
    this.root.visible = false;
  }

  reset() {
    this.hp = this.maxHp = 3200; // tuned for melee that lands: about 3 minutes for a squad that fights well
    this.state = 'hidden';
    this.t = 0;
    this.yaw = Math.PI;
    this.root.position.set(ARENA.x, 30, ARENA.z + 8);
    this.flash = 0;
    this.phase = 1;
    this.staggerAt = 0.8;
    this.atk = null;
    this.cleanupTelegraphs();
    this.crossfade(this.fly);
    this.model.rotation.set(0, 0, 0);
  }

  get pos() { return this.root.position; }
  get alive() { return this.hp > 0; }

  crossfade(a, dur = 0.25, once = false, speed = 1) {
    if (once) { a.reset(); a.setLoop(THREE.LoopOnce, 1); a.clampWhenFinished = true; }
    a.timeScale = speed;
    a.play();
    if (this.cur !== a) { this.cur.crossFadeTo(a, dur, false); }
    a.setEffectiveWeight(1);
    this.cur = a;
  }
  anim(name, speed = 1) { this.crossfade(this.mixer.clipAction(this.clips[name]), 0.18, true, speed); }

  cleanupTelegraphs() { if (this.tele) { for (const t of this.tele) this.fx.removeTelegraph(t); } this.tele = []; }

  flyby() {
    this.root.visible = true;
    this.state = 'flyby';
    this.t = 0;
    this.audio.roar(0.6);
  }

  intro() {
    this.root.visible = true;
    this.state = 'intro';
    this.t = 0;
    this.root.position.set(ARENA.x, 34, ARENA.z + 6);
    this.yaw = Math.PI;
  }

  hurt(amount, ally, from) {
    if (!this.alive || this.state === 'hidden' || this.state === 'intro') return false;
    const mult = this.state === 'stagger' ? 1.5 : this.state === 'recover' ? 1.2 : 1;
    const dmg = Math.round(amount * mult);
    this.hp = Math.max(0, this.hp - dmg);
    this.flash = Math.max(this.flash, 0.6);
    this.brain.observe_damage(ally, dmg);
    if (this.atk) this.atk.taken += dmg;
    this.fx.number(from || this.pos.clone().setY(4), String(dmg), mult > 1 ? 'crit' : 'hit');
    const frac = this.hp / this.maxHp;
    if (frac <= 0) { this.die(); return true; }
    if (frac < 0.66 && this.phase === 1) this.enrage(2);
    else if (frac < 0.33 && this.phase === 2) this.enrage(3);
    else if (frac < this.staggerAt && this.state !== 'stagger') {
      this.staggerAt -= 0.2;
      this.finishAttack();
      this.state = 'stagger'; this.t = 0;
      this.anim('Hit', 0.8);
      this.audio.roar(0.4);
      this.game.toast('It staggers! Strike now', 'good');
    }
    return true;
  }

  enrage(phase) {
    this.phase = phase;
    this.finishAttack();
    this.state = 'roar'; this.t = 0;
    this.anim('Attack', 0.6);
    this.audio.roar(1);
    this.game.shake(0.9);
    this.game.toast(phase === 2 ? 'Varekhal takes to the air in fury' : 'Varekhal burns with everything it has learned', 'bad');
    this.fx.ring(this.pos, 0xff5a1a, 14, 1.0);
  }

  die() {
    this.finishAttack();
    this.state = 'dead'; this.t = 0;
    this.anim('Death', 0.6);
    this.audio.roar(1.2);
    this.game.shake(1);
    this.game.onDragonDead();
  }

  finishAttack() {
    if (this.atk) {
      const a = this.atk;
      const r = Math.max(-1, Math.min(1, a.dealt / 40 + a.kills * 0.6 - a.taken / 80));
      this.brain.reward(r);
      this.atk = null;
    }
    this.cleanupTelegraphs();
    if (this.fireSfx) { this.fireSfx(); this.fireSfx = null; }
  }

  chooseAttack() {
    const views = new Float32Array(16);
    this.game.heroes.forEach((h, i) => {
      const d = Math.hypot(h.pos.x - this.pos.x, h.pos.z - this.pos.z);
      const a = Math.atan2(h.pos.x - this.pos.x, h.pos.z - this.pos.z) - this.yaw;
      const rel = Math.abs(Math.atan2(Math.sin(a), Math.cos(a)));
      views.set([h.alive ? 1 : 0, d, rel < 1.0 ? 0 : rel < 2.2 ? 1 : 2, h.hp / h.maxHp], i * 4);
    });
    const r = this.brain.decide(views);
    if (r < 0) return null;
    return { kind: r & 15, target: this.game.heroes[(r >> 4) & 15], aim: (r >> 8) & 15, dealt: 0, kills: 0, taken: 0, hitSet: new Set() };
  }

  /** Damage every hero inside telegraph t once per attack. */
  strike(t, dmg, { knock = 0, unblockable = false, multi = false } = {}) {
    for (const h of this.game.heroes) {
      if (!h.alive || !t.contains(h.pos)) continue;
      if (!multi && this.atk.hitSet.has(h)) continue;
      this.atk.hitSet.add(h);
      const before = h.hp;
      const hit = this.game.damageHero(h, dmg, { from: this.pos, knock, unblockable });
      if (hit) {
        this.atk.dealt += before - h.hp;
        if (!h.alive) this.atk.kills++;
        this.brain.note_hit(this.atk.kind);
      }
    }
  }

  update(dt) {
    this.mixer.update(dt);
    this.t += dt;
    this.flash = Math.max(0, this.flash - dt * 5);
    for (const m of this.mats) if (m.userData.baseEmissive) m.emissive.copy(m.userData.baseEmissive).lerp(HIT, this.flash * 0.3);
    const head = this.nose.getWorldPosition(this.tmpHead || (this.tmpHead = new THREE.Vector3()));
    this.eyeLight.position.copy(head);
    this.eyeLight.intensity = this.root.visible ? 3 + (this.atk ? 4 : 0) : 0;
    const p = this.pos;
    const bob = Math.sin(performance.now() / 600) * 0.35;

    switch (this.state) {
      case 'hidden': return;
      case 'flyby': {
        const k = this.t / 4.5;
        p.set(-70 + k * 140, 26 - Math.sin(k * Math.PI) * 8, 60 + k * 50);
        this.yaw = Math.atan2(140, 50);
        if (k >= 1) { this.state = 'hidden'; this.root.visible = false; }
        break;
      }
      case 'intro': {
        const k = Math.min(1, this.t / 3.2);
        p.y = THREE.MathUtils.lerp(34, HOVER, 1 - Math.pow(1 - k, 3));
        if (k >= 1 && !this.landed) {
          this.landed = true;
          this.fx.dust(p, 80, 9); this.fx.ring(p, 0xffa060, 16, 1.2);
          this.anim('Attack', 0.55); this.audio.roar(1.2); this.game.shake(1);
        }
        if (this.t > 5) { this.state = 'idle'; this.t = 0; this.landed = false; this.crossfade(this.fly); }
        break;
      }
      case 'roar':
        if (this.t > 2.2) { this.state = 'idle'; this.t = 0; this.crossfade(this.fly); }
        break;
      case 'stagger':
        p.y = THREE.MathUtils.lerp(p.y, 0.4, dt * 4);
        if (this.t > 2.6) { this.state = 'idle'; this.t = 0; this.crossfade(this.fly); }
        break;
      case 'dead':
        p.y = THREE.MathUtils.lerp(p.y, -0.6, dt * 1.5);
        if (this.t > 1.2 && !this.crashed) { this.crashed = true; this.fx.dust(p, 120, 10); this.game.shake(1); }
        return;
      case 'idle': {
        const target = this.game.nearestHero(p) || this.game.player;
        const want = this.phase >= 2 ? 1.0 : 1.5;
        // stalk into sword range (body edge about 2 m from the hero) so melee can actually land
        const dx = target.pos.x - p.x, dz = target.pos.z - p.z, d = Math.hypot(dx, dz);
        const desired = this.radius + 2;
        const sp = Math.max(-0.4, Math.min(1, (d - desired) / 3)) * 3.2 * dt;
        if (d > 0.1) { p.x += (dx / d) * sp - (dz / d) * dt * 0.5; p.z += (dz / d) * sp + (dx / d) * dt * 0.5; }
        this.clampArena();
        this.turnToward(target.pos, 2.5, dt);
        p.y = THREE.MathUtils.lerp(p.y, HOVER + bob, dt * 3);
        if (this.t > want) {
          this.atk = this.chooseAttack();
          if (this.atk) { this.state = 'attack'; this.t = 0; this.atkStage = 0; }
        }
        break;
      }
      case 'attack':
        this.runAttack(dt, head, bob);
        break;
      case 'recover': // the punish window: low, slow and open after every attack
        p.y = THREE.MathUtils.lerp(p.y, 0.3, dt * 5);
        if (this.t > this.recoverFor) { this.state = 'idle'; this.t = 0; this.crossfade(this.fly); }
        break;
    }
    this.root.rotation.y = this.yaw;
  }

  clampArena() {
    const p = this.pos, dx = p.x - ARENA.x, dz = p.z - ARENA.z, d = Math.hypot(dx, dz), m = ARENA.r - 4;
    if (d > m) { p.x = ARENA.x + (dx / d) * m; p.z = ARENA.z + (dz / d) * m; }
  }
  turnToward(q, rate, dt) {
    const y = Math.atan2(q.x - this.pos.x, q.z - this.pos.z);
    let d = y - this.yaw;
    d = Math.atan2(Math.sin(d), Math.cos(d));
    this.yaw += Math.sign(d) * Math.min(Math.abs(d), rate * dt);
  }

  runAttack(dt, head, bob) {
    const a = this.atk, p = this.pos, tgt = a.target, fast = this.phase === 3 ? 0.75 : this.phase === 2 ? 0.88 : 1;
    const wind = (s) => s * fast;
    const done = () => {
      this.finishAttack();
      this.state = 'recover'; this.t = 0;
      this.recoverFor = this.phase === 3 ? 0.8 : this.phase === 2 ? 1.1 : 1.5;
    };
    switch (a.kind) {
      case ATK.BITE: {
        if (this.atkStage === 0) {
          this.turnToward(tgt.pos, 4, dt);
          a.spot = tgt.pos.clone();
          const t = this.fx.telegraph('circle', { radius: 3.4 });
          t.mesh.position.set(a.spot.x, 0.06, a.spot.z);
          this.tele.push(t);
          this.atkStage = 1; this.t = 0;
          this.audio.growl();
        } else if (this.atkStage === 1) {
          const k = this.t / wind(0.95);
          this.tele[0].mat.uniforms.progress.value = k;
          this.turnToward(a.spot, 5, dt);
          if (k >= 0.55 && !a.lunged) { a.lunged = true; this.anim('Attack', 0.9); }
          if (a.lunged) { const dx = a.spot.x - p.x, dz = a.spot.z - p.z, d = Math.hypot(dx, dz); if (d > 3.5) { p.x += dx / d * 18 * dt; p.z += dz / d * 18 * dt; } }
          p.y = THREE.MathUtils.lerp(p.y, 0.6, dt * 6);
          if (k >= 1) {
            this.strike(this.tele[0], 30, { knock: 5 });
            this.fx.dust(a.spot, 30, 5); this.game.shake(0.45); this.audio.slam(0.6);
            this.atkStage = 2; this.t = 0;
          }
        } else if (this.t > 0.9) done();
        break;
      }
      case ATK.FIRE: {
        const range = 17, angle = 0.95;
        if (this.atkStage === 0) {
          const t = this.fx.telegraph('cone', { radius: range, angle, color: 0xff6a1a });
          this.tele.push(t);
          this.atkStage = 1; this.t = 0;
          this.audio.inhale();
        }
        const t = this.tele[0];
        let aimYaw = Math.atan2(tgt.pos.x - p.x, tgt.pos.z - p.z);
        if (a.aim === 1) aimYaw += 0.32; else if (a.aim === 2) aimYaw -= 0.32;
        if (this.atkStage === 1) {
          this.turnToward({ x: p.x + Math.sin(aimYaw), z: p.z + Math.cos(aimYaw) }, 3, dt);
          const k = this.t / wind(1.15);
          t.mat.uniforms.progress.value = k;
          t.mesh.position.set(p.x, 0.06, p.z);
          t.setYaw(this.yaw);
          p.y = THREE.MathUtils.lerp(p.y, HOVER + 1.2, dt * 3);
          if (k >= 1) { this.atkStage = 2; this.t = 0; this.anim('Attack2', 0.95); this.fireSfx = this.audio.fire(); }
        } else if (this.atkStage === 2) {
          // sweep slightly while breathing, so standing still is never safe
          this.yaw += Math.sin(this.t * 2.2) * 0.35 * dt;
          t.mesh.position.set(p.x, 0.06, p.z); t.setYaw(this.yaw);
          t.mat.uniforms.progress.value = 1;
          const dir = new THREE.Vector3(Math.sin(this.yaw), -0.35, Math.cos(this.yaw));
          this.fx.fire(head, dir, 0.35, 19, 9);
          this.fx.flash(head.clone().addScaledVector(dir, 5), 0xff7a2a, 14);
          if (((this.t * 6) | 0) !== a.tick) { a.tick = (this.t * 6) | 0; this.strike(t, 7, { multi: true, unblockable: false }); }
          if (this.t > 1.8) { this.atkStage = 3; this.t = 0; if (this.fireSfx) { this.fireSfx(); this.fireSfx = null; } this.cleanupTelegraphs(); }
        } else if (this.t > 0.7) done();
        break;
      }
      case ATK.DIVE: {
        if (this.atkStage === 0) {
          this.atkStage = 1; this.t = 0;
          this.audio.roar(0.5);
          const t = this.fx.telegraph('circle', { radius: 6 });
          this.tele.push(t);
          t.mesh.visible = false;
        } else if (this.atkStage === 1) { // rise
          p.y = THREE.MathUtils.lerp(p.y, 17, dt * 2.5);
          if (this.t > 1.0) { this.atkStage = 2; this.t = 0; this.tele[0].mesh.visible = true; }
        } else if (this.atkStage === 2) { // track the target's shadow
          const t = this.tele[0];
          const lock = this.t > wind(1.3);
          if (!lock) t.mesh.position.lerp(new THREE.Vector3(tgt.pos.x, 0.06, tgt.pos.z), Math.min(1, dt * 5));
          t.mat.uniforms.progress.value = this.t / wind(1.8);
          p.x = THREE.MathUtils.lerp(p.x, t.mesh.position.x, dt * 2);
          p.z = THREE.MathUtils.lerp(p.z, t.mesh.position.z - 1.5, dt * 2);
          this.turnToward(t.mesh.position, 3, dt);
          if (this.t > wind(1.8)) { this.atkStage = 3; this.t = 0; this.anim('Attack', 1.2); a.spot = t.mesh.position.clone(); }
        } else if (this.atkStage === 3) { // slam
          const s = a.spot;
          p.y = THREE.MathUtils.lerp(p.y, 0.2, Math.min(1, dt * 14));
          p.x = THREE.MathUtils.lerp(p.x, s.x, dt * 10); p.z = THREE.MathUtils.lerp(p.z, s.z, dt * 10);
          if (this.t > 0.3 && !a.slammed) {
            a.slammed = true;
            this.strike(this.tele[0], 38, { knock: 8, unblockable: true });
            this.fx.dust(s, 90, 12); this.fx.ring(s, 0xffa060, 14, 0.8);
            this.fx.sparks(s.clone().setY(0.4), 40);
            this.game.shake(1); this.audio.slam(1);
            this.cleanupTelegraphs();
          }
          if (this.t > 1.6) done();
        }
        this.clampArena();
        break;
      }
      case ATK.TAIL: {
        if (this.atkStage === 0) {
          const t = this.fx.telegraph('ring', { radius: 8.5, inner: 1.5 });
          t.mesh.position.set(p.x, 0.06, p.z);
          this.tele.push(t);
          this.atkStage = 1; this.t = 0; this.audio.growl();
        } else if (this.atkStage === 1) {
          const k = this.t / wind(0.85);
          this.tele[0].mat.uniforms.progress.value = k;
          p.y = THREE.MathUtils.lerp(p.y, 0.5, dt * 5);
          if (k >= 1) { this.atkStage = 2; this.t = 0; this.anim('Attack2', 1.4); this.audio.whoosh(); }
        } else if (this.atkStage === 2) {
          this.yaw += dt * Math.PI * 2 / 0.6;
          if (this.t > 0.25 && !a.hit) { a.hit = true; this.strike(this.tele[0], 26, { knock: 7 }); this.fx.dust(p, 50, 8); this.game.shake(0.5); }
          if (this.t > 0.6) { this.atkStage = 3; this.t = 0; this.cleanupTelegraphs(); }
        } else if (this.t > 0.9) done();
        break;
      }
      case ATK.GUST: {
        if (this.atkStage === 0) {
          const t = this.fx.telegraph('circle', { radius: 9, color: 0xffb04a });
          t.mesh.position.set(p.x, 0.06, p.z);
          this.tele.push(t);
          this.atkStage = 1; this.t = 0;
        } else if (this.atkStage === 1) {
          const k = this.t / wind(0.8);
          this.tele[0].mat.uniforms.progress.value = k;
          p.y = THREE.MathUtils.lerp(p.y, HOVER + 2.5, dt * 3);
          if (k >= 1) {
            this.anim('Attack2', 1.1); this.audio.whoosh();
            this.strike(this.tele[0], 12, { knock: 12 });
            this.fx.dust(p.clone().setY(0), 100, 14); this.fx.ring(p, 0xffd0a0, 18, 0.7); this.game.shake(0.5);
            this.atkStage = 2; this.t = 0; this.cleanupTelegraphs();
          }
        } else if (this.t > 1.0) done();
        break;
      }
      default: done();
    }
    void bob;
  }

  get attackName() { return this.atk ? NAMES[this.atk.kind] : ''; }
}
const HIT = new THREE.Color(0xff5a20);
