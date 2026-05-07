# Unit SFX

This directory holds per-unit and shared sound effects, addressed by
`UnitData.sfx_attack_path` / `sfx_death_path` / `sfx_hit_path` /
`sfx_footstep_path`. See
`docs/03-units-races/units-sequence-atlas-spec.md §6` for the full naming
spec.

## Directory layout

```
audio/sfx/units/
├── _shared/                      ← fallbacks if per-unit file is missing
│   ├── melee_swing.ogg          melee_hit.ogg
│   ├── arrow_release.ogg        arrow_hit.ogg
│   ├── magic_cast.ogg           magic_hit.ogg
│   ├── death_humanoid.ogg       death_metal.ogg
│   └── footstep_light.ogg       footstep_heavy.ogg
└── human/
    ├── h1_squire_attack.ogg
    ├── h1_squire_hit.ogg
    ├── h1_squire_death.ogg
    ├── h1_squire_footstep.ogg
    ├── h2_longbow_attack.ogg
    ...
```

## Status

v0.0.8 ships **only the directory structure + README + `UnitData` fields**.
Actual `.ogg` content is NOT in this commit — `animal-mediakit` does not
expose audio generation today (gateway shows only image/video/lipsync as of
v0.0.8). When a sound generator with reasonable quality lands, run

```
tools/audio/gen_unit_sfx.py --unit h1_squire
```

(stub script — see file for current state).

Until then, runtime calls into `AudioManager.play_unit_sfx()` will
**no-op** for paths that don't resolve, which is safer than picking random
fallback noise.

## Filename convention

`{unit_id}_{kind}.ogg` where kind ∈ {attack, hit, death, footstep}.
All lowercase, snake-case, max 1.0s of audio (footstep ≤ 0.2s).
44.1 kHz mono is fine; stereo is wasteful for footstep-density events.
