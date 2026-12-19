import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { ShaderPass } from 'three/addons/postprocessing/ShaderPass.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import init, { Brain } from '../../crates/web/pkg/arcii_web.js';
import { loadAll, HEROES } from './assets.js';
import { Actor } from './actor.js';
import { buildLevel, ARENA } from './level.js';
import { Fx } from './fx.js';
import { Dragon } from './dragon.js';
import { Player, Companion, Skeleton, Projectiles, COST } from './units.js';
import { initAudio, sfx } from './audio.js';
import { initInput, pollPad, consume, consumeLook, clearPresses, settings, usingPad } from './input.js';
import './style.css';

const $ = (id) => document.getElementById(id);
const SAVE_KEY = 'arciimage.varekhal.v1';
const PREFS_KEY = 'arciimage.prefs.v2';
// v1 saved quality 'high' by default; keep only sensitivity and invert from it so everyone starts on auto quality
const oldPrefs = JSON.parse(localStorage.getItem('arciimage.prefs.v1') || '{}');
const prefs = Object.assign({ quality: 'auto', sens: oldPrefs.sens ?? 1, invertY: oldPrefs.invertY ?? false }, JSON.parse(localStorage.getItem(PREFS_KEY) || '{}'));
Object.assign(settings, { sens: prefs.sens, invertY: prefs.invertY });

// ------------------------------------------------------------------ renderer
const canvas = $('c');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: false, powerPreference: 'high-performance' });
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.15;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFShadowMap;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(55, 1, 0.1, 600);
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
scene.environmentIntensity = 0.18;

const composer = new EffectComposer(renderer);
composer.addPass(new RenderPass(scene, camera));
const bloom = new UnrealBloomPass(new THREE.Vector2(256, 256), 0.6, 0.55, 0.78);
composer.addPass(bloom);
composer.addPass(new OutputPass());
// Final grade: vignette, film grain, a red pulse when the player is hurt.
const gradePass = new ShaderPass({
  uniforms: { tDiffuse: { value: null }, time: { value: 0 }, hurt: { value: 0 }, fade: { value: 0 } },
  vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
  fragmentShader: `uniform sampler2D tDiffuse; uniform float time, hurt, fade; varying vec2 vUv;
    float h(vec2 p){ return fract(sin(dot(p, vec2(12.9898,78.233)) + time) * 43758.5453); }
    void main(){
      vec3 c = texture2D(tDiffuse, vUv).rgb;
      vec2 q = vUv - 0.5; float r = dot(q, q);
      c *= mix(1.0, 0.35, smoothstep(0.12, 0.55, r));
      c = mix(c, c * vec3(1.05, 0.98, 0.92), 0.5);
      c += (h(vUv * 800.0) - 0.5) * 0.035;
      c = mix(c, vec3(0.5, 0.02, 0.0), hurt * smoothstep(0.05, 0.4, r) * 0.7);
      gl_FragColor = vec4(c * (1.0 - fade), 1.0);
    }`,
});
composer.addPass(gradePass);

