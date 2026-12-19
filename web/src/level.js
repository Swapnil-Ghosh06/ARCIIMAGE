import * as THREE from 'three';
import { grade } from './assets.js';

export const PATH = [[0, -6], [0, 16], [-7, 32], [-5, 50], [4, 66], [3, 82], [0, 100]].map(([x, z]) => new THREE.Vector2(x, z));
export const ARENA = { x: 0, z: 128, r: 25 };
const HALF_W = 6.5;

function rng(seed) { let s = seed; return () => ((s = (s * 16807) % 2147483647) / 2147483647); }

function distToPath(x, z) {
  let best = Infinity, along = 0, acc = 0;
  for (let i = 0; i < PATH.length - 1; i++) {
    const a = PATH[i], b = PATH[i + 1];
    const abx = b.x - a.x, abz = b.y - a.y, l2 = abx * abx + abz * abz;
    const t = Math.max(0, Math.min(1, ((x - a.x) * abx + (z - a.y) * abz) / l2));
    const d = Math.hypot(x - (a.x + abx * t), z - (a.y + abz * t));
    if (d < best) { best = d; along = acc + Math.sqrt(l2) * t; }
    acc += Math.sqrt(l2);
  }
  return { d: best, along };
}

function canvasTex(size, draw, repeat = 1) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  draw(c.getContext('2d'), size);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.repeat.set(repeat, repeat);
  t.anisotropy = 8;
  return t;
}

function noise(g, s, n, colors, rmin, rmax) {
  for (let i = 0; i < n; i++) {
    g.fillStyle = colors[(Math.random() * colors.length) | 0];
    g.globalAlpha = 0.05 + Math.random() * 0.12;
    const r = rmin + Math.random() * (rmax - rmin);
    g.beginPath(); g.arc(Math.random() * s, Math.random() * s, r, 0, Math.PI * 2); g.fill();
  }
  g.globalAlpha = 1;
}

