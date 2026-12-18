import * as THREE from 'three';

/** GPU-friendly pooled particles: fire, smoke, sparks, embers, heal motes. */
class Particles {
  constructor(scene, n, blending) {
    this.n = n;
    this.next = 0;
    const g = new THREE.BufferGeometry();
    this.pos = new Float32Array(n * 3);
    this.col = new Float32Array(n * 4);
    this.size = new Float32Array(n);
    this.vel = new Float32Array(n * 3);
    this.life = new Float32Array(n);
    this.max = new Float32Array(n);
    this.kind = new Uint8Array(n);
    this.s0 = new Float32Array(n);
    g.setAttribute('position', new THREE.BufferAttribute(this.pos, 3));
    g.setAttribute('pcol', new THREE.BufferAttribute(this.col, 4));
    g.setAttribute('size', new THREE.BufferAttribute(this.size, 1));
    this.mat = new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, blending, vertexColors: true,
      uniforms: { scale: { value: 600 } },
      vertexShader: `attribute float size; attribute vec4 pcol; varying vec4 vC; uniform float scale;
        void main() { vC = pcol; vec4 mv = modelViewMatrix * vec4(position, 1.0); gl_PointSize = size * scale / -mv.z; gl_Position = projectionMatrix * mv; }`,
      fragmentShader: `varying vec4 vC; void main() { vec2 d = gl_PointCoord - 0.5; float r = length(d) * 2.0; if (r > 1.0) discard;
        float a = pow(1.0 - r, 1.6); gl_FragColor = vec4(vC.rgb * a, vC.a * a); }`,
    });
    this.points = new THREE.Points(g, this.mat);
    this.points.frustumCulled = false;
    scene.add(this.points);
  }
  emit(p, v, life, size, kind) {
    const i = this.next; this.next = (this.next + 1) % this.n;
    this.pos.set([p.x, p.y, p.z], i * 3);
    this.vel.set([v.x, v.y, v.z], i * 3);
    this.life[i] = this.max[i] = life;
    this.s0[i] = size;
    this.kind[i] = kind;
  }
  update(dt) {
    for (let i = 0; i < this.n; i++) {
      if (this.life[i] <= 0) { this.size[i] = 0; continue; }
      this.life[i] -= dt;
      const t = 1 - Math.max(0, this.life[i]) / this.max[i];
      const k = this.kind[i];
      const vi = i * 3;
      if (k === 2 || k === 5) this.vel[vi + 1] -= 9.8 * dt; // sparks, debris fall
      if (k === 0) { this.vel[vi] *= 0.96; this.vel[vi + 2] *= 0.96; this.vel[vi + 1] += 2.2 * dt; } // fire rises
      if (k === 1) { this.vel[vi + 1] += 0.6 * dt; }
      for (let a = 0; a < 3; a++) this.pos[vi + a] += this.vel[vi + a] * dt;
      if (this.pos[vi + 1] < 0.05 && (k === 2 || k === 5)) { this.pos[vi + 1] = 0.05; this.vel[vi + 1] *= -0.3; this.vel[vi] *= 0.6; this.vel[vi + 2] *= 0.6; }
      let r, g, b, a, s;
      if (k === 0) { // fire: white-yellow → orange → deep red → fade
        r = 1.0; g = Math.max(0, 0.85 - t * 1.1); b = Math.max(0, 0.5 - t * 2.5); a = (1 - t) * 0.9; s = this.s0[i] * (0.6 + t * 1.6);
      } else if (k === 1) { r = g = b = 0.08; a = (1 - t) * 0.5 * Math.min(1, t * 4); s = this.s0[i] * (1 + t * 2.5); } // smoke
      else if (k === 2) { r = 1; g = 0.75 - t * 0.4; b = 0.35; a = 1 - t; s = this.s0[i] * (1 - t * 0.5); } // sparks
      else if (k === 3) { r = 1; g = 0.45; b = 0.1; a = Math.sin(t * Math.PI) * 0.9; s = this.s0[i]; } // embers
      else if (k === 4) { r = 0.4; g = 1; b = 0.55; a = (1 - t); s = this.s0[i] * (1 - t * 0.4); } // heal
      else { r = 0.25; g = 0.22; b = 0.2; a = (1 - t) * 0.8; s = this.s0[i]; } // dust / debris
      this.col.set([r, g, b, a], i * 4);
      this.size[i] = s;
    }
    const at = this.points.geometry.attributes;
    at.position.needsUpdate = at.pcol.needsUpdate = at.size.needsUpdate = true;
  }
}