// auto starts at medium and steps down if the measured frame rate is low
let level = prefs.quality === 'auto' ? 'medium' : prefs.quality;
const QUALITY = {
  high: { ratio: Math.min(devicePixelRatio, 1.5), shadows: true, bloom: true },
  medium: { ratio: 1, shadows: true, bloom: true },
  low: { ratio: 0.75, shadows: false, bloom: false },
};
function applyQuality() {
  const q = QUALITY[level];
  const shadowsChanged = renderer.shadowMap.enabled !== q.shadows;
  renderer.setPixelRatio(q.ratio);
  renderer.shadowMap.enabled = q.shadows;
  bloom.enabled = q.bloom;
  bloom.strength = 0.55;
  resize();
  if (!shadowsChanged) return;
  scene.traverse((o) => { if (o.material) (Array.isArray(o.material) ? o.material : [o.material]).forEach((m) => { m.needsUpdate = true; }); });
}
function resize() {
  const w = innerWidth, h = innerHeight;
  renderer.setSize(w, h, false);
  composer.setPixelRatio(renderer.getPixelRatio());
  composer.setSize(w, h);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
addEventListener('resize', resize);

// ------------------------------------------------------------------ game object shared with units and the dragon
const game = {
  scene, camera, audio: sfx, heroes: [], enemies: [], control: false, camYaw: 0, lockTarget: null,
  toast, shake: (k) => { shakeAmt = Math.max(shakeAmt, k); },
  hitstop: (t) => { hitstopT = Math.max(hitstopT, t); },
  staminaEmpty: () => { const b = $('st-fill').parentElement; b.classList.remove('empty'); void b.offsetWidth; b.classList.add('empty'); },
};
let shakeAmt = 0, hitstopT = 0, hurtFx = 0;
let state = 'loading'; // loading | title | play | paused | dead | victory
let phase = 'explore'; // explore | intro | boss
let camPitch = 0.36, camDist = 6.4;
let brain, L, fx, dragon, player, companions, proj;
let encounters, checkpoint, flybyDone, gateLine, story, stats;

// ------------------------------------------------------------------ boot
initInput(canvas, () => state === 'play' && game.control);
resize();
(async () => {
  const [assets] = await Promise.all([loadAll((p) => { $('load-fill').style.width = (p * 100).toFixed(0) + '%'; }), init()]);
  brain = new Brain((Math.random() * 2 ** 31) >>> 0);
  const saved = localStorage.getItem(SAVE_KEY);
  if (saved) { try { brain.load(Uint8Array.from(atob(saved), (c) => c.charCodeAt(0))); } catch { /* corrupt save: start fresh */ } }
  build(assets);
  applyQuality();
  $('loading').classList.add('hidden');
  showTitle();
  requestAnimationFrame(frame);
})().catch((e) => { $('load-text').textContent = 'Failed to load: ' + e.message; console.error(e); });

function build(assets) {
  const knightBox = new THREE.Box3().setFromObject(assets['hero:Knight'].scene);
  L = buildLevel(scene, assets, 1.85 / (knightBox.max.y - knightBox.min.y));
  game.level = L;
  fx = game.fx = new Fx(scene, camera);
  proj = new Projectiles(game);
  const cfg = {
    Knight: { hp: 160, rim: 0x5a6aa0 }, Barbarian: { hp: 190, rim: 0x8a4a2a },
    Mage: { hp: 110, rim: 0x6a4ab8 }, Rogue: { hp: 120, rim: 0x2a8a6a },
  };
  const actors = HEROES.map((n) => {
    const a = new Actor(assets['hero:' + n], { name: n, hp: cfg[n].hp, rimColor: cfg[n].rim, height: n === 'Barbarian' ? 1.95 : 1.85 });
    scene.add(a.root);
    a.loop('Idle');
    return a;
  });
  game.heroes = actors; // brain order: You, Barbarian, Mage, Rogue
  player = game.player = new Player(actors[0], game);
  companions = actors.slice(1).map((a, i) => new Companion(a, game, i + 1));
  dragon = game.dragon = new Dragon(assets.dragon, { scene, fx, audio: sfx, brain, game });
  game.assets = assets;
  checkpoint = { x: 0, z: -2, name: 'The Old Road' };
  respawnWorld(true);
}

const ENCOUNTERS = [
  { at: 20, label: 'The risen dead block the road', spawn: [['Skeleton_Minion', -3, 29], ['Skeleton_Minion', -8, 32], ['Skeleton_Minion', -5, 35]], bark: ['Barbarian', 'The graves are moving. Good — I was bored.'] },
  { at: 37, label: 'The graves empty around you', spawn: [['Skeleton_Minion', -9, 43], ['Skeleton_Minion', -3, 45], ['Skeleton_Warrior', -6, 47], ['Skeleton_Minion', -1, 42]], bark: ['Rogue', 'They were waiting in the graves. Back to back!'] },
  { at: 54, label: 'The crypt guard wakes', spawn: [['Skeleton_Warrior', -1, 62], ['Skeleton_Minion', 3, 60], ['Skeleton_Minion', -3, 65], ['Skeleton_Warrior', 4, 67]], bark: ['Rogue', 'Big ones. Keep their backs to me.'] },
  { at: 70, label: 'Its watchers drop from the walls', spawn: [['Skeleton_Warrior', 5, 76], ['Skeleton_Minion', 1, 77], ['Skeleton_Minion', 7, 79]], bark: ['Barbarian', 'It flew over to look at us, and left these behind. Cowards.'] },
  { at: 82, label: 'Last of the dragon\'s thralls', spawn: [['Skeleton_Minion', 4, 89], ['Skeleton_Minion', -1, 91], ['Skeleton_Warrior', 2, 95], ['Skeleton_Minion', -3, 94]], bark: ['Mage', 'Its servants. We\'re close.'] },
];
const CHECKPOINTS = [{ x: 4, z: 6, name: 'Roadside Shrine' }, { x: -8, z: 50, name: 'Crypt Shrine' }, { x: 5.5, z: 93, name: 'Gate Shrine' }];

/** Put the squad at the checkpoint; rebuild skeletons of encounters not yet cleared. */
function respawnWorld(first = false) {
  if (!encounters) encounters = ENCOUNTERS.map((e) => ({ ...e, started: false, cleared: false, units: [] }));
  for (const e of game.enemies) scene.remove(e.a.root);
  game.enemies = [];
  for (const e of encounters) {
    e.started = false;
    e.units = e.cleared ? [] : e.spawn.map(([t, x, z]) => new Skeleton(game.assets, game, t, x, z));
    game.enemies.push(...e.units);
  }
  game.heroes.forEach((h, i) => {
    h.alive = true; h.hp = h.maxHp; h.stamina = 100; h.vel.set(0, 0, 0); h.iframes = 0;
    h.pos.set(checkpoint.x + (i % 2 ? 1.4 : -1.4) * (i > 0), 0, checkpoint.z - (i > 1 ? 1.6 : 0) - i * 0.3);
    h.yaw = 0;
  });
  player.reset(); companions.forEach((c) => c.reset());
  player.potions = player.maxPotions;
  game.lockTarget = null;
  game.camYaw = 0;
  phase = 'explore';
  L.walkable = L.walkableOpen || (L.walkableOpen = L.walkable);
  dragon.reset();
  gateLine = null;
  if (first) { flybyDone = false; story = new Set(); stats = { deaths: 0, start: performance.now() }; }
}

// ------------------------------------------------------------------ combat glue (called from units and the dragon)
game.targets = () => {
  const t = game.enemies.filter((e) => e.alive);
  if (phase === 'boss' && dragon.alive && dragon.pos.y < 4.5 && !['hidden', 'intro', 'flyby', 'dead'].includes(dragon.state)) t.push(dragon);
  return t;
};
game.pickTarget = (c) => {
  if (game.lockTarget && game.lockTarget.alive && Math.random() < 0.7) return game.lockTarget;
  const ts = game.targets();
  let best = null, bd = 22;
  for (const t of ts) { const d = t.pos.distanceTo(c.pos) - (t.radius || 0); if (d < bd) { bd = d; best = t; } }
  return best;
};
game.nearestHero = (p) => {
  let best = null, bd = Infinity;
  for (const h of game.heroes) if (h.alive) { const d = Math.hypot(h.pos.x - p.x, h.pos.z - p.z); if (d < bd) { bd = d; best = h; } }
  return best;
};
game.hitTarget = (t, dmg, ally, heavy, attacker, at) => {
  if (t === dragon) {
    const p = at || (attacker ? attacker.pos.clone().lerp(dragon.pos, 0.6).setY(2.2) : dragon.pos.clone().setY(3));
    if (dragon.hurt(dmg * (heavy ? 1.1 : 1), ally, p)) { fx.sparks(p, heavy ? 26 : 14, 0); sfx.hit(heavy); }
  } else t.hurt(dmg, ally, heavy);
  if (ally === 0) stats.dealt = (stats.dealt || 0) + dmg;
};
/** Returns true if the hit connected. Handles dodge i-frames, blocking, knockback, downing. */
game.damageHero = (h, dmg, { from, knock = 0, unblockable = false } = {}) => {
  if (!h.alive || h.iframes > 0) {
    if (h === player.a && h.iframes > 0 && !game.perfectShown) { game.perfectShown = true; setTimeout(() => (game.perfectShown = false), 600); fx.number(h.pos.clone().setY(2.1), 'DODGED', 'dodge'); }
    return false;
  }
  const isPlayer = h === player.a;
  const yaw = Math.atan2(from.x - h.pos.x, from.z - h.pos.z);
  if (isPlayer && player.state === 'block' && !unblockable && Math.abs(Math.atan2(Math.sin(yaw - h.yaw), Math.cos(yaw - h.yaw))) < 1.4) {
    h.stamina -= dmg * 1.6;
    sfx.parry();
    fx.sparks(h.pos.clone().setY(1.2).add(new THREE.Vector3(Math.sin(yaw) * 0.5, 0, Math.cos(yaw) * 0.5)), 20, 2);
    if (h.stamina <= 0) { h.stamina = 0; toast('Guard broken', 'bad', 1); player.state = 'hit'; player.timer = 1.0; h.play('Hit_B', { speed: 0.8 }); }
    else { player.onHurt(dmg, false); dmg *= 0.2; }
  }
  dmg = Math.round(dmg);
  h.hp -= dmg;
  h.flash = 1;
  if (knock) h.vel.set(-Math.sin(yaw), 0, -Math.cos(yaw)).multiplyScalar(knock);
  fx.number(h.pos.clone().setY(2), String(dmg), isPlayer ? 'taken' : 'ally');
  sfx.hit(dmg > 20);
  if (isPlayer) { hurtFx = Math.min(1, hurtFx + dmg / 40); game.shake(Math.min(0.6, dmg / 50)); }
  if (h.hp <= 0) {
    h.hp = 0; h.alive = false;
    h.cancel();
    h.play(Math.random() < 0.5 ? 'Death_A' : 'Death_B', { hold: true });
    if (game.lockTarget === h) game.lockTarget = null;
    if (isPlayer) onPlayerDown();
    else toast(`${h.name} is down — hold E near them to revive`, 'bad', 2.5);
  } else if (isPlayer) { if (player.state !== 'block') player.onHurt(dmg, knock > 4); }
  else companions[game.heroes.indexOf(h) - 1].onHurt(dmg, knock > 4);
  return true;
};
game.downedNear = (p) => game.heroes.find((h) => !h.alive && h !== player.a && h.pos.distanceTo(p) < 2.4) || null;
game.reviveHero = (h) => {
  h.alive = true; h.hp = Math.round(h.maxHp * 0.45);
  h.play('Lie_StandUp', { speed: 1.2 });
  fx.heal(h.pos); sfx.heal();
  toast(`${h.name} is back on their feet`, 'good', 1.6);
};
game.shoot = (from, target, dmg, ally, kind) => proj.shoot(from, target, dmg, ally, kind);
game.onHeal = (idx, amt) => { if (phase === 'boss') brain.observe_heal(idx, amt); };
game.onPlayerDodge = (dir) => {
  if (phase !== 'boss') return;
  // dodge direction relative to the dragon: 0 left, 1 right, 2 back (away), 3 toward
  const toP = Math.atan2(player.pos.x - dragon.pos.x, player.pos.z - dragon.pos.z);
  const rel = Math.atan2(Math.sin(Math.atan2(dir.x, dir.z) - toP), Math.cos(Math.atan2(dir.x, dir.z) - toP));
  brain.observe_dodge(Math.abs(rel) < 0.8 ? 2 : Math.abs(rel) > 2.3 ? 3 : rel > 0 ? 0 : 1);
};
game.onEnemyKilled = () => { stats.kills = (stats.kills || 0) + 1; if (game.lockTarget && !game.lockTarget.alive) game.lockTarget = null; };
game.onDragonDead = () => {
  game.lockTarget = null;
  brain.end_attempt(false);
  saveBrain();
  subtitle('Mage', 'It\'s over… but it learned so much about us. Imagine if it had one more try.', 6);
  setTimeout(() => endScreen('victory'), 4500);
};

function onPlayerDown() {
  stats.deaths++;
  game.control = false;
  if (phase === 'boss' || phase === 'intro') { brain.end_attempt(true); saveBrain(); }
  setTimeout(() => endScreen('dead'), 2200);
}
function saveBrain() {
  const b = brain.save();
  let s = '';
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000));
  try { localStorage.setItem(SAVE_KEY, btoa(s)); } catch { /* storage full or blocked: keep playing without persistence */ }
}

