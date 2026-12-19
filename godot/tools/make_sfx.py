"""Procedural sound effects for Cinis Discens (our own work, CC0). Run: python3 godot/tools/make_sfx.py"""
import math, os, random, struct, wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
rnd = random.Random(7)


def noise(n):
    return [rnd.uniform(-1, 1) for _ in range(n)]


def lowpass(x, cut):
    a = 1 - math.exp(-2 * math.pi * cut / RATE)
    y, out = 0.0, []
    for v in x:
        y += a * (v - y)
        out.append(y)
    return out


def highpass(x, cut):
    lp = lowpass(x, cut)
    return [a - b for a, b in zip(x, lp)]


def env(n, attack, decay_pow=2.0):
    a = max(1, int(attack * RATE))
    return [(i / a) if i < a else (1 - (i - a) / max(1, n - a)) ** decay_pow for i in range(n)]


def tone(n, f0, f1=None, shape="sine"):
    f1 = f0 if f1 is None else f1
    ph, out = 0.0, []
    for i in range(n):
        f = f0 * (f1 / f0) ** (i / n)
        ph += 2 * math.pi * f / RATE
        out.append(math.sin(ph) if shape == "sine" else 2 * ((ph / (2 * math.pi)) % 1) - 1)
    return out


def mix(*parts):
    n = max(len(p) for p in parts)
    return [sum(p[i] if i < len(p) else 0 for p in parts) for i in range(n)]


def mul(x, e):
    return [a * b for a, b in zip(x, e)]


def gain(x, g):
    return [v * g for v in x]


def save(name, x, loop=False):
    if loop:  # crossfade the tail into the head so the loop has no click
        k = int(0.25 * RATE)
        head, tail = x[:k], x[-k:]
        x = x[k:-k] + [t * (1 - i / k) + h * (i / k) for i, (h, t) in enumerate(zip(head, tail))]
    peak = max(1e-6, max(abs(v) for v in x))
    x = [v / peak * 0.85 for v in x]
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(v * 32767)) for v in x))


def s(t):
    return int(t * RATE)


def whoosh(t, lo, hi, attack):
    n = s(t)
    x = highpass(lowpass(noise(n), hi), lo)
    return mul(x, env(n, attack, 1.6))


save("swing", whoosh(0.22, 400, 2600, 0.06))
save("swing_heavy", whoosh(0.42, 200, 1500, 0.12))
for name, t, f, crack in [("hit", 0.18, 95, 0.5), ("hit_heavy", 0.32, 70, 0.8)]:
    n = s(t)
    thump = mul(tone(n, f, f * 0.45), env(n, 0.003, 3))
    snap = mul(highpass(noise(n), 1800), env(n, 0.001, 8))
    save(name, mix(thump, gain(snap, crack)))
save("roll", whoosh(0.32, 150, 900, 0.05))
n = s(0.45)
save("block", mul(mix(*[gain(tone(n, f), a) for f, a in [(520, 1), (1230, 0.6), (1870, 0.4), (2650, 0.25)]]), env(n, 0.001, 4)))
n = s(0.9)
chime = mix(*[[0] * s(d) + mul(tone(n - s(d), f), env(n - s(d), 0.01, 2.5)) for f, d in [(660, 0), (880, 0.08), (1320, 0.16)]])
save("heal", chime)
for name, t, f, g in [("roar", 1.7, 72, 1.0), ("growl", 1.0, 52, 0.7)]:
    n = s(t)
    vib = [math.sin(2 * math.pi * 7 * i / RATE) * 0.06 for i in range(n)]
    ph, saw = 0.0, []
    for i in range(n):
        ph += 2 * math.pi * f * (1 + vib[i]) * (1 + 0.25 * math.sin(math.pi * i / n)) / RATE
        saw.append(2 * ((ph / (2 * math.pi)) % 1) - 1)
    body = lowpass(mix(saw, gain(noise(n), 0.5)), 700)
    save(name, gain(mul(body, env(n, 0.15, 1.3)), g))
n = s(1.0)
save("slam", mix(mul(tone(n, 58, 28), env(n, 0.002, 2.5)), mul(lowpass(noise(n), 400), env(n, 0.002, 3))))
n = s(2.2)
crackle = [0.0] * n
for _ in range(90):
    p = rnd.randrange(n - 200)
    for j in range(rnd.randrange(30, 160)):
        crackle[p + j] += rnd.uniform(-1, 1) * (1 - j / 160)
roar_bed = lowpass(noise(n), 900)
save("fire", mix(gain(roar_bed, 1.4), gain(highpass(crackle, 1200), 0.5)), loop=True)
save("whoosh", whoosh(0.65, 90, 700, 0.2))
n = s(0.28)
buf = [rnd.uniform(-1, 1) for _ in range(RATE // 220)]
pluck = []
for i in range(n):
    v = buf[i % len(buf)]
    buf[i % len(buf)] = 0.5 * (v + buf[(i + 1) % len(buf)]) * 0.996
    pluck.append(v)
save("arrow", mix(mul(pluck, env(n, 0.001, 3)), gain(whoosh(0.28, 1500, 5000, 0.02), 0.4)))
n = s(0.4)
save("bolt", mul(mix(tone(n, 1300, 280), gain(tone(n, 2600, 560), 0.3)), env(n, 0.005, 2)))
n = s(8.0)
wind_mod = [0.6 + 0.4 * math.sin(2 * math.pi * 0.17 * i / RATE + 1.3 * math.sin(2 * math.pi * 0.05 * i / RATE)) for i in range(n)]
wind = mul(lowpass(highpass(noise(n), 120), 600), wind_mod)
pops = [0.0] * n
for _ in range(40):
    p = rnd.randrange(n - 100)
    for j in range(60):
        pops[p + j] += rnd.uniform(-1, 1) * (1 - j / 60)
save("ambient", mix(wind, gain(highpass(pops, 2000), 0.25)), loop=True)
print("wrote", sorted(os.listdir(OUT)))
