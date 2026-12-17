# LatteNightZomboid

A Project Zomboid mod by Latte Night Studio.

## Structure (Build 42)

Build 42 uses a versioned mod structure. Files live in `common/` (shared across
versions) and in a version folder such as `42/` which contains `mod.info`:

```
LatteNightZomboid/
├── 42/                        # Build 42 specific files
│   ├── mod.info               # Mod metadata (name, id, version, ...)
│   └── media/
│       └── lua/
│           ├── client/
│           │   └── LatteNightClient.lua   # Client-side code (auto-loaded)
│           ├── server/
│           │   └── LatteNightServer.lua   # Server-side code (auto-loaded)
│           └── shared/
│               └── LatteNightShared.lua   # Shared code (auto-loaded)
├── common/                    # Assets shared by all game versions
│   └── media/
└── README.md
```

Lua files under `media/lua/client`, `media/lua/server` and `media/lua/shared`
are loaded automatically by the game - no manifest entry needed.

Other asset folders can be added inside `42/media/` (or `common/media/`) as needed:
`scripts/`, `textures/`, `models_X/`, `maps/`, `ui/`, `sound/`, etc.

## Installation

Copy the whole `LatteNightZomboid` folder to:
- Windows: `C:\Users\<you>\Zomboid\mods\`
- Linux: `~/.local/share/Zomboid/Mods/`

Then enable the mod in the main menu: **Mods** -> tick the mod -> **Accept**.

## Development notes

- `mod.info` must live inside the version folder (`42/`), not at the mod root.
- `versionMin` / `versionMax` declare supported game versions.
- Keep folder names lowercase (`common`, not `Common`) for Linux compatibility.

## License

MIT License