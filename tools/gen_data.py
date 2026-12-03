#!/usr/bin/env python3
"""Builds Sumu/Data.lua from the client's own map tables.

Usage:
  python3 -I tools/gen_data.py --fetch 1.60.1.71037   # download the CSVs from wago.tools, then generate
  python3 -I tools/gen_data.py --csv DIR BUILD        # generate from CSVs already in DIR

Trigger areas come from DIR/area_chunks.json, written by tools/extract_area_chunks.py from the
local game install (the terrain is not in any table). Without it, overlays get no trigger area.

Tables used (all from the same build):
  WorldMapOverlay      every exploration overlay: art id, texture rect, hover rect, area ids
  UiMapAssignment      each zone map's world rectangle, to turn world positions into map positions
  UiMapXMapArt, UiMap  which zone map each art belongs to (only zone maps are kept)
  UiMapArt, UiMapArtStyleLayer  the art's pixel size, to turn pixels into 0..1 map positions
  AreaTable            English area names, used when the client gives no localized name
  Achievement, CriteriaTree, Criteria
                       Explore Azeroth (the Legacy exploration point): its continents, their zone
                       achievements and each zone's areas. An area criterion (type 43) names a
                       WorldMapOverlay, often one on an older map art; it is matched by area id to
                       the overlay the current zone map shows.
"""
import argparse
import csv
import json
import os
import sys
import urllib.request

TABLES = ["WorldMapOverlay", "UiMapAssignment", "Map", "UiMapXMapArt", "UiMap", "UiMapArt", "UiMapArtStyleLayer", "AreaTable",
          "Achievement", "CriteriaTree", "Criteria"]
ZONE_TYPE = "3"
EXPLORE_AZEROTH = "62053"
CRITERIA_ACHIEVEMENT = "8"
CRITERIA_EXPLORE_OVERLAY = "43"
CHUNK = 533.3333333 / 16      # yards per terrain chunk side
ORIGIN = 32 * 533.3333333      # world X/Y of the north-west corner of chunk (0, 0)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def fetch(build, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    for name in TABLES:
        url = f"https://wago.tools/db2/{name}/csv?build={build}"
        req = urllib.request.Request(url, headers={"User-Agent": "sumu-datagen"})
        with urllib.request.urlopen(req, timeout=60) as resp, open(os.path.join(out_dir, name + ".csv"), "wb") as f:
            f.write(resp.read())