const decalShader = {
  vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
  fragmentShader: `uniform float progress; uniform vec3 color; uniform float inner; uniform float time; varying vec2 vUv;
    void main() {
      float r = length(vUv - 0.5) * 2.0;
      float edge = smoothstep(0.93, 0.97, r) * (1.0 - smoothstep(0.985, 1.0, r));
      float fill = 0.2 + step(r, max(inner, progress)) * 0.26;
      float pulse = 0.75 + 0.25 * sin(time * 18.0);
      float a = (edge * 0.95 + fill) * pulse;
      gl_FragColor = vec4(color * (1.0 + edge), a);
    }`,
};

/** Ground telegraphs: circle, cone (sector) or ring that fills up before the hit lands. */
export class Telegraph {
  constructor(scene, shape, { radius, inner = 0, angle = Math.PI / 3, color = 0xff3b1a }) {
    let geo;
    if (shape === 'cone') geo = new THREE.CircleGeometry(radius, 48, -Math.PI / 2 - angle / 2, angle);
    else if (shape === 'ring') geo = new THREE.RingGeometry(inner, radius, 64);
    else geo = new THREE.CircleGeometry(radius, 64);
    this.mat = new THREE.ShaderMaterial({
      ...decalShader, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide,
      uniforms: { progress: { value: 0 }, color: { value: new THREE.Color(color) }, inner: { value: inner / radius }, time: { value: 0 } },
    });
    this.mesh = new THREE.Mesh(geo, this.mat);
    this.mesh.rotation.x = -Math.PI / 2;
    this.mesh.position.y = 0.06;
    this.shape = shape; this.radius = radius; this.inner = inner; this.angle = angle;
    this.scene = scene;
    scene.add(this.mesh);
  }
  /** World-space test, used for damage and for companions deciding to get out. */
  contains(p) {
    const dx = p.x - this.mesh.position.x, dz = p.z - this.mesh.position.z;
    const d = Math.hypot(dx, dz);
    if (d > this.radius || d < this.inner) return false;
    if (this.shape !== 'cone') return true;
    const dir = this.mesh.rotation.z; // yaw stored on z because the mesh lies flat
    const a = Math.atan2(dx, dz) - dir;
    const w = Math.atan2(Math.sin(a), Math.cos(a));
    return Math.abs(w) <= this.angle / 2;
  }
  setYaw(yaw) { this.mesh.rotation.z = yaw; }
  dispose() { this.scene.remove(this.mesh); this.mesh.geometry.dispose(); this.mat.dispose(); }
}

