import * as THREE from 'three';
import { Actor } from './actor.js';
import { moveAxis, held, consume } from './input.js';

const TAU = Math.PI * 2;
const angDiff = (a, b) => Math.atan2(Math.sin(a - b), Math.cos(a - b));
const flatDist = (a, b) => Math.hypot(a.x - b.x, a.z - b.z);
const yawTo = (from, to) => Math.atan2(to.x - from.x, to.z - from.z);

/** True if `t` is inside a melee swing from actor `a` (range from body edge, arc in radians). */
function inSwing(a, t, range, arc) {
  const d = flatDist(a.pos, t.pos) - (t.radius || 0.45);
  if (d > range) return false;
  return arc >= TAU || Math.abs(angDiff(yawTo(a.pos, t.pos), a.yaw)) <= arc / 2 || d < 0.3;
}

/** Push velocity (knockback) and apply it through the level's collision. */
function integrate(actor, game, dt) {
  if (actor.vel.lengthSq() > 0.01) {
    game.level.move(actor.pos, actor.vel.x * dt, actor.vel.z * dt, actor.radius);
    actor.vel.multiplyScalar(Math.pow(0.02, dt));
  }
}

const LIGHT = [
  { clip: '1H_Melee_Attack_Slice_Diagonal', dmg: 22, hitAt: 0.36, speed: 1.35, range: 2.3, arc: 2.2, stam: 9 },
  { clip: '1H_Melee_Attack_Slice_Horizontal', dmg: 24, hitAt: 0.36, speed: 1.35, range: 2.3, arc: 2.6, stam: 9 },
  { clip: 'Dualwield_Melee_Attack_Chop', dmg: 36, hitAt: 0.44, speed: 1.2, range: 2.5, arc: 1.8, stam: 12, heavy: true },
];
const HEAVY = { clip: '2H_Melee_Attack_Spin', dmg: 46, hitAt: 0.42, speed: 1.05, range: 3.0, arc: TAU, stam: 30, heavy: true };
export const COST = { dodge: 22, sprint: 14 };

// ------------------------------------------------------------------ player
export class Player {
  constructor(actor, game) {
    this.a = actor; this.game = game; this.idx = 0;
    this.state = 'free'; this.timer = 0; this.combo = 0; this.comboWindow = 0;
    this.potions = 3; this.maxPotions = 3; this.stamDelay = 0; this.revive = 0;
  }
  get pos() { return this.a.pos; }

  reset() { this.state = 'free'; this.timer = 0; this.a.cancel(); this.a.loop('Idle'); this.revive = 0; }

  canAct() { return this.state === 'free' || this.state === 'block'; }

  /** Any action can start while stamina is above zero (it may dip to 0), so presses never feel dead. */
  spend(n) {
    if (this.a.stamina <= 1) { this.game.toast('Out of stamina', 'warn', 0.8); this.game.staminaEmpty?.(); return false; }
    this.a.stamina = Math.max(0, this.a.stamina - n); this.stamDelay = 0.45; return true;
  }

  /** Forward direction of input in world space, using the camera yaw. */
  wish() {
    const m = moveAxis(), y = this.game.camYaw;
    return { x: Math.sin(y) * m.y - Math.cos(y) * m.x, z: Math.cos(y) * m.y + Math.sin(y) * m.x, len: Math.hypot(m.x, m.y) };
  }

  startAttack(atk) {
    this.queued = false;
    if (!this.spend(atk.stam)) return;
    const lock = this.game.lockTarget;
    if (lock) this.a.yaw = yawTo(this.pos, lock.pos);
    else { const w = this.wish(); if (w.len > 0.2) this.a.yaw = Math.atan2(w.x, w.z); }
    this.atk = { ...atk, done: false };
    this.atkDur = this.timer = this.a.play(atk.clip, { speed: atk.speed, fade: 0.06 });
    this.state = 'attack';
    this.game.audio.swing(atk.heavy);
  }

