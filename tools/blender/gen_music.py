# The game's music, synthesised: bone flute, a low drone, skin drums, rattles, one cave of an echo. No samples.
#   blender -b --factory-startup -P tools/blender/gen_music.py
# Output assets/audio/music/: MUS_Theme · MUS_Day_1 · MUS_Day_2 · MUS_Night_1 · MUS_Night_2 (pieces with an end, played
# now and then) · MUS_Danger (16 bars, loops without a seam). world/music.gd decides what plays when.
import aud, os, math
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "audio", "music")
rng = np.random.default_rng(4090)
PENTA = [0, 3, 5, 7, 10]      # minor pentatonic
ROOT = 146.83                 # D3


def hz(step, octave=0):
    return ROOT * 2 ** ((PENTA[step % 5] + 12 * (step // 5)) / 12 + octave)


def smooth_noise(n, rate):
    """Slow random curve, about -1..1, `rate` turns a second."""
    k = max(int(n / SR * rate) + 4, 4)
    return np.interp(np.linspace(0, k - 1, n), np.arange(k), rng.uniform(-1, 1, k))


def band(x, lo, hi):
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    f *= 1 / (1 + (lo / np.maximum(fr, 1)) ** 4) / (1 + (fr / hi) ** 4)
    return np.fft.irfft(f, len(x))


def add(buf, at, x, gain=1.0, pan=0.0):
    i = int(at * SR)
    x = x[:max(len(buf) - i, 0)]
    a = (pan + 1) * math.pi / 4
    buf[i:i + len(x), 0] += x * gain * math.cos(a)
    buf[i:i + len(x), 1] += x * gain * math.sin(a)


def flute(freq, dur, frm=None, soft=1.0):
    """A bone flute: nearly a sine, the breath louder than on a made flute, a scooped start, vibrato that comes late."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    glide = np.exp(-t / 0.07)
    bend = 2 ** (-0.6 * glide / 12) if frm is None else (frm / freq) ** np.exp(-t / 0.05)
    vib = 1 + 0.006 * np.clip((t - 0.5) / 0.8, 0, 1) * np.sin(2 * math.pi * 4.7 * t + rng.uniform(0, 6))
    drift = 1 + 0.0025 * smooth_noise(n, 1.5)
    ph = 2 * math.pi * np.cumsum(freq * bend * vib * drift) / SR
    env = np.minimum(t / 0.09, 1) * np.minimum((dur - t) / min(0.35, dur * 0.4), 1)
    env = np.clip(env, 0, 1) ** 1.3 * (0.85 + 0.15 * smooth_noise(n, 3))
    tone = np.sin(ph) + 0.22 * np.sin(2 * ph + 0.4) + 0.07 * np.sin(3 * ph)
    air = band(rng.normal(0, 1, n), freq * 0.9, freq * 2.6)
    air /= np.abs(air).max() + 1e-9
    chiff = np.exp(-t / 0.05) * 0.5
    return (tone * 0.5 * env + air * env * (0.16 + chiff)) * soft


def drone(dur, freq, bright=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for k in range(1, 9):
        amp = bright ** (k - 1) / k ** 1.25 * (0.65 + 0.35 * smooth_noise(n, 0.12 + 0.05 * k))
        for det in (-0.0017, 0.0019):
            out += amp * np.sin(2 * math.pi * freq * k * (1 + det) * t + rng.uniform(0, 6)) * 0.5
    return out * 0.4


def drum(freq=62.0, dur=0.9, skin=0.35, hit=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    ph = 2 * math.pi * np.cumsum(freq * (1 + 0.75 * np.exp(-t / 0.028))) / SR
    x = np.sin(ph) * np.exp(-t / 0.2) + 0.35 * np.sin(1.59 * ph) * np.exp(-t / 0.09) + 0.16 * np.sin(2.3 * ph) * np.exp(-t / 0.05)
    slap = band(rng.normal(0, 1, n), 250, 2200) * np.exp(-t / 0.022)
    return (x + skin * slap) * hit * np.minimum(t / 0.002, 1)


def rattle(dur=0.16):
    n = int(dur * SR)
    t = np.arange(n) / SR
    grains = np.zeros(n)
    for _ in range(26):
        i = int(abs(rng.normal(0.04, 0.03)) * SR) % n
        grains[i] += rng.uniform(0.4, 1)
    x = np.convolve(grains, rng.normal(0, 1, 500) * np.exp(-np.arange(500) / 90))[:n]
    return band(x, 1800, 7500) * np.exp(-t / 0.07)


def cave(buf, secs=3.2, wet=0.32, wrap=False):
    n = int(secs * SR)
    t = np.arange(n) / SR
    out = np.array(buf)
    for c in (0, 1):
        ir = band(rng.normal(0, 1, n), 160, 3400) * np.exp(-t / (secs / 5.5)) * np.minimum(t / 0.03, 1)
        ir /= np.sqrt((ir ** 2).sum())
        m = len(buf) + n
        w = np.fft.irfft(np.fft.rfft(buf[:, c], m) * np.fft.rfft(ir, m), m)
        out[:, c] = buf[:, c] * (1 - wet * 0.4) + w[:len(buf)] * wet
        if wrap:      # the tail comes round to the first bar
            out[:n, c] += w[len(buf):] * wet
    return out


def save(name, buf, peak_db, fade=(0.0, 0.0)):
    n = len(buf)
    t = np.arange(n) / SR
    if fade[0]:
        buf = buf * np.clip(t / fade[0], 0, 1)[:, None] ** 1.5
    if fade[1]:
        buf = buf * np.clip((n / SR - t) / fade[1], 0, 1)[:, None] ** 1.5
    buf = buf - buf.mean(0)
    buf = np.tanh(buf / (np.abs(buf).max() + 1e-9) * 1.2) / math.tanh(1.2) * 10 ** (peak_db / 20)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".ogg")
    aud.Sound.buffer(buf.astype(np.float32), SR).write(path, SR, aud.CHANNELS_STEREO, aud.FORMAT_S16, aud.CONTAINER_OGG, aud.CODEC_VORBIS, 160000)
    rms = 20 * math.log10(math.sqrt((buf ** 2).mean()))
    print("MUS %s %.1fs rms %.1f dB peak %.1f dB" % (name, n / SR, rms, 20 * math.log10(np.abs(buf).max())))


def phrase(buf, at, notes, octave, gain, pan=0.0, soft=1.0):
    """notes: (scale step or None for a rest, seconds). Each slides from the one before."""
    prev = None
    for step, dur in notes:
        if step is None:
            prev = None
        else:
            f = hz(step, octave)
            add(buf, at, flute(f, dur + 0.12, prev, soft * rng.uniform(0.85, 1.0)), gain, pan)
            prev = f
        at += dur * rng.uniform(0.97, 1.04)
    return at


# The people's tune, and what is made from it.
CALL = [(4, 0.5), (5, 1.9), (4, 0.4), (3, 0.5), (2, 2.4)]
ANSWER = [(2, 0.4), (3, 0.6), (1, 0.6), (0, 2.8)]
RISE = [(0, 0.5), (2, 0.5), (3, 0.6), (5, 2.6), (6, 0.4), (5, 1.4)]
FALL = [(5, 0.7), (4, 0.5), (3, 0.5), (2, 0.6), (1, 0.4), (0, 3.2)]
LOW = [(0, 1.6), (1, 0.5), (0, 2.6)]


def piece(dur, drones):
    buf = np.zeros((int(dur * SR), 2))
    for f, g, b, pan in drones:
        add(buf, 0, drone(dur, f, b), g, pan)
    return buf


b = piece(96, [(73.42, 0.34, 0.75, -0.3), (110.0, 0.2, 0.7, 0.35)])
t = phrase(b, 7, CALL, 1, 0.42, -0.15); t = phrase(b, t + 1.6, ANSWER, 1, 0.42, -0.15)
for i in range(22):
    at = 26 + i * 2.6
    g = min(1, i / 6) * min(1, (22 - i) / 5)
    add(b, at, drum(58), 0.5 * g, 0.05); add(b, at + 0.42, drum(66, hit=0.6), 0.4 * g, 0.1)
    if i % 2:
        add(b, at + 1.3, rattle(), 0.16 * g, 0.5)
t = phrase(b, 32, RISE, 1, 0.42, -0.15); phrase(b, 35.5, LOW, 0, 0.3, 0.4); t = phrase(b, t + 1.8, FALL, 1, 0.42, -0.15)
t = phrase(b, t + 4, CALL, 1, 0.4, -0.2); phrase(b, t - 3.6, [(0, 1.2), (2, 2.8)], 1, 0.26, 0.45); t = phrase(b, t + 1.2, FALL, 1, 0.42, -0.15)
phrase(b, t + 3, LOW, 0, 0.32, 0.2)
save("MUS_Theme", cave(b, 3.6, 0.36), -3.0, (5, 9))

b = piece(78, [(73.42, 0.26, 0.6, -0.2), (146.83, 0.1, 0.6, 0.4)])
t = phrase(b, 6, RISE, 1, 0.4, 0.1); t = phrase(b, t + 5, ANSWER, 1, 0.4, 0.1); t = phrase(b, t + 7, CALL, 1, 0.36, -0.2)
phrase(b, t + 3, FALL, 1, 0.38, 0.1); phrase(b, 45, LOW, 0, 0.22, -0.5)
save("MUS_Day_1", cave(b, 3.8, 0.4), -4.0, (6, 10))

b = piece(74, [(98.0, 0.22, 0.6, 0.2), (73.42, 0.2, 0.55, -0.35)])
t = phrase(b, 5, [(5, 2.2), (4, 0.4), (5, 0.4), (6, 2.6)], 1, 0.34, -0.25)
t = phrase(b, t + 4, FALL, 1, 0.38, -0.1); t = phrase(b, t + 6, [(3, 0.5), (5, 0.5), (7, 2.8), (6, 0.5), (5, 1.8)], 1, 0.32, 0.25)
phrase(b, t + 4, ANSWER, 1, 0.38, 0.0)
save("MUS_Day_2", cave(b, 4.0, 0.42), -4.0, (6, 10))

b = piece(84, [(73.42, 0.34, 0.5, 0.0), (77.78, 0.05, 0.4, 0.6), (55.0, 0.24, 0.5, -0.4)])
for i in range(17):       # a heart, far off
    at = 8 + i * 4.1
    add(b, at, drum(50, skin=0.1), 0.34, -0.3); add(b, at + 0.38, drum(48, skin=0.08, hit=0.6), 0.3, -0.3)
t = phrase(b, 16, LOW, 0, 0.34, 0.3); t = phrase(b, t + 9, [(2, 1.8), (1, 0.6), (0, 3.4)], 0, 0.32, 0.2)
phrase(b, t + 10, [(0, 0.8), (-1, 3.6)], 0, 0.32, -0.2)
save("MUS_Night_1", cave(b, 4.6, 0.46), -5.0, (7, 11))

b = piece(80, [(65.41, 0.3, 0.55, -0.2), (98.0, 0.14, 0.5, 0.4)])
for at in (11, 24.5, 39, 55, 63):
    for k in range(5):
        add(b, at + k * 0.19, rattle(), 0.09 * (1 - k * 0.12), 0.6 - 0.25 * k)
t = phrase(b, 9, [(3, 2.6), (2, 0.5), (0, 3.2)], 0, 0.3, 0.1); t = phrase(b, t + 11, [(4, 2.0), (3, 0.7), (2, 3.4)], 0, 0.3, 0.3)
phrase(b, t + 9, [(1, 0.7), (0, 4.2)], 0, 0.32, -0.1)
save("MUS_Night_2", cave(b, 4.6, 0.46), -5.0, (7, 11))

# Danger: 108 beats a minute, 16 bars of 4. Everything is laid on a ring, so the end runs into the start.
beat = 60 / 108
dur = 64 * beat
n = int(round(dur * SR))
b = np.zeros((n, 2))


def ring(at, x, gain, pan=0.0):
    tmp = np.zeros((n + len(x) + 10, 2))
    add(tmp, at % dur, x, gain, pan)
    b[:] += tmp[:n]
    b[:len(tmp) - n] += tmp[n:]


for bar in range(16):
    o = bar * 4 * beat
    for at, f, g in [(0, 56, 1.0), (1.5, 62, 0.55), (2, 56, 0.75), (3, 70, 0.5), (3.5, 70, 0.62)]:
        ring(o + at * beat + rng.uniform(0, 0.006), drum(f, hit=g), 0.6, -0.1)
    if bar % 4 == 3:
        for k in range(6):
            ring(o + (2.5 + k * 0.25) * beat, drum(84 + 5 * k, 0.4, 0.5, 0.35 + 0.07 * k), 0.45, 0.35)
    if bar >= 4:
        for k in range(8):
            ring(o + k * 0.5 * beat, rattle(), 0.16 if k % 2 else 0.09, 0.45)
    if bar % 4 == 0:      # a horn's groan under it, a half step over the root
        x = drone(7.0, 73.42 if bar % 8 == 0 else 77.78, 0.95)
        tt = np.arange(len(x)) / SR
        ring(o, x * np.clip(tt / 1.6, 0, 1) * np.clip((7.0 - tt) / 3.0, 0, 1), 0.42, 0.0)
save("MUS_Danger", cave(b, 1.8, 0.2, wrap=True), -3.0)
