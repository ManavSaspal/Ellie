"""Makes Ellie's dictation sounds from scratch, as small WAV files.

    python3 scripts/make-sounds.py            # writes to Ellie/Resources/Sounds

Each sound is a soft click plus one or two short notes. Tweak the numbers
below and run it again to change them.
"""
import math, os, random, struct, sys, wave

RATE = 44100
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "Ellie", "Resources", "Sounds")
os.makedirs(OUT, exist_ok=True)


def env(i, n, attack=0.004, decay=8.0):
    """Quick fade-in (no click), then an exponential fade-out."""
    t = i / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    tail = min(1.0, (n - i) / (RATE * 0.004))  # tiny fade at the very end
    return a * math.exp(-decay * t) * tail


def tone(freq, dur, decay=8.0, partials=((1, 1.0),), attack=0.004, sweep_to=None):
    """A note made of sine partials; optionally glides from freq to sweep_to."""
    n = int(RATE * dur)
    out, phase = [], [0.0] * len(partials)
    for i in range(n):
        f = freq if sweep_to is None else freq * (sweep_to / freq) ** (i / n)
        s = 0.0
        for k, (mult, amp) in enumerate(partials):
            phase[k] += 2 * math.pi * f * mult / RATE
            s += amp * math.sin(phase[k])
        out.append(s * env(i, n, attack, decay))
    return out


def silence(dur):
    return [0.0] * int(RATE * dur)


def mix(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def offset(track, dur):
    return silence(dur) + track


def noise_tick(dur=0.012, decay=300.0, smooth=0.6, gain=1.0):
    """A short click. Higher smooth = duller, softer click."""
    rnd = random.Random(7)
    n = int(RATE * dur)
    prev, out = 0.0, []
    for i in range(n):
        prev = smooth * prev + (1 - smooth) * rnd.uniform(-1, 1)
        out.append(gain * prev * math.exp(-decay * i / RATE))
    return out


def blip(freq, at=0.0, dur=0.07, decay=60, partials=((1, 1.0),)):
    return offset(tone(freq, dur, decay, partials, attack=0.001), at)


def save(name, samples, peak=0.55):
    top = max(abs(s) for s in samples) or 1.0
    data = b"".join(struct.pack("<h", int(s / top * peak * 32767)) for s in samples)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)


# Warm, rounded tones: a soft click, low notes, and a gentle second harmonic.
WARM = ((1, 1.0), (2.0, 0.22), (3.0, 0.05))

def soft_tick():
    return noise_tick(dur=0.010, smooth=0.88, gain=0.45)

# Start: a soft click and a rising fifth (C4 -> G4). A touch louder than the
# others, so it's heard even when Bluetooth headphones switch into call mode.
save("dictation-start", mix(soft_tick(), blip(262, dur=0.09, decay=32, partials=WARM),
                            blip(392, at=0.035, dur=0.13, decay=26, partials=WARM)), peak=0.8)

# Stop: the same click and a falling fifth (G4 -> C4). Reads as "done", not "error".
save("dictation-stop", mix(soft_tick(), blip(392, dur=0.09, decay=32, partials=WARM),
                           blip(262, at=0.04, dur=0.14, decay=24, partials=WARM)), peak=0.6)

# Error or discarded: two low knocks on the same note, like "nuh-uh".
save("dictation-error", mix(soft_tick(), blip(233, dur=0.08, decay=40, partials=WARM),
                            offset(soft_tick(), 0.12), blip(233, at=0.12, dur=0.10, decay=34, partials=WARM)), peak=0.6)