  update(dt) {
    const a = this.a, g = this.game;
    if (!a.alive) return;
    this.timer -= dt;
    this.comboWindow -= dt;
    this.stamDelay -= dt;
    if (this.stamDelay <= 0 && this.state !== 'block') a.stamina = Math.min(100, a.stamina + 45 * dt);
    if (this.state === 'block') a.stamina = Math.min(100, a.stamina + 8 * dt);
    const w = this.wish();
    const lock = g.lockTarget;
    const controllable = g.control;

    // queued presses are only consumed when the player can act on them
    if (controllable) {
      // a click anywhere in the swing queues the next combo hit, so fast clicking always chains
      if (this.state === 'attack' && !this.atk.heavy && consume('light')) this.queued = true;
      if (this.state === 'attack' && this.atk.done && this.queued && this.combo < LIGHT.length) {
        this.queued = false;
        this.startAttack(LIGHT[this.combo++]);
      }
      if (this.canAct() || (this.state === 'attack' && this.atk.done && this.timer < 0.25)) {
        if (consume('dodge')) this.dodge(w);
        else if (consume('heavy')) { this.combo = 0; this.startAttack(HEAVY); }
        else if (consume('light')) {
          if (this.comboWindow <= 0 || this.combo >= LIGHT.length) this.combo = 0;
          this.startAttack(LIGHT[this.combo++]);
        } else if (consume('potion')) this.drink();
      }
    }

    switch (this.state) {
      case 'attack': {
        const atk = this.atk, k = 1 - this.timer / this.atkDur;
        if (k < atk.hitAt) { // lunge toward the target during wind-up
          const step = (lock && flatDist(this.pos, lock.pos) - lock.radius < 1.4) ? 0 : 3.2 * dt;
          g.level.move(this.pos, Math.sin(a.yaw) * step, Math.cos(a.yaw) * step, a.radius);
          if (lock) a.faceToward(lock.pos, 8, dt);
        }
        if (!atk.done && k >= atk.hitAt) {
          atk.done = true;
          let any = false;
          for (const t of g.targets()) if (inSwing(a, t, atk.range + (t.radius > 2 ? 0.6 : 0), atk.arc)) { g.hitTarget(t, atk.dmg * (0.9 + Math.random() * 0.2), 0, atk.heavy, a); any = true; }
          if (any) { g.hitstop(atk.heavy ? 0.11 : 0.06); g.shake(atk.heavy ? 0.25 : 0.12); }
          if (atk.arc >= TAU) g.fx.dust(this.pos, 16, 3);
        }
        if (this.timer <= 0) { this.state = 'free'; this.comboWindow = 0.55; if (this.combo >= LIGHT.length) this.combo = 0; }
        break;
      }
      case 'dodge': {
        const k = 1 - this.timer / this.dodgeDur;
        const sp = 7.5 * Math.max(0, 1 - k * 1.1);
        g.level.move(this.pos, this.dodgeDir.x * sp * dt, this.dodgeDir.z * sp * dt, a.radius);
        if (this.timer <= 0) this.state = 'free';
        break;
      }
      case 'potion':
        if (!this.healed && this.timer < this.potionDur * 0.45) {
          this.healed = true;
          a.hp = Math.min(a.maxHp, a.hp + 60);
          g.fx.heal(this.pos); g.audio.heal();
          g.fx.number(this.pos.clone().setY(2), '+60', 'heal');
        }
        this.move(w, dt, 1.2, lock);
        if (this.timer <= 0) this.state = 'free';
        break;
      case 'hit':
        if (this.timer <= 0) this.state = 'free';
        break;
      case 'revive':
        if (!held.interact || !this.reviving || this.reviving.alive) { this.state = 'free'; this.revive = 0; a.loop('Idle'); break; }
        this.revive += dt / 2.2;
        a.faceToward(this.reviving.pos, 8, dt);
        if (this.revive >= 1) { g.reviveHero(this.reviving); this.state = 'free'; this.revive = 0; }
        break;
      case 'block':
        if (!held.block || !controllable) { this.state = 'free'; break; }
        a.loop('Blocking');
        if (lock) a.faceToward(lock.pos, 10, dt);
        this.move(w, dt, 1.9, lock, true);
        break;
      case 'free': {
        if (controllable && held.block) { this.state = 'block'; break; }
        const downed = g.downedNear(this.pos);
        if (controllable && downed && held.interact) { this.state = 'revive'; this.reviving = downed; this.revive = 0; a.loop('Interact'); break; }
        if (!controllable) { a.loop('Idle'); break; }
        const sprint = held.sprint && w.len > 0.3 && a.stamina > 2;
        if (sprint) { a.stamina -= COST.sprint * dt; this.stamDelay = 0.5; }
        this.move(w, dt, sprint ? 7.6 : 5.0, sprint ? null : lock);
        break;
      }
    }
    integrate(a, g, dt);
  }

