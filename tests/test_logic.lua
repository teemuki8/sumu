-- Run: luajit tests/test_logic.lua  (from the repo root)
local ns = {}
local chunk = assert(loadfile("Sumu/Logic.lua"))
chunk("Sumu", ns)
local L = ns.Logic

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

test("Key rounds to whole pixels", function()
  eq(L.Key(321, 362, 195, 110), "321:362:195:110")
  eq(L.Key(320.6, 361.9999, 195.4, 109.5), "321:362:195:110")
end)

test("ExploredSet keys the game's explored overlays", function()
  local set = L.ExploredSet({
    { textureWidth = 321, textureHeight = 362, offsetX = 195, offsetY = 110, fileDataIDs = { 1 } },
    { textureWidth = 0, textureHeight = 10, offsetX = 1, offsetY = 1 },
    "junk",
  })
  eq(set["321:362:195:110"], true)
  local n = 0
  for _ in pairs(set) do n = n + 1 end
  eq(n, 1, "only valid overlays")
end)

test("ExploredSet tolerates nil and non-tables", function()
  eq(next(L.ExploredSet(nil)), nil)
  eq(next(L.ExploredSet(42)), nil)
end)

test("Pending drops explored overlays and keeps order", function()
  local entries = { { k = "a" }, { k = "b" }, { k = "c" } }
  local out = L.Pending(entries, { b = true })
  eq(#out, 2); eq(out[1].k, "a"); eq(out[2].k, "c")
  eq(#L.Pending(nil, {}), 0)
end)

test("AreaLabel joins names, prefers the lookup, falls back to the id", function()
  local names = { [10] = "Moonglow Lake" }
  local label = L.AreaLabel({ a = { 10, 11, 12 } }, function(id)
    if id == 11 then return "Darkwhisper Gorge" end
    return names[id]
  end)
  eq(label, "Moonglow Lake / Darkwhisper Gorge / #12")
end)

test("AreaLabel skips duplicate names", function()
  eq(L.AreaLabel({ a = { 1, 2 } }, function() return "Same" end), "Same")
end)

-- Legacy progress -------------------------------------------------------
local zone = { achievement = 1, map = 10, areas = {
  { c = 101, k = "a", n = "One" },
  { c = 102, k = "b", n = "Two" },
  { c = 103, n = "No overlay" },
} }

test("ZoneProgress counts overlays and asks the achievement for the rest", function()
  local done, total, missing, unknown = L.ZoneProgress(zone, { a = true }, function(ach, crit)
    eq(ach, 1); eq(crit, 103); return true
  end)
  eq(done, 2); eq(total, 3); eq(#missing, 1); eq(missing[1].n, "Two"); eq(unknown, 0)
end)

test("ZoneProgress counts an unanswerable criterion as missing and unknown", function()
  local done, total, missing, unknown = L.ZoneProgress(zone, { a = true, b = true }, function() return nil end)
  eq(done, 2); eq(total, 3); eq(#missing, 1); eq(missing[1].n, "No overlay"); eq(unknown, 1)
end)

test("Summary lists only unfinished zones and totals everything", function()
  local legacy = {
    { name = "East", zones = { zone, { achievement = 2, map = 20, areas = { { c = 201, k = "z" } } } } },
    { name = "West", zones = { { achievement = 3, map = 30, areas = { { c = 301, k = "y" } } } } },
  }
  local explored = { [10] = { a = true }, [20] = { z = true }, [30] = {} }
  local s = L.Summary(legacy, function(map) return explored[map] end, function() return false end)
  eq(s.done, 2); eq(s.total, 5)
  eq(#s[1].open, 1); eq(s[1].open[1].zone, zone); eq(s[1].open[1].done, 1); eq(s[1].open[1].total, 3)
  eq(s[1].finished, 1); eq(s[1].zones, 2)
  eq(#s[2].open, 1); eq(s[2].finished, 0)
end)

-- Fishing pools ---------------------------------------------------------
test("IsPoolName knows the data's pool names and pool-like new ones", function()
  local known = { ["Sagefish School"] = true }
  eq(L.IsPoolName("Sagefish School", known), true)
  eq(L.IsPoolName("School of Glimmerfin", known), true)
  eq(L.IsPoolName("Floating Wreckage", {}), true)
  eq(L.IsPoolName("Oil Spill", {}), true)
  eq(L.IsPoolName("Peacebloom", known), false)
  eq(L.IsPoolName("Schoolhouse Key", known), false)
  eq(L.IsPoolName(nil, known), false)
  eq(L.IsPoolName(12, known), false)
end)

test("Yards measures across the zone's real size", function()
  eq(L.Yards(0.1, 0, { 2000, 1000 }), 200)
  eq(L.Yards(0, 0.1, { 2000, 1000 }), 100)
  eq(L.Yards(0.03, 0.04, { 1000, 1000 }), 50)
end)

test("AddLearned keeps a new place and skips one already known", function()
  local size = { 1000, 1000 }
  local data = { { 0.50, 0.50, 1 } }
  local learned = {}
  eq(L.AddLearned(learned, data, size, 0.51, 0.50, "Oil Spill"), false, "10 yd from a data spot")
  eq(#learned, 0)
  eq(L.AddLearned(learned, data, size, 0.60, 0.50, "Oil Spill"), true)
  eq(#learned, 1); eq(learned[1][1], 0.60); eq(learned[1][3], "Oil Spill")
  eq(L.AddLearned(learned, data, size, 0.61, 0.50, "Oil Spill"), false, "10 yd from a learned spot")
  eq(L.AddLearned(learned, nil, size, 0.80, 0.80, "Oil Spill"), true, "a map with no data")
  eq(#learned, 2)
end)

test("AddLearned merges by map share when the zone size is unknown", function()
  local learned = {}
  eq(L.AddLearned(learned, nil, nil, 0.2, 0.2, "A"), true)
  eq(L.AddLearned(learned, nil, nil, 0.203, 0.2, "A"), false)
  eq(L.AddLearned(learned, nil, nil, 0.3, 0.2, "A"), true)
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
