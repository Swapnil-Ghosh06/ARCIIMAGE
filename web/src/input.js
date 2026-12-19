// Keyboard + mouse (pointer lock) + Gamepad API. Presses are latched until the frame consumes them.
const keys = new Set();
const mouseHeld = new Set();
// press name -> time pressed; a press not used within BUFFER seconds is dropped so it never fires late
const pending = new Map();
const BUFFER = 0.3;
const press = (name) => pending.set(name, performance.now());
const look = { x: 0, y: 0 };
let prevPad = [];
let pad = null;
export const settings = { sens: 1, invertY: false };

const PRESS = { KeyF: 'potion', Tab: 'lock', KeyR: 'lock', Space: 'dodge', Escape: 'pause', Enter: 'confirm', KeyE: 'interact', KeyJ: 'light', KeyK: 'heavy' };
let active = () => true;

/** `isPlaying` says whether clicks on the canvas should count as attacks. */
export function initInput(canvas, isPlaying) {
  active = isPlaying;
  addEventListener('keydown', (e) => {
    if (e.code === 'Tab' || e.code === 'Space' || e.code.startsWith('Arrow')) e.preventDefault();
    keys.add(e.code); // before the repeat check: a held key must come back after a focus loss cleared it
    if (e.repeat) return;
    if (PRESS[e.code]) press(PRESS[e.code]);
  });
  addEventListener('keyup', (e) => keys.delete(e.code));
  addEventListener('blur', () => { keys.clear(); mouseHeld.clear(); });
  // attacks count even when the mouse is not captured (lock can fail or be released on a trackpad)
  canvas.addEventListener('mousedown', (e) => {
    mouseHeld.add(e.button);
    if (!active()) return;
    if (e.button === 0) press(e.ctrlKey ? 'heavy' : 'light'); // ctrl+click is the Mac right click
    if (e.button === 2) press('heavy');
    if (e.button === 1) { press('lock'); e.preventDefault(); }
  });
  // two-finger swipe on a trackpad turns the camera
  canvas.addEventListener('wheel', (e) => {
    e.preventDefault();
    const k = e.deltaMode === 1 ? 0.05 : 0.0022;
    look.x += e.deltaX * k * settings.sens;
    look.y += e.deltaY * k * 0.7 * settings.sens * (settings.invertY ? -1 : 1);
  }, { passive: false });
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
  keyLook(dt);
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  pad = [...pads].find((x) => x && x.connected) || null;
  if (!pad) return;
  const b = pad.buttons.map((x) => x.pressed);
  const edge = (i) => b[i] && !prevPad[i];
  if (edge(2) || edge(5)) press('light');
  if (edge(3) || edge(7)) press('heavy');
  if (edge(1)) press('dodge');
  if (edge(0)) { press('confirm'); press('interact'); }
  if (edge(12) || edge(15)) press('potion');
  if (edge(11)) press('lock');
  if (edge(9)) press('pause');
  prevPad = b;
  const dz = (v) => (Math.abs(v) < 0.15 ? 0 : v);
  look.x += dz(pad.axes[2] || 0) * 2.6 * dt * settings.sens;
  look.y += dz(pad.axes[3] || 0) * 1.8 * dt * settings.sens * (settings.invertY ? -1 : 1);
}

/** Arrow keys turn the camera, for playing without a mouse. */
function keyLook(dt) {
  if (keys.has('ArrowLeft')) look.x -= 2.4 * dt * settings.sens;
  if (keys.has('ArrowRight')) look.x += 2.4 * dt * settings.sens;
  if (keys.has('ArrowUp')) look.y -= 1.4 * dt * settings.sens;
  if (keys.has('ArrowDown')) look.y += 1.4 * dt * settings.sens;
}

/** Movement in camera terms: x = right, y = forward, length <= 1. */
export function moveAxis() {
  let x = 0, y = 0;
  if (pad) { x = pad.axes[0] || 0; y = -(pad.axes[1] || 0); if (Math.hypot(x, y) < 0.2) x = y = 0; }
  if (keys.has('KeyD')) x += 1;
  if (keys.has('KeyA')) x -= 1;
  if (keys.has('KeyW')) y += 1;
  if (keys.has('KeyS')) y -= 1;
  const l = Math.hypot(x, y);
  return l > 1 ? { x: x / l, y: y / l } : { x, y };
}

export const held = {
  get block() { return keys.has('KeyQ') || keys.has('ShiftRight') || (pad && pad.buttons[4]?.pressed) || (pad && pad.buttons[6]?.pressed); },
  get sprint() { return keys.has('ShiftLeft') || (pad && pad.buttons[10]?.pressed); },
  get interact() { return keys.has('KeyE') || (pad && pad.buttons[0]?.pressed); },
};

export function consumeLook() { const o = { ...look }; look.x = look.y = 0; return o; }
export function consume(name) {
  const t = pending.get(name);
  pending.delete(name);
  return t !== undefined && performance.now() - t <= BUFFER * 1000;
}
export function clearPresses() { pending.clear(); }
export const usingPad = () => !!pad;