  move(w, dt, speed, lock, quiet = false) {
    const a = this.a;
    const v = speed * Math.min(1, w.len);
    if (w.len > 0.05) this.game.level.move(this.pos, w.x / Math.max(w.len, 1e-3) * v * dt, w.z / Math.max(w.len, 1e-3) * v * dt, a.radius);
    if (lock) {
      a.faceToward(lock.pos, 10, dt);
      if (quiet) return;
      if (w.len < 0.1) { a.loop('Idle'); return; }
      const rel = angDiff(Math.atan2(w.x, w.z), a.yaw);
      if (Math.abs(rel) < 0.8) a.loop('Running_A', v / 5);
      else if (Math.abs(rel) > 2.3) a.loop('Walking_Backwards', 1.3);
      else a.loop(rel > 0 ? 'Running_Strafe_Left' : 'Running_Strafe_Right', 0.9);
      return;
    }
    if (w.len > 0.05) a.face(Math.atan2(w.x, w.z), 12, dt);
    if (quiet) return;
    if (w.len < 0.1) a.loop('Idle');
    else if (v < 2.6) a.loop('Walking_A', 1.1);
    else a.loop(v > 6 ? 'Running_B' : 'Running_A', v > 6 ? 1.1 : v / 5);
  }

  dodge(w) {
    if (!this.spend(COST.dodge)) return;
    const a = this.a;
    let dir = w.len > 0.2 ? { x: w.x / w.len, z: w.z / w.len } : { x: -Math.sin(a.yaw), z: -Math.cos(a.yaw) };
    const rel = angDiff(Math.atan2(dir.x, dir.z), a.yaw);
    let clip = 'Dodge_Forward';
    if (this.game.lockTarget || w.len <= 0.2) {
      if (Math.abs(rel) > 2.3) clip = 'Dodge_Backward';
      else if (Math.abs(rel) > 0.8) clip = rel > 0 ? 'Dodge_Left' : 'Dodge_Right';
    } else a.yaw = Math.atan2(dir.x, dir.z);
    this.dodgeDir = dir;
    this.dodgeDur = this.timer = Math.min(0.62, this.a.play(clip, { speed: 1.35, fade: 0.05 }));
    a.iframes = 0.42;
    this.state = 'dodge';
    this.combo = 0;
    this.game.audio.dodge();
    this.game.onPlayerDodge(dir);
  }

  drink() {
    if (this.potions <= 0) { this.game.toast('No flasks left', 'warn', 0.8); return; }
    if (this.a.hp >= this.a.maxHp) return;
    this.potions--;
    this.healed = false;
    this.potionDur = this.timer = this.a.play('Use_Item', { speed: 1.3 });
    this.state = 'potion';
  }

  /** Called by the game when the player takes a hit that is not dodged. */
  onHurt(dmg, heavy) {
    if (this.state === 'block') { this.a.play('Block_Hit', { speed: 1.4 }); return; }
    if (dmg < 8 && !heavy) return;
    this.state = 'hit';
    this.timer = Math.min(0.5, this.a.play(Math.random() < 0.5 ? 'Hit_A' : 'Hit_B', { speed: 1.4 }));
  }
}

// ------------------------------------------------------------------ companions
const ROLE = {
  Barbarian: { kind: 'brute', slot: [-1.8, -1.4], react: 0.35 },
  Mage: { kind: 'healer', slot: [1.8, -2.4], react: 0.25 },
  Rogue: { kind: 'ranger', slot: [0.2, -3.6], react: 0.2 },
};

