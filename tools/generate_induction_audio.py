#!/usr/bin/env python3
"""Original, deterministic automotive compressor effects; no input recordings.

Run from any directory. Use --check to verify the packaged WAVs without editing
them; --write regenerates the four PCM sources. The loops represent a steady
compressor operating point, not an already-pitched acceleration sweep.
"""
from __future__ import annotations

import argparse
import array
import math
import random
import sys
import wave
from pathlib import Path

RATE = 44100
TAU = math.tau
OUTPUT = Path(__file__).resolve().parents[1] / "assets/audio/engines/induction_shared"
SPECS = {
    "turbo_spool": (2.0, True),
    "supercharger_whine": (2.0, True),
    "blowoff": (0.48, False),
    "flutter": (0.56, False),
}


def rms(samples):
    return math.sqrt(sum(s * s for s in samples) / len(samples))


def biquad(samples, cutoff, highpass=False, q=0.707, periodic=False):
    """Two-pole filter, optionally warmed through repeated identical periods."""
    omega = TAU * cutoff / RATE
    cos = math.cos(omega)
    alpha = math.sin(omega) / (2.0 * q)
    a0 = 1.0 + alpha
    if highpass:
        b0, b1, b2 = (1.0 + cos) / 2, -(1.0 + cos), (1.0 + cos) / 2
    else:
        b0, b1, b2 = (1.0 - cos) / 2, 1.0 - cos, (1.0 - cos) / 2
    b0, b1, b2 = b0 / a0, b1 / a0, b2 / a0
    a1, a2 = -2.0 * cos / a0, (1.0 - alpha) / a0
    z1 = z2 = 0.0
    output = []
    for _ in range(3 if periodic else 1):
        output = []
        for x in samples:
            y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            output.append(y)
    return output


def unit_band(n, rng_seed, lo, hi, periodic=False):
    rng = random.Random(rng_seed)
    noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    band = biquad(noise, lo, highpass=True, periodic=periodic)
    band = biquad(band, hi, periodic=periodic)
    gain = 1.0 / max(1e-7, rms(band))
    return [v * gain for v in band]


def ease(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3.0 - 2.0 * x)


def source(slot):
    seconds, loop = SPECS[slot]
    n = round(seconds * RATE)
    if slot == "turbo_spool":
        # Compressor shaft whistle with subtle blade-pass texture. The
        # fundamental is dominant; restrained filtered airflow and weak
        # de-correlated partials keep it mechanical rather than a vacuum roar.
        # All carriers/modulators are integer-period across a two-second loop.
        hiss = unit_band(n, 337, 1500, 7400, True)
        turbine = unit_band(n, 101, 1750, 4200, True)
        raw = []
        for i in range(n):
            t = i / RATE
            p = TAU * 1517 * t + 0.11 * math.sin(TAU * 2.5 * t) + 0.035 * math.sin(TAU * 17.5 * t)
            breath = 1.0 + 0.037 * math.sin(TAU * 5.5 * t + .8)
            v = (0.245 * math.sin(p) + 0.029 * math.sin(2*p + .5)
                 + 0.013 * math.sin(TAU * 1531 * t + .9)
                 + 0.009 * math.sin(TAU * 4551 * t + .3))
            raw.append(v * breath + 0.036 * hiss[i] + 0.014 * turbine[i])
        # Match the preceding sample's RMS. The runtime mix applies the
        # requested 5 percent linear attenuation to all induction voices.
        return master(raw, loop, .18)
    if slot == "supercharger_whine":
        # Positive displacement rotors and belt mesh. Distinct from the
        # smooth higher turbine tone; gear/order harmonics stay RPM-coherent.
        mechanical = unit_band(n, 4501, 450, 4400, True)
        air = unit_band(n, 9103, 250, 1300, True)
        raw = []
        for i in range(n):
            t = i / RATE
            p = TAU * 378 * t + .11 * math.sin(TAU * 18 * t)
            v = (0.085 * math.sin(p) + .16 * math.sin(2*p+.3)
                 + .085 * math.sin(3*p+1.1) + .048 * math.sin(4*p+.8)
                 + .022 * math.sin(5*p-.4) + .017 * math.sin(6*p+.9))
            belt = .035 * math.sin(TAU * 1121 * t + .14 * math.sin(TAU*29.5*t))
            body = 1 + .11 * math.sin(TAU * 18 * t + .2)
            raw.append(body * v + belt + .032 * mechanical[i] + .023 * air[i])
        return master(raw, loop, .19)
    if slot == "blowoff":
        # Fast valve crack, pressurized rush, then a descending breathy tail.
        jet = unit_band(n, 773, 900, 7900)
        body = unit_band(n, 143, 230, 2700)
        raw = []
        phase = 0.0
        for i in range(n):
            t = i / RATE
            attack = ease(t / .009)
            envelope = attack * math.exp(-t / .118)
            tail = ease((seconds - t) / .045)
            phase += TAU * (540 + 930 * math.exp(-t / .096)) / RATE
            whistle = .12 * math.sin(phase) * math.exp(-t / .095)
            crack = .10 * body[i] * math.exp(-t / .019)
            raw.append((.46 * jet[i] + .26 * body[i] + whistle + crack) * envelope * tail)
        return master(raw, loop, .14)
    if slot == "flutter":
        # Compression surge is a decelerating sequence of pressure pulses,
        # not repeated copies of the blow-off or a machine-gun sample.
        jet = unit_band(n, 8859, 750, 5800)
        body = unit_band(n, 5561, 260, 2100)
        transients = [(0.001, 1.00, .066, 1760), (.078, .76, .073, 1500),
                      (.173, .50, .079, 1210), (.284, .30, .085, 975),
                      (.408, .15, .077, 780)]
        raw = []
        for i in range(n):
            t = i / RATE
            value = 0.0
            for start, gain, decay, freq in transients:
                u = t - start
                if u < 0:
                    continue
                env = gain * ease(u / .007) * math.exp(-u / decay) * ease((.102 - u) / .018)
                # Slightly falling carrier, turbulent jet, softer low air body.
                p = TAU * (freq * u - freq * 1.2 * u * u)
                value += env * (.35 * jet[i] + .20 * body[i] + .20 * math.sin(p))
            raw.append(value * ease((seconds-t)/.040))
        return master(raw, loop, .15)
    raise ValueError(slot)


