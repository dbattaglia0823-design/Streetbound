# Original Streetbound forced-induction audio

These four original effects were procedurally authored for this project on
2026-12-30. They contain no third-party recordings, songs, or borrowed audio.
The deterministic editable source is
[`tools/generate_induction_audio.py`](../../../../tools/generate_induction_audio.py);
it uses only Python's standard library.

| Asset | Runtime use | Duration |
| --- | --- | --- |
| turbo_spool.wav | Continuous pressure-driven shaft whistle, restrained airflow | 2.00 s |
| supercharger_whine.wav | Continuous engine-driven mechanical rotor/belt harmonics | 2.00 s |
| blowoff.wav | One valve vent, falling airy burst | 0.48 s |
| flutter.wav | One compressor-surge event, five decaying pulses | 0.56 s |

Each clip is mono 44.1 kHz signed 16-bit PCM with a bounded peak. Loops use
periodic phase and filtered noise; the mixer loops duplicated resources
without mutating source metadata. Transients are non-looping, zero-ended and
rate-limited by simulated boost release. Existing exact-car and family
sources and explicit designer overrides retain priority above these
original shared effects. These are fictional generic acoustic treatments,
not claimed recordings of real makes/models.

January 1, 2027: the turbo source was independently re-authored at matched
0.180 RMS with a higher dominant 1,517 Hz whistle and reduced broadband
air noise. Runtime induction voices use exactly 0.95 linear gain; the
supercharger, blow-off and flutter source files remain byte-identical.
Regenerate only the revised turbo with `--write --slot turbo_spool`.
