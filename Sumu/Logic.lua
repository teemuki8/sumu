-- Pure helpers: which overlays of a map are still unexplored, and what to call them.
local addonName, ns = ...

local L = {}
ns.Logic = L

local function whole(v) return math.floor((tonumber(v) or 0) + 0.5) end

-- The same key Data.lua uses: "width:height:offsetX:offsetY" in whole map-art pixels.
function L.Key(w, h, x, y)
  return whole(w) .. ":" .. whole(h) .. ":" .. whole(x) .. ":" .. whole(y)
end

-- Set of keys for the overlays C_MapExplorationInfo.GetExploredMapTextures handed out.
function L.ExploredSet(list)
  local set = {}
  if type(list) ~= "table" then return set end
  for _, info in ipairs(list) do
    if type(info) == "table" and (tonumber(info.textureWidth) or 0) > 0 and (tonumber(info.textureHeight) or 0) > 0 then
      set[L.Key(info.textureWidth, info.textureHeight, info.offsetX, info.offsetY)] = true
    end
  end
  return set
end

-- Entries from Data.lua whose overlay the character has not explored yet.
function L.Pending(entries, explored)
  local out = {}
  if type(entries) ~= "table" then return out end
  for _, e in ipairs(entries) do
    if not explored[e.k] then out[#out + 1] = e end
  end
  return out
end

-- "Name / Name" for the overlay's areas; nameOf(id) returns a name or nil.
function L.AreaLabel(entry, nameOf)
  local parts, seen = {}, {}
  for _, id in ipairs(entry.a or {}) do
    local name = nameOf(id) or ("#" .. id)
    if not seen[name] then
      seen[name] = true
      parts[#parts + 1] = name
    end
  end
  return table.concat(parts, " / ")
end

-- Legacy (Explore Azeroth) progress for one character.
-- explored: set from ExploredSet for the zone's map. criterionDone(achievementID, criteriaID)
-- answers areas that have no overlay on the current map: true, false, or nil when unknown.
-- Returns done, total, missing areas, and how many of the missing could not be answered.
function L.ZoneProgress(zone, explored, criterionDone)
  local done, missing, unknown = 0, {}, 0
  for _, area in ipairs(zone.areas) do
    local ok
    if area.k then
      ok = explored[area.k] == true
    else
      ok = criterionDone(zone.achievement, area.c)
      if ok == nil then unknown = unknown + 1 end
    end
    if ok then done = done + 1 else missing[#missing + 1] = area end
  end
  return done, #zone.areas, missing, unknown
end

-- Per continent: open = unfinished zones { zone, done, total, missing, unknown }, finished and
-- zones counts. Totals over everything in s.done and s.total.
function L.Summary(legacy, exploredFor, criterionDone)
  local s = { done = 0, total = 0 }
  for i, cont in ipairs(legacy) do
    local c = { name = cont.name, open = {}, finished = 0, zones = #cont.zones }
    for _, zone in ipairs(cont.zones) do
      local done, total, missing, unknown = L.ZoneProgress(zone, exploredFor(zone.map) or {}, criterionDone)
      s.done, s.total = s.done + done, s.total + total
      if done == total then
        c.finished = c.finished + 1
      else
        c.open[#c.open + 1] = { zone = zone, done = done, total = total, missing = missing, unknown = unknown }
      end
    end
    s[i] = c
  end
  return s
end

-- Fishing pools ---------------------------------------------------------
-- Words that end the name of every kind of pool in the old world (English client).
local POOL_WORDS = { "School", "Swarm", "Shoal", "Wreckage", "Debris", "Flotsam", "Oil Spill" }
local SAME_PLACE_YARDS = 25
local NO_SIZE = { 1000, 1000 }

-- A world object's name is a pool: one the data lists, or a pool word as a whole word.
function L.IsPoolName(name, known)
  if type(name) ~= "string" or name == "" then return false end
  if known and known[name] then return true end
  for _, w in ipairs(POOL_WORDS) do
    if name:find("%f[%a]" .. w .. "%f[%A]") then return true end
  end
  return false
end

-- Distance in yards of a 0..1 map offset; size = { yards wide, yards high }.
function L.Yards(dx, dy, size)
  size = size or NO_SIZE
  local x, y = dx * size[1], dy * size[2]
  return math.sqrt(x * x + y * y)
end

local function near(list, size, x, y)
  for _, p in ipairs(list or {}) do
    if L.Yards(p[1] - x, p[2] - y, size) < SAME_PLACE_YARDS then return true end
  end
  return false
end

-- Adds { x, y, name } to learned unless the data or learned already has a place within
-- SAME_PLACE_YARDS. Returns whether it was added.
function L.AddLearned(learned, data, size, x, y, name)
  if near(data, size, x, y) or near(learned, size, x, y) then return false end
  learned[#learned + 1] = { x, y, name }
  return true
end
