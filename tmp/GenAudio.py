# -*- coding: utf-8 -*-
"""echo-streets 8-bit SFX / ambient generator.

Stdlib only (wave / math / struct). 22050 Hz, 16-bit, mono.
Style: short, hard-edged, square-wave + noise + exponential decay.
Peak normalized to ~0.5. Output: assets/audio/*.wav
"""
import math
import os
import struct
import wave

SR = 22050
PEAK = 0.5
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "audio"))

# xorshift32 deterministic noise (no random import, reproducible builds)
_seed = 0x9E3779B9


def _rnd():
    global _seed
    x = _seed
    x ^= (x << 13) & 0xFFFFFFFF
    x &= 0xFFFFFFFF
    x ^= x >> 17
    x ^= (x << 5) & 0xFFFFFFFF
    x &= 0xFFFFFFFF
    _seed = x
    return x / 0x80000000 - 1.0


def _osc(dur, f0, f1=None, duty=0.5):
    """Phase-continuous square sweep f0->f1 over dur seconds."""
    n = max(1, int(round(dur * SR)))
    f1 = f0 if f1 is None else f1
    ph = 0.0
    out = []
    for i in range(n):
        f = f0 + (f1 - f0) * (i / max(1, n - 1))
        ph += f / SR
        out.append(1.0 if (ph % 1.0) < duty else -1.0)
    return out


def _noise(dur):
    return [_rnd() for _ in range(max(1, int(round(dur * SR))))]


def _lp(samples, alpha):
    y = 0.0
    out = []
    for s in samples:
        y += alpha * (s - y)
        out.append(y)
    return out


def _decay(samples, k):
    return [s * math.exp(-i / SR * k) for i, s in enumerate(samples)]


def _attack(samples, sec):
    a = max(1, int(sec * SR))
    return [s * (i / a) if i < a else s for i, s in enumerate(samples)]


def _place(dst, frag, at):
    start = int(round(at * SR))
    for j, s in enumerate(frag):
        i = start + j
        if 0 <= i < len(dst):
            dst[i] += s


def _mix(dur, layers):
    out = [0.0] * int(round(dur * SR))
    for frag, at in layers:
        _place(out, frag, at)
    return out


def write_wav(name, samples, peak=PEAK):
    m = max(1e-9, max(abs(s) for s in samples))
    g = peak / m
    ints = [max(-32767, min(32767, int(round(s * g * 32767)))) for s in samples]
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(struct.pack("<%dh" % len(ints), *ints))
    print("%-16s %6.2fs  peak=%.2f" % (name, len(ints) / SR, peak))


# ── SFX ──────────────────────────────────────────────────────────
def shoot_pistol():
    return _mix(0.16, [
        (_decay(_noise(0.05), 90), 0.0),                    # crack
        (_decay(_osc(0.14, 700, 180), 35), 0.005),          # body thump
    ])


def shoot_shotgun():
    return _mix(0.32, [
        (_decay(_osc(0.28, 300, 70), 14), 0.0),             # low blast
        (_decay(_lp(_noise(0.12), 0.4), 25), 0.0),          # roar
        (_decay(_noise(0.03), 150), 0.0),                   # snap
    ])


def reload_start():
    return _mix(0.15, [
        (_decay(_noise(0.012), 400), 0.0),                  # mag release
        (_decay(_osc(0.05, 1100), 120), 0.004),
        (_decay(_lp(_noise(0.08), 0.25), 18), 0.06),        # slide rack
    ])


def reload_end():
    return _mix(0.12, [
        (_decay(_osc(0.09, 480, 420), 55), 0.0),
        (_decay(_noise(0.02), 200), 0.01),
        (_decay(_osc(0.03, 900), 150), 0.05),               # seat click
    ])


def dry_fire():
    return _mix(0.07, [
        (_decay(_noise(0.008), 500), 0.0),
        (_decay(_osc(0.05, 800, 500), 130), 0.003),
    ])


def zombie_hit():
    return _mix(0.12, [
        (_decay(_osc(0.11, 190, 85, duty=0.4), 26), 0.0),   # fleshy thump
        (_decay(_lp(_noise(0.04), 0.3), 45), 0.0),
    ])


