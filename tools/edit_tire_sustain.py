"""Edit the existing CC0 tire squeal into a continuous sustained loop.

No new audio is synthesized. All samples derive from the checked-in audible-edge
recording. The original file is retained unchanged.
"""
import hashlib
import math
from pathlib import Path
import struct
import wave

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/audio/tire_screech_recorded_cc0.wav"
OUTPUT = ROOT / "assets/audio/tire_screech_sustain_cc0.wav"
EXPECTED = "15bbea363b7c5508c9a3c3237cde37d871df037caff0848a6b6ad2b4039c6bfc"


def rms_range(samples, rate):
    window = round(rate * .025)
    circular = samples + samples[:window]
    rms = [math.sqrt(sum(v * v for v in circular[i:i+window]) / window)
           for i in range(0, len(samples), window)]
    return min(rms), max(rms), 20 * math.log10(max(rms) / min(rms))


def edit():
    assert hashlib.sha256(SOURCE.read_bytes()).hexdigest() == EXPECTED, "Unexpected source recording"
    with wave.open(str(SOURCE)) as reader:
        assert reader.getnchannels() == 1 and reader.getsampwidth() == 2
        rate = reader.getframerate()
        frames = reader.getnframes()
        samples = list(struct.unpack(f"<{frames}h", reader.readframes(frames)))
    # Trim only the onset and dying tail. Gentle +/-4dB leveling retains
    # actual tire texture while removing the once-per-cycle volume pulsing.
    sustain = samples[round(.085 * rate):round(.60 * rate)]
    energy = [0.0]
    for value in sustain:
        energy.append(energy[-1] + value * value)
    radius = round(.025 * rate)
    leveled = []
    for i, value in enumerate(sustain):
        lo, hi = max(0, i-radius), min(len(sustain), i+radius+1)
        rms = math.sqrt((energy[hi]-energy[lo])/(hi-lo))
        gain = min(10**.4, max(10**(-.4), 6000/max(1, rms)))
        leveled.append(value * gain)
    # Circular equal-power overlap of actual source tail and head. Both
    # ends of the overlap are adjacent to unedited contiguous source samples.
    fade = round(.09 * rate)
    overlap = [leveled[-fade+i]*math.cos(i/(fade-1)*math.pi*.5)
               + leveled[i]*math.sin(i/(fade-1)*math.pi*.5)
               for i in range(fade)]
    loop = overlap + leveled[fade:-fade]
    attenuation = min(1., 28000/max(abs(x) for x in loop))
    pcm = [round(x*attenuation) for x in loop]
    # Rotate cyclic phase to a naturally matched adjacent sample boundary,
    # avoiding a click even with a raw PCM loop at arbitrary playback pitch.
    candidates = range(fade+2, len(pcm)-2)
    phase = min(candidates, key=lambda i: abs(pcm[i]-pcm[i-1])
                + abs((pcm[i+1]-pcm[i])-(pcm[i-1]-pcm[i-2])))
    pcm = pcm[phase:] + pcm[:phase]
    with wave.open(str(OUTPUT), "wb") as writer:
        writer.setnchannels(1)
        writer.setsampwidth(2)
        writer.setframerate(rate)
        writer.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))
    old, new = rms_range(samples, rate), rms_range(pcm, rate)
    assert new[2] < 4.0 and new[0] > 4000 and abs(pcm[-1]-pcm[0]) < 100
    print(f"TIRE SUSTAIN EDIT PASS: {len(pcm)/rate:.3f}s, source RMS range {old[2]:.2f}dB -> {new[2]:.2f}dB, seam step {abs(pcm[-1]-pcm[0])}, peak {max(abs(x) for x in pcm)}")


if __name__ == "__main__":
    edit()