// ------------------------------------------------------------------ flow
function showTitle() {
  state = 'title';
  const j = JSON.parse(brain.journal());
  $('title-attempts').textContent = j.attempts ? `Varekhal has fought your squad ${j.attempts} time${j.attempts > 1 ? 's' : ''} and won ${j.wins}. It remembers.` : 'Varekhal has never seen you fight. Yet.';
  show('title');
}
function show(id) {
  for (const s of ['title', 'pause', 'dead', 'victory', 'controls']) $(s).classList.toggle('hidden', s !== id);
  $('hud').classList.toggle('hidden', !(id === null || id === 'pause'));
  if (id) $('lock').classList.add('hidden');
}
function begin() {
  initAudio();
  show(null);
  state = 'play';
  game.control = true;
  clearPresses();
  canvas.requestPointerLock?.();
  if (!story.has('intro')) {
    story.add('intro');
    subtitle('Barbarian', 'Varekhal burned Eastmere. And Holt. They say it learns how you fight, then never falls for it twice.', 6);
    setTimeout(() => subtitle('Mage', 'Then we don\'t fight the same way twice. Follow the road, Captain. The lair is past the Ashen Gate.', 6), 6200);
  }
}
function pause(on) {
  if (on && state === 'play') { state = 'paused'; show('pause'); document.exitPointerLock?.(); }
  else if (!on && state === 'paused') { state = 'play'; show(null); clearPresses(); canvas.requestPointerLock?.(); }
}
function endScreen(kind) {
  state = kind;
  document.exitPointerLock?.();
  const j = JSON.parse(brain.journal());
  const list = $(kind === 'dead' ? 'dead-journal' : 'win-journal');
  list.innerHTML = '';
  for (const line of j.lines) { const li = document.createElement('li'); li.textContent = line; list.appendChild(li); }
  if (!j.lines.length) list.innerHTML = '<li>It is still watching. Fight it to teach it.</li>';
  if (kind === 'victory') {
    const t = Math.round((performance.now() - stats.start) / 1000);
    $('win-stats').textContent = `Time ${Math.floor(t / 60)}m ${t % 60}s · Falls ${stats.deaths} · Varekhal's record vs you: ${j.wins}–${j.attempts - j.wins}`;
  } else {
    $('dead-sub').textContent = phase === 'boss' ? `Attempt ${j.attempts}. Varekhal remembers everything you just did.` : 'The road claims another. Rise at the last shrine.';
  }
  show(kind);
}
function retry() {
  const boss = phase === 'boss' || phase === 'intro';
  respawnWorld();
  if (boss) { placeAtGate(); startBoss(true); }
  begin();
}
function placeAtGate() {
  game.heroes.forEach((h, i) => { h.pos.set(ARENA.x - 3 + i * 2, 0, ARENA.z - ARENA.r + 6 - (i % 2)); h.yaw = 0; });
  game.camYaw = 0;
}

