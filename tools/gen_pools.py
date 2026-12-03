#!/usr/bin/env python3
"""Builds Sumu/Pools.lua: where fishing pools can appear, on each zone map.

Pools are spawned by the server, so their places are in no client file. They come from two
open-source server databases instead, which list the spawn points as the community recorded them
on the original servers (not from WoW: Forever, so Forever can differ):

  AzerothCore (Wrath-era old world, GPL-2.0)
    https://github.com/azerothcore/azerothcore-wotlk  data/sql/base/db_world/gameobject.sql,
    gameobject_template.sql
  CMaNGOS classic-db (1.12, GPL-3.0; its COPYRIGHT.md: game content stays Blizzard's)
    https://github.com/cmangos/classic-db  Full_DB/ClassicDB_*.sql.gz

Usage:
  python3 -I tools/gen_pools.py --fetch DIR       # download both into DIR, then generate
  python3 -I tools/gen_pools.py --src DIR         # generate from DIR already downloaded
  (--csv tools/csv/<build> picks the client's UiMapAssignment/UiMap; default: the newest build)

A pool object is a gameobject_template of type 25 (fishing hole). Spawns of both databases on the
two old-world continents are merged when closer than MERGE_YARDS (one place can hold several kinds
of pool), and each place goes on every zone map whose world rectangle holds it.
"""
import argparse
import csv
import gzip
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.abspath(__file__))
ZONE_TYPE = "3"
FISHING_HOLE = "25"
CONTINENTS = (0, 1)
MERGE_YARDS = 12
# Zone maps whose rectangle holds pools that do not belong on them.
SKIP_MAPS = {"1458"}  # Undercity: the map shows the city below ground, not Tirisfal's water
ACORE = "https://raw.githubusercontent.com/azerothcore/azerothcore-wotlk/master/data/sql/base/db_world/"
CMANGOS = "https://raw.githubusercontent.com/cmangos/classic-db/master/Full_DB/ClassicDB_1_12_1_z2815.sql.gz"


def sql_tuples(sql, table):
    """Rows of every `INSERT INTO `table` ... VALUES (...),(...);` in a MySQL dump, as lists of strings."""
    head = f"INSERT INTO `{table}` "
    pos = sql.find(head)
    while pos >= 0:
        i = sql.index("VALUES", pos) + len("VALUES")
        n = len(sql)
        while i < n:
            while sql[i] in " \t\r\n,":
                i += 1
            if sql[i] != "(":
                break
            i += 1
            row, cur, quoted = [], [], False
            while True:
                c = sql[i]
                if quoted:
                    if c == "\\":
                        cur.append(sql[i + 1])
                        i += 2
                        continue
                    if c == "'":
                        quoted = False
                    else:
                        cur.append(c)
                elif c == "'":
                    quoted = True
                elif c == ",":
                    row.append("".join(cur))
                    cur = []
                elif c == ")":
                    row.append("".join(cur))
                    i += 1
                    break
                else:
                    cur.append(c)
                i += 1
            yield row
            while i < n and sql[i] in " \t\r\n":
                i += 1
            if i >= n or sql[i] == ";":
                break
        pos = sql.find(head, i)


