// Synthesized sound: no audio files to download.
let ctx = null, master = null, noiseBuf = null;

export function initAudio() {
  if (ctx) { if (ctx.state === 'suspended') ctx.resume(); return; }
  ctx = new (window.AudioContext || window.webkitAudioContext)();
  master = ctx.createGain();
  master.gain.value = 0.55;
  const comp = ctx.createDynamicsCompressor();
  master.connect(comp).connect(ctx.destination);
  noiseBuf = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
  const d = noiseBuf.getChannelData(0);
  for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
  drone();
}

function env(g, t, a, peak, dec) {
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(peak, t + a);
  g.gain.exponentialRampToValueAtTime(0.0001, t + a + dec);
}
function noise(t, dur, type, f0, f1, peak, q = 1) {
  const s = ctx.createBufferSource(); s.buffer = noiseBuf;
  const f = ctx.createBiquadFilter(); f.type = type; f.Q.value = q;
  f.frequency.setValueAtTime(f0, t); f.frequency.exponentialRampToValueAtTime(f1, t + dur);
  const g = ctx.createGain(); env(g, t, 0.005, peak, dur);
  s.connect(f).connect(g).connect(master); s.start(t); s.stop(t + dur + 0.05);
}
function tone(t, type, f0, f1, dur, peak) {
  const o = ctx.createOscillator(); o.type = type;
  o.frequency.setValueAtTime(f0, t); o.frequency.exponentialRampToValueAtTime(f1, t + dur);
  const g = ctx.createGain(); env(g, t, 0.004, peak, dur);
  o.connect(g).connect(master); o.start(t); o.stop(t + dur + 0.05);
}

export const sfx = {
  swing(heavy) { if (!ctx) return; const t = ctx.currentTime; noise(t, heavy ? 0.28 : 0.16, 'bandpass', heavy ? 500 : 1400, heavy ? 2200 : 4200, heavy ? 0.35 : 0.22, 2); },
  hit(heavy) {
    if (!ctx) return; const t = ctx.currentTime;
    tone(t, 'sine', heavy ? 140 : 190, 40, heavy ? 0.35 : 0.18, heavy ? 0.9 : 0.6);
    noise(t, 0.12, 'highpass', 2500, 900, heavy ? 0.5 : 0.35);
  },
  parry() {
    if (!ctx) return; const t = ctx.currentTime;
    for (const f of [1870, 2490, 3320]) tone(t, 'triangle', f, f * 0.98, 0.9, 0.12);
    noise(t, 0.08, 'highpass', 6000, 3000, 0.4);
  },
  dodge() { if (!ctx) return; noise(ctx.currentTime, 0.2, 'lowpass', 900, 300, 0.18); },
  tell() {
    if (!ctx) return; const t = ctx.currentTime;
    tone(t, 'sine', 880, 870, 0.8, 0.12); tone(t + 0.07, 'sine', 1318, 1300, 0.8, 0.09);
  },
  roar(k = 1) {
    if (!ctx) return; const t = ctx.currentTime, d = 1.2 + k;
    for (const [f, det] of [[70, 0], [104, 9], [52, -7]]) {
      const o = ctx.createOscillator(); o.type = 'sawtooth'; o.detune.value = det;
      o.frequency.setValueAtTime(f * 1.5, t); o.frequency.exponentialRampToValueAtTime(f, t + d);
      const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.setValueAtTime(1400, t); lp.frequency.exponentialRampToValueAtTime(200, t + d);
      const g = ctx.createGain(); env(g, t, 0.15, 0.35 * k, d);
      o.connect(lp).connect(g).connect(master); o.start(t); o.stop(t + d + 0.2);
    }
    noise(t, d, 'bandpass', 700, 180, 0.5 * k, 0.8);
  },
  growl() { if (!ctx) return; const t = ctx.currentTime; tone(t, 'sawtooth', 60, 45, 0.7, 0.25); noise(t, 0.6, 'lowpass', 500, 120, 0.3); },
  inhale() { if (!ctx) return; noise(ctx.currentTime, 1.0, 'bandpass', 300, 2400, 0.25, 1.5); },
  whoosh() { if (!ctx) return; noise(ctx.currentTime, 0.5, 'bandpass', 250, 900, 0.5, 1.2); },
  slam(k = 1) { if (!ctx) return; const t = ctx.currentTime; tone(t, 'sine', 80, 25, 0.9, 1.0 * k); noise(t, 0.6, 'lowpass', 2000, 60, 0.7 * k); },
  /** Continuous fire roar; returns a stop function. */
  fire() {
    if (!ctx) return () => {};
    const t = ctx.currentTime;
    const s = ctx.createBufferSource(); s.buffer = noiseBuf; s.loop = true;
    const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = 900;
    const g = ctx.createGain(); g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.6, t + 0.15);
    s.connect(f).connect(g).connect(master); s.start(t);
    return () => { const n = ctx.currentTime; g.gain.cancelScheduledValues(n); g.gain.setValueAtTime(g.gain.value, n); g.gain.exponentialRampToValueAtTime(0.0001, n + 0.3); s.stop(n + 0.35); };
  },
  bones() { if (!ctx) return; const t = ctx.currentTime; for (let i = 0; i < 5; i++) noise(t + i * 0.05, 0.05, 'bandpass', 1800 + Math.random() * 1500, 900, 0.2, 4); },
  heal() { if (!ctx) return; const t = ctx.currentTime; for (const [i, f] of [523, 659, 784].entries()) tone(t + i * 0.08, 'sine', f, f, 0.6, 0.1); },
  arrow() { if (!ctx) return; noise(ctx.currentTime, 0.12, 'highpass', 3000, 1500, 0.15); },
  ko() { if (!ctx) return; const t = ctx.currentTime; tone(t, 'sine', 90, 30, 1.6, 0.9); noise(t, 1.2, 'lowpass', 1200, 80, 0.5); },
};

function drone() {
  for (const [f, det] of [[55, -6], [82.4, 5]]) {
    const o = ctx.createOscillator(); o.type = 'sawtooth'; o.frequency.value = f; o.detune.value = det;
    const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 260;
    const lfo = ctx.createOscillator(); lfo.frequency.value = 0.07;
    const lg = ctx.createGain(); lg.gain.value = 120;
    lfo.connect(lg).connect(lp.frequency);
    const g = ctx.createGain(); g.gain.value = 0.035;
    o.connect(lp).connect(g).connect(master); o.start(); lfo.start();
  }
}