$('btn-begin').onclick = begin;
$('btn-controls').onclick = () => show('controls');
$('btn-controls-back').onclick = () => (state === 'paused' ? show('pause') : showTitle());
$('btn-resume').onclick = () => pause(false);
$('btn-pause-controls').onclick = () => show('controls');
$('btn-checkpoint').onclick = () => { stats.deaths++; if (phase === 'boss') { brain.end_attempt(true); saveBrain(); } retry(); };
$('btn-retry').onclick = retry;
$('btn-again').onclick = () => { respawnWorld(); placeAtGate(); startBoss(true); begin(); };
$('btn-forget').onclick = () => {
  if (!confirm('Erase everything Varekhal has learned about your squad?')) return;
  localStorage.removeItem(SAVE_KEY);
  location.reload();
};
$('opt-quality').value = prefs.quality;
$('opt-sens').value = prefs.sens;
$('opt-invert').checked = prefs.invertY;
$('opt-quality').onchange = (e) => { prefs.quality = e.target.value; savePrefs(); level = prefs.quality === 'auto' ? 'medium' : prefs.quality; perf.n = 0; perf.sum = 0; applyQuality(); };
$('opt-sens').oninput = (e) => { prefs.sens = settings.sens = +e.target.value; savePrefs(); };
$('opt-invert').onchange = (e) => { prefs.invertY = settings.invertY = e.target.checked; savePrefs(); };
function savePrefs() { localStorage.setItem(PREFS_KEY, JSON.stringify(prefs)); }
canvas.addEventListener('click', () => { if (state === 'play' && document.pointerLockElement !== canvas) canvas.requestPointerLock?.(); });
document.addEventListener('pointerlockchange', () => { if (!document.pointerLockElement && state === 'play' && !usingPad()) pause(true); });