def read_text(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8", errors="replace") as f:
        return f.read()


def fishing_holes(sql):
    """entry -> name of every fishing hole template (gameobject_template: entry, type, displayId, name, ...)."""
    return {int(r[0]): r[3] for r in sql_tuples(sql, "gameobject_template") if r[1] == FISHING_HOLE}


def acore_spawns(src):
    holes = fishing_holes(read_text(os.path.join(src, "gameobject_template.sql")))
    out = []
    # gameobject: guid, id, map, zoneId, areaId, spawnMask, phaseMask, position_x, position_y, ...
    for r in sql_tuples(read_text(os.path.join(src, "gameobject.sql")), "gameobject"):
        entry, m = int(r[1]), int(r[2])
        if entry in holes and m in CONTINENTS:
            out.append((m, float(r[7]), float(r[8]), holes[entry]))
    return out


def cmangos_spawns(path):
    sql = read_text(path)
    holes = fishing_holes(sql)
    entries = {}
    for r in sql_tuples(sql, "gameobject_spawn_entry"):
        entries.setdefault(int(r[0]), []).append(int(r[1]))
    out = []
    # gameobject: guid, id, map, spawnMask, position_x, position_y, ...; id 0 = one of gameobject_spawn_entry
    for r in sql_tuples(sql, "gameobject"):
        guid, entry, m = int(r[0]), int(r[1]), int(r[2])
        if m not in CONTINENTS:
            continue
        for e in ([entry] if entry else entries.get(guid, [])):
            if e in holes:
                out.append((m, float(r[4]), float(r[5]), holes[e]))
    return out


def merge_spawns(spawns, radius=MERGE_YARDS):
    """(map, x, y, name) spawns to places {map, x, y, names}: a spawn within radius of a place joins it."""
    spots = []
    r2 = radius * radius
    for m, x, y, name in spawns:
        for s in spots:
            if s["map"] == m and (s["x"] - x) ** 2 + (s["y"] - y) ** 2 <= r2:
                s["n"] += 1
                s["x"] += (x - s["x"]) / s["n"]
                s["y"] += (y - s["y"]) / s["n"]
                if name not in s["names"]:
                    s["names"].append(name)
                    s["names"].sort()
                break
        else:
            spots.append({"map": m, "x": x, "y": y, "names": [name], "n": 1})
    return spots


def zone_yards(a):
    """Width (along the map's x, world Y) and height (along y, world X) of a zone map, in yards."""
    return float(a["Region_4"]) - float(a["Region_1"]), float(a["Region_3"]) - float(a["Region_0"])


def place_on_maps(spots, assignments):
    """uiMapID -> [(u, v, names)] for every zone map rectangle that holds the place."""
    out = {}
    for a in assignments:
        x0, x1 = sorted((float(a["Region_0"]), float(a["Region_3"])))
        y0, y1 = sorted((float(a["Region_1"]), float(a["Region_4"])))
        for s in spots:
            if s["map"] != int(a["MapID"]) or not (x0 <= s["x"] <= x1 and y0 <= s["y"] <= y1):
                continue
            u = float(a["UiMin_0"]) + (y1 - s["y"]) / (y1 - y0) * (float(a["UiMax_0"]) - float(a["UiMin_0"]))
            v = float(a["UiMin_1"]) + (x1 - s["x"]) / (x1 - x0) * (float(a["UiMax_1"]) - float(a["UiMin_1"]))
            out.setdefault(int(a["UiMapID"]), []).append((u, v, s["names"]))
    return out


def zone_assignments(csv_dir):
    def rows(name):
        with open(os.path.join(csv_dir, name + ".csv"), newline="", encoding="utf-8") as f:
            return list(csv.DictReader(f))
    ui_map = {r["ID"]: r for r in rows("UiMap")}
    seen, out = set(), []
    for r in rows("UiMapAssignment"):
        if (r["WMOGroupID"] == "0" and r["OrderIndex"] == "0" and int(r["MapID"]) in CONTINENTS
                and ui_map.get(r["UiMapID"], {}).get("Type") == ZONE_TYPE and r["UiMapID"] not in seen
                and r["UiMapID"] not in SKIP_MAPS):
            seen.add(r["UiMapID"])
            out.append(dict(r, Name=ui_map[r["UiMapID"]]["Name_lang"]))
    return out


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_lua(path, csv_dir, placed, assignments):
    names = sorted({n for spots in placed.values() for _, _, ns in spots for n in ns})
    index = {n: i + 1 for i, n in enumerate(names)}
    by_id = {int(a["UiMapID"]): a for a in assignments}
    out = [
        "-- Generated by tools/gen_pools.py. Do not edit by hand.",
        "-- Where fishing pools can appear, from the AzerothCore (GPL-2.0) and CMaNGOS classic-db (GPL-3.0)",
        "-- server databases: the original servers' spawn points, not WoW: Forever's own.",
        f"-- Zone maps from the client tables in {os.path.relpath(csv_dir, os.path.dirname(ROOT))}.",
        "-- maps[uiMapID] = { { x, y, nameIndex, ... } } (0..1 on the map); size[uiMapID] = { yards wide, yards high }",
        "local addonName, ns = ...",
        "",
        "ns.Pools = {",
        "  names = { " + ", ".join(lua_str(n) for n in names) + " },",
        "  size = {",
    ]
    for m in sorted(placed):
        w, h = zone_yards(by_id[m])
        out.append(f"    [{m}] = {{ {w:.0f}, {h:.0f} }},")
    out += ["  },", "  maps = {"]
    for m in sorted(placed):
        out.append(f"    [{m}] = {{ -- {by_id[m]['Name']}")
        for u, v, ns in sorted(placed[m], key=lambda p: (round(p[1], 4), p[0])):
            out.append(f"      {{ {u:.4f}, {v:.4f}, {', '.join(str(index[n]) for n in ns)} }},")
        out.append("    },")
    out += ["  },", "}", ""]
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))


def fetch(dest):
    os.makedirs(os.path.join(dest, "acore"), exist_ok=True)
    jobs = [(ACORE + n, os.path.join(dest, "acore", n)) for n in ("gameobject.sql", "gameobject_template.sql")]
    jobs.append((CMANGOS, os.path.join(dest, os.path.basename(CMANGOS))))
    for url, path in jobs:
        req = urllib.request.Request(url, headers={"User-Agent": "sumu-datagen"})
        with urllib.request.urlopen(req, timeout=120) as resp, open(path, "wb") as f:
            f.write(resp.read())


def newest_csv():
    base = os.path.join(ROOT, "csv")
    builds = sorted(os.listdir(base), key=lambda b: [int(p) for p in b.split(".")])
    return os.path.join(base, builds[-1])


def main():
    p = argparse.ArgumentParser()
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--fetch", metavar="DIR")
    g.add_argument("--src", metavar="DIR")
    p.add_argument("--csv", default=None)
    p.add_argument("--out", default=os.path.join(os.path.dirname(ROOT), "Sumu", "Pools.lua"))
    args = p.parse_args()
    src = args.fetch or args.src
    if args.fetch:
        fetch(src)
    csv_dir = args.csv or newest_csv()
    spawns = acore_spawns(os.path.join(src, "acore")) + cmangos_spawns(os.path.join(src, os.path.basename(CMANGOS)))
    spots = merge_spawns(spawns)
    assignments = zone_assignments(csv_dir)
    placed = place_on_maps(spots, assignments)
    write_lua(args.out, csv_dir, placed, assignments)
    print(f"{len(spawns)} spawns -> {len(spots)} places -> {sum(len(v) for v in placed.values())} pins on "
          f"{len(placed)} zone maps: {args.out}", file=sys.stderr)


if __name__ == "__main__":
    main()
