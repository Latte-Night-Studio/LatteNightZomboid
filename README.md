# LatteNightZomboid

A Project Zomboid mod by Latte Night Studio.

## Structure (Steam Workshop item)

The repository root is a Workshop item: it can be uploaded to Steam directly
(in-game uploader or Steam Uploader tool). The mod itself lives in
`Contents/mods/LatteNightZomboid/` with a versioned Build 42 layout:

```
LatteNightZomboid/
├── workshop.txt               # Steam Workshop metadata
├── preview.png                # 512x512 preview image
└── Contents/
    └── mods/
        └── LatteNightZomboid/
            ├── 42/                        # Build 42 specific files
            │   ├── mod.info               # Mod metadata
            │   └── media/
            │       └── lua/
            │           ├── client/
            │           │   └── LatteNightClient.lua   # auto-loaded
            │           ├── server/
            │           │   └── LatteNightServer.lua   # auto-loaded
            │           └── shared/
            │               └── LatteNightShared.lua   # auto-loaded
            └── common/                    # Assets shared by all versions
                └── media/
```

Lua files under `media/lua/client`, `media/lua/server` and `media/lua/shared`
are loaded automatically by the game - no manifest entry needed.

Other asset folders can be added inside `42/media/` (or `common/media/`) as needed:
`scripts/`, `textures/`, `models_X/`, `maps/`, `ui/`, `sound/`, etc.

## Installation

Copy the whole `LatteNightZomboid` folder to:
- Windows: `C:\Users\<you>\Zomboid\Workshop\` (recommended for development)
- Or publish to Steam Workshop via the in-game uploader / Steam Uploader tool.

Then enable the mod in the main menu: **Mods** -> tick the mod -> **Accept**.

## Development notes

- `mod.info` must live inside the version folder (`42/`), not at the mod root.
- `versionMin` / `versionMax` declare supported game versions.
- Keep folder names lowercase (`common`, not `Common`) for Linux compatibility.

## License

MIT License