// ------------------------------------------------------------------ boss
function startBoss(quick = false) {
  phase = 'intro';
  game.control = false;
  game.lockTarget = null;
  L.walkable = (x, z) => Math.hypot(x - ARENA.x, z - ARENA.z) <= ARENA.r - 0.5;
  gateLine = { z: ARENA.z - ARENA.r + 1.5 };
  for (const e of game.enemies) if (e.alive) e.crumble();
  dragon.reset();
  dragon.intro();
  if (quick) dragon.t = 1.8;
  $('boss').classList.remove('hidden');
  const card = $('boss-card');
  card.classList.remove('show'); void card.offsetWidth; card.classList.add('show');
  sfx.roar(0.8);
  setTimeout(() => {
    if (phase !== 'intro') return;
    phase = 'boss'; game.control = true;
    game.lockTarget = dragon;
    subtitle('Rogue', quick ? 'It\'s watching who we protect. Mix it up.' : 'Spread out! Don\'t let it pin us together!', 4);
  }, quick ? 3400 : 5400);
}

// ------------------------------------------------------------------ UI helpers
let toastT = 0, subT = 0;
function toast(text, cls = '', dur = 2) { const el = $('toast'); el.textContent = text; el.className = 'show ' + cls; toastT = dur; }
function subtitle(who, text, dur = 4) { $('sub').innerHTML = `<b>${who}</b> ${text}`; $('sub').classList.add('show'); subT = dur; }

