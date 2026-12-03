#!/usr/bin/env python3
"""Reads which terrain chunk belongs to which area, from a local WoW install, for the maps that
hold the zone maps in Data.lua. Exploration triggers when the player stands on a chunk of the
area, so these chunks are the exact places where the map gets revealed.

Usage:
  python3 tools/extract_area_chunks.py --lib PATH/libcasc.so --game "PATH/World of Warcraft" \
      --product wowf --csv tools/csv/1.60.1.71037

Writes <csv>/area_chunks.json: { mapID: { areaID: [[gx, gy], ...] } } where a chunk's global
column gx = tileCol * 16 + chunkX (runs east, world Y falling) and row gy = tileRow * 16 + chunkY
(runs south, world X falling). Chunk (gx, gy) covers world X from 17066.67 - gy * 33.33 down
33.33 yards and world Y from 17066.67 - gx * 33.33 down 33.33 yards.

Reads the game's files only; nothing in the game folder is changed. The game may be running.
"""
import argparse
import csv
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from casc import Casc, chunks  # noqa: E402

ZONE_TYPE = "3"


def rows(csv_dir, name):
    with open(os.path.join(csv_dir, name + ".csv"), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def zone_map_ids(csv_dir):
    ui_map = {r["ID"]: r for r in rows(csv_dir, "UiMap")}
    zone_ui = {r["UiMapID"] for r in rows(csv_dir, "UiMapXMapArt") if ui_map.get(r["UiMapID"], {}).get("Type") == ZONE_TYPE}
    return sorted({r["MapID"] for r in rows(csv_dir, "UiMapAssignment") if r["UiMapID"] in zone_ui}, key=int)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--lib", required=True)
    p.add_argument("--game", required=True)
    p.add_argument("--product", default="wowf")
    p.add_argument("--csv", required=True)
    args = p.parse_args()

    maps = {r["ID"]: r for r in rows(args.csv, "Map")}
    wanted_areas = set()
    for r in rows(args.csv, "WorldMapOverlay"):
        for i in range(4):
            if r[f"AreaID_{i}"] not in ("", "0"):
                wanted_areas.add(int(r[f"AreaID_{i}"]))

    storage = Casc(args.lib, args.game, args.product)
    out = {}
    try:
        for map_id in zone_map_ids(args.csv):
            wdt_id = int(maps[map_id]["WdtFileDataID"] or 0)
            wdt = storage.read(wdt_id) if wdt_id else None
            if not wdt:
                print(f"map {map_id}: no WDT", file=sys.stderr)
                continue
            maid = next((o for m, o, _ in chunks(wdt) if m == "MAID"), None)
            if maid is None:
                print(f"map {map_id}: WDT has no MAID", file=sys.stderr)
                continue
            areas, tiles, missing = {}, 0, 0
            for index in range(64 * 64):
                root = struct.unpack_from("<I", wdt, maid + index * 32)[0]
                if not root:
                    continue
                adt = storage.read(root)
                if not adt:
                    missing += 1
                    continue
                tiles += 1
                tile_row, tile_col = divmod(index, 64)
                for magic, o, _ in chunks(adt):
                    if magic != "MCNK":
                        continue
                    cx, cy = struct.unpack_from("<II", adt, o + 4)
                    area = struct.unpack_from("<I", adt, o + 0x34)[0]
                    if area in wanted_areas:
                        areas.setdefault(str(area), []).append([tile_col * 16 + cx, tile_row * 16 + cy])
            out[map_id] = areas
            print(f"map {map_id} ({maps[map_id]['Directory']}): {tiles} tiles, {missing} unreadable, {len(areas)} areas", file=sys.stderr)
    finally:
        storage.close()
    path = os.path.join(args.csv, "area_chunks.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))
    print(path, file=sys.stderr)


if __name__ == "__main__":
    main()
