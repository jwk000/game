# Clash of Races

> 2D top-down RTS war simulation for Android. Iron Pact (humans) + future Orcs and Undead.
>
> **Status**: M0 - Project Skeleton (W1-W2)
> **Engine**: Godot 4.6.2 stable
> **Platform**: Android-first (iOS in v1.1)
> **Mode**: Single-player PvE, local save, asynchronous multi-army campaigns

---

## Quick Start

### Run in Godot Editor

```bash
# Open project in Godot 4.6+
godot --path .
```

Or double-click `project.godot` to open in the Godot Editor.

### Headless Smoke Test

```bash
godot --headless --import        # First-time asset import
godot --headless --quit-after 60 # Boot scene tree, verify autoloads load
```

Expected console output on success:
```
[EventBus] Initialized. 51 signals registered.
[GameState] Initialized. Session: ses_...
[AudioManager] Initialized: 2 BGM players + 16 SFX players
[MainMenu] Ready. EventBus alive: true
```

---

## Project Structure

```
.
├── project.godot              # Godot project config + autoload registrations
├── icon.svg                   # App icon (placeholder - Tier 1 occupier)
├── default_bus_layout.tres    # Audio bus config (Master/BGM/SFX/Voice)
│
├── scenes/                    # Godot scenes (.tscn)
├── scripts/                   # GDScript code
│   ├── core/                  # 5 autoload singletons (EventBus, GameState, ...)
│   ├── units/                 # Unit base classes
│   ├── buildings/             # Building base classes
│   └── ...                    # See scripts/README.md
│
├── resources/                 # Resource (.tres) data files (data-driven design)
├── art/                       # PNG/sprite art assets
│   └── _references/           # MUST READ: Standard reference images
├── audio/                     # OGG/WAV audio (silent placeholders in M0-M4)
├── data/                      # JSON data (campaigns, expedition seeds)
├── i18n/                      # Translation CSVs (zh_CN + en_US for v1.0)
├── tests/                     # GUT unit tests
├── addons/                    # Third-party Godot plugins
│
└── docs/                      # ALL design + planning docs
    ├── 00-INDEX.md            # Start here
    ├── 01-overview ~ 09-technical    # Game design (10 docs)
    ├── 10-development-plan/   # Project plan (6 docs: agent team, milestones, MVP scope, tasks, risk)
    ├── art-prompt-library.md  # AI art prompt library + reference image protocol
    └── audio-prompt-list.md   # Audio prompt list (generated in M5)
```

---

## Documentation

- 📋 [Game Design Index](docs/00-INDEX.md) - 17 documents covering every system
- 🗺️ [Development Plan](docs/10-development-plan/README.md) - 6-month roadmap to launch
- 🎯 [MVP Scope](docs/10-development-plan/mvp-scope.md) - What's in/out of v1.0
- 📅 [Milestones](docs/10-development-plan/milestones.md) - M0-M6 with quality gates
- 🤖 [Agent Team](docs/10-development-plan/agent-team.md) - 13 AI agent roles
- 📦 [Task Backlog](docs/10-development-plan/task-backlog.md) - All tasks T001-T604

---

## Development Mode

This project uses a **1 producer + AI agent team** model:
- 1 human (project producer / decision maker / final QA)
- 13 specialized AI agents executing tasks (programming, art, design, QA, ...)
- Strict Quality Gates between milestones
- All work tracked via task IDs (T001-T604) in `docs/10-development-plan/task-backlog.md`

---

## License

Private / Proprietary - © 2026 HappyElements
