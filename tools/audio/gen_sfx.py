#!/usr/bin/env python3
"""Procedural sound + music generator for Apex Bite.

Every sound in the game is synthesised here (noise, oscillators, filters,
formants, simple reverb) and written as 16-bit mono WAV files into
assets/audio/. Loops carry a RIFF 'smpl' chunk so Godot imports them as
looping streams. Re-run after editing:

    python3 tools/audio/gen_sfx.py

Requires numpy + scipy. Deterministic (fixed seed).
"""
import os
import struct
import numpy as np
from scipy import signal

SR = 32000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "audio")
rng = np.random.default_rng(20261129)
manifest = {}


# ----------------------------------------------------------------- basics

def T(dur):
    return np.arange(int(dur * SR)) / SR


def noise(n):
    return rng.uniform(-1.0, 1.0, n)


def brown(n):
    x = np.cumsum(rng.normal(0, 1, n))
    x = signal.sosfilt(signal.butter(1, 20, "hp", fs=SR, output="sos"), x)
    return x / (np.max(np.abs(x)) + 1e-9)


def pink(n):
    w = rng.normal(0, 1, n)
    f = np.fft.rfft(w)
    freqs = np.fft.rfftfreq(n, 1 / SR)
    freqs[0] = 1
    f /= np.sqrt(freqs)
    x = np.fft.irfft(f, n)
    return x / (np.max(np.abs(x)) + 1e-9)