def master(raw, loop, target_rms):
    if loop:
        average = sum(raw) / len(raw)
        raw = [v - average for v in raw]
    # Gentle finite peak shaping, not clipping or runtime processing.
    gain = target_rms / max(1e-7, rms(raw))
    shaped = [math.tanh(v * gain * 1.12) for v in raw]
    peak = max(abs(v) for v in shaped)
    gain = min(.88 / peak, target_rms / max(1e-7, rms(shaped)))
    samples = [round(32767 * max(-.95, min(.95, v * gain))) for v in shaped]
    if not loop:
        samples[0] = samples[-1] = 0
    return samples


def write_wave(path, samples):
    data = array.array("h", samples)
    if sys.byteorder != "little":
        data.byteswap()
    with wave.open(str(path), "wb") as wav:
        wav.setparams((1, 2, RATE, len(samples), "NONE", "not compressed"))
        wav.writeframes(data.tobytes())


def read_wave(path):
    with wave.open(str(path), "rb") as wav:
        assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate(),
                wav.getcomptype()) == (1, 2, RATE, "NONE"), path
        data = array.array("h")
        data.frombytes(wav.readframes(wav.getnframes()))
    if sys.byteorder != "little":
        data.byteswap()
    return list(data)


def validate(slot, samples, original):
    seconds, loop = SPECS[slot]
    n = round(seconds * RATE)
    assert len(samples) == n, (slot, "duration")
    # Portable across libm implementations; mono PCM rounds to nearest int.
    assert max(abs(x-y) for x, y in zip(samples, original)) <= 1, (slot, "regeneration")
    scaled = [s / 32768.0 for s in samples]
    peak = max(map(abs, scaled))
    energy = rms(scaled)
    assert .07 < energy < .27 and peak < .90, (slot, "gain", energy, peak)
    assert abs(sum(scaled)/n) < .02, (slot, "dc")
    seam = abs(scaled[-1] - scaled[0])
    max_step = max(abs(x-y) for x, y in zip(scaled, scaled[1:]))
    if loop:
        # A cyclic waveform: wrap must be quieter than its own ordinary
        # per-sample derivative, and free of a large discontinuity.
        assert seam <= max_step and seam < .20, (slot, "loop seam", seam, max_step)
        assert abs(rms(scaled[:RATE//10]) - rms(scaled[-RATE//10:])) < .06, (slot, "loop gain seam")
    else:
        assert samples[0] == samples[-1] == 0, (slot, "endpoints")
        assert rms(scaled[-RATE//100:]) < .003, (slot, "tail")
    print(f"{slot:23s} {seconds:.2f}s | RMS {energy:.3f} | peak {peak:.3f} | wrap {seam:.5f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--slot", choices=SPECS, help="regenerate or validate only the selected source")
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--write", action="store_true")
    modes.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.write:
        OUTPUT.mkdir(parents=True, exist_ok=True)
    sources = {}
    for slot in ([args.slot] if args.slot else SPECS):
        samples = source(slot)
        path = OUTPUT / f"{slot}.wav"
        if args.write:
            write_wave(path, samples)
        extracted = read_wave(path)
        validate(slot, extracted, samples)
        sources[slot] = extracted
    if not args.slot:
        assert sources["turbo_spool"] != sources["supercharger_whine"]
        assert sources["blowoff"] != sources["flutter"]
    print("Original induction audio: PASS")


if __name__ == "__main__":
    main()