const partyEls = [1, 2, 3].map((i) => $('party').children[i - 1]);
const lag = { player: 1, boss: 1 };
const domCache = new Map();
/** Write a DOM value only when it changed; per-frame layout work was a real cost. */
function put(el, key, v) {
  let c = domCache.get(el);
  if (!c) domCache.set(el, (c = {}));
  if (c[key] === v) return;
  c[key] = v;
  if (key === 'text') el.textContent = v; else if (key === 'html') el.innerHTML = v; else el.style[key] = v;
}
const pct = (k) => (Math.round(k * 1000) / 10) + '%';
function updateHud(dt) {
  const p = player.a;
  const hpk = p.hp / p.maxHp;
  lag.player = hpk < lag.player ? Math.max(hpk, lag.player - dt * 0.35) : hpk;
  put($('hp-fill'), 'width', pct(hpk));
  put($('hp-lag'), 'width', pct(lag.player));
  put($('hp-num'), 'text', `${Math.ceil(p.hp)} / ${p.maxHp}`);
  put($('st-fill'), 'width', pct(p.stamina / 100));
  $('st-fill').classList.toggle('low', p.stamina < COST.dodge);
  put($('flask-n'), 'text', String(player.potions));
  $('ab-potion').classList.toggle('empty', player.potions === 0);
  $('ab-dodge').classList.toggle('empty', p.stamina < COST.dodge * 0.5);
  companions.forEach((c, i) => {
    const el = partyEls[i], h = c.a;
    put(el.querySelector('.fill'), 'width', pct(h.hp / h.maxHp));
    el.classList.toggle('down', !h.alive);
    put(el.querySelector('.state'), 'text', !h.alive ? 'DOWN' : c.state === 'cast' && c.what === 'heal' ? 'HEALING' : '');
  });
  if (phase === 'boss' || phase === 'intro') {
    const k = dragon.hp / dragon.maxHp;
    lag.boss = k < lag.boss ? Math.max(k, lag.boss - dt * 0.25) : k;
    put($('boss-fill'), 'width', pct(k));
    put($('boss-lag'), 'width', pct(lag.boss));
    put($('boss-atk'), 'text', dragon.attackName ? dragon.attackName.toUpperCase() : dragon.state === 'stagger' ? 'STAGGERED' : dragon.state === 'recover' ? 'OPENING — STRIKE' : '');
  } else $('boss').classList.add('hidden');
  // objective tracker
  let obj = 'Follow the road to the Ashen Gate', sub = '';
  const active = encounters.find((e) => e.started && !e.cleared);
  if (phase === 'boss' || phase === 'intro') { obj = 'Slay Varekhal'; sub = `Phase ${dragon.phase} of 3`; }
  else if (active) { obj = active.label; sub = `${active.units.filter((u) => !u.a.alive).length} / ${active.units.length} destroyed`; }
  else if (player.pos.z > 98) obj = 'Enter the lair';
  put($('obj-main'), 'text', obj); put($('obj-sub'), 'text', sub);
  // contextual prompt
  const downed = game.downedNear(player.pos);
  const prompt = $('prompt');
  if (downed && state === 'play') {
    prompt.classList.remove('hidden');
    put(prompt, 'html', `<kbd>${usingPad() ? 'A' : 'E'}</kbd> Hold to revive ${downed.name}<div class="ring" style="--k:${player.revive.toFixed(2)}"></div>`);
  } else prompt.classList.add('hidden');
  // lock-on marker
  const lm = $('lock');
  if (game.lockTarget && game.lockTarget.alive) {
    const t = game.lockTarget;
    const v = t.pos.clone().setY(t === dragon ? t.pos.y + 3.2 : 1.2).project(camera);
    lm.classList.toggle('hidden', v.z > 1);
    lm.style.transform = `translate(${(v.x * 0.5 + 0.5) * innerWidth}px, ${(-v.y * 0.5 + 0.5) * innerHeight}px) translate(-50%,-50%)`;
  } else lm.classList.add('hidden');
  if ((toastT -= dt) <= 0) $('toast').classList.remove('show');
  if ((subT -= dt) <= 0) $('sub').classList.remove('show');
}

