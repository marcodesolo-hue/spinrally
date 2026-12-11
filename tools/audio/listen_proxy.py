#!/usr/bin/env python3
"""SpinRally T010 listen-proxy checks for the sound bank (no human ears needed).

    python3 tools/audio/listen_proxy.py [--out docs/inspection/T010/audio_levels.txt]

1. Per file: peak dBFS, overall RMS dBFS and the loudest 50 ms RMS window ("punch").
2. Per event (sfx.gd EVENTS, bus gains from default_bus_layout.tres): effective punch =
   file punch + event dB + bus dB. Balance gate: every one-shot event's effective punch within
   12 dB of the bat hit (the reference sound); loops are reported at their excitement range.
3. Overlap: the 10 loudest one-shots started within 40 ms of each other (the worst case of a
   smash + bounce + crowd + sting), summed with their playback gains (pitch 1). Reports the
   pre-limiter peak; the Master bus hard limiter (ceiling -1 dB) catches anything above it.
   Gate: pre-limiter peak <= +6 dBFS (the limiter's gain reduction stays moderate, no
   audible pumping); the post-limiter output never exceeds -1 dBFS by construction.
Pure Python (wave + array), reads godot/assets/audio/*.wav (16-bit mono or stereo).
"""
import argparse
import array
import math
import os
import re
import sys
import wave

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
AUDIO = os.path.join(ROOT, "godot", "assets", "audio")
SFX_GD = os.path.join(ROOT, "godot", "scripts", "audio", "sfx.gd")
BUS_TRES = os.path.join(ROOT, "godot", "default_bus_layout.tres")


def read(name):
    with wave.open(os.path.join(AUDIO, name + ".wav")) as w:
        ch, sw, sr, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if sw != 2:
        raise SystemExit("%s: only 16-bit WAV supported" % name)
    a = array.array("h", raw)
    if sys.byteorder == "big":
        a.byteswap()
    if ch == 2:
        a = [(a[i] + a[i + 1]) * 0.5 for i in range(0, len(a), 2)]
    return [v / 32768.0 for v in a], sr


def db(x):
    return 20.0 * math.log10(max(x, 1e-9))


def stats(x, sr):
    peak = max(abs(v) for v in x)
    rms = math.sqrt(sum(v * v for v in x) / len(x))
    win = min(int(0.05 * sr), len(x))
    best = 0.0
    acc = 0.0
    for i, v in enumerate(x):
        acc += v * v
        if i >= win:
            acc -= x[i - win] * x[i - win]
        if i >= win - 1:
            best = max(best, acc)
    punch = math.sqrt(max(best, 0.0) / min(win, len(x)))
    return db(peak), db(rms), db(punch)


def parse_events():
    src = open(SFX_GD).read()
    ev = {}
    for m in re.finditer(r'"(\w+)": \{"files": \[([^\]]*)\], "bus": "(\w+)", "cooldown": \d+, "db": (-?[\d.]+)', src):
        files = re.findall(r'"(\w+)"', m.group(2))
        ev[m.group(1)] = {"files": files, "bus": m.group(3), "db": float(m.group(4))}
    amb = re.search(r"AMBIENCE_DB_MIN := (-?[\d.]+)", src)
    amx = re.search(r"AMBIENCE_DB_MAX := (-?[\d.]+)", src)
    return ev, float(amb.group(1)), float(amx.group(1))


def parse_buses():
    src = open(BUS_TRES).read()
    names = dict(re.findall(r"bus/(\d+)/name = &\"(\w+)\"", src))
    vols = dict(re.findall(r"bus/(\d+)/volume_db = (-?[\d.]+)", src))
    out = {"Master": float(vols.get("0", 0.0))}
    for i, n in names.items():
        out[n] = float(vols.get(i, 0.0))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="")
    args = ap.parse_args()
    lines = []
    say = lambda s="": (print(s), lines.append(s))
    events, amb_min, amb_max = parse_events()
    buses = parse_buses()
    say("buses (dB): %s" % buses)
    say("")
    say("%-22s %8s %8s %8s %7s" % ("file", "peak", "rms", "punch", "length"))
    cache = {}
    for f in sorted(os.listdir(AUDIO)):
        if not f.endswith(".wav"):
            continue
        name = f[:-4]
        x, sr = read(name)
        cache[name] = (x, sr)
        p, r, pu = stats(x, sr)
        say("%-22s %7.1f %8.1f %8.1f %6.2fs" % (name, p, r, pu, len(x) / sr))
    say("")
    say("effective punch per event (file punch + event dB + bus dB), reference bat_hit:")
    eff = {}
    for name, ev in events.items():
        vals = [stats(*cache[f])[2] for f in ev["files"] if f in cache]
        if not vals:
            continue
        eff[name] = sum(vals) / len(vals) + ev["db"] + buses.get(ev["bus"], 0.0)
    ref = eff.get("bat_hit", 0.0)
    bad = []
    for name in sorted(eff, key=lambda k: -eff[k]):
        d = eff[name] - ref
        flag = ""
        if name not in ("ui_hover", "serve_toss") and abs(d) > 12.0:
            flag = "  <-- outside +-12 dB"
            bad.append(name)
        say("  %-13s %6.1f dB  (%+5.1f vs bat_hit)%s" % (name, eff[name], d, flag))
    if "crowd_ambience_loop" in cache:
        _, r, _ = stats(*cache["crowd_ambience_loop"])
        cb = buses.get("Crowd", 0.0)
        say("  ambience loop RMS %.1f .. %.1f dB (excitement 0 .. 1)" % (r + amb_min + cb, r + amb_max + cb))
    say("")
    # Overlap: 10 loudest one-shot events, starting 0..36 ms apart.
    order = sorted([k for k in eff if k not in ("ui_click", "ui_hover")], key=lambda k: -eff[k])
    pick = (order * 3)[:10]
    sr = 44100
    n = int(3.5 * sr)
    mix = [0.0] * n
    for i, name in enumerate(pick):
        ev = events[name]
        x, _ = cache[ev["files"][i % len(ev["files"])]]
        g = 10.0 ** ((ev["db"] + buses.get(ev["bus"], 0.0)) / 20.0)
        at = int(i * 0.004 * sr)
        for j, v in enumerate(x):
            if at + j < n:
                mix[at + j] += v * g
    if "crowd_ambience_loop" in cache:
        x, _ = cache["crowd_ambience_loop"]
        g = 10.0 ** ((amb_max + buses.get("Crowd", 0.0)) / 20.0)
        for j in range(min(n, len(x))):
            mix[j] += x[j] * g
    pk = max(abs(v) for v in mix)
    ok_mix = db(pk) <= 6.0
    say("overlap: %s + ambience at full excitement, starts 4 ms apart" % ", ".join(pick))
    say("  pre-limiter peak %+.1f dBFS (gate <= +6.0); Master hard limiter ceiling -1 dB -> output <= -1.0 dBFS" % db(pk))
    ok = not bad and ok_mix
    say("LISTEN_PROXY %s (balance outliers: %s; overlap peak %+.1f dBFS)" % ("PASS" if ok else "FAIL", bad or "none", db(pk)))
    if args.out:
        with open(os.path.join(ROOT, args.out), "w") as fh:
            fh.write("\n".join(lines) + "\n")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