export class Companion {
  constructor(actor, game, idx) {
    this.a = actor; this.game = game; this.idx = idx;
    this.role = ROLE[actor.name];
    this.cd = Math.random(); this.healCd = 2; this.timer = 0; this.state = 'free'; this.dangerT = 0; this.swing = 0;
    this.strafe = Math.random() < 0.5 ? 1 : -1;
  }
  get pos() { return this.a.pos; }
  reset() { this.state = 'free'; this.timer = 0; this.a.cancel(); this.a.loop('Idle'); this.dangerT = 0; }

  update(dt) {
    const a = this.a, g = this.game;
    if (!a.alive) return;
    this.cd -= dt; this.healCd -= dt; this.timer -= dt;
    integrate(a, g, dt);
    if (this.state === 'cast') { this.castTick(); if (this.timer <= 0) this.state = 'free'; else return; }
    if (this.state === 'hit') { if (this.timer <= 0) this.state = 'free'; else return; }

    // get out of telegraphs, after a short human-like reaction time
    const danger = g.fx.danger(a.pos);
    if (danger) this.dangerT += dt; else this.dangerT = 0;
    if (danger && this.dangerT > this.role.react) {
      const c = danger.mesh.position;
      let dx = a.pos.x - c.x, dz = a.pos.z - c.z;
      if (danger.shape === 'cone') { // run sideways out of a breath cone
        const yw = danger.mesh.rotation.z, side = Math.sign(angDiff(Math.atan2(dx, dz), yw)) || 1;
        dx = Math.sin(yw + side * Math.PI / 2); dz = Math.cos(yw + side * Math.PI / 2);
      }
      const l = Math.hypot(dx, dz) || 1;
      this.go(dx / l, dz / l, 6.4, dt);
      return;
    }

    const target = g.pickTarget(this);
    if (!target) return this.follow(dt);
    const d = flatDist(a.pos, target.pos) - target.radius;
    const kind = this.role.kind;

    if (kind === 'healer' && this.healCd <= 0) {
      const hurt = g.heroes.filter((h) => h.alive && h.hp / h.maxHp < 0.7).sort((x, y) => x.hp / x.maxHp - y.hp / y.maxHp)[0];
      if (hurt) {
        if (flatDist(a.pos, hurt.pos) > 11) return this.moveTo(hurt.pos, 5.2, dt);
        this.healTarget = hurt;
        this.cast('Spellcast_Raise', 'heal', 1.2);
        this.healCd = 7.5;
        return;
      }
    }
    if (kind === 'brute') {
      if (d > 1.5) return this.moveTo(target.pos, 5.6, dt);
      a.faceToward(target.pos, 10, dt);
      if (this.cd <= 0) {
        this.swing ^= 1;
        this.cast(this.swing ? 'Dualwield_Melee_Attack_Slice' : 'Dualwield_Melee_Attack_Chop', 'melee', 1.15);
        this.target = target; this.cd = 1.5 + Math.random() * 0.4;
        g.audio.swing(false);
      } else a.loop('Idle');
      return;
    }
    // ranged: hold a band of distance and circle
    const want = kind === 'healer' ? 9 : 11.5;
    a.faceToward(target.pos, 8, dt);
    if (d > want + 2.5) return this.moveTo(target.pos, 5.2, dt);
    if (d < want - 3) { const y = yawTo(target.pos, a.pos); this.go(Math.sin(y), Math.cos(y), 4.5, dt, true); return; }
    if (this.cd <= 0) {
      this.target = target;
      if (kind === 'healer') { this.cast('Spellcast_Shoot', 'bolt', 1.2); this.cd = 2.4 + Math.random() * 0.6; }
      else { this.cast('1H_Ranged_Shoot', 'arrow', 1.3); this.cd = 1.5 + Math.random() * 0.4; }
      return;
    }
    const y = yawTo(target.pos, a.pos) + this.strafe * Math.PI / 2;
    if (Math.random() < dt * 0.3) this.strafe *= -1;
    this.go(Math.sin(y), Math.cos(y), 2.2, dt, true);
  }

