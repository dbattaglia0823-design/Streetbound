# Imported recorded audio: source and rights

## Asphalt tire squeal

- Original retained in-game source: `tire_screech_recorded_cc0.wav`
- Continuous playback derivative: `tire_screech_sustain_cc0.wav`
- Original recording: **Chrysler LHS tire squeal 02 (04-25-2009).wav**
- Author: **audible-edge**
- Freesound URL: https://freesound.org/people/audible-edge/sounds/71737/
- License: **CC0 1.0 Universal**, verified on the Freesound sound page
- Recorded vehicle: 1996 Chrysler LHS, 3.5L V6
- Recorded with Rode NTG2 and Zoom H4
- Imported edited file source: https://github.com/egore/openstreetmap-racer/blob/main/sounds/tire_screech.wav
- Processing as documented by the mirror: the first tire squeal was cropped
  to ~0.73 s, mixed down to mono and volume-adjusted; small fade edges avoid
  loop clicks. See upstream `sounds/SOURCES.md`.
- Original source's license remains CC0. Credit is optional but recommended.

The sustained playback derivative uses only existing samples between 85 and
600 ms, bounded ±4 dB short-window leveling, a circular 90 ms equal-power
crossfade and rotation to a naturally matching sample boundary. The original
recording is unchanged; the derivative is 425 ms mono 44.1 kHz PCM, with no
added sounds. Runtime keeps one loop advancing continuously and modulates
its gain from tire slip, surface and speed. No fresh waveform is synthesized.

This clip replaces the previous synthetic default for **asphalt wheel slip
only**. The sound is controlled by tire slip and wheelspin, not by the
equipped engine model. Dirt/gravel tire playback remains unchanged.

## Generic engine recordings

See `engines/generic_cc0/README.md`. Six CC0 pitch variants of **one**
public-domain-derived car-engine recording are blended in a quiet recorded
texture layer only when a combustion car lacks a dedicated recording.

## Recorded rainfall (public domain)

- Runtime file: `rain_field_recorded_pd.wav`
- Recording: **Rain** by **ezwa**, PDSounds record 682 (November 13, 2008).
- Source and license: https://commons.wikimedia.org/wiki/File:Rain_(1).ogg (public-domain dedication by the author).
- Source SHA-1: `893284b4d41ea06c68133e46f12af29b506ea640`.
- Processing: mono 32 kHz PCM, original 7–35 second region, smooth 220 Hz high-pass, one-second constant-power loop overlap and fixed -23 dBFS RMS normalization. No added effects or music.
- Playback is a cached 27-second loop with independent weather gain, no runtime resynthesis.
