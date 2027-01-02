# Original environment audio — Streetbound

Seven original nonmusical procedural ambience loops made for Streetbound
on 2027-01-01. No field recordings, copyrighted music, or third-party source
audio are used. Deterministic editable generator:
`tools/generate_environment_audio.py --write` (validate with `--check`).

| File | Intended physical sound |
| --- | --- |
| city.wav | Distant rolling traffic and irregular brief pass-by wash |
| residential.wav | Quiet suburban hush, scattered short bird-like chirps |
| wind.wav | Dry foliage rustle and light woodland air |
| industrial.wav | Mechanical ventilation, restrained fan and clinks |
| surf.wav | Tiny shore laps, only close to actual authored water |
| tunnel.wav | Steady damped air duct/ventilation background |
| room.wav | Enclosed parking/meet-room HVAC and faint machinery |

Each is mono 24 kHz signed 16-bit PCM, 16 seconds, bounded peak, warmed
band filters and joined loop endpoints; no periodic low-frequency surf
crashes. The game uses exact 0.8 linear environment gain, with existing
recorded rain routed separately and occluded under covered pavement.