  cast(clip, what, speed) {
    this.state = 'cast'; this.what = what; this.fired = false;
    this.dur = this.timer = this.a.play(clip, { speed });
  }
  castTick() {
    const g = this.game, k = 1 - this.timer / this.dur;
    if (this.fired || k < 0.45) return;
    this.fired = true;
    if (this.what === 'melee') {
      if (this.target.alive && inSwing(this.a, this.target, 1.9 + (this.target.radius > 2 ? 0.6 : 0), 2.2)) g.hitTarget(this.target, 17 + Math.random() * 6, this.idx, false, this.a);
    } else if (this.what === 'heal') {
      const h = this.healTarget;
      if (h && h.alive) {
        const amt = Math.min(45, h.maxHp - h.hp);
        h.hp += amt;
        g.fx.heal(h.pos); g.audio.heal();
        g.fx.number(h.pos.clone().setY(2), '+' + Math.round(amt), 'heal');
        g.onHeal(this.idx, amt);
      }
    } else {
      const from = this.a.pos.clone().add(new THREE.Vector3(Math.sin(this.a.yaw) * 0.6, 1.3, Math.cos(this.a.yaw) * 0.6));
      g.shoot(from, this.target, this.what === 'bolt' ? 15 : 12, this.idx, this.what);
    }
  }

  follow(dt) {
    const p = this.game.player.a, [sx, sz] = this.role.slot;
    const c = Math.cos(p.yaw), s = Math.sin(p.yaw);
    const tx = p.pos.x + sx * c + sz * s, tz = p.pos.z - sx * s + sz * c;
    const d = Math.hypot(tx - this.a.pos.x, tz - this.a.pos.z);
    if (d < 0.6) { this.a.loop('Idle'); return; }
    this.moveTo({ x: tx, z: tz }, d > 5 ? 7.2 : d > 2 ? 5 : 2.2, dt);
  }
  moveTo(p, speed, dt) {
    const dx = p.x - this.a.pos.x, dz = p.z - this.a.pos.z, l = Math.hypot(dx, dz) || 1;
    this.go(dx / l, dz / l, speed, dt);
  }
  go(x, z, speed, dt, keepFacing = false) {
    const a = this.a;
    const before = a.pos.clone();
    this.game.level.move(a.pos, x * speed * dt, z * speed * dt, a.radius);
    const moved = before.distanceTo(a.pos) / dt;
    if (!keepFacing) a.face(Math.atan2(x, z), 10, dt);
    if (moved < 0.3) a.loop('Idle');
    else if (keepFacing) {
      const rel = angDiff(Math.atan2(x, z), a.yaw);
      a.loop(Math.abs(rel) > 2.3 ? 'Walking_Backwards' : rel > 0 ? 'Running_Strafe_Left' : 'Running_Strafe_Right', 0.8);
    } else a.loop(moved < 2.8 ? 'Walking_A' : 'Running_A', moved < 2.8 ? 1 : moved / 5);
  }
  onHurt(dmg, heavy) {
    if (dmg < 10 && !heavy) return;
    this.state = 'hit';
    this.timer = Math.min(0.5, this.a.play('Hit_A', { speed: 1.4 }));
  }
}

// ------------------------------------------------------------------ skeletons
const SK = {
  Skeleton_Minion: { hp: 70, dmg: 11, speed: 3.8, height: 1.7, poise: false, rim: 0x5a2a1a },
  Skeleton_Warrior: { hp: 150, dmg: 18, speed: 3.1, height: 2.0, poise: true, rim: 0x7a2010 },
};

let eyeTex = null;
/** One shared glow texture; each skeleton gets its own material so its eyes can brighten when it swings. */
function EYE_MAT() {
  if (!eyeTex) {
    const c = document.createElement('canvas'); c.width = c.height = 32;
    const g = c.getContext('2d'), gr = g.createRadialGradient(16, 16, 0, 16, 16, 16);
    gr.addColorStop(0, 'rgba(255,220,160,1)'); gr.addColorStop(0.3, 'rgba(255,80,20,0.9)'); gr.addColorStop(1, 'rgba(255,40,0,0)');
    g.fillStyle = gr; g.fillRect(0, 0, 32, 32);
    eyeTex = new THREE.CanvasTexture(c);
  }
  return new THREE.SpriteMaterial({ map: eyeTex, color: 0xffffff, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false, fog: false });
}