export class Fx {
  constructor(scene, camera) {
    this.scene = scene;
    this.camera = camera;
    this.add = new Particles(scene, 2600, THREE.AdditiveBlending);
    this.norm = new Particles(scene, 900, THREE.NormalBlending);
    this.rings = [];
    this.telegraphs = [];
    this.numbers = [];
    this.flashLight = new THREE.PointLight(0xff8a3a, 0, 18, 2);
    scene.add(this.flashLight);
    this.time = 0;
    this.v = new THREE.Vector3();
    this.layer = document.getElementById('numbers');
  }
  fire(p, dir, spread, speed, n = 6) {
    for (let i = 0; i < n; i++) {
      const v = this.v.set(dir.x + (Math.random() - 0.5) * spread, dir.y + (Math.random() - 0.5) * spread, dir.z + (Math.random() - 0.5) * spread).normalize().multiplyScalar(speed * (0.7 + Math.random() * 0.5));
      this.add.emit(p, v, 0.55 + Math.random() * 0.35, 1.1 + Math.random() * 1.2, 0);
      if (Math.random() < 0.25) this.norm.emit(p, v.clone().multiplyScalar(0.6), 1.4, 1.6, 1);
    }
  }
  sparks(p, n = 18, color = 2) {
    for (let i = 0; i < n; i++) this.add.emit(p, this.v.set((Math.random() - 0.5) * 9, Math.random() * 6, (Math.random() - 0.5) * 9), 0.35 + Math.random() * 0.3, 0.14 + Math.random() * 0.1, color);
  }
  heal(p) {
    for (let i = 0; i < 26; i++) this.add.emit(this.v.set(p.x + (Math.random() - 0.5), p.y + Math.random() * 1.8, p.z + (Math.random() - 0.5)).clone(), new THREE.Vector3(0, 1 + Math.random(), 0), 1.0, 0.28, 4);
  }
  dust(p, n = 20, power = 4) {
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2;
      this.norm.emit(p, this.v.set(Math.cos(a) * power * Math.random(), 0.5 + Math.random() * power * 0.4, Math.sin(a) * power * Math.random()), 0.9 + Math.random() * 0.6, 0.9 + Math.random() * 1.2, 5);
    }
  }
  ember(p) { this.add.emit(p, this.v.set((Math.random() - 0.5) * 0.4, 0.6 + Math.random() * 0.8, (Math.random() - 0.5) * 0.4), 3 + Math.random() * 3, 0.12, 3); }
  ring(p, color, size, dur = 0.6) {
    const m = new THREE.Mesh(new THREE.RingGeometry(0.85, 1, 64), new THREE.MeshBasicMaterial({ color, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide }));
    m.rotation.x = -Math.PI / 2; m.position.set(p.x, 0.08, p.z);
    this.scene.add(m);
    this.rings.push({ m, t: 0, size, dur });
  }
  flash(p, color, intensity) { this.flashLight.position.copy(p); this.flashLight.color.set(color); this.flashLight.intensity = intensity; }
  telegraph(shape, opts) { const t = new Telegraph(this.scene, shape, opts); this.telegraphs.push(t); return t; }
  removeTelegraph(t) { t.dispose(); this.telegraphs = this.telegraphs.filter((x) => x !== t); }
  /** Danger check for AI: is p inside any active telegraph? */
  danger(p) { return this.telegraphs.find((t) => t.contains(p)); }
  number(p, text, cls) {
    const el = document.createElement('div');
    el.className = `dmg ${cls}`;
    el.textContent = text;
    this.layer.appendChild(el);
    this.numbers.push({ el, p: p.clone().add(new THREE.Vector3((Math.random() - 0.5) * 0.6, 0, 0)), t: 0 });
  }
  update(dt) {
    this.time += dt;
    this.add.update(dt);
    this.norm.update(dt);
    for (const t of this.telegraphs) t.mat.uniforms.time.value = this.time;
    for (let i = this.rings.length - 1; i >= 0; i--) {
      const r = this.rings[i];
      r.t += dt / r.dur;
      const s = 0.3 + r.t * r.size;
      r.m.scale.set(s, s, s);
      r.m.material.opacity = Math.max(0, 1 - r.t);
      if (r.t >= 1) { this.scene.remove(r.m); r.m.geometry.dispose(); r.m.material.dispose(); this.rings.splice(i, 1); }
    }
    this.flashLight.intensity *= Math.pow(0.002, dt);
    const w = innerWidth, h = innerHeight;
    for (let i = this.numbers.length - 1; i >= 0; i--) {
      const n = this.numbers[i];
      n.t += dt;
      const v = this.v.copy(n.p); v.y += 0.6 + n.t * 1.4;
      v.project(this.camera);
      const vis = v.z < 1;
      n.el.style.transform = `translate(${(v.x * 0.5 + 0.5) * w}px, ${(-v.y * 0.5 + 0.5) * h}px) translate(-50%, -50%) scale(${1 + Math.max(0, 0.25 - n.t) * 2})`;
      n.el.style.opacity = vis ? String(Math.min(1, 2.2 - n.t * 2)) : '0';
      if (n.t > 1.1) { n.el.remove(); this.numbers.splice(i, 1); }
    }
  }
}