def filt(x, kind, f, order=2):
    if kind == "bp":
        lo, hi = f
        sos = signal.butter(order, [max(lo, 10), min(hi, SR / 2 - 100)], "bp", fs=SR, output="sos")
    else:
        sos = signal.butter(order, min(f, SR / 2 - 100), kind, fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def sweep(x, kind, f0, f1, chunk=128, order=2, width=1.0):
    """Time-varying filter (exponential cutoff sweep), chunked with carried state."""
    n = len(x)
    out = np.zeros(n)
    zi = None
    for i in range(0, n, chunk):
        frac = i / max(n - 1, 1)
        fc = f0 * (f1 / f0) ** frac
        if kind == "bp":
            sos = signal.butter(order, [max(fc / (1 + width), 20), min(fc * (1 + width), SR / 2 - 200)], "bp", fs=SR, output="sos")
        else:
            sos = signal.butter(order, min(fc, SR / 2 - 200), kind, fs=SR, output="sos")
        if zi is None or zi.shape != signal.sosfilt_zi(sos).shape:
            zi = signal.sosfilt_zi(sos) * 0.0
        out[i:i + chunk], zi = signal.sosfilt(sos, x[i:i + chunk], zi=zi)
    return out


def edecay(tt, tau, start=0.0):
    e = np.exp(-(tt - start) / tau)
    e[tt < start] = 0.0
    return e


def attack_decay(tt, a, tau, start=0.0):
    x = tt - start
    e = np.where(x < a, x / max(a, 1e-6), np.exp(-(x - a) / tau))
    e[x < 0] = 0.0
    return e


def osc_phase(freq):
    """freq: array (Hz) → phase in radians."""
    return 2 * np.pi * np.cumsum(freq) / SR


def bl_saw(phase, f_max, n_max=40):
    n = int(max(1, min(n_max, (SR / 2 - 500) / max(f_max, 1))))
    out = np.zeros_like(phase)
    for k in range(1, n + 1):
        out += np.sin(k * phase) / k
    return out * (2 / np.pi)


def reverb(x, mix=0.25, size=1.0, damp=3500):
    combs = [(int(0.0297 * SR * size), 0.78), (int(0.0371 * SR * size), 0.76),
             (int(0.0411 * SR * size), 0.74), (int(0.0437 * SR * size), 0.72)]
    wet = np.zeros(len(x))
    for d, g in combs:
        a = np.zeros(d + 1)
        a[0] = 1.0
        a[d] = -g
        wet += signal.lfilter([1.0], a, x)
    for d, g in [(int(0.005 * SR), 0.7), (int(0.0017 * SR), 0.7)]:
        b = np.zeros(d + 1)
        b[0] = -g
        b[d] = 1.0
        a = np.zeros(d + 1)
        a[0] = 1.0
        a[d] = -g
        wet = signal.lfilter(b, a, wet)
    wet = filt(wet, "lowpass", damp, 1)
    wet /= (np.max(np.abs(wet)) + 1e-9)
    return x * (1 - mix) + wet * mix * np.max(np.abs(x))


def pad_len(x, dur):
    n = int(dur * SR)
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def place(dst, src, at):
    i = int(at * SR)
    if i >= len(dst):
        return
    j = min(len(dst), i + len(src))
    dst[i:j] += src[:j - i]


def fade(x, fin=0.002, fout=0.01):
    x = x.copy()
    a = int(fin * SR)
    b = int(fout * SR)
    if a > 0:
        x[:a] *= np.linspace(0, 1, a)
    if b > 0:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def norm(x, peak=0.9):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def soft_clip(x, drive=1.5):
    return np.tanh(x * drive) / np.tanh(drive)


def write(name, x, loop=False, peak=0.9):
    os.makedirs(OUT, exist_ok=True)
    x = norm(x, peak) if not loop else x * (peak / (np.max(np.abs(x)) + 1e-9))
    if not loop:
        x = fade(x)
    data = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    n = len(x)
    chunks = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16)
    chunks += b"data" + struct.pack("<I", len(data)) + data
    if len(data) % 2:
        chunks += b"\x00"
    if loop:
        smpl = struct.pack("<9I", 0, 0, int(1e9 / SR), 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, n - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    riff = b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks
    with open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.write(riff)
    base = name.rsplit("_", 1)[0] if name[-1].isdigit() and "_" in name else name
    manifest[base] = manifest.get(base, 0) + 1


def make_loop(x, xfade):
    """x has length L + X; returns length L where the tail X is cross-faded into the head."""
    X = int(xfade * SR)
    L = len(x) - X
    out = x[:L].copy()
    r = np.linspace(0, 1, X)
    out[:X] = x[:X] * r + x[L:L + X] * (1 - r)
    return out


def fold_loop(x, L):
    """Musical loop: the tail after L is added onto the head (reverb/release continuity)."""
    out = x[:L].copy()
    tail = x[L:]
    out[:len(tail)] += tail[:L]
    return out


# ----------------------------------------------------------------- creature / impact sounds

def bite(v):
    d = 0.4
    tt = T(d)
    thump = np.sin(osc_phase(120 - 70 * np.minimum(tt / 0.12, 1))) * edecay(tt, 0.07)
    crack = filt(noise(len(tt)), "bp", (1400, 5200)) * edecay(tt, 0.022)
    clicks = filt(noise(len(tt)), "bp", (2500, 9000)) * (edecay(tt, 0.006, 0.0) + 0.8 * edecay(tt, 0.006, 0.055 + 0.01 * v))
    wet = filt(noise(len(tt)), "bp", (250, 1100)) * attack_decay(tt, 0.01, 0.11)
    return thump * 1.0 + crack * 0.7 + clicks * 0.6 + wet * 0.5


def chomp(v):
    d = 0.55
    tt = T(d)
    x = np.sin(osc_phase(95 - 45 * np.minimum(tt / 0.1, 1))) * edecay(tt, 0.08)
    for k in range(4):
        at = 0.02 + k * (0.07 + 0.015 * v) + rng.uniform(0, 0.02)
        g = filt(noise(len(tt)), "bp", (500 + 300 * k, 4200)) * edecay(tt, 0.028, at)
        x += g * rng.uniform(0.5, 0.9)
    x += filt(noise(len(tt)), "bp", (200, 900)) * attack_decay(tt, 0.02, 0.15) * 0.5
    return x


def crunch():
    d = 0.6
    tt = T(d)
    n = len(tt)
    imp = np.zeros(n)
    dens = np.exp(-tt / 0.18)
    imp[rng.uniform(0, 1, n) < dens * 0.02] = 1.0
    imp *= rng.uniform(0.3, 1.0, n)
    x = filt(imp, "bp", (900, 6000)) * 3
    x += sum(np.sin(2 * np.pi * f * tt) * edecay(tt, tau) * a for f, tau, a in [(170, 0.12, 0.5), (390, 0.07, 0.3)])
    return x


def gulp():
    d = 0.42
    tt = T(d)
    f = 280 * (90 / 280) ** (tt / d)
    x = np.sin(osc_phase(f)) * (0.6 + 0.4 * np.sin(2 * np.pi * 17 * tt)) * attack_decay(tt, 0.02, 0.12)
    pop = np.sin(osc_phase(500 + 1500 * np.minimum((tt - 0.3) / 0.04, 1).clip(0))) * edecay(tt, 0.025, 0.3)
    return filt(x, "lowpass", 900) + pop * 0.35


def droplets(tt, count, t0, t1, amp=0.4):
    x = np.zeros(len(tt))
    for _ in range(count):
        at = rng.uniform(t0, t1)
        f0 = rng.uniform(900, 3400)
        tau = rng.uniform(0.012, 0.03)
        local = np.clip(tt - at, 0, None)
        ph = 2 * np.pi * f0 * (local + 0.9 * local * local / 0.04)
        x += np.sin(ph) * edecay(tt, tau, at) * amp * rng.uniform(0.3, 1.0) * np.exp(-(at - t0) / (t1 - t0 + 1e-3))
    return x


def splash_small(v):
    d = 0.85
    tt = T(d)
    body = sweep(noise(len(tt)), "lowpass", 7000, 1200) * attack_decay(tt, 0.006, 0.13 + 0.03 * v)
    low = filt(noise(len(tt)), "lowpass", 400) * attack_decay(tt, 0.01, 0.1)
    return body + low * 0.6 + droplets(tt, 14, 0.06, 0.65, 0.35)


def splash_big():
    d = 1.9
    tt = T(d)
    boom = np.sin(osc_phase(60 - 25 * np.minimum(tt / 0.3, 1))) * attack_decay(tt, 0.01, 0.22)
    body = sweep(noise(len(tt)), "lowpass", 6500, 700) * attack_decay(tt, 0.01, 0.38)
    roar = filt(brown(len(tt)), "lowpass", 600) * attack_decay(tt, 0.04, 0.5)
    x = boom * 0.9 + body + roar * 0.7 + droplets(tt, 45, 0.15, 1.6, 0.3)
    return reverb(x, 0.18, 1.2)


def whoosh():
    d = 0.65
    tt = T(d)
    env = np.sin(np.pi * tt / d) ** 2
    return sweep(noise(len(tt)), "bp", 280, 2600, width=0.6) * env


def tail_slap():
    d = 0.35
    tt = T(d)
    slap = filt(noise(len(tt)), "highpass", 900) * edecay(tt, 0.025)
    thump = np.sin(2 * np.pi * 85 * tt) * edecay(tt, 0.05)
    wet = filt(noise(len(tt)), "bp", (400, 2200)) * attack_decay(tt, 0.01, 0.08)
    return slap + thump * 0.8 + wet * 0.6


def gunshot(v):
    d = 1.0
    tt = T(d)
    crack = filt(noise(len(tt)), "highpass", 1200) * edecay(tt, 0.007)
    body = filt(noise(len(tt)), "lowpass", 2800 + 600 * v) * edecay(tt, 0.045)
    boom = np.sin(osc_phase(85 - 40 * np.minimum(tt / 0.1, 1))) * edecay(tt, 0.08)
    x = crack * 1.0 + body * 0.8 + boom * 0.7
    echo = np.zeros(len(tt))
    place(echo, filt(x, "lowpass", 1500) * 0.3, 0.17 + 0.03 * v)
    place(echo, filt(x, "lowpass", 900) * 0.15, 0.38)
    return reverb(x + echo, 0.15, 1.4)


def bullet_water():
    d = 0.35
    tt = T(d)
    zip_ = filt(noise(len(tt)), "bp", (2200, 7000)) * edecay(tt, 0.01)
    plop = np.sin(osc_phase(600 + 900 * np.minimum(tt / 0.06, 1))) * edecay(tt, 0.045, 0.005)
    spl = filt(noise(len(tt)), "lowpass", 2500) * attack_decay(tt, 0.004, 0.06)
    return zip_ * 0.6 + plop * 0.5 + spl * 0.6


def bullet_hit():
    d = 0.45
    tt = T(d)
    thud = filt(noise(len(tt)), "lowpass", 900) * edecay(tt, 0.03)
    body = np.sin(2 * np.pi * 140 * tt) * edecay(tt, 0.06)
    whine = np.sin(osc_phase(3200 - 1500 * tt / d)) * attack_decay(tt, 0.02, 0.12, 0.02) * 0.15
    return thud + body * 0.7 + whine


def scream(f_base, vowel, length):
    tt = T(length)
    rise = np.minimum(tt / 0.12, 1)
    fall = np.clip((tt - length * 0.65) / (length * 0.35), 0, 1)
    f0 = f_base * (0.65 + 0.45 * rise - 0.3 * fall)
    f0 *= 1 + 0.035 * np.sin(2 * np.pi * 6.2 * tt) + 0.01 * filt(noise(len(tt)), "lowpass", 30) * 4
    src = bl_saw(osc_phase(f0), np.max(f0), 30)
    forms = {"a": [(850, 1.0), (1250, 0.75), (2750, 0.4)],
             "e": [(600, 1.0), (1900, 0.6), (2800, 0.35)],
             "o": [(550, 1.0), (950, 0.7), (2500, 0.25)]}[vowel]
    x = np.zeros(len(tt))
    for fc, g in forms:
        x += filt(src, "bp", (fc * 0.88, fc * 1.12), 2) * g
    x += filt(noise(len(tt)), "bp", (1500, 4500)) * 0.12
    env = np.minimum(tt / 0.04, 1) * np.clip((length - tt) / 0.25, 0, 1)
    return reverb(soft_clip(x * env * 3, 1.4), 0.12, 0.8)


def gull(v):
    d = 1.15
    tt = T(d)
    x = np.zeros(len(tt))
    at = 0.02
    for k in range(3):
        L = rng.uniform(0.17, 0.25)
        lt = T(L)
        f = (1950 - 120 * k - 150 * v) * (1 - 0.32 * (lt / L)) * (1 + 0.12 * np.exp(-lt / 0.02))
        ph = osc_phase(f)
        call = sum(np.sin(h * ph) * a for h, a in [(1, 1.0), (2, 0.55), (3, 0.3), (4, 0.15)])
        call *= 0.7 + 0.3 * np.sin(2 * np.pi * 75 * lt)
        call *= np.minimum(lt / 0.015, 1) * np.clip((L - lt) / 0.06, 0, 1)
        place(x, call * (1.0 - 0.18 * k), at)
        at += L + rng.uniform(0.07, 0.12)
    return reverb(filt(x, "bp", (900, 6000)), 0.15, 1.5)


def wood_crack(v):
    d = 0.9
    tt = T(d)
    n = len(tt)
    crack = filt(noise(n), "highpass", 1500) * edecay(tt, 0.012)
    imp = np.zeros(n)
    dens = np.exp(-tt / (0.2 + 0.05 * v))
    imp[rng.uniform(0, 1, n) < dens * 0.012] = 1.0
    splinter = filt(imp * rng.uniform(0.2, 1, n), "bp", (900, 5000)) * 2.5
    res = sum(np.sin(2 * np.pi * f * tt) * edecay(tt, tau) * a for f, tau, a in
              [(150 + 20 * v, 0.18, 0.6), (380, 0.1, 0.35), (720, 0.06, 0.25)])
    thud = filt(noise(n), "lowpass", 350) * edecay(tt, 0.06)
    return crack + splinter + res + thud * 0.7


def metal_hit():
    d = 1.4
    tt = T(d)
    x = filt(noise(len(tt)), "highpass", 2000) * edecay(tt, 0.008) * 0.6
    for f, tau, a in [(420, 0.7, 1.0), (426, 0.65, 0.5), (1093, 0.45, 0.6), (1876, 0.3, 0.45),
                      (2730, 0.2, 0.3), (3960, 0.12, 0.2)]:
        x += np.sin(2 * np.pi * f * tt + rng.uniform(0, 6)) * edecay(tt, tau) * a
    return x


def explosion():
    d = 2.2
    tt = T(d)
    n = len(tt)
    crack = filt(noise(n), "highpass", 800) * edecay(tt, 0.02)
    body = filt(brown(n), "lowpass", 900) * attack_decay(tt, 0.004, 0.55)
    sub = np.sin(osc_phase(55 - 20 * np.minimum(tt / 0.4, 1))) * attack_decay(tt, 0.005, 0.3)
    imp = np.zeros(n)
    imp[rng.uniform(0, 1, n) < np.exp(-tt / 0.6) * 0.003] = 1.0
    debris = filt(imp * rng.uniform(0.2, 1, n), "bp", (600, 4000)) * 2
    x = soft_clip(crack * 0.8 + body * 1.2 + sub + debris * 0.5, 1.6)
    return reverb(x, 0.22, 1.6, 2500)


def hurt():
    d = 0.5
    tt = T(d)
    thump = np.sin(osc_phase(75 - 30 * np.minimum(tt / 0.1, 1))) * edecay(tt, 0.09)
    growl = filt(noise(len(tt)), "bp", (90, 650)) * (0.6 + 0.4 * np.sin(2 * np.pi * 33 * tt)) * attack_decay(tt, 0.01, 0.16)
    return soft_clip(thump * 1.0 + growl * 1.4, 2.0)


def frenzy():
    d = 1.6
    tt = T(d)
    riser = sweep(noise(len(tt)), "bp", 400, 7000, width=0.5) * np.clip(tt / 0.6, 0, 1) ** 2 * (tt < 0.62)
    ht = T(d - 0.6)
    hit = np.zeros(len(ht))
    for f in [110, 164.81, 220, 277.18, 329.63]:
        for det in (-0.006, 0.006):
            hit += bl_saw(osc_phase(np.full(len(ht), f * (1 + det))), f, 25)
    hit = sweep(hit, "lowpass", 600, 5000) * attack_decay(ht, 0.01, 0.35)
    shimmer = sum(np.sin(2 * np.pi * f * ht) * edecay(ht, 0.25, k * 0.07) for k, f in enumerate([1318.5, 1661.2, 1975.5, 2637.0]))
    place(riser, hit * 0.5 + shimmer * 0.25, 0.6)
    return reverb(riser, 0.25, 1.3)


def combo():
    d = 0.4
    tt = T(d)
    x = np.zeros(len(tt))
    for k, f in enumerate([1318.5, 1975.5]):
        at = k * 0.07
        x += (np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(2 * np.pi * f * 2.76 * tt)) * edecay(tt, 0.12, at)
    return reverb(x, 0.2, 0.7)


def ui_click():
    d = 0.08
    tt = T(d)
    return np.sin(2 * np.pi * 1250 * tt) * edecay(tt, 0.012) + filt(noise(len(tt)), "highpass", 3000) * edecay(tt, 0.003) * 0.4


def bubble_burst(tt, count, t0, t1, amp=1.0):
    x = np.zeros(len(tt))
    for _ in range(count):
        at = rng.uniform(t0, t1)
        f0 = rng.uniform(350, 1500)
        tau = rng.uniform(0.015, 0.045)
        local = np.clip(tt - at, 0, None)
        ph = 2 * np.pi * f0 * (local + 1.5 * local * local / 0.05)
        x += np.sin(ph) * edecay(tt, tau, at) * rng.uniform(0.3, 1.0) * amp
    return x


def bubbles():
    tt = T(1.0)
    return bubble_burst(tt, 16, 0.0, 0.8) + filt(noise(len(tt)), "lowpass", 600) * attack_decay(tt, 0.05, 0.3) * 0.15


def heartbeat():
    tt = T(0.9)
    x = np.zeros(len(tt))
    for at, f, a in [(0.0, 55, 1.0), (0.27, 62, 0.75)]:
        x += np.sin(2 * np.pi * f * np.clip(tt - at, 0, None)) * attack_decay(tt, 0.008, 0.07, at) * a
        x += filt(noise(len(tt)), "lowpass", 180) * attack_decay(tt, 0.005, 0.05, at) * a * 0.6
    return x


# ----------------------------------------------------------------- loops

def engine():
    L = 1.0
    tt = T(L)
    f = 42.0  # integer cycles per loop → seamless
    x = np.zeros(len(tt))
    for h, a in [(1, 1.0), (2, 0.7), (3, 0.5), (4, 0.35), (6, 0.25), (8, 0.15), (11, 0.08)]:
        x += np.sin(2 * np.pi * f * h * tt + h * 0.7) * a
    firing = 0.55 + 0.45 * np.clip(np.sin(2 * np.pi * f * tt), 0, 1) ** 3
    x = x * firing * (1 + 0.08 * np.sin(2 * np.pi * 3 * tt))
    xn = np.concatenate([noise(len(tt)), noise(int(0.1 * SR))])
    hiss = make_loop(filt(xn, "bp", (900, 3500)), 0.1)
    hiss *= 0.5 + 0.5 * np.clip(np.sin(2 * np.pi * f * tt), 0, 1)
    return filt(soft_clip(x * 0.45 + hiss * 0.25, 1.3), "lowpass", 2600)


def siren():
    L = 2.4
    tt = T(L)
    f = 700 + 500 * (0.5 - 0.5 * np.cos(2 * np.pi * tt / L))  # mean 950 Hz * 2.4 s = 2280 whole cycles
    ph = osc_phase(f)
    x = np.sin(ph) + 0.33 * np.sin(3 * ph) + 0.18 * np.sin(5 * ph)
    return filt(x, "lowpass", 4000, 1)


def ambient_surf():
    L, X = 8.0, 0.6
    tt = T(L + X)
    n = len(tt)
    fizz = filt(pink(n), "bp", (500, 6000)) * 0.18
    x = fizz.copy()
    for at, dur in [(0.3, 3.8), (4.2, 4.0)]:
        lt = np.clip(tt - at, 0, None)
        env = np.where(lt < 0.9, (lt / 0.9) ** 2, np.exp(-(lt - 0.9) / (dur * 0.35))) * (tt >= at)
        crash = filt(pink(n), "lowpass", 1500) * env
        recede = filt(noise(n), "bp", (1800, 7000)) * np.clip((lt - 1.2) / 0.8, 0, 1) * np.exp(-np.clip(lt - 1.2, 0, None) / 1.4) * (tt >= at)
        x += crash * 0.9 + recede * 0.25
    x += filt(brown(n), "lowpass", 200) * 0.3
    return make_loop(x, X)


def ambient_underwater():
    L, X = 8.0, 0.8
    tt = T(L + X)
    n = len(tt)
    rumble = filt(brown(n), "lowpass", 260) * (0.75 + 0.25 * np.sin(2 * np.pi * 0.25 * tt))
    drone = (np.sin(2 * np.pi * 55 * tt) + 0.6 * np.sin(2 * np.pi * 55.4 * tt) + 0.3 * np.sin(2 * np.pi * 82.5 * tt)) * 0.08
    bub = bubble_burst(tt, 22, 0.2, L, 0.12)
    return make_loop(rumble + drone + bub, X)


# ----------------------------------------------------------------- music

NOTE = {n: i for i, n in enumerate(["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"])}


def hz(name):
    n, octave = name[:-1], int(name[-1])
    return 440.0 * 2 ** ((NOTE[n] + 12 * (octave + 1) - 69) / 12)


def pad_note(f, dur, rel=0.8):
    tt = T(dur + rel)
    x = np.zeros(len(tt))
    for det in (-0.007, 0.0, 0.0065):
        x += bl_saw(osc_phase(np.full(len(tt), f * (1 + det))), f, 10)
    env = np.minimum(tt / 0.35, 1) * np.clip((dur + rel - tt) / rel, 0, 1)
    return filt(x * env, "lowpass", 1100, 2) * 0.33


def marimba(f, dur=0.6):
    tt = T(dur)
    return (np.sin(2 * np.pi * f * tt) * edecay(tt, 0.28) + 0.3 * np.sin(2 * np.pi * f * 4 * tt) * edecay(tt, 0.04)
            + 0.08 * np.sin(2 * np.pi * f * 9.2 * tt) * edecay(tt, 0.01))


def pluck(f, dur=0.8, bright=2500):
    tt = T(dur)
    x = bl_saw(osc_phase(np.full(len(tt), f)), f, 20) * edecay(tt, 0.22)
    return sweep(x, "lowpass", bright, 300)


def bass(f, dur=0.6):
    tt = T(dur)
    return (np.sin(2 * np.pi * f * tt) + 0.35 * np.sin(4 * np.pi * f * tt)) * attack_decay(tt, 0.01, 0.35) * np.clip((dur - tt) / 0.05, 0, 1)


def kick():
    tt = T(0.35)
    return np.sin(osc_phase(130 * (45 / 130) ** np.minimum(tt / 0.12, 1))) * attack_decay(tt, 0.002, 0.13)


def hat(dur=0.05, hp=6000):
    tt = T(dur)
    return filt(noise(len(tt)), "highpass", hp) * edecay(tt, dur / 3.5)


def music_menu():
    bpm = 96
    beat = 60 / bpm
    bar = beat * 4
    bars = [["C4", "E4", "G4", "B4"], ["A3", "C4", "E4", "G4"], ["F3", "A3", "C4", "E4"], ["G3", "B3", "D4", "F4"],
            ["C4", "E4", "G4", "B4"], ["E3", "G3", "B3", "D4"], ["F3", "A3", "C4", "E4"], ["G3", "B3", "D4", "G4"]]
    roots = ["C2", "A1", "F2", "G2", "C2", "E2", "F2", "G2"]
    L = int(bar * len(bars) * SR)
    x = np.zeros(L + int(3 * SR))
    for b, chord in enumerate(bars):
        t0 = b * bar
        for nn in chord:
            place(x, pad_note(hz(nn), bar), t0)
        place(x, bass(hz(roots[b]), beat * 1.6) * 0.9, t0)
        place(x, bass(hz(roots[b]) * 1.5, beat * 0.9) * 0.5, t0 + beat * 2.5)
        arp = chord + [c[:-1] + str(int(c[-1]) + 1) for c in chord]
        pattern = [0, 2, 4, 3, 5, 4, 6, 7]
        for i in range(8):
            f = hz(arp[pattern[i] % len(arp)])
            place(x, marimba(f) * (0.55 if i % 2 == 0 else 0.4), t0 + i * beat / 2)
        for i in range(16):
            place(x, hat(0.04, 7000) * (0.18 if i % 4 == 2 else 0.08), t0 + i * beat / 4)
    x = reverb(x, 0.25, 1.5, 4000)
    return fold_loop(x, L)


def music_game():
    bpm = 100
    beat = 60 / bpm
    bar = beat * 4
    chords = [["D3", "F3", "A3"], ["D3", "F3", "A3"], ["A#2", "D3", "F3"], ["C3", "E3", "G3"],
              ["D3", "F3", "A3"], ["D3", "F3", "A3"], ["G2", "A#2", "D3"], ["A2", "C#3", "E3"]]
    roots = ["D2", "D2", "A#1", "C2", "D2", "D2", "G1", "A1"]
    L = int(bar * len(chords) * SR)
    x = np.zeros(L + int(3 * SR))
    for b, chord in enumerate(chords):
        t0 = b * bar
        for nn in chord:
            place(x, pad_note(hz(nn), bar, 1.0) * 0.8, t0)
        for i in range(8):  # driving eighth-note bass
            f = hz(roots[b]) * (2 if i in (3, 7) else 1)
            tt = T(beat / 2)
            bs = bl_saw(osc_phase(np.full(len(tt), f)), f, 12) * attack_decay(tt, 0.004, 0.12)
            place(x, filt(bs, "lowpass", 520) * 0.55, t0 + i * beat / 2)
        for i in (0, 2):
            place(x, kick() * 0.9, t0 + i * beat)
        if b % 4 == 3:
            place(x, kick() * 0.7, t0 + 3.5 * beat)
        for i in range(8):
            place(x, hat(0.05, 6500) * (0.12 if i % 2 else 0.06), t0 + i * beat / 2)
        mel = chord + [chord[0][:-1] + str(int(chord[0][-1]) + 1)]
        for i, k in enumerate([3, 1, 2, 0] if b % 2 == 0 else [2, 3, 1, 3]):
            place(x, pluck(hz(mel[k]) * 2, 0.7) * 0.22, t0 + i * beat + beat * 0.5)
    x = reverb(x, 0.22, 1.4, 3500)
    return fold_loop(soft_clip(x * 1.2, 1.2), L)


# ----------------------------------------------------------------- v1.1 sounds

def boss_alarm():
    """Ominous low horn swell with a dissonant upper voice (megalodon spotted)."""
    d = 2.6
    tt = T(d)
    env = np.clip(tt / 0.5, 0, 1) * np.clip((d - tt) / 0.9, 0, 1)
    x = np.zeros(len(tt))
    for f, a in [(55.0, 1.0), (58.3, 0.7), (110.0, 0.45), (164.8, 0.25), (233.1, 0.18)]:
        x += bl_saw(osc_phase(np.full(len(tt), f) * (1 + 0.004 * np.sin(2 * np.pi * 0.7 * tt))), f, 18) * a
    x = sweep(x, "lowpass", 300, 1400) * env
    x += filt(brown(len(tt)), "lowpass", 120) * env * 0.5
    return reverb(soft_clip(x, 1.4), 0.3, 1.8, 2000)


def boss_roar():
    """Huge underwater growl / rumble (megalodon charge)."""
    d = 1.8
    tt = T(d)
    env = attack_decay(tt, 0.08, 0.6)
    f0 = 42 + 10 * np.sin(2 * np.pi * 1.7 * tt)
    growl = bl_saw(osc_phase(f0), 60, 30) * (0.6 + 0.4 * np.sin(2 * np.pi * 23 * tt))
    noise_body = filt(noise(len(tt)), "bp", (80, 700)) * (0.6 + 0.4 * np.sin(2 * np.pi * 31 * tt))
    x = soft_clip((growl * 0.8 + noise_body) * env * 2.0, 2.2)
    return reverb(filt(x, "lowpass", 1200), 0.25, 1.6, 1500)


def sonar_ping():
    d = 2.2
    tt = T(d)
    x = np.sin(2 * np.pi * 1180 * tt) * attack_decay(tt, 0.005, 0.35)
    x += 0.3 * np.sin(2 * np.pi * 2360 * tt) * attack_decay(tt, 0.005, 0.12)
    echo = np.zeros(len(tt))
    place(echo, x * 0.35, 0.55)
    place(echo, x * 0.15, 1.1)
    return reverb(x + echo, 0.35, 2.0, 3000)


def sub_alarm():
    """Klaxon loop: two alternating square-ish tones (integer cycles per half)."""
    L = 1.2
    tt = T(L)
    half = len(tt) // 2
    f = np.where(np.arange(len(tt)) < half, 600.0, 450.0)  # 0.6 s * 600 = 360, * 450 = 270 cycles
    ph = osc_phase(f)
    x = np.sin(ph) + 0.4 * np.sin(3 * ph) + 0.2 * np.sin(5 * ph)
    gate = np.ones(len(tt))
    ramp = int(0.01 * SR)
    for i0 in (0, half):
        gate[i0:i0 + ramp] = np.linspace(0, 1, ramp)
        gate[i0 + half - ramp:i0 + half] = np.linspace(1, 0, ramp)
    return filt(x * gate, "lowpass", 3500, 1)


def ultrasonic():
    """Repeller pulse: sweeping high whine with a pressure thump."""
    d = 1.4
    tt = T(d)
    f = 2400 + 3800 * (tt / d)
    whine = np.sin(osc_phase(f)) * (0.6 + 0.4 * np.sin(2 * np.pi * 38 * tt)) * attack_decay(tt, 0.05, 0.6)
    thump = np.sin(osc_phase(90 - 40 * np.minimum(tt / 0.2, 1))) * attack_decay(tt, 0.004, 0.18)
    return reverb(whine * 0.6 + thump, 0.3, 1.5)


def camera_shutter():
    d = 0.25
    tt = T(d)
    c1 = filt(noise(len(tt)), "bp", (2000, 8000)) * edecay(tt, 0.006)
    c2 = filt(noise(len(tt)), "bp", (1500, 6000)) * edecay(tt, 0.008, 0.07)
    mech = np.sin(2 * np.pi * 900 * tt) * edecay(tt, 0.01, 0.07) * 0.3
    return c1 + c2 * 0.8 + mech


def net_tear():
    """Ropes snapping one after another + fabric rip."""
    d = 0.9
    tt = T(d)
    n = len(tt)
    x = filt(noise(n), "bp", (900, 5000)) * attack_decay(tt, 0.02, 0.25) * 0.6
    for k in range(5):
        at = 0.03 + k * rng.uniform(0.08, 0.14)
        f = rng.uniform(180, 320)
        x += np.sin(osc_phase(np.full(n, f) * (1 + 0.6 * edecay(tt, 0.02, at)))) * edecay(tt, 0.05, at) * 0.7
        x += filt(noise(n), "highpass", 2500) * edecay(tt, 0.004, at)
    return x


def motor_crank():
    """Outboard pull-start attempts: rope zip + coughing engine that dies."""
    d = 2.0
    tt = T(d)
    n = len(tt)
    x = np.zeros(n)
    for k, at in enumerate([0.0, 0.75]):
        zip_ = sweep(noise(int(0.35 * SR)), "bp", 600, 2400, width=0.4) * np.sin(np.pi * np.linspace(0, 1, int(0.35 * SR))) * 0.5
        place(x, zip_, at)
        for j in range(4 + 2 * k):
            ct = at + 0.32 + j * (0.07 + 0.02 * j)
            cough = filt(noise(int(0.08 * SR)), "lowpass", 900) * np.exp(-np.arange(int(0.08 * SR)) / (0.02 * SR))
            cough += np.sin(2 * np.pi * 55 * np.arange(int(0.08 * SR)) / SR) * np.exp(-np.arange(int(0.08 * SR)) / (0.03 * SR))
            place(x, cough * (1.0 - 0.12 * j), ct)
    return soft_clip(x, 1.3)


def metal_creak():
    """Hull stress groan (submarine damage)."""
    d = 1.6
    tt = T(d)
    f = 95 + 40 * np.sin(2 * np.pi * 0.6 * tt) + 8 * filt(noise(len(tt)), "lowpass", 8) * 20
    x = bl_saw(osc_phase(f), 160, 20) * (0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 9 * tt)))
    x = filt(x, "bp", (120, 1600)) * attack_decay(tt, 0.15, 0.6)
    ping = sum(np.sin(2 * np.pi * fr * tt) * edecay(tt, 0.4, 0.9) * a for fr, a in [(780, 0.3), (1630, 0.15)])
    return reverb(x + ping, 0.3, 1.5)