export class Skeleton {
  constructor(assets, game, type, x, z) {
    const s = SK[type];
    this.s = s; this.game = game; this.type = type;
    this.a = new Actor(assets['enemy:' + type], { name: type, height: s.height, hp: s.hp, team: 'enemy', rimColor: s.rim, headScale: 1 });
    this.a.pos.set(x, 0, z);
    this.a.yaw = Math.random() * TAU;
    const hand = this.a.model.getObjectByName('handslot.r');
    if (hand) hand.add(assets['weapon:blade'].scene.clone(true));
    game.scene.add(this.a.root);
    // eyes: glowing sprites, not lights (a real light per skeleton made every pixel slower)
    const eyes = new THREE.Group(), eyeMat = EYE_MAT();
    for (const x of [-0.07, 0.07]) {
      const e = new THREE.Sprite(eyeMat);
      e.scale.setScalar(0.16); e.position.set(x, s.height * 0.86, 0.14);
      eyes.add(e);
    }
    this.a.root.add(eyes);
    this.eyes = eyes;
    this.radius = 0.5;
    this.state = 'dormant';
    this.a.play('Skeletons_Inactive_Floor_Pose', { hold: true, fade: 0 });
    this.a.update(0.01);
    this.cd = 1 + Math.random();
    this.home = new THREE.Vector3(x, 0, z);
  }
  get pos() { return this.a.pos; }
  get alive() { return this.a.alive && this.state !== 'dormant' && this.state !== 'gone'; }

  awaken(delay = 0) {
    this.wake = delay;
    this.state = 'waking';
  }

  /** Collapse without a fight (the lair seals and the dragon's hold on them breaks). */
  crumble() {
    this.a.alive = false; this.a.hp = 0;
    this.state = 'dead'; this.timer = 0;
    this.a.play('Death_C_Skeletons', { hold: true });
  }

  hurt(dmg, ally, heavy) {
    const a = this.a, g = this.game;
    a.hp -= dmg;
    a.flash = 1;
    g.fx.number(a.pos.clone().setY(this.s.height), String(Math.round(dmg)), heavy ? 'crit' : 'hit');
    g.fx.sparks(a.pos.clone().setY(1.1), heavy ? 22 : 12);
    g.audio.bones();
    if (a.hp <= 0) {
      a.alive = false;
      this.state = 'dead'; this.timer = 0;
      a.play(Math.random() < 0.5 ? 'Death_A' : 'Death_B', { hold: true });
      g.onEnemyKilled(this);
      return;
    }
    if (!this.s.poise || heavy) {
      this.state = 'hit';
      this.timer = Math.min(0.55, a.play(Math.random() < 0.5 ? 'Hit_A' : 'Hit_B', { speed: 1.3 }));
      const y = yawTo(g.player.pos, a.pos);
      a.vel.set(Math.sin(y), 0, Math.cos(y)).multiplyScalar(heavy ? 5 : 2.5);
    }
  }

