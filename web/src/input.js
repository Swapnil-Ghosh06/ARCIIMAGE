// Keyboard + mouse (pointer lock) + Gamepad API. Presses are latched until the frame consumes them.
const keys = new Set();
const mouseHeld = new Set();
const pending = new Set();
const look = { x: 0, y: 0 };
let prevPad = [];
let pad = null;
export const settings = { sens: 1, invertY: false };

const PRESS = { KeyF: 'potion', Tab: 'lock', KeyR: 'lock', Space: 'dodge', Escape: 'pause', Enter: 'confirm', KeyE: 'interact' };

export function initInput(canvas) {
  addEventListener('keydown', (e) => {
    if (e.code === 'Tab' || e.code === 'Space') e.preventDefault();
    if (e.repeat) return;
    keys.add(e.code);
    if (PRESS[e.code]) pending.add(PRESS[e.code]);
  });
  addEventListener('keyup', (e) => keys.delete(e.code));
  addEventListener('blur', () => { keys.clear(); mouseHeld.clear(); });
  canvas.addEventListener('mousedown', (e) => {
    mouseHeld.add(e.button);
    if (document.pointerLockElement !== canvas) return;
    if (e.button === 0) pending.add('light');
    if (e.button === 2) pending.add('heavy');
    if (e.button === 1) { pending.add('lock'); e.preventDefault(); }
  });
  addEventListener('mouseup', (e) => mouseHeld.delete(e.button));
  canvas.addEventListener('contextmenu', (e) => e.preventDefault());
  addEventListener('mousemove', (e) => {
    if (document.pointerLockElement !== canvas) return;
    look.x += e.movementX * 0.0024 * settings.sens;
    look.y += e.movementY * 0.0024 * settings.sens * (settings.invertY ? -1 : 1);
  });
}

/** Call once per frame: reads the first connected gamepad and latches its button edges. */
export function pollPad(dt) {
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  pad = [...pads].find((x) => x && x.connected) || null;
  if (!pad) return;
  const b = pad.buttons.map((x) => x.pressed);
  const edge = (i) => b[i] && !prevPad[i];
  if (edge(2) || edge(5)) pending.add('light');
  if (edge(3) || edge(7)) pending.add('heavy');
  if (edge(1)) pending.add('dodge');
  if (edge(0)) { pending.add('confirm'); pending.add('interact'); }
  if (edge(12) || edge(15)) pending.add('potion');
  if (edge(11)) pending.add('lock');
  if (edge(9)) pending.add('pause');
  prevPad = b;
  const dz = (v) => (Math.abs(v) < 0.15 ? 0 : v);
  look.x += dz(pad.axes[2] || 0) * 2.6 * dt * settings.sens;
  look.y += dz(pad.axes[3] || 0) * 1.8 * dt * settings.sens * (settings.invertY ? -1 : 1);
}

/** Movement in camera terms: x = right, y = forward, length <= 1. */
export function moveAxis() {
  let x = 0, y = 0;
  if (pad) { x = pad.axes[0] || 0; y = -(pad.axes[1] || 0); if (Math.hypot(x, y) < 0.2) x = y = 0; }
  if (keys.has('KeyD') || keys.has('ArrowRight')) x += 1;
  if (keys.has('KeyA') || keys.has('ArrowLeft')) x -= 1;
  if (keys.has('KeyW') || keys.has('ArrowUp')) y += 1;
  if (keys.has('KeyS') || keys.has('ArrowDown')) y -= 1;
  const l = Math.hypot(x, y);
  return l > 1 ? { x: x / l, y: y / l } : { x, y };
}

export const held = {
  get block() { return keys.has('KeyQ') || keys.has('ShiftRight') || (pad && pad.buttons[4]?.pressed) || (pad && pad.buttons[6]?.pressed); },
  get sprint() { return keys.has('ShiftLeft') || (pad && pad.buttons[10]?.pressed); },
  get interact() { return keys.has('KeyE') || (pad && pad.buttons[0]?.pressed); },
};

export function consumeLook() { const o = { ...look }; look.x = look.y = 0; return o; }
export function consume(name) { const had = pending.has(name); pending.delete(name); return had; }
export function clearPresses() { pending.clear(); }
export const usingPad = () => !!pad;
