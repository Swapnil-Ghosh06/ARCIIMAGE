import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';
import * as SkeletonUtils from 'three/addons/utils/SkeletonUtils.js';

const BASE = './assets/';
export const HEROES = ['Knight', 'Barbarian', 'Mage', 'Rogue'];
const ENV = ['tree_dead_large', 'tree_dead_medium', 'tree_dead_small', 'grave_A', 'grave_B', 'gravestone', 'gravemarker_A', 'crypt',
  'arch_gate', 'arch', 'fence', 'fence_broken', 'fence_pillar', 'lantern_standing', 'post_lantern', 'skull', 'bone_A', 'ribcage', 'shrine_candles', 'coffin'];
const DUNGEON = ['pillar', 'rubble_large', 'wall_cracked', 'banner_thin_red', 'candle_triple', 'barrier_column'];

export async function loadAll(onProgress) {
  const loader = new GLTFLoader();
  loader.setMeshoptDecoder(MeshoptDecoder);
  const jobs = [
    ...HEROES.map((n) => ['hero:' + n, `heroes/${n}.glb`]),
    ['enemy:Skeleton_Warrior', 'enemies/Skeleton_Warrior.glb'],
    ['enemy:Skeleton_Minion', 'enemies/Skeleton_Minion.glb'],
    ['weapon:blade', 'enemies/Skeleton_Blade.gltf'],
    ['dragon', 'dragon/dragon.glb'],
    ...ENV.map((n) => ['env:' + n, `env/${n}.gltf`]),
    ...DUNGEON.map((n) => ['env:' + n, `env/${n}.glb`]),
  ];
  const out = {};
  let done = 0;
  await Promise.all(jobs.map(([key, url]) => loader.loadAsync(BASE + url).then((g) => {
    out[key] = g;
    onProgress(++done / jobs.length);
  })));
  return out;
}

/** Independent copy of a skinned model (own skeleton) sharing geometry. */
export function cloneSkinned(gltf) {
  return SkeletonUtils.clone(gltf.scene);
}

/** Grade a model's materials toward a darker, less saturated palette so nothing reads as a toy. */
export function grade(root, { dark = 0.72, desat = 0.35, rim = null, rough = 0.85 } = {}) {
  const seen = new Set();
  root.traverse((o) => {
    if (!o.isMesh) return;
    o.castShadow = true;
    o.receiveShadow = true;
    const mats = Array.isArray(o.material) ? o.material : [o.material];
    mats.forEach((m, i) => {
      if (seen.has(m)) return;
      const c = m.clone();
      if (c.color) {
        const hsl = {};
        c.color.getHSL(hsl);
        c.color.setHSL(hsl.h, hsl.s * (1 - desat), hsl.l).multiplyScalar(dark);
      }
      c.roughness = Math.max(c.roughness ?? 0, rough);
      if (c.map) c.map.anisotropy = 8;
      if (rim) addRim(c, rim);
      seen.add(c);
      if (Array.isArray(o.material)) o.material[i] = c; else o.material = c;
    });
  });
}

/** Fresnel rim light: separates silhouettes from the dark background. */
export function addRim(m, rim) {
  m.onBeforeCompile = (sh) => {
    sh.uniforms.rimColor = rim;
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', '#include <common>\nuniform vec3 rimColor;')
      .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance += rimColor * pow(1.0 - max(dot(normal, normalize(vViewPosition)), 0.0), 2.6);');
  };
  m.customProgramCacheKey = () => 'rim';
}

/** Scale a model so its bounding-box height equals `h` metres; returns the scale used. */
export function fitHeight(root, h) {
  root.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(root);
  const s = h / Math.max(0.001, box.max.y - box.min.y);
  root.scale.multiplyScalar(s);
  return s;
}