  update(dt) {
    const a = this.a, g = this.game;
    a.update(dt);
    this.timer -= dt;
    this.eyes.visible = this.state !== 'dormant' && this.state !== 'dead';
    this.eyes.children[0].material.opacity = this.state === 'attack' ? 1 : 0.75;
    a.rim.value.setHex(this.state === 'attack' && !this.hitDone ? 0xff4010 : this.s.rim);
    switch (this.state) {
      case 'dormant': return;
      case 'waking':
        this.wake -= dt;
        if (this.wake <= 0) {
          this.state = 'rising';
          this.timer = a.play('Skeletons_Awaken_Floor', { speed: 1.25 });
          g.fx.dust(a.pos, 18, 2.5);
          g.audio.bones();
        }
        return;
      case 'rising':
        if (this.timer <= 0) { this.state = 'chase'; a.loop('Idle_Combat'); }
        return;
      case 'dead':
        if (this.timer < -3) a.root.position.y -= dt * 0.4;
        if (this.timer < -6) { this.state = 'gone'; g.scene.remove(a.root); }
        return;
      case 'gone': return;
      case 'hit':
        integrate(a, g, dt);
        if (this.timer <= 0) this.state = 'chase';
        return;
      case 'attack': {
        const k = 1 - this.timer / this.dur;
        if (k < 0.4 && this.target) a.faceToward(this.target.pos, 5, dt);
        if (!this.hitDone && k >= 0.55) {
          this.hitDone = true;
          for (const h of g.heroes) if (h.alive && inSwing(a, h, 1.6, 1.6)) g.damageHero(h, this.s.dmg, { from: a.pos, knock: 3 });
        }
        if (this.timer <= 0) { this.state = 'chase'; this.cd = 1.2 + Math.random() * 1.2; }
        return;
      }
      case 'chase': {
        integrate(a, g, dt);
        this.cd -= dt;
        const t = g.nearestHero(a.pos);
        if (!t) { a.loop('Idle_Combat'); return; }
        this.target = t;
        const d = flatDist(a.pos, t.pos);
        a.faceToward(t.pos, 6, dt);
        // keep skeletons from stacking on each other
        let px = 0, pz = 0;
        for (const o of g.enemies) if (o !== this && o.alive) { const dd = flatDist(a.pos, o.pos); if (dd < 1.3) { px += (a.pos.x - o.pos.x) / (dd || 1); pz += (a.pos.z - o.pos.z) / (dd || 1); } }
        if (d > 1.7) {
          const sp = this.s.speed * dt;
          g.level.move(a.pos, Math.sin(a.yaw) * sp + px * dt, Math.cos(a.yaw) * sp + pz * dt, a.radius);
          a.loop(d > 5 ? 'Running_C' : 'Walking_D_Skeletons', d > 5 ? 1 : 1.2);
        } else if (this.cd <= 0) {
          this.state = 'attack'; this.hitDone = false;
          this.dur = this.timer = a.play(Math.random() < 0.5 ? '1H_Melee_Attack_Chop' : '1H_Melee_Attack_Slice_Diagonal', { speed: this.s.poise ? 0.75 : 0.9 });
          g.audio.swing(this.s.poise);
        } else { g.level.move(a.pos, px * dt, pz * dt, a.radius); a.loop('Idle_Combat'); }
      }
    }
  }
}

// ------------------------------------------------------------------ projectiles
export class Projectiles {
  constructor(game) {
    this.game = game; this.list = [];
    this.geo = new THREE.SphereGeometry(0.09, 8, 6);
    this.mats = {
      arrow: new THREE.MeshBasicMaterial({ color: 0xffd9a0 }),
      bolt: new THREE.MeshBasicMaterial({ color: 0xb48aff }),
    };
  }
  shoot(from, target, dmg, ally, kind) {
    const m = new THREE.Mesh(this.geo, this.mats[kind]);
    m.scale.setScalar(kind === 'bolt' ? 2.4 : 1);
    m.position.copy(from);
    this.game.scene.add(m);
    this.list.push({ m, target, dmg, ally, kind, life: 2.5, speed: kind === 'bolt' ? 20 : 34 });
    if (kind === 'arrow') this.game.audio.arrow();
  }
  update(dt) {
    const g = this.game;
    for (let i = this.list.length - 1; i >= 0; i--) {
      const p = this.list[i];
      p.life -= dt;
      const t = p.target;
      const aim = t.pos.clone().setY(t.radius > 2 ? Math.max(2.5, t.pos.y + 2.5) : 1.1);
      const dir = aim.sub(p.m.position);
      const dist = dir.length();
      p.m.position.addScaledVector(dir.normalize(), Math.min(dist, p.speed * dt));
      g.fx.add.emit(p.m.position, new THREE.Vector3(0, 0.3, 0), 0.25, p.kind === 'bolt' ? 0.5 : 0.18, p.kind === 'bolt' ? 4 : 2);
      const hit = dist < (t.radius > 2 ? 2.2 : 0.6);
      if (hit || p.life <= 0 || !t.alive) {
        if (hit && t.alive) g.hitTarget(t, p.dmg * (0.9 + Math.random() * 0.2), p.ally, false, null, p.m.position.clone());
        g.scene.remove(p.m);
        this.list.splice(i, 1);
      }
    }
  }
}
