# Sumu

WoW: Forever addon (Interface `16001`, Finnish UI). Display only.

- Shows exact terrain rectangles and markers on the world map where standing reveals unexplored sub-zones.
- Shows fishing pool spawn locations on zone maps and remembers pools you hover over in the world.
- Lists remaining zones and areas for **Explore Azeroth** (Legacy) from the minimap button, addon compartment, or `/sumu`.

## Installation

1. Download `Sumu-0.5.0.zip` from [Releases](https://github.com/teemuki8/sumu/releases).
2. Extract it into your `World of Warcraft/_forever_/Interface/AddOns/` folder so that `AddOns/Sumu/Sumu.toc` exists.
3. Restart the game (a newly added addon requires a full client restart, not `/reload`).

## Commands

- `/sumu` – open/close the unexplored areas window
- `/sumu merkit` – toggle exploration markers on the world map
- `/sumu parvet` – toggle fishing pool pins on the world map
- `/sumu nappi` – toggle the minimap button

Minimap button: left-click opens the window, right-click toggles map markers. Settings and learned fishing pools are saved in `SumuDB`.

## Data sources

- Map overlays, zone rectangles, and Explore Azeroth criteria (`Sumu/Data.lua`): generated from WoW: Forever build `1.60.1.71037` client tables (via `wago.tools`) and local terrain chunks (`tools/extract_area_chunks.py`).
- Fishing pool locations (`Sumu/Pools.lua`): generated from [AzerothCore](https://github.com/azerothcore/azerothcore-wotlk) (GPL-2.0) and [CMaNGOS classic-db](https://github.com/cmangos/classic-db) (GPL-3.0) spawn tables (`tools/gen_pools.py`). Original server spawn points are used as a baseline; WoW: Forever spawns can differ, and pools you hover over in-game are recorded automatically.

## Development

```sh
luajit tests/test_logic.lua
luajit tests/test_smoke.lua
python3 -I -m unittest discover -s tools -p 'test_*.py'
```

Regenerating data files:

```sh
python3 -I tools/gen_data.py --fetch <build>
python3 tools/extract_area_chunks.py --lib <path/to/libcasc.so> --game "<path/to/World of Warcraft>" --product wowf --csv tools/csv/<build>
python3 -I tools/gen_data.py --csv tools/csv/<build> <build>
python3 -I tools/gen_pools.py --fetch <dir>
```