def rows(csv_dir, name):
    with open(os.path.join(csv_dir, name + ".csv"), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def merge_rects(cells):
    """Grid cells {(gx, gy)} to rectangles (gx0, gy0, gx1, gy1), end exclusive, covering each cell once:
    runs along a row first, then equal runs on consecutive rows join."""
    by_row = {}
    for gx, gy in cells:
        by_row.setdefault(gy, []).append(gx)
    open_rects, done = {}, []
    for gy in sorted(by_row):
        spans, xs = [], sorted(by_row[gy])
        start = prev = xs[0]
        for gx in xs[1:]:
            if gx != prev + 1:
                spans.append((start, prev + 1))
                start = gx
            prev = gx
        spans.append((start, prev + 1))
        still = {}
        for span in spans:
            r = open_rects.get(span)
            if r and r[3] == gy:
                still[span] = (r[0], r[1], r[2], gy + 1)
            else:
                still[span] = (span[0], gy, span[1], gy + 1)
        for span, r in open_rects.items():
            if span not in still or still[span][1] != r[1]:
                done.append(r)
        open_rects = still
    done.extend(open_rects.values())
    return sorted(done, key=lambda r: (r[1], r[0]))


def world_to_map(assignment, wx, wy):
    """World X (north) / Y (west) to the zone map's 0..1 position, from a UiMapAssignment row."""
    a = {k: float(v) for k, v in assignment.items() if k.startswith(("Region_", "UiMin_", "UiMax_"))}
    u = a["UiMin_0"] + (a["Region_4"] - wy) / (a["Region_4"] - a["Region_1"]) * (a["UiMax_0"] - a["UiMin_0"])
    v = a["UiMin_1"] + (a["Region_3"] - wx) / (a["Region_3"] - a["Region_0"]) * (a["UiMax_1"] - a["UiMin_1"])
    return u, v


def grid_rect_to_map(assignment, rect):
    """Chunk rectangle (gx0, gy0, gx1, gy1) to (left, top, right, bottom) on the zone map, clipped to it;
    None when nothing of it is on the map."""
    gx0, gy0, gx1, gy1 = rect
    l, t = world_to_map(assignment, ORIGIN - gy0 * CHUNK, ORIGIN - gx0 * CHUNK)
    r, b = world_to_map(assignment, ORIGIN - gy1 * CHUNK, ORIGIN - gx1 * CHUNK)
    l, r = max(min(l, r), 0.0), min(max(l, r), 1.0)
    t, b = max(min(t, b), 0.0), min(max(t, b), 1.0)
    if r <= l or b <= t:
        return None
    return l, t, r, b


def load_chunks(csv_dir):
    path = os.path.join(csv_dir, "area_chunks.json")
    if not os.path.exists(path):
        print(f"  note: {path} missing, run tools/extract_area_chunks.py; no trigger areas", file=sys.stderr)
        return {}
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def trigger_area(assignment, cells):
    """Map rectangles for the cells on this map, and the centre of the cell nearest their middle."""
    cells = {(gx, gy) for gx, gy in cells
             if grid_rect_to_map(assignment, (gx, gy, gx + 1, gy + 1)) is not None}
    if not cells:
        return [], None
    rects = [m for m in (grid_rect_to_map(assignment, r) for r in merge_rects(cells)) if m]
    mx = sum(gx for gx, _ in cells) / len(cells)
    my = sum(gy for _, gy in cells) / len(cells)
    gx, gy = min(cells, key=lambda c: (c[0] - mx) ** 2 + (c[1] - my) ** 2)
    l, t, r, b = grid_rect_to_map(assignment, (gx, gy, gx + 1, gy + 1))
    return rects, ((l + r) / 2, (t + b) / 2)


def build_data(csv_dir):
    ui_map = {r["ID"]: r for r in rows(csv_dir, "UiMap")}
    zone_arts = {}
    for r in rows(csv_dir, "UiMapXMapArt"):
        m = ui_map.get(r["UiMapID"])
        if m and m["Type"] == ZONE_TYPE:
            zone_arts.setdefault(r["UiMapArtID"], m["Name_lang"])
    style_of = {r["ID"]: r["UiMapArtStyleID"] for r in rows(csv_dir, "UiMapArt")}
    size_of = {}
    for r in rows(csv_dir, "UiMapArtStyleLayer"):
        if r["LayerIndex"] == "0":
            size_of[r["UiMapArtStyleID"]] = (int(r["LayerWidth"]), int(r["LayerHeight"]))
    area_names = {r["ID"]: r["AreaName_lang"] for r in rows(csv_dir, "AreaTable")}
    map_of_art = {}
    for r in rows(csv_dir, "UiMapXMapArt"):
        if ui_map.get(r["UiMapID"], {}).get("Type") == ZONE_TYPE:
            map_of_art.setdefault(r["UiMapArtID"], r["UiMapID"])
    assignment = {}
    for r in rows(csv_dir, "UiMapAssignment"):
        if r["WMOGroupID"] == "0" and r["OrderIndex"] == "0":
            assignment.setdefault(r["UiMapID"], r)
    chunk_areas = load_chunks(csv_dir)

    arts, used_areas = {}, set()
    for r in rows(csv_dir, "WorldMapOverlay"):
        art = r["UiMapArtID"]
        if art not in zone_arts:
            continue
        width, height = size_of.get(style_of.get(art), (1002, 668))
        w, h, x, y = (int(r[k]) for k in ("TextureWidth", "TextureHeight", "OffsetX", "OffsetY"))
        if w <= 0 or h <= 0:
            continue
        top, bottom, left, right = (int(r[k]) for k in ("HitRectTop", "HitRectBottom", "HitRectLeft", "HitRectRight"))
        # The hover rect hugs the painted part of the overlay; the texture rect includes empty margins.
        # A few rows have no hover rect, or one whose centre falls off the texture; use the texture's centre there.
        cx, cy = (left + right) / 2, (top + bottom) / 2
        if not (right > left and bottom > top and x <= cx <= x + w and y <= cy <= y + h):
            cx, cy = x + w / 2, y + h / 2
        nx = min(max(cx / width, 0.001), 0.999)
        ny = min(max(cy / height, 0.001), 0.999)
        areas = [int(r[f"AreaID_{i}"]) for i in range(4) if r[f"AreaID_{i}"] not in ("", "0")]
        used_areas.update(areas)
        rects = []
        a = assignment.get(map_of_art[art])
        if a and chunk_areas:
            cells = [c for area in areas for c in chunk_areas.get(a["MapID"], {}).get(str(area), [])]
            rects, centre = trigger_area(a, cells)
            if centre:
                nx, ny = centre
            else:
                names = ", ".join(area_names.get(str(i), str(i)) for i in areas)
                print(f"  note: {zone_arts[art]}: {names} has no terrain on the map (inside a building or cave?)", file=sys.stderr)
        arts.setdefault(int(art), []).append((int(r["ID"]), f"{w}:{h}:{x}:{y}", nx, ny, areas, rects))
    names = {a: area_names[str(a)] for a in sorted(used_areas) if area_names.get(str(a))}
    return arts, names, zone_arts


def overlay_areas(r):
    return {int(r[f"AreaID_{i}"]) for i in range(4) if r[f"AreaID_{i}"] not in ("", "0")}


def overlay_key(r):
    return f"{r['TextureWidth']}:{r['TextureHeight']}:{r['OffsetX']}:{r['OffsetY']}"


def build_legacy(csv_dir):
    ach = {r["ID"]: r for r in rows(csv_dir, "Achievement")}
    crit = {r["ID"]: r for r in rows(csv_dir, "Criteria")}
    children = {}
    for r in rows(csv_dir, "CriteriaTree"):
        children.setdefault(r["Parent"], []).append(r)
    overlays = {r["ID"]: r for r in rows(csv_dir, "WorldMapOverlay")}
    ui_map = {r["ID"]: r for r in rows(csv_dir, "UiMap")}
    map_of_art = {}
    for r in rows(csv_dir, "UiMapXMapArt"):
        m = ui_map.get(r["UiMapID"])
        if m and m["Type"] == ZONE_TYPE:
            map_of_art.setdefault(r["UiMapArtID"], r["UiMapID"])
    current = [o for o in overlays.values() if o["UiMapArtID"] in map_of_art]

    def leaves(tree_id):
        out = []
        for node in sorted(children.get(tree_id, []), key=lambda r: int(r["OrderIndex"] or 0)):
            if node["CriteriaID"] != "0":
                out.append(node)
            out += leaves(node["ID"])
        return out

    def title(a):
        t = a["Title_lang"]
        return t[len("Explore "):] if t.startswith("Explore ") else t

    continents, problems = [], []
    for cnode in leaves(ach[EXPLORE_AZEROTH]["Criteria_tree"]):
        c = crit[cnode["CriteriaID"]]
        if c["Type"] != CRITERIA_ACHIEVEMENT:
            continue
        cont = ach[c["Asset"]]
        zones = []
        for znode in leaves(cont["Criteria_tree"]):
            zc = crit[znode["CriteriaID"]]
            if zc["Type"] != CRITERIA_ACHIEVEMENT:
                continue
            zach = ach[zc["Asset"]]
            area_nodes = [n for n in leaves(zach["Criteria_tree"]) if crit[n["CriteriaID"]]["Type"] == CRITERIA_EXPLORE_OVERLAY]
            # Candidates on current zone maps for each criterion, by shared area id.
            cands = []
            for n in area_nodes:
                o = overlays.get(crit[n["CriteriaID"]]["Asset"])
                if o is None:
                    cands.append((n, None, []))
                elif o["UiMapArtID"] in map_of_art:
                    cands.append((n, o, [o]))
                else:
                    cands.append((n, o, [x for x in current if overlay_areas(x) & overlay_areas(o)]))
            # The zone's map is the art most of its criteria land on; matches elsewhere are dropped.
            votes = {}
            for _, _, ms in cands:
                for m in ms:
                    votes[m["UiMapArtID"]] = votes.get(m["UiMapArtID"], 0) + 1
            if not votes:
                problems.append(f"{zach['Title_lang']}: no overlay on any current map")
                continue
            art = max(votes, key=votes.get)
            areas = []
            for n, o, ms in cands:
                ms = [m for m in ms if m["UiMapArtID"] == art]
                entry = {"c": int(n["CriteriaID"]), "n": n["Description_lang"]}
                if len(ms) == 1:
                    entry["k"] = overlay_key(ms[0])
                    entry["a"] = sorted(overlay_areas(ms[0]))
                else:
                    if len(ms) > 1:
                        problems.append(f"{zach['Title_lang']}: {n['Description_lang']} matches {len(ms)} overlays")
                    entry["a"] = sorted(overlay_areas(o)) if o else []
                areas.append(entry)
            zones.append({"name": title(zach), "achievement": int(zach["ID"]), "map": int(map_of_art[art]), "areas": areas})
        zones.sort(key=lambda z: z["name"])
        continents.append({"name": title(cont), "achievement": int(cont["ID"]), "zones": zones})
    return continents, problems


def legacy_lua(continents):
    out = ["ns.Data.legacy = {", f"  achievement = {EXPLORE_AZEROTH},"]
    for cont in continents:
        out.append(f"  {{ name = {lua_str(cont['name'])}, achievement = {cont['achievement']}, zones = {{")
        for z in cont["zones"]:
            out.append(f"    {{ name = {lua_str(z['name'])}, achievement = {z['achievement']}, map = {z['map']}, areas = {{")
            for a in z["areas"]:
                key = f"k = {lua_str(a['k'])}, " if "k" in a else ""
                out.append(f"      {{ c = {a['c']}, {key}n = {lua_str(a['n'])}, a = {{ {', '.join(map(str, a['a']))} }} }},")
            out.append("    } },")
        out.append("  } },")
    out += ["}", ""]
    return out


def write_lua(path, build, arts, names, zone_arts, continents):
    total = sum(len(v) for v in arts.values())
    out = [
        "-- Generated by tools/gen_data.py from the client's WorldMapOverlay, UiMap and AreaTable tables,",
        f"-- build {build}: {len(arts)} zone maps, {total} overlays. Do not edit by hand.",
        "-- arts[artID] = { { k = \"width:height:offsetX:offsetY\", x = 0..1, y = 0..1, a = { areaID, ... },",
        "--                 t = { left, top, right, bottom, ... } } }",
        "-- t: the terrain where standing reveals the overlay (0..1 map rectangles); x, y: a point inside it.",
        "local addonName, ns = ...",
        "",
        "ns.Data = {",
        f"  build = {lua_str(build)},",
        "  names = {",
    ]
    for a, n in names.items():
        out.append(f"    [{a}] = {lua_str(n)},")
    out += ["  },", "  arts = {"]
    for art in sorted(arts):
        out.append(f"    [{art}] = {{ -- {zone_arts[str(art)]}")
        for _, key, nx, ny, areas, rects in sorted(arts[art]):
            flat = ", ".join(f"{v:.4f}" for rect in rects for v in rect)
            out.append(f"      {{ k = {lua_str(key)}, x = {nx:.4f}, y = {ny:.4f}, a = {{ {', '.join(map(str, areas))} }},"
                       f" t = {{ {flat} }} }},")
        out.append("    },")
    out += ["  },", "}", ""]
    out += legacy_lua(continents)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    return total


def main():
    p = argparse.ArgumentParser()
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--fetch", metavar="BUILD")
    g.add_argument("--csv", nargs=2, metavar=("DIR", "BUILD"))
    p.add_argument("--out", default=os.path.join(ROOT, "Sumu", "Data.lua"))
    args = p.parse_args()
    if args.fetch:
        build, csv_dir = args.fetch, os.path.join(ROOT, "tools", "csv", args.fetch)
        fetch(build, csv_dir)
    else:
        csv_dir, build = args.csv
    arts, names, zone_arts = build_data(csv_dir)
    continents, problems = build_legacy(csv_dir)
    total = write_lua(args.out, build, arts, names, zone_arts, continents)
    zones = sum(len(c["zones"]) for c in continents)
    areas = sum(len(z["areas"]) for c in continents for z in c["zones"])
    loose = sum(1 for c in continents for z in c["zones"] for a in z["areas"] if "k" not in a)
    print(f"{args.out}: {len(arts)} maps, {total} overlays, {len(names)} area names", file=sys.stderr)
    print(f"Explore Azeroth: {zones} zones, {areas} areas, {loose} read from the achievement instead of an overlay", file=sys.stderr)
    for p in problems:
        print("  note: " + p, file=sys.stderr)


if __name__ == "__main__":
    main()