def cave_ambient():
    """Dark cave room tone with distant drips and a slow sub drone (loop)."""
    L, X = 10.0, 0.8
    tt = T(L + X)
    n = len(tt)
    room = filt(brown(n), "lowpass", 180) * (0.7 + 0.3 * np.sin(2 * np.pi * 0.1 * tt))
    drone = (np.sin(2 * np.pi * 41.2 * tt) + 0.5 * np.sin(2 * np.pi * 61.7 * tt + 1.0)) * 0.07
    drips = np.zeros(n)
    for _ in range(9):
        at = rng.uniform(0.3, L)
        f0 = rng.uniform(900, 2200)
        local = np.clip(tt - at, 0, None)
        drips += np.sin(2 * np.pi * f0 * (local + 2.0 * local * local / 0.05)) * edecay(tt, 0.03, at) * rng.uniform(0.2, 0.5)
    wet = reverb(drips, 0.6, 2.5, 2500)
    return make_loop(room + drone + wet, X)


# ----------------------------------------------------------------- main

def main():
    for i in range(2):
        write(f"bite_{i + 1}", bite(i))
        write(f"chomp_{i + 1}", chomp(i))
        write(f"splash_small_{i + 1}", splash_small(i))
        write(f"gunshot_{i + 1}", gunshot(i))
        write(f"gull_{i + 1}", gull(i))
        write(f"wood_crack_{i + 1}", wood_crack(i))
    write("scream_1", scream(620, "a", 1.1))
    write("scream_2", scream(480, "e", 0.95))
    write("scream_3", scream(300, "o", 1.0))
    write("crunch", crunch())
    write("gulp", gulp())
    write("splash_big", splash_big())
    write("whoosh", whoosh())
    write("tail_slap", tail_slap())
    write("bullet_water", bullet_water())
    write("bullet_hit", bullet_hit())
    write("metal_hit", metal_hit())
    write("explosion", explosion())
    write("hurt", hurt())
    write("frenzy", frenzy())
    write("combo", combo())
    write("ui_click", ui_click())
    write("bubbles", bubbles())
    write("heartbeat", heartbeat())
    write("engine", engine(), loop=True, peak=0.7)
    write("siren", siren(), loop=True, peak=0.6)
    write("ambient_surf", ambient_surf(), loop=True, peak=0.7)
    write("ambient_underwater", ambient_underwater(), loop=True, peak=0.7)
    write("music_menu", music_menu(), loop=True, peak=0.55)
    write("music_game", music_game(), loop=True, peak=0.55)
    # v1.1
    write("boss_alarm", boss_alarm())
    write("boss_roar", boss_roar())
    write("sonar_ping", sonar_ping())
    write("sub_alarm", sub_alarm(), loop=True, peak=0.55)
    write("ultrasonic", ultrasonic())
    write("camera_shutter", camera_shutter())
    write("net_tear", net_tear())
    write("motor_crank", motor_crank())
    write("metal_creak", metal_creak())
    write("cave_ambient", cave_ambient(), loop=True, peak=0.6)
    print("MANIFEST", dict(sorted(manifest.items())))


if __name__ == "__main__":
    main()
