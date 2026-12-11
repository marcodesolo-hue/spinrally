#!/usr/bin/env python3
"""SpinRally T008 sound bank: every sound is synthesised here (no third-party audio).

    python3 tools/audio/synth_sfx.py            # writes godot/assets/audio/*.wav

Pure standard library (math, random, array, wave): mono, 16-bit PCM, 44.1 kHz. Each sound is
normalised to its own peak target (all <= -3 dBFS, the brief allows <= -1 dBFS). Seeds are
fixed, so the output is byte-identical on every run.

Sounds are built from damped resonant modes (hits, bounces), filtered noise (net, toss,
crowd), formant-filtered detuned voices (crowd "ooh"/cheer), random clap grains (applause)
and simple sine chimes (UI, stings, heartbeat). Loops (crowd ambience, heartbeat) are made
seamless by cross-fading the tail into the head.
T010: fuller crowd (roar, whistles, real-shaped claps, denser applause, more voices) and an
original menu music loop (music_menu_loop). `--only=crowd,music` regenerates a subset.
"""
import array
import math
import os
import random
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "godot", "assets", "audio")
TAU = 2.0 * math.pi


# ---------------------------------------------------------------- primitives

def zeros(seconds):
    return [0.0] * int(seconds * SR)


def biquad(x, kind, f0, q=0.707):
    """RBJ cookbook biquad. kind: lp, hp, bp (constant 0 dB peak gain)."""
    w0 = TAU * min(f0, SR * 0.45) / SR
    cw, sw = math.cos(w0), math.sin(w0)
    alpha = sw / (2.0 * q)
    if kind == "lp":
        b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
    elif kind == "hp":
        b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
    else:  # bp
        b0, b1, b2 = alpha, 0.0, -alpha
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    y = [0.0] * len(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def noise(n, rng):
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def add(dst, src, at=0, gain=1.0):
    for i, v in enumerate(src):
        j = at + i
        if 0 <= j < len(dst):
            dst[j] += v * gain
    return dst


def mode(n, f, decay, amp=1.0, phase=0.0, glide=0.0):
    """Exponentially damped sine; decay = time constant (s); glide = relative pitch drop."""
    out = [0.0] * n
    ph = phase
    for i in range(n):
        t = i / SR
        ff = f * (1.0 - glide * (1.0 - math.exp(-t / 0.03)))
        ph += TAU * ff / SR
        out[i] = amp * math.exp(-t / decay) * math.sin(ph)
    return out


def env_ar(n, attack, release_tau):
    a = max(1, int(attack * SR))
    return [(i / a) if i < a else math.exp(-(i - a) / SR / release_tau) for i in range(n)]


def mul(x, e):
    return [a * b for a, b in zip(x, e)]


def fade_edges(x, fin=0.001, fout=0.004):
    n = len(x)
    a, b = int(fin * SR), int(fout * SR)
    for i in range(min(a, n)):
        x[i] *= i / a
    for i in range(min(b, n)):
        x[n - 1 - i] *= i / b
    return x


def normalise(x, peak_db):
    p = max(abs(v) for v in x) or 1.0
    g = 10 ** (peak_db / 20.0) / p
    return [v * g for v in x]


def loop_crossfade(x, fade_s):
    """x holds loop + fade_s extra seconds; the tail is mixed into the head (equal power)."""
    f = int(fade_s * SR)
    body = x[:-f]
    tail = x[-f:]
    for i in range(f):
        k = i / f
        body[i] = body[i] * math.sin(k * math.pi / 2) + tail[i] * math.cos(k * math.pi / 2)
    return body


def write(name, x, peak_db=-3.0):
    x = normalise(x, peak_db)
    data = array.array("h", [max(-32767, min(32767, int(round(v * 32767)))) for v in x])
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print("%-28s %6.3f s" % (name + ".wav", len(x) / SR))


# ---------------------------------------------------------------- impacts

def click(n, rng, hp=2500.0, tau=0.0012, amp=1.0):
    c = noise(n, rng)
    c = biquad(c, "hp", hp)
    return [v * amp * math.exp(-i / SR / tau) for i, v in enumerate(c)]


def bat_rubber(seed):
    rng = random.Random(seed)
    n = int(0.16 * SR)
    j = lambda: 1.0 + rng.uniform(-0.04, 0.04)
    x = [0.0] * n
    add(x, click(n, rng, 2200, 0.0015, 0.9))
    add(x, mode(n, 1250 * j(), 0.022, 1.0, glide=0.03))
    add(x, mode(n, 2550 * j(), 0.012, 0.55))
    add(x, mode(n, 4100 * j(), 0.006, 0.35))
    add(x, mode(n, 240 * j(), 0.028, 0.45))  # blade body
    return fade_edges(x)


def bat_edge(seed):
    rng = random.Random(seed)
    n = int(0.18 * SR)
    j = lambda: 1.0 + rng.uniform(-0.05, 0.05)
    x = [0.0] * n
    add(x, click(n, rng, 4000, 0.0008, 0.6))
    add(x, mode(n, 720 * j(), 0.045, 1.0))  # hollow wood knock
    add(x, mode(n, 1680 * j(), 0.02, 0.5))
    add(x, mode(n, 5200 * j(), 0.004, 0.25))  # clack
    return fade_edges(x)


def table_bounce(seed):
    rng = random.Random(seed)
    n = int(0.2 * SR)
    j = lambda: 1.0 + rng.uniform(-0.04, 0.04)
    x = [0.0] * n
    add(x, click(n, rng, 1800, 0.0012, 0.7))
    add(x, mode(n, 1020 * j(), 0.035, 1.0, glide=0.02))
    add(x, mode(n, 2300 * j(), 0.014, 0.45))
    add(x, mode(n, 165 * j(), 0.06, 0.6))  # table body
    return fade_edges(x)


def floor_bounce(seed):
    rng = random.Random(seed)
    n = int(0.3 * SR)
    j = lambda: 1.0 + rng.uniform(-0.05, 0.05)
    x = [0.0] * n
    add(x, click(n, rng, 900, 0.002, 0.5))
    add(x, mode(n, 640 * j(), 0.03, 1.0))
    add(x, mode(n, 1400 * j(), 0.012, 0.35))
    add(x, mode(n, 95 * j(), 0.05, 0.5))
    x = biquad(x, "lp", 3500)
    # small room tail
    tail = biquad(noise(n, rng), "bp", 900, 0.8)
    add(x, mul(tail, env_ar(n, 0.005, 0.06)), 0, 0.08)
    return fade_edges(x)


def net_touch():
    rng = random.Random(41)
    n = int(0.22 * SR)
    r = biquad(noise(n, rng), "bp", 1400, 0.9)
    x = mul(r, env_ar(n, 0.003, 0.045))
    add(x, mode(n, 140, 0.035, 0.9))
    add(x, mode(n, 520, 0.02, 0.35))
    return fade_edges(biquad(x, "lp", 5000))


def serve_toss():
    rng = random.Random(51)
    n = int(0.32 * SR)
    w = noise(n, rng)
    # Swoosh: band-pass sweep implemented in short blocks.
    out = [0.0] * n
    block = 256
    for b in range(0, n, block):
        k = b / n
        f = 600 + 2400 * k
        seg = biquad(w[max(0, b - 512):b + block], "bp", f, 1.2)[-min(block, n - b):]
        for i, v in enumerate(seg):
            out[b + i] = v
    e = [math.sin(math.pi * min(1.0, i / n)) ** 2 for i in range(n)]
    x = mul(out, e)
    add(x, mode(n, 1900, 0.006, 0.35))  # light tick of the release
    return fade_edges(x, 0.003, 0.01)


# ---------------------------------------------------------------- stings and UI

def tone(n, f, tau, amp=1.0, harm=(1.0, 0.35, 0.12), attack=0.004):
    out = [0.0] * n
    a = int(attack * SR)
    for h, ha in enumerate(harm, 1):
        ph = 0.0
        for i in range(n):
            t = i / SR
            ph += TAU * f * h / SR
            e = (i / a if i < a else 1.0) * math.exp(-t / (tau / h))
            out[i] += amp * ha * e * math.sin(ph)
    return out


def note(name):
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    semis = names[name[0]] + (1 if "#" in name else 0) + 12 * (int(name[-1]) - 4)
    return 440.0 * 2 ** (semis / 12.0)


def point_won():
    n = int(0.75 * SR)
    x = [0.0] * n
    add(x, tone(int(0.5 * SR), note("E5"), 0.25))
    add(x, tone(int(0.6 * SR), note("B5"), 0.3), int(0.09 * SR))
    add(x, tone(int(0.6 * SR), note("E6"), 0.28, 0.6), int(0.18 * SR))
    return fade_edges(x, 0.001, 0.05)


def point_lost():
    n = int(0.75 * SR)
    x = [0.0] * n
    add(x, tone(int(0.5 * SR), note("E4"), 0.25, harm=(1.0, 0.2)))
    add(x, tone(int(0.6 * SR), note("B3"), 0.32, harm=(1.0, 0.2)), int(0.14 * SR))
    return fade_edges(biquad(x, "lp", 2500), 0.001, 0.05)


def ui_click():
    n = int(0.05 * SR)
    x = tone(n, 1760, 0.012, harm=(1.0, 0.25))
    add(x, click(n, random.Random(61), 3000, 0.0006, 0.3))
    return fade_edges(x)


def ui_hover():
    n = int(0.04 * SR)
    return fade_edges(tone(n, 1175, 0.01, harm=(1.0,), attack=0.003))


def heartbeat():
    period = 0.86  # ~70 bpm
    n = int(period * SR)
    x = [0.0] * n
    add(x, mode(int(0.25 * SR), 62, 0.06, 1.0, glide=0.25))  # lub
    add(x, mode(int(0.25 * SR), 52, 0.05, 0.7, glide=0.25), int(0.27 * SR))  # dub
    x = biquad(x, "lp", 400)
    return fade_edges(x, 0.002, 0.02)


# ---------------------------------------------------------------- crowd

def murmur(seconds, seed, n_voices=14):
    """Indistinct crowd chatter: band-limited noise whose level wanders per 'talker group'."""
    rng = random.Random(seed)
    n = int(seconds * SR)
    out = [0.0] * n
    for v in range(n_voices):
        f = rng.uniform(350, 2200)
        band = biquad(noise(n, rng), "bp", f, rng.uniform(1.5, 3.0))
        # syllable-rate amplitude (3-6 Hz) times a slow phrase envelope
        sr = rng.uniform(3.0, 6.0)
        pr = rng.uniform(0.15, 0.4)
        p1, p2 = rng.uniform(0, TAU), rng.uniform(0, TAU)
        for i in range(n):
            t = i / SR
            syl = 0.5 + 0.5 * math.sin(TAU * sr * t + p1)
            phr = max(0.0, math.sin(TAU * pr * t + p2))
            out[i] += band[i] * syl * syl * phr
    rumble = biquad(noise(n, rng), "lp", 180)
    add(out, rumble, 0, 1.2)
    return out


def crowd_loop():
    """T010: fuller bed: more talker groups, a soft roar and a sparse distant clap patter."""
    rng = random.Random(72)
    n = int(9.0 * SR)
    x = murmur(9.0, 71, 26)
    add(x, roar(n, rng, 0.25, 0.6), 0, 0.35)
    add(x, clap_field(9.0, rng, 6.0, 6.0), 0, 0.12)
    return loop_crossfade(x, 1.0)  # 8.0 s seamless


def roar(n, rng, wobble_lo, wobble_hi):
    """T010: broadband crowd roar: band-limited noise with 'ah' formant colour and a slow,
    random level wobble (many people shouting at once)."""
    base = biquad(biquad(noise(n, rng), "hp", 220), "lp", 3800)
    col = [0.0] * n
    add(col, biquad(base, "bp", 700, 1.2), 0, 1.0)
    add(col, biquad(base, "bp", 1200, 1.5), 0, 0.7)
    add(col, base, 0, 0.35)
    rates = [rng.uniform(wobble_lo, wobble_hi) for _ in range(3)]
    phs = [rng.uniform(0, TAU) for _ in range(3)]
    for i in range(n):
        t = i / SR
        w = 0.0
        for r, ph in zip(rates, phs):
            w += math.sin(TAU * r * t + ph)
        col[i] *= 0.75 + 0.25 * w / 3.0
    return col


def clap_field(seconds, rng, rate_lo, rate_hi):
    """T010: individual hand claps (bright crack + a little palm body) at a random rate."""
    n = int(seconds * SR)
    x = [0.0] * n
    clap_n = int(0.04 * SR)
    t = rng.uniform(0.0, 0.05)
    while t < seconds - 0.05:
        t += rng.expovariate(rng.uniform(rate_lo, rate_hi))
        x_c = clap(clap_n, rng)
        add(x, x_c, int(t * SR), rng.uniform(0.3, 1.0))
    return x


def clap(n, rng):
    crack = biquad(noise(n, rng), "bp", rng.uniform(1100, 2800), 1.2)
    body = biquad(noise(n, rng), "bp", rng.uniform(450, 750), 2.0)
    tau = rng.uniform(0.005, 0.011)
    out = [0.0] * n
    for i in range(n):
        e = math.exp(-i / SR / tau)
        out[i] = (crack[i] + 0.5 * body[i] * math.exp(-i / SR / 0.004)) * e
    return out


def voices(n, rng, count, f_lo, f_hi, glide):
    """Detuned saw-ish voices with vibrato and a pitch glide (relative, over the length)."""
    out = [0.0] * n
    for _ in range(count):
        f0 = rng.uniform(f_lo, f_hi)
        vib = rng.uniform(4.5, 6.5)
        ph = rng.uniform(0, 1)
        start = rng.uniform(0, 0.08) * SR
        for i in range(n):
            if i < start:
                continue
            t = i / SR
            k = i / n
            f = f0 * (1.0 + glide * k) * (1.0 + 0.01 * math.sin(TAU * vib * t))
            ph = (ph + f / SR) % 1.0
            out[i] += (2.0 * ph - 1.0) * 0.5 + 0.5 * math.sin(TAU * ph)
    return out


def crowd_ooh():
    rng = random.Random(81)
    n = int(1.6 * SR)
    v = voices(n, rng, 40, 165, 300, -0.12)
    x = [0.0] * n
    add(x, biquad(v, "bp", 320, 2.5), 0, 1.0)  # "oo" F1
    add(x, biquad(v, "bp", 820, 3.0), 0, 0.45)  # "oo" F2
    r = roar(n, rng, 0.8, 1.6)
    add(x, biquad(r, "lp", 1100), 0, 0.5)  # T010: a breathy mass under the voices
    e = [min(1.0, i / (0.16 * SR)) * (1.0 if i < 0.55 * SR else math.exp(-(i - 0.55 * SR) / SR / 0.32)) for i in range(n)]
    return fade_edges(mul(x, e), 0.002, 0.05)


def crowd_cheer():
    """T010: 36 detuned voices on 'ah' formants + a broadband roar + two whistles + claps."""
    rng = random.Random(91)
    n = int(2.8 * SR)
    v = voices(n, rng, 36, 300, 700, 0.10)
    x = [0.0] * n
    add(x, biquad(v, "bp", 750, 1.6), 0, 0.55)
    add(x, biquad(v, "bp", 1250, 2.0), 0, 0.35)
    add(x, biquad(v, "bp", 2400, 3.0), 0, 0.12)
    add(x, roar(n, rng, 0.7, 2.0), 0, 0.9)
    for k in range(2):  # finger whistles: rising glides with vibrato
        at = rng.uniform(0.15, 0.6)
        wn = int(rng.uniform(0.45, 0.7) * SR)
        f0, f1 = rng.uniform(1700, 2100), rng.uniform(2500, 3000)
        ph = 0.0
        w = [0.0] * wn
        for i in range(wn):
            k2 = i / wn
            f = f0 + (f1 - f0) * min(1.0, k2 * 2.5) + 40 * math.sin(TAU * 7 * i / SR)
            ph += TAU * f / SR
            w[i] = math.sin(ph) * min(1.0, i / (0.03 * SR)) * min(1.0, (wn - i) / (0.08 * SR))
        add(x, w, int(at * SR), 0.10)
    add(x, clap_field(2.8, rng, 60.0, 90.0), 0, 0.35)
    e = [min(1.0, i / (0.2 * SR)) * (1.0 if i < 0.9 * SR else math.exp(-(i - 0.9 * SR) / SR / 0.7)) for i in range(n)]
    return fade_edges(mul(x, e), 0.002, 0.08)


def applause():
    """T010: denser and brighter (was 160 claps/s peak of thin noise grains)."""
    rng = random.Random(101)
    n = int(3.2 * SR)
    x = [0.0] * n
    clap_n = int(0.04 * SR)
    t = 0.0
    while t < 3.1:
        k = t / 3.2
        rate = 300.0 * min(1.0, k / 0.12) * (1.0 - 0.7 * max(0.0, (k - 0.4) / 0.6))
        t += rng.expovariate(max(rate, 6.0))
        add(x, clap(clap_n, rng), int(t * SR), rng.uniform(0.35, 1.0))
    add(x, roar(n, rng, 0.5, 1.0), 0, 0.08)
    return fade_edges(x, 0.002, 0.12)


# ---------------------------------------------------------------- music (T010)

def add_wrap(dst, src, at, gain=1.0):
    n = len(dst)
    for i, v in enumerate(src):
        dst[(at + i) % n] += v * gain


def pad_note(n, f, amp):
    """Soft detuned saw pad, low-passed later by the caller."""
    out = [0.0] * n
    for det in (-0.004, 0.0, 0.0045):
        ph = random.Random(int(f * 10)).uniform(0, 1)
        ff = f * (1.0 + det)
        for i in range(n):
            ph = (ph + ff / SR) % 1.0
            out[i] += (2.0 * ph - 1.0) * amp / 3.0
    a = int(0.25 * SR)
    r = int(0.35 * SR)
    for i in range(n):
        e = min(1.0, i / a) * min(1.0, (n - i) / r)
        out[i] *= e
    return out


def music_menu_loop():
    """T010: original 19.2 s menu loop, 100 BPM, I-V-vi-IV in C (2 bars each): soft pad,
    plucked arpeggio, sine bass, light kick and hat. Tails wrap round, so it loops seamlessly."""
    rng = random.Random(1201)
    beat = 60.0 / 100.0
    bar = 4 * beat
    n = int(8 * bar * SR)
    x = [0.0] * n
    chords = [["C4", "E4", "G4"], ["G3", "B3", "D4"], ["A3", "C4", "E4"], ["F3", "A3", "C4"]]
    bass = ["C3", "G2", "A2", "F2"]
    pad = [0.0] * n
    for ci, ch in enumerate(chords):
        at = int(ci * 2 * bar * SR)
        ln = int(2 * bar * SR) + int(0.3 * SR)
        for nm in ch:
            add_wrap(pad, pad_note(ln, note(nm), 0.22), at)
        # arpeggio: 8th notes over the chord tones an octave up
        tones = [note(nm) * 2 for nm in ch] + [note(ch[1]) * 4]
        for k in range(16):
            f = tones[[0, 1, 2, 3, 2, 1, 0, 2][k % 8]]
            pl = tone(int(0.45 * SR), f, 0.16, 0.16, (1.0, 0.25, 0.08), 0.002)
            add_wrap(x, pl, at + int(k * beat * 0.5 * SR))
        # bass: quarter notes on the root
        for k in range(8):
            bl = tone(int(0.5 * SR), note(bass[ci]), 0.3, 0.35, (1.0, 0.15), 0.006)
            add_wrap(x, bl, at + int(k * beat * SR))
    add(x, biquad(pad, "lp", 1400), 0, 1.0)
    for b in range(32):  # kick on 1 and 3, hat on every 8th
        at = int(b * beat * SR)
        if b % 2 == 0:
            kn = int(0.18 * SR)
            ph = 0.0
            kick = [0.0] * kn
            for i in range(kn):
                t = i / SR
                ph += TAU * (48.0 + 70.0 * math.exp(-t / 0.03)) / SR
                kick[i] = math.sin(ph) * math.exp(-t / 0.07) * 0.5
            add_wrap(x, kick, at)
        for h in range(2):
            hn = int(0.04 * SR)
            hat = biquad(noise(hn, rng), "hp", 7000)
            hat = [v * math.exp(-i / SR / 0.012) * (0.05 if h else 0.08) for i, v in enumerate(hat)]
            add_wrap(x, hat, at + int(h * beat * 0.5 * SR))
    return x


def main():
    import sys
    only = ""
    for a in sys.argv[1:]:
        if a.startswith("--only="):
            only = a[len("--only="):]
    want = lambda name: only == "" or any(k in name for k in only.split(","))
    os.makedirs(OUT, exist_ok=True)
    jobs = []
    for i, s in enumerate((11, 12, 13), 1):
        jobs.append(("bat_hit_rubber_%d" % i, lambda s=s: bat_rubber(s), -3.0))
    for i, s in enumerate((21, 22), 1):
        jobs.append(("bat_hit_edge_%d" % i, lambda s=s: bat_edge(s), -3.0))
    for i, s in enumerate((31, 32, 33), 1):
        jobs.append(("table_bounce_%d" % i, lambda s=s: table_bounce(s), -4.0))
    jobs.append(("net_touch", net_touch, -5.0))
    for i, s in enumerate((111, 112), 1):
        jobs.append(("floor_bounce_%d" % i, lambda s=s: floor_bounce(s), -5.0))
    jobs.append(("serve_toss", serve_toss, -8.0))
    jobs.append(("point_won", point_won, -4.0))
    jobs.append(("point_lost", point_lost, -5.0))
    jobs.append(("crowd_ambience_loop", crowd_loop, -6.0))
    jobs.append(("crowd_cheer", crowd_cheer, -3.0))
    jobs.append(("crowd_ooh", crowd_ooh, -4.0))
    jobs.append(("crowd_applause", applause, -3.0))
    jobs.append(("ui_click", ui_click, -6.0))
    jobs.append(("ui_hover", ui_hover, -10.0))
    jobs.append(("heartbeat_loop", heartbeat, -4.0))
    jobs.append(("music_menu_loop", music_menu_loop, -6.0))
    for name, fn, peak in jobs:
        if want(name):
            write(name, fn(), peak)


if __name__ == "__main__":
    main()