def zombie_die():
    return _mix(0.40, [
        (_decay(_osc(0.38, 240, 50, duty=0.35), 7), 0.0),   # growl down
        (_decay(_lp(_noise(0.25), 0.2), 9), 0.02),
    ])


def player_hurt():
    return _mix(0.22, [
        (_decay(_osc(0.20, 120, 65, duty=0.45), 15), 0.0),
        (_decay(_noise(0.10), 32), 0.0),
        (_decay(_noise(0.02), 300), 0.0),                   # sharp intake
    ])


def explosion():
    return _mix(0.90, [
        (_decay(_lp(_noise(0.70), 0.10), 6.5), 0.0),
        (_decay(_osc(0.85, 70, 28), 4), 0.0),               # sub thump
        (_decay(_noise(0.05), 60), 0.0),                    # blast front
    ])


def pickup():
    return _mix(0.16, [
        (_decay(_osc(0.07, 660), 14), 0.0),
        (_decay(_osc(0.09, 990), 12), 0.07),
    ])


def perk_pickup():
    return _mix(0.30, [
        (_decay(_osc(0.08, 523), 11), 0.00),
        (_decay(_osc(0.08, 659), 11), 0.07),
        (_decay(_osc(0.08, 784), 11), 0.14),
        (_decay(_osc(0.09, 1046), 10), 0.21),
    ])


def ui_move():
    return _mix(0.07, [(_decay(_osc(0.05, 880), 30), 0.0)])


def ui_select():
    return _mix(0.10, [(_decay(_osc(0.09, 660, 1320), 16), 0.0)])


def boss_roar():
    return _mix(1.10, [
        (_attack(_decay(_osc(1.05, 95, 42, duty=0.35), 2.6), 0.06), 0.0),
        (_attack(_decay(_lp(_noise(0.90), 0.15), 3.0), 0.10), 0.0),
        (_attack(_decay(_osc(0.90, 190, 84, duty=0.3), 3.5), 0.05), 0.05),
    ])


def ambient_loop():
    """8 s seamless low-frequency storm.

    Every component is exactly 8 s-periodic:
    - sine partials at multiples of 0.125 Hz (27.5 * 8 = 220 cycles)
    - amplitude LFOs at 0.125 / 0.25 / 0.375 Hz (1/2/3 cycles over 8 s)
    - noise rumble: periodic noise tiled 3x then one-pole low-passed;
      the transient dies long before the middle copy, so the kept
      middle segment is the circular steady state and wraps seamlessly.
    """
    n = 8 * SR
    out = [0.0] * n
    partials = [
        (27.5, 0.30, 0.125, 0.45, 0.00),
        (33.0, 0.22, 0.25, 0.35, 0.13),
        (44.0, 0.18, 0.375, 0.30, 0.31),
        (55.0, 0.14, 0.125, 0.40, 0.52),
        (66.0, 0.10, 0.25, 0.35, 0.77),
        (82.5, 0.06, 0.375, 0.30, 0.41),
    ]
    for f, amp, lf, la, ph in partials:
        for i in range(n):
            t = i / SR
            lfo = (1.0 - la) + la * 0.5 * (1.0 + math.sin(2 * math.pi * lf * t + ph))
            out[i] += amp * lfo * math.sin(2 * math.pi * f * t + ph)
    base = [_rnd() for _ in range(n)]
    rumble = _lp(base + base + base, 0.06)
    for i in range(n):
        t = i / SR
        gust = 0.5 + 0.5 * math.sin(2 * math.pi * 0.125 * t)
        out[i] += 0.9 * rumble[n + i] * (0.35 + 0.65 * gust)
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    names = [
        ("shoot_pistol", shoot_pistol), ("shoot_shotgun", shoot_shotgun),
        ("reload_start", reload_start), ("reload_end", reload_end),
        ("dry_fire", dry_fire), ("zombie_hit", zombie_hit),
        ("zombie_die", zombie_die), ("player_hurt", player_hurt),
        ("explosion", explosion), ("pickup", pickup),
        ("perk_pickup", perk_pickup), ("ui_move", ui_move),
        ("ui_select", ui_select), ("boss_roar", boss_roar),
    ]
    for name, fn in names:
        write_wav(name, fn())
    write_wav("ambient_loop", ambient_loop(), peak=0.45)
    print("done -> %s" % OUT)


if __name__ == "__main__":
    main()