// ------------------------------------------------------------------ world logic per frame
let sectorT = 0;
function worldLogic(dt) {
  const pz = player.pos.z;
  for (const e of encounters) {
    if (!e.started && !e.cleared && pz > e.at) {
      e.started = true;
      e.units.forEach((u, i) => u.awaken(i * 0.35));
      subtitle(...e.bark, 4);
      sfx.bones();
    }
    if (e.started && !e.cleared && e.units.every((u) => !u.a.alive)) { e.cleared = true; if (phase === 'explore') toast('Path cleared', 'good', 1.6); }
  }
  for (const c of CHECKPOINTS) {
    if (Math.hypot(player.pos.x - c.x, player.pos.z - c.z) < 3.2 && checkpoint.name !== c.name) {
      checkpoint = c;
      player.potions = player.maxPotions;
      game.heroes.forEach((h) => { if (h.alive) h.hp = h.maxHp; });
      fx.heal(player.pos);
      sfx.heal();
      toast(`Shrine kindled — ${c.name}. Flasks refilled.`, 'good', 2.5);
    }
  }
  if (!flybyDone && pz > 66) {
    flybyDone = true;
    dragon.flyby();
    game.shake(0.4);
    setTimeout(() => subtitle('Rogue', 'Above us! …It didn\'t attack. It\'s watching how we move.', 5), 900);
  }
  if (!story.has('gate') && pz > 97) { story.add('gate'); subtitle('Mage', 'Past this gate is its lair. Whatever it learns about us, it keeps.', 5); }
  if (phase === 'explore' && Math.hypot(player.pos.x - ARENA.x, player.pos.z - ARENA.z) < ARENA.r - 5) startBoss();
  if (phase === 'boss') {
    if ((sectorT -= dt) <= 0) {
      sectorT = 0.8;
      const a = Math.atan2(player.pos.x - dragon.pos.x, player.pos.z - dragon.pos.z) - dragon.yaw;
      const rel = Math.abs(Math.atan2(Math.sin(a), Math.cos(a)));
      brain.observe_sector(rel < 1.0 ? 0 : rel < 2.2 ? 1 : 2);
    }
    if (gateLine) for (let i = 0; i < 3; i++) fx.fire(new THREE.Vector3(ARENA.x + (Math.random() - 0.5) * 12, 0.2, gateLine.z - 1), new THREE.Vector3(0, 1, 0), 0.6, 3, 1);
  }
  // lock-on toggle: dragon in the boss fight, otherwise the nearest skeleton in front of the camera
  if (consume('lock')) {
    if (game.lockTarget) game.lockTarget = null;
    else {
      const ts = game.targets();
      let best = null, bs = Infinity;
      for (const t of ts) {
        const d = player.pos.distanceTo(t.pos);
        const ang = Math.abs(Math.atan2(Math.sin(Math.atan2(t.pos.x - player.pos.x, t.pos.z - player.pos.z) - game.camYaw), Math.cos(Math.atan2(t.pos.x - player.pos.x, t.pos.z - player.pos.z) - game.camYaw)));
        const s = d + ang * 8;
        if (d < 25 && s < bs) { bs = s; best = t; }
      }
      game.lockTarget = best;
    }
  }
  if (game.lockTarget && (!game.lockTarget.alive || player.pos.distanceTo(game.lockTarget.pos) > 32)) game.lockTarget = null;
}

// ------------------------------------------------------------------ camera
const camPos = new THREE.Vector3(0, 4, -8), camLook = new THREE.Vector3();
function updateCamera(dt, rawDt) {
  const lk = consumeLook();
  const t = game.lockTarget;
  if (phase === 'intro') {
    // cinematic: low angle on the landing dragon
    const want = new THREE.Vector3(ARENA.x + 9, 2.2, ARENA.z - ARENA.r + 9);
    camPos.lerp(want, 1 - Math.pow(0.02, rawDt));
    camLook.lerp(dragon.pos.clone().setY(dragon.pos.y + 4), 1 - Math.pow(0.001, rawDt));
    camera.position.copy(camPos);
    camera.lookAt(camLook);
    game.camYaw = Math.atan2(camLook.x - camPos.x, camLook.z - camPos.z);
    return;
  }
  if (state === 'play') {
    game.camYaw -= lk.x;
    camPitch = THREE.MathUtils.clamp(camPitch + lk.y, -0.15, 1.1);
  }
  const head = player.pos.clone().setY(1.55);
  if (t) {
    const want = Math.atan2(t.pos.x - player.pos.x, t.pos.z - player.pos.z);
    game.camYaw += Math.atan2(Math.sin(want - game.camYaw), Math.cos(want - game.camYaw)) * (1 - Math.pow(0.004, rawDt));
    const big = t === dragon;
    camPitch = THREE.MathUtils.lerp(camPitch, big ? 0.2 : 0.34, 1 - Math.pow(0.1, rawDt));
  }
  // pull back when the dragon is close so its head stays in frame
  const near = t === dragon ? Math.max(0, 1 - (Math.hypot(player.pos.x - dragon.pos.x, player.pos.z - dragon.pos.z) - dragon.radius) / 8) : 0;
  const dist = THREE.MathUtils.lerp(camDist, phase === 'boss' ? 9.5 + near * 3 : 6.4, 1 - Math.pow(0.3, rawDt));
  camDist = dist;
  const cp = Math.cos(camPitch);
  const want = head.clone().add(new THREE.Vector3(-Math.sin(game.camYaw) * cp * dist, Math.sin(camPitch) * dist + 0.4, -Math.cos(game.camYaw) * cp * dist));
  want.y = Math.max(0.5, want.y);
  camPos.lerp(want, 1 - Math.pow(0.0005, rawDt));
  const look = t ? head.clone().lerp(t.pos.clone().setY(t === dragon ? t.pos.y + 3 + near * 2.5 : 1.2), t === dragon ? 0.35 : 0.25) : head.clone().add(new THREE.Vector3(Math.sin(game.camYaw) * 2, 0.2, Math.cos(game.camYaw) * 2));
  camLook.lerp(look, 1 - Math.pow(0.0005, rawDt));
  camera.position.copy(camPos);
  if (shakeAmt > 0.001) camera.position.add(new THREE.Vector3((Math.random() - 0.5), (Math.random() - 0.5), (Math.random() - 0.5)).multiplyScalar(shakeAmt * 0.5));
  camera.lookAt(camLook);
  shakeAmt *= Math.pow(0.004, rawDt);
}