export function buildLevel(scene, assets, worldScale) {
  const L = { colliders: [], lanterns: [] };
  const R = rng(7);

  // --- sky dome: ember horizon fading to night
  const sky = new THREE.Mesh(new THREE.SphereGeometry(400, 32, 16), new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    vertexShader: 'varying vec3 vP; void main() { vP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `varying vec3 vP; void main() {
      float h = vP.y;
      vec3 horizon = vec3(0.32, 0.09, 0.05), mid = vec3(0.06, 0.04, 0.08), top = vec3(0.01, 0.012, 0.03);
      vec3 c = mix(horizon, mid, smoothstep(-0.05, 0.25, h));
      c = mix(c, top, smoothstep(0.25, 0.8, h));
      float glow = pow(max(0.0, dot(vP, normalize(vec3(0.0, 0.05, 1.0)))), 6.0);
      c += vec3(0.5, 0.14, 0.04) * glow * 0.6;
      gl_FragColor = vec4(c, 1.0); }`,
  }));
  scene.add(sky);
  L.sky = sky;
  const moon = new THREE.Mesh(new THREE.CircleGeometry(9, 48), new THREE.MeshBasicMaterial({ color: 0xffe2c0, fog: false }));
  moon.position.set(-120, 140, -180); moon.lookAt(0, 0, 0);
  scene.add(moon);

  // --- distant mountains (silhouettes in the fog)
  const mtnMat = new THREE.MeshStandardMaterial({ color: 0x120e12, roughness: 1, flatShading: true });
  // jagged ridgeline: displaced cones, overlapping, so the horizon reads as rock rather than pyramids
  for (let i = 0; i < 40; i++) {
    const a = (i / 40) * Math.PI * 2 + R() * 0.1, d = 150 + R() * 70;
    const geo = new THREE.ConeGeometry(28 + R() * 34, 26 + R() * 48, 14, 6);
    const pa = geo.attributes.position, seed = R() * 100;
    for (let k = 0; k < pa.count; k++) {
      const x = pa.getX(k), y = pa.getY(k), z = pa.getZ(k), h = (y + 50) / 100;
      const n = Math.sin(x * 0.21 + seed) * Math.cos(z * 0.17 + seed) + Math.sin((x + z) * 0.5 + seed) * 0.4;
      pa.setXYZ(k, x * (1 + n * 0.25), y + n * 6 * h, z * (1 + n * 0.25));
    }
    geo.computeVertexNormals();
    const m = new THREE.Mesh(geo, mtnMat);
    m.position.set(Math.sin(a) * d, 4, 60 + Math.cos(a) * d);
    m.scale.x = 1.3 + R() * 0.8;
    m.rotation.y = R() * 6;
    scene.add(m);
  }

  // --- ground
  const groundTex = canvasTex(512, (g, s) => {
    g.fillStyle = '#1d1a19'; g.fillRect(0, 0, s, s);
    noise(g, s, 2500, ['#2c2622', '#120f0e', '#35302a', '#1a1a1f'], 2, 14);
    noise(g, s, 600, ['#3b2a22', '#0b0a0a'], 1, 3);
  }, 60);
  const ground = new THREE.Mesh(new THREE.PlaneGeometry(600, 600, 120, 120), new THREE.MeshStandardMaterial({ map: groundTex, roughness: 1, color: 0x8a8480 }));
  ground.rotation.x = -Math.PI / 2;
  ground.position.z = 60;
  ground.receiveShadow = true;
  scene.add(ground);
  // gentle hills away from the walkable path (plane is shifted +60 in z)
  const gp = ground.geometry.attributes.position;
  for (let i = 0; i < gp.count; i++) {
    const x = gp.getX(i), z = -gp.getY(i) + 60;
    const dp = distToPath(x, z).d, da = Math.hypot(x - ARENA.x, z - ARENA.z) - ARENA.r;
    const away = Math.min(dp - HALF_W - 3, da - 4);
    gp.setZ(i, away > 0 ? Math.min(14, away * 0.22) * (0.6 + 0.4 * Math.sin(x * 0.09) * Math.cos(z * 0.07)) + Math.sin(x * 0.3 + z * 0.2) * 0.3 * Math.min(1, away / 6) : 0);
  }
  gp.needsUpdate = true;
  ground.geometry.computeVertexNormals();

  // --- the road: worn flagstones
  const roadTex = canvasTex(512, (g, s) => {
    g.fillStyle = '#26221f'; g.fillRect(0, 0, s, s);
    for (let y = 0; y < s; y += 64) for (let x = (y / 64) % 2 ? -32 : 0; x < s; x += 64) {
      const v = 40 + Math.random() * 22;
      g.fillStyle = `rgb(${v},${v - 4},${v - 8})`; g.fillRect(x + 3, y + 3, 58, 58);
    }
    noise(g, s, 1500, ['#000', '#4a423a', '#2a1f1a'], 1, 6);
  }, 1);
  const pts = PATH.map((p) => new THREE.Vector3(p.x, 0.02, p.y));
  const curve = new THREE.CatmullRomCurve3(pts);
  const N = 160, verts = [], uvs = [], idx = [];
  let len = 0, prev = curve.getPoint(0);
  for (let i = 0; i <= N; i++) {
    const p = curve.getPoint(i / N), t = curve.getTangent(i / N);
    len += p.distanceTo(prev); prev = p;
    const nx = -t.z, nz = t.x, w = 2.6;
    verts.push(p.x + nx * w, 0.03, p.z + nz * w, p.x - nx * w, 0.03, p.z - nz * w);
    uvs.push(0, len / 5, 1, len / 5);
    if (i < N) { const a = i * 2; idx.push(a, a + 1, a + 2, a + 1, a + 3, a + 2); }
  }
  const roadGeo = new THREE.BufferGeometry();
  roadGeo.setAttribute('position', new THREE.Float32BufferAttribute(verts, 3));
  roadGeo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  roadGeo.setIndex(idx); roadGeo.computeVertexNormals();
  const road = new THREE.Mesh(roadGeo, new THREE.MeshStandardMaterial({ map: roadTex, roughness: 0.95, color: 0x9a948c }));
  road.receiveShadow = true;
  scene.add(road);

  // --- props: every copy of a model is drawn as one InstancedMesh, so the world can be dense and stay fast
  const batches = new Map();
  const m4 = new THREE.Matrix4(), q = new THREE.Quaternion(), up = new THREE.Vector3(0, 1, 0);
  const prop = (name, x, z, { s = 1, yaw = R() * 6.28, collide = 0, y = 0, tilt = 0 } = {}) => {
    if (!assets['env:' + name]) return;
    if (!batches.has(name)) batches.set(name, []);
    q.setFromAxisAngle(up, yaw);
    if (tilt) q.multiply(new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), tilt));
    batches.get(name).push(new THREE.Matrix4().compose(new THREE.Vector3(x, y, z), q.clone(), new THREE.Vector3().setScalar(worldScale * s)));
    if (collide) L.colliders.push({ x, z, r: collide * s });
  };
  /** Width of a model in metres at prop scale s (to place colliders and spacing from real sizes). */
  const widthOf = (name, s) => { const b = new THREE.Box3().setFromObject(assets['env:' + name].scene); return (b.max.x - b.min.x) * worldScale * s; };
  const flushProps = () => {
    for (const [name, mats] of batches) {
      const tpl = assets['env:' + name].scene.clone(true);
      grade(tpl, { dark: 0.55, desat: 0.55 });
      tpl.updateMatrixWorld(true);
      tpl.traverse((o) => {
        if (!o.isMesh) return;
        const im = new THREE.InstancedMesh(o.geometry, o.material, mats.length);
        mats.forEach((pm, i) => im.setMatrixAt(i, m4.multiplyMatrices(pm, o.matrixWorld)));
        im.castShadow = true; im.receiveShadow = true;
        im.computeBoundingSphere();
        scene.add(im);
      });
    }
  };
  // soft glow sprites stand in for lights on candles and lanterns (real lights are expensive)
  const glowTex = canvasTex(64, (g, s) => {
    const gr = g.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
    gr.addColorStop(0, 'rgba(255,214,150,1)'); gr.addColorStop(0.25, 'rgba(255,140,50,0.55)'); gr.addColorStop(1, 'rgba(255,90,20,0)');
    g.fillStyle = gr; g.fillRect(0, 0, s, s);
  });
  glowTex.wrapS = glowTex.wrapT = THREE.ClampToEdgeWrapping;
  const glows = [];
  const glow = (x, y, z, size = 1.2) => glows.push([x, y, z, size]);
  const flushGlows = () => {
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(glows.flatMap((g) => g.slice(0, 3)), 3));
    geo.setAttribute('size', new THREE.Float32BufferAttribute(glows.map((g) => g[3]), 1));
    const mat = new THREE.ShaderMaterial({
      uniforms: { map: { value: glowTex }, t: { value: 0 }, scale: { value: 600 } }, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
      vertexShader: `attribute float size; uniform float t, scale; varying float vF;
        void main() { vec4 mv = modelViewMatrix * vec4(position, 1.0); vF = 0.85 + 0.15 * sin(t * 9.0 + position.x * 3.1 + position.z);
          gl_PointSize = min(120.0, size * vF * scale / -mv.z); gl_Position = projectionMatrix * mv; }`,
      fragmentShader: 'uniform sampler2D map; varying float vF; void main() { gl_FragColor = texture2D(map, gl_PointCoord) * vF; }',
    });
    const pts = new THREE.Points(geo, mat);
    pts.frustumCulled = false;
    scene.add(pts);
    L.glowMat = mat;
  };

  const heightOf = (name, s) => { const b = new THREE.Box3().setFromObject(assets['env:' + name].scene); return (b.max.y - b.min.y) * worldScale * s; };
  /** A point beside the road: u along the road (0..1), off metres to the side (negative = left). */
  const side = (u, off) => {
    u = Math.min(1, Math.max(0, u)); // the curve has no points outside 0..1
    const p = curve.getPointAt(u), t = curve.getTangentAt(u);
    return { x: p.x - t.z * off, z: p.z + t.x * off, along: Math.atan2(-t.z, t.x) };
  };
  const clear = (x, z, m = 1) => distToPath(x, z).d > HALF_W + m;
  // dead forest: a dense near band and a deeper far band on both sides
  for (let u = 0; u < 1; u += 0.006) {
    for (const sd of [-1, 1]) {
      for (const [lo, hi, chance] of [[HALF_W + 2, HALF_W + 9, 0.8], [HALF_W + 10, HALF_W + 32, 0.9]]) {
        if (R() > chance) continue;
        const o = side(u + (R() - 0.5) * 0.004, sd * (lo + R() * (hi - lo)));
        if (!clear(o.x, o.z, 1.5)) continue;
        const k = R();
        prop(k < 0.4 ? 'tree_dead_large' : k < 0.75 ? 'tree_dead_medium' : 'tree_dead_small', o.x, o.z, { s: 1.5 + R() * 1.6, collide: 0.6, tilt: (R() - 0.5) * 0.12 });
      }
    }
  }
  // ruined walls follow the road, with rubble where they fell
  for (let u = 0.03, k = 0; u < 0.95; u += 0.055, k++) {
    const o = side(u, (k % 2 ? 1 : -1) * (HALF_W + 1.4 + R() * 1.5));
    if (!clear(o.x, o.z, 0.5)) continue;
    prop('wall_cracked', o.x, o.z, { s: 1.1 + R() * 0.5, yaw: o.along + (R() - 0.5) * 0.25 });
    if (R() < 0.6) { const r = side(u + 0.012, (k % 2 ? 1 : -1) * (HALF_W + 2.5)); prop('rubble_large', r.x, r.z, { s: 0.35 + R() * 0.25 }); }
    if (R() < 0.5) { const c = side(u - 0.012, (k % 2 ? 1 : -1) * (HALF_W + 1)); prop('barrier_column', c.x, c.z, { s: 0.9, yaw: o.along + R() * 0.6, collide: 0.7 }); }
  }
  // broken arches span the road: you pass under the old kingdom on the way to the lair
  for (const u of [0.16, 0.48, 0.74]) {
    const p = side(u, 0), sc = 15 / widthOf('arch', 1), w = widthOf('arch', sc);
    prop('arch', p.x, p.z, { s: sc, yaw: p.along });
    for (const sd of [-1, 1]) { const leg = side(u, sd * (w / 2 - w * 0.08)); L.colliders.push({ x: leg.x, z: leg.z, r: w * 0.08 }); }
  }
  // standing lanterns (glow only) and the litter of those who walked this road before
  for (let u = 0.02, k = 0; u < 0.97; u += 0.07, k++) {
    const o = side(u, (k % 2 ? 1 : -1) * 3.6);
    prop('lantern_standing', o.x, o.z, { s: 1.5, collide: 0.3 });
    glow(o.x, heightOf('lantern_standing', 1.5) * 0.8, o.z, 0.5);
  }
  for (let i = 0; i < 110; i++) {
    const o = side(R(), (R() < 0.5 ? -1 : 1) * (2.4 + R() * 4));
    prop(['skull', 'bone_A', 'bone_A', 'ribcage'][(R() * 4) | 0], o.x, o.z, { s: 0.35 + R() * 0.35, tilt: (R() - 0.5) * 0.6 });
  }
  // the graveyard: rows of graves on both sides between the first and third encounters, candles on some
  for (let i = 0; i < 90; i++) {
    const u = 0.22 + R() * 0.45, sd = R() < 0.5 ? -1 : 1;
    const o = side(u, sd * (HALF_W - 2.6 + R() * 9));
    if (distToPath(o.x, o.z).d < 3) continue;
    const k = ['grave_A', 'grave_B', 'gravestone', 'gravemarker_A', 'gravestone'][(R() * 5) | 0];
    prop(k, o.x, o.z, { s: 1.2 + R() * 0.3, yaw: o.along + (sd > 0 ? Math.PI : 0) + (R() - 0.5) * 0.4, collide: 0.5, tilt: (R() - 0.5) * 0.18 });
    if (R() < 0.22) { prop('candle_triple', o.x + 0.6, o.z + 0.4, { s: 1.4 }); glow(o.x + 0.6, 0.75, o.z + 0.4, 0.35); }
  }
  prop('crypt', -17, 44, { s: 2.4, yaw: 1.4, collide: 4 });
  prop('crypt', 17, 63, { s: 2.0, yaw: -1.6, collide: 3.4 });
  for (const [x, z, yaw] of [[6.5, 4, -1.2], [-10.5, 50, 1.2], [7.5, 92, -1.4]]) {
    prop('shrine_candles', x, z, { s: 1.4, yaw, collide: 0.8 });
    glow(x, 1.6, z, 0.9);
    prop('banner_thin_red', x + 1.2, z + 0.8, { s: 1.6, yaw });
  }
  for (const [x, z, yaw] of [[-8, 58, 0.4], [9, 38, 2.2], [-11, 76, 1.1], [8, 18, 0.2]]) prop('coffin', x, z, { s: 1.4, yaw, collide: 1 });
  for (let z = 26; z < 70; z += 2.2) { if (distToPath(-12, z).d > 3) prop(R() < 0.3 ? 'fence_broken' : 'fence', -12.5 + (z - 26) * 0.05, z, { s: 1.4, yaw: 1.57 }); }
  for (let z = 44; z < 80; z += 2.2) { if (distToPath(13, z).d > 3) prop(R() < 0.35 ? 'fence_broken' : 'fence', 13, z, { s: 1.4, yaw: 1.57 }); }
  // lanterns light the way
  for (const [x, z] of [[2.8, 6], [-3.5, 24], [-9, 38], [-2, 56], [6.5, 72], [3.5, 90]]) {
    prop('post_lantern', x, z, { s: 1.6, yaw: 0, collide: 0.3 });
    L.lanterns.push(new THREE.Vector3(x, 2.8, z));
  }
  // A fixed pool of real lights follows the lanterns nearest the player. Three.js lights every pixel with
  // every light, so the count must stay small and constant (changing it recompiles all shaders).
  L.lightPool = [0, 1, 2].map(() => { const l = new THREE.PointLight(0xffa050, 0, 16, 1.7); scene.add(l); return l; });
  // gate into the lair
  prop('arch_gate', 0, 101, { s: 2.6, yaw: 0 });
  L.colliders.push({ x: -5.2, z: 101, r: 1.3 }, { x: 5.2, z: 101, r: 1.3 });

  // --- the lair: a scorched crater with lava seams
  const lavaTex = canvasTex(1024, (g, s) => {
    g.fillStyle = '#000'; g.fillRect(0, 0, s, s);
    g.strokeStyle = '#ff6a1a'; g.lineCap = 'round';
    const crack = (x, y, a, l, w) => {
      if (l < 10 || w < 0.6) return;
      const nx = x + Math.cos(a) * l, ny = y + Math.sin(a) * l;
      g.lineWidth = w; g.shadowColor = '#ff3a00'; g.shadowBlur = 12;
      g.beginPath(); g.moveTo(x, y); g.lineTo(nx, ny); g.stroke();
      crack(nx, ny, a + (Math.random() - 0.5) * 0.8, l * 0.82, w * 0.85);
      if (Math.random() < 0.35) crack(nx, ny, a + (Math.random() - 0.5) * 2, l * 0.55, w * 0.6);
    };
    for (let i = 0; i < 14; i++) crack(s / 2, s / 2, (i / 14) * Math.PI * 2 + Math.random() * 0.3, 70, 6);
  });
  lavaTex.wrapS = lavaTex.wrapT = THREE.ClampToEdgeWrapping;
  lavaTex.repeat.set(1, 1);
  const floorTex = canvasTex(1024, (g, s) => {
    g.fillStyle = '#17120f'; g.fillRect(0, 0, s, s);
    noise(g, s, 5000, ['#2a1e18', '#0a0807', '#33251c', '#1c1310'], 3, 22);
  });
  floorTex.repeat.set(1, 1);
  const lair = new THREE.Mesh(new THREE.CircleGeometry(ARENA.r + 3, 96), new THREE.MeshStandardMaterial({
    map: floorTex, emissiveMap: lavaTex, emissive: 0xffffff, emissiveIntensity: 1.6, roughness: 0.95,
  }));
  lair.rotation.x = -Math.PI / 2;
  lair.position.set(ARENA.x, 0.04, ARENA.z);
  lair.receiveShadow = true;
  scene.add(lair);
  L.lavaMat = lair.material;
  const entrance = (a) => Math.abs(Math.atan2(Math.sin(a + Math.PI / 2), Math.cos(a + Math.PI / 2))) < 0.35; // the gap you came in by
  for (let i = 0; i < 18; i++) {
    const a = (i / 18) * Math.PI * 2 + 0.2;
    if (entrance(a)) continue;
    const x = ARENA.x + Math.cos(a) * (ARENA.r + 2), z = ARENA.z + Math.sin(a) * (ARENA.r + 2);
    if (i % 3 === 0) prop('rubble_large', x, z, { s: 2.2 });
    else prop('pillar', x, z, { s: 2.6, yaw: R() * 0.3, collide: 1.2, tilt: i % 5 === 0 ? 0.12 : 0 });
    if (i % 4 === 1) prop('banner_thin_red', x * 0.98 + ARENA.x * 0.02, z * 0.98 + ARENA.z * 0.02, { s: 2.4, yaw: -a + Math.PI / 2 });
  }
  // an outer ring of broken walls closes the crater in
  const wallW = widthOf('wall_cracked', 1.6);
  for (let a = 0; a < Math.PI * 2; a += wallW / (ARENA.r + 6)) {
    if (entrance(a)) continue;
    prop('wall_cracked', ARENA.x + Math.cos(a) * (ARENA.r + 6), ARENA.z + Math.sin(a) * (ARENA.r + 6), { s: 1.6, yaw: -a + Math.PI / 2, tilt: (R() - 0.5) * 0.1 });
  }
  // braziers burning on the rim
  L.braziers = [];
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * Math.PI * 2 + 0.6;
    if (entrance(a)) continue;
    const x = ARENA.x + Math.cos(a) * (ARENA.r - 0.5), z = ARENA.z + Math.sin(a) * (ARENA.r - 0.5);
    prop('barrier_column', x, z, { s: 0.6, yaw: -a });
    prop('candle_triple', x, z, { s: 3, y: heightOf('barrier_column', 0.6) * 0.5 });
    glow(x, 2.6, z, 1.6);
    L.braziers.push(new THREE.Vector3(x, 2.2, z));
  }
  // remains of those who came before
  for (let i = 0; i < 45; i++) {
    const a = R() * Math.PI * 2, d = 5 + R() * 19;
    prop(['skull', 'bone_A', 'ribcage', 'skull', 'bone_A'][(R() * 5) | 0], ARENA.x + Math.cos(a) * d, ARENA.z + Math.sin(a) * d, { s: 0.45 + R() * 0.5, tilt: (R() - 0.5) * 0.5 });
  }
  prop('ribcage', ARENA.x - 14, ARENA.z + 10, { s: 7, yaw: 0.6, collide: 2.5 });
  prop('ribcage', ARENA.x + 16, ARENA.z - 6, { s: 6, yaw: 2.2, collide: 2.2 });
  prop('skull', ARENA.x + 6, ARENA.z + 17, { s: 5, yaw: 3.6, collide: 2 });
  const lavaLight = new THREE.PointLight(0xff5a1a, 60, 45, 1.4);
  lavaLight.position.set(ARENA.x, 3, ARENA.z);
  scene.add(lavaLight);
  L.lavaLight = lavaLight;

  // --- lighting
  scene.add(new THREE.HemisphereLight(0x5a6a9a, 0x2a1810, 0.55));
  const moonLight = new THREE.DirectionalLight(0xb8c4ff, 1.5);
  moonLight.position.set(-30, 50, -20);
  moonLight.castShadow = true;
  moonLight.shadow.mapSize.set(2048, 2048);
  const sc = moonLight.shadow.camera;
  sc.left = sc.bottom = -32; sc.right = sc.top = 32; sc.near = 1; sc.far = 140;
  moonLight.shadow.bias = -0.0005; moonLight.shadow.normalBias = 0.03;
  scene.add(moonLight, moonLight.target);
  L.moon = moonLight;
  scene.fog = new THREE.FogExp2(0x1a0e0c, 0.022);

  // --- atmosphere: low ground fog (one instanced draw) and ash drifting around the camera
  const fogTex = canvasTex(128, (g, s) => {
    const gr = g.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
    gr.addColorStop(0, 'rgba(120,100,95,0.55)'); gr.addColorStop(1, 'rgba(120,100,95,0)');
    g.fillStyle = gr; g.fillRect(0, 0, s, s);
  });
  fogTex.wrapS = fogTex.wrapT = THREE.ClampToEdgeWrapping;
  const fogMesh = new THREE.InstancedMesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: fogTex, transparent: true, depthWrite: false, opacity: 0.35, color: 0x8a6a60 }), 140);
  for (let i = 0; i < 140; i++) {
    const inArena = i > 110;
    const o = inArena ? { x: ARENA.x + (R() - 0.5) * 40, z: ARENA.z + (R() - 0.5) * 40 } : side(R(), (R() - 0.5) * 30);
    const sz = 8 + R() * 10;
    fogMesh.setMatrixAt(i, m4.compose(new THREE.Vector3(o.x, 0.25 + R() * 0.6, o.z), q.setFromEuler(new THREE.Euler(-Math.PI / 2, 0, R() * 6.28)), new THREE.Vector3(sz, sz, 1)));
  }
  fogMesh.computeBoundingSphere();
  fogMesh.renderOrder = 2;
  scene.add(fogMesh);
  const ASH = 500, ashGeo = new THREE.BufferGeometry(), ashPos = new Float32Array(ASH * 3);
  for (let i = 0; i < ASH; i++) ashPos.set([(R() - 0.5) * 40, R() * 14, (R() - 0.5) * 40], i * 3);
  ashGeo.setAttribute('position', new THREE.BufferAttribute(ashPos, 3));
  const ash = new THREE.Points(ashGeo, new THREE.PointsMaterial({ color: 0x9a8f88, size: 0.07, transparent: true, opacity: 0.7, depthWrite: false }));
  ash.frustumCulled = false;
  scene.add(ash);

  flushProps();
  flushGlows();

  L.walkable = (x, z) => distToPath(x, z).d <= HALF_W || Math.hypot(x - ARENA.x, z - ARENA.z) <= ARENA.r;
  L.inArena = (x, z) => Math.hypot(x - ARENA.x, z - ARENA.z) <= ARENA.r + 1;
  L.progress = (x, z) => distToPath(x, z).along;
  /** Move from p by (dx, dz) respecting bounds and props. */
  L.move = (p, dx, dz, r = 0.45) => {
    const tryAt = (x, z) => {
      if (!L.walkable(x, z)) return false;
      for (const c of L.colliders) if (Math.hypot(x - c.x, z - c.z) < c.r + r) return false;
      return true;
    };
    if (tryAt(p.x + dx, p.z + dz)) { p.x += dx; p.z += dz; }
    else if (tryAt(p.x + dx, p.z)) p.x += dx;
    else if (tryAt(p.x, p.z + dz)) p.z += dz;
  };
  let lastT = 0;
  L.update = (t, focus, fx) => {
    const dt = Math.min(0.1, t - lastT); lastT = t;
    if (L.glowMat) L.glowMat.uniforms.t.value = t;
    // ash: drift down and wrap around a box centred on the player
    for (let i = 0; i < ASH; i++) {
      let x = ashPos[i * 3], y = ashPos[i * 3 + 1] - dt * (0.4 + (i % 7) * 0.06), z = ashPos[i * 3 + 2];
      x += Math.sin(t * 0.5 + i) * dt * 0.3;
      if (y < 0) y += 14;
      const wrap = (v, c) => v - c > 20 ? v - 40 : v - c < -20 ? v + 40 : v; // keep each flake within 20 m of the player
      ashPos[i * 3] = wrap(x, focus.x); ashPos[i * 3 + 1] = y; ashPos[i * 3 + 2] = wrap(z, focus.z);
    }
    ashGeo.attributes.position.needsUpdate = true;
    // braziers burn when the player is near the lair
    if (L.braziers && Math.hypot(focus.x - ARENA.x, focus.z - ARENA.z) < ARENA.r + 20) {
      for (const b of L.braziers) if (Math.random() < 0.5) fx.fire(b, new THREE.Vector3(0, 1, 0), 0.25, 1.6, 1);
    }
    moonLight.position.set(focus.x - 30, 50, focus.z - 20);
    moonLight.target.position.copy(focus);
    L.lavaMat.emissiveIntensity = 1.3 + Math.sin(t * 1.7) * 0.35 + Math.sin(t * 5.3) * 0.1;
    lavaLight.intensity = 50 + Math.sin(t * 2.1) * 12;
    const dist = (p) => Math.hypot(p.x - focus.x, p.z - focus.z);
    const want = [...L.lanterns].sort((a, b) => dist(a) - dist(b)).slice(0, L.lightPool.length);
    // a light keeps its lantern while that lantern is still among the nearest, so lights never jump
    const free = want.filter((p) => !L.lightPool.some((l) => l.userData.src === p));
    for (const l of L.lightPool) {
      if (!want.includes(l.userData.src)) l.userData.src = free.shift();
      const p = l.userData.src;
      l.position.copy(p);
      l.intensity = (13 + Math.sin(t * 9 + p.z) * 1.5) * Math.max(0, Math.min(1, (30 - dist(p)) / 8)); // far ones fade out
    }
    if (Math.random() < 0.9) {
      const a = Math.random() * Math.PI * 2, d = Math.random() * ARENA.r;
      fx.ember(new THREE.Vector3(ARENA.x + Math.cos(a) * d, 0.2, ARENA.z + Math.sin(a) * d));
    }
  };
  return L;
}
