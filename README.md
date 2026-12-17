# LatteNightZomboid

A Project Zomboid mod by Latte Night Studio.

## Structure

```
LatteNightZomboid/
├── mod.info                 # Mod metadata
├── media/
│   ├── lua/
│   │   ├── LatteNightZomboid.lua    # Main entry point
│   │   ├── client/
│   │   │   └── LatteNightClient.lua # Client-side code
│   │   ├── server/
│   │   │   └── LatteNightServer.lua # Server-side code
│   │   └── shared/
│   │       └── LatteNightShared.lua # Shared code (client + server)
│   ├── scripts/             # Item/recipe definitions
│   ├── textures/            # Texture files
│   ├── models/              # 3D model files
│   └── maps/                # Map files
```

## Installation

1. Clone this repository to your Project Zomboid mods folder:
   - Steam: `C:\Users\[User]\Zomboid\Mods\`
   - GOG: `C:\Users\[User]\Zomboid\Mods\`
   - Linux: `~/.local/share/Zomboid/Mods/`

2. Enable the mod in the Project Zomboid launcher under "Mods".

## Development

- Client-side code goes in `media/lua/client/`
- Server-side code goes in `media/lua/server/`
- Shared code goes in `media/lua/shared/`
- Main entry point is `media/lua/LatteNightZomboid.lua`

## License

MIT License