// ------------------------------------------------------------------ main loop
let last = performance.now(), titleT = 0;
const perf = { n: 0, sum: 0 };
/** Auto quality: average 90 frames of play; below ~45 fps step down one level. */
function watchPerf(ms) {
  if (prefs.quality !== 'auto' || state !== 'play' || level === 'low') return;
  perf.sum += ms; perf.n++;
  if (perf.n < 90) return;
  const avg = perf.sum / perf.n;
  perf.n = 0; perf.sum = 0;
  if (avg > 22) { level = level === 'high' ? 'medium' : 'low'; applyQuality(); }
}
const STEP = 1 / 45; // the simulation never takes a step longer than this, so low fps is not slow motion
function simulate(dt) {
  if (state === 'play') worldLogic(dt);
  player.update(dt);
  companions.forEach((c) => c.update(dt));
  for (const e of game.enemies) e.update(dt);
  dragon.update(dt);
  proj.update(dt);
  pushOutOfDragon();
}
/** Heroes cannot walk through the dragon's body while it is on the ground. */
function pushOutOfDragon() {
  if (phase !== 'boss' || !dragon.alive || dragon.pos.y > 4.5) return;
  for (const h of game.heroes) {
    const dx = h.pos.x - dragon.pos.x, dz = h.pos.z - dragon.pos.z, d = Math.hypot(dx, dz), min = dragon.radius + h.radius;
    if (d >= min) continue;
    const k = d > 1e-3 ? (min - d) / d : 0;
    L.move(h.pos, d > 1e-3 ? dx * k : min, d > 1e-3 ? dz * k : 0, h.radius);
  }
}
function frame(now) {
  requestAnimationFrame(frame);
  const ms = now - last;
  const rawDt = Math.min(0.1, Math.max(0, ms / 1000));
  last = now;
  watchPerf(ms);
  pollPad(rawDt);
  if (consume('pause')) { if (state === 'play') pause(true); else if (state === 'paused') pause(false); }
  if (state === 'title' && consume('confirm')) begin();

  let dt = rawDt;
  if (hitstopT > 0) { hitstopT -= rawDt; dt = rawDt * 0.06; }
  const running = state === 'play' || state === 'dead' || state === 'victory';
  if (running) {
    const n = Math.ceil(dt / STEP - 1e-6) || 1;
    for (let i = 0; i < n; i++) simulate(dt / n);
  }
  game.heroes.forEach((h) => h.update(running ? dt : rawDt));
  fx.update(running ? dt : rawDt);
  L.update(now / 1000, player.pos, fx);

  if (state === 'title' || state === 'loading') {
    // slow orbit over the squad for the title screen
    titleT += rawDt * 0.05;
    camera.position.set(Math.sin(titleT) * 9, 3.2, -6 + Math.cos(titleT) * 9);
    camera.lookAt(0, 1.4, 2);
    camPos.copy(camera.position);
  } else updateCamera(dt, rawDt);

  hurtFx = Math.max(0, hurtFx - rawDt * 1.2);
  gradePass.uniforms.hurt.value = Math.max(hurtFx, player.a.alive ? Math.max(0, 0.35 - player.a.hp / player.a.maxHp) * 1.5 : 0.8);
  gradePass.uniforms.time.value = now / 1000;
  if (state === 'play' || state === 'paused') updateHud(rawDt);
  composer.render(rawDt);
}

// exposed for automated tests
window.__game = { game, renderer, get state() { return state; }, get phase() { return phase; }, get dragon() { return dragon; }, get quality() { return level; }, startBoss, begin };
