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
  const L = { colliders: [], lanterns: [], fireLights: [] };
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

  // --- props
  const prop = (name, x, z, { s = 1, yaw = R() * 6.28, collide = 0, y = 0 } = {}) => {
    const g = assets['env:' + name];
    if (!g) return null;
    const o = g.scene.clone(true);
    grade(o, { dark: 0.55, desat: 0.55 });
    o.scale.setScalar(worldScale * s);
    o.position.set(x, y, z);
    o.rotation.y = yaw;
    scene.add(o);
    if (collide) L.colliders.push({ x, z, r: collide * s });
    return o;
  };
  // dead forest flanking the road
  for (let z = -10; z < 104; z += 3.2) {
    for (const side of [-1, 1]) {
      if (R() < 0.25) continue;
      const base = PATH.reduce((b, p) => (Math.abs(p.y - z) < Math.abs(b.y - z) ? p : b));
      const off = HALF_W + 2 + R() * 14;
      const x = base.x + side * off + (R() - 0.5) * 3;
      if (distToPath(x, z).d < HALF_W + 1) continue;
      const kind = R();
      prop(kind < 0.4 ? 'tree_dead_large' : kind < 0.75 ? 'tree_dead_medium' : 'tree_dead_small', x, z, { s: 1.6 + R() * 1.4, collide: 0.6 });
    }
  }
  // graveyard between the two encounters
  for (let i = 0; i < 26; i++) {
    const z = 22 + R() * 44, side = R() < 0.5 ? -1 : 1;
    const base = distToPath(0, z);
    const x = (z < 40 ? -5 : z < 58 ? -4 : 2) + side * (3.5 + R() * 4);
    if (distToPath(x, z).d < 2.2) continue;
    const k = ['grave_A', 'grave_B', 'gravestone', 'gravemarker_A', 'gravestone'][(R() * 5) | 0];
    prop(k, x, z, { s: 1.3, yaw: (side > 0 ? -1.57 : 1.57) + (R() - 0.5) * 0.5, collide: 0.5 });
    void base;
  }
  prop('crypt', -17, 44, { s: 2.4, yaw: 1.4, collide: 4 });
  prop('shrine_candles', 6.5, 4, { s: 1.4, yaw: -1.2, collide: 0.8 });
  prop('shrine_candles', -10.5, 50, { s: 1.4, yaw: 1.2, collide: 0.8 });
  prop('shrine_candles', 7.5, 92, { s: 1.4, yaw: -1.4, collide: 0.8 });
  prop('coffin', -8, 58, { s: 1.4, yaw: 0.4, collide: 1 });
  for (let z = 26; z < 70; z += 2.2) { const p = distToPath(-12, z); if (p.d > 3) prop(R() < 0.3 ? 'fence_broken' : 'fence', -12.5 + (z - 26) * 0.05, z, { s: 1.4, yaw: 1.57 }); }
  // lanterns light the way
  for (const [x, z] of [[2.8, 6], [-3.5, 24], [-9, 38], [-2, 56], [6.5, 72], [3.5, 90]]) {
    prop('post_lantern', x, z, { s: 1.6, yaw: 0, collide: 0.3 });
    const l = new THREE.PointLight(0xffa050, 14, 16, 1.7);
    l.position.set(x, 2.8, z);
    scene.add(l);
    L.lanterns.push(l);
  }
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
  for (let i = 0; i < 14; i++) {
    const a = (i / 14) * Math.PI * 2 + 0.2;
    if (Math.abs(Math.atan2(Math.sin(a + Math.PI / 2), Math.cos(a + Math.PI / 2))) < 0.35) continue; // leave the entrance open
    const x = ARENA.x + Math.cos(a) * (ARENA.r + 2), z = ARENA.z + Math.sin(a) * (ARENA.r + 2);
    if (i % 3 === 0) prop('rubble_large', x, z, { s: 2.2 });
    else prop('pillar', x, z, { s: 2.6, yaw: R() * 0.3, collide: 1.2 });
    if (i % 4 === 1) prop('banner_thin_red', x * 0.98 + ARENA.x * 0.02, z * 0.98 + ARENA.z * 0.02, { s: 2.4, yaw: -a + Math.PI / 2 });
  }
  // remains of those who came before
  for (let i = 0; i < 18; i++) {
    const a = R() * Math.PI * 2, d = 6 + R() * 17;
    prop(['skull', 'bone_A', 'ribcage', 'skull'][(R() * 4) | 0], ARENA.x + Math.cos(a) * d, ARENA.z + Math.sin(a) * d, { s: 0.55 + R() * 0.45 });
  }
  prop('ribcage', ARENA.x - 14, ARENA.z + 10, { s: 7, yaw: 0.6, collide: 2.5 });
  prop('ribcage', ARENA.x + 16, ARENA.z - 6, { s: 6, yaw: 2.2, collide: 2.2 });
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
  L.update = (t, focus, fx) => {
    moonLight.position.set(focus.x - 30, 50, focus.z - 20);
    moonLight.target.position.copy(focus);
    L.lavaMat.emissiveIntensity = 1.3 + Math.sin(t * 1.7) * 0.35 + Math.sin(t * 5.3) * 0.1;
    lavaLight.intensity = 50 + Math.sin(t * 2.1) * 12;
    for (const l of L.lanterns) l.intensity = 13 + Math.sin(t * 9 + l.position.z) * 1.5;
    if (Math.random() < 0.9) {
      const a = Math.random() * Math.PI * 2, d = Math.random() * ARENA.r;
      fx.ember(new THREE.Vector3(ARENA.x + Math.cos(a) * d, 0.2, ARENA.z + Math.sin(a) * d));
    }
  };
  return L;
}
