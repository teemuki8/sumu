-- Pools you see in the world: when the cursor is on a fishing pool, the game shows its name in
-- GameTooltip. Sumu then keeps the place where you stand (you are within casting range of it)
-- for that zone's map, unless the map already has a place there. Display only.
local addonName, ns = ...
local L = ns.Logic

local Fishing = {}
ns.Fishing = Fishing

local ZONE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

local known = {}
for _, name in ipairs(ns.Pools and ns.Pools.names or {}) do known[name] = true end

local function readable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

-- The zone map the player is on: sub-zone and micro maps go up to their zone.
local function zoneMap()
  local id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if not readable(id) then return nil end
  for _ = 1, 5 do
    local info = id and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    if not (info and info.mapType and info.mapType > ZONE and info.parentMapID and info.parentMapID > 0) then break end
    id = info.parentMapID
  end
  return id
end

local function learn(name)
  local mapID = zoneMap()
  local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  if not (readable(x) and readable(y)) or (x == 0 and y == 0) then return end
  local list = ns.db.learned[mapID] or {}
  local data = ns.Pools and ns.Pools.maps[mapID]
  local size = ns.Pools and ns.Pools.size[mapID]
  if L.AddLearned(list, data, size, x, y, name) then
    ns.db.learned[mapID] = list
    ns.Map.Refresh()
  end
end

-- World objects' tooltips belong to no addon frame and name no unit or item.
local function onTooltip(tt)
  if not ns.db then return end
  local owner = tt.GetOwner and tt:GetOwner()
  if owner and owner ~= UIParent and owner ~= WorldFrame then return end
  if tt.GetUnit and tt:GetUnit() then return end
  if tt.GetItem and tt:GetItem() then return end
  local line = _G[(tt.GetName and tt:GetName() or "GameTooltip") .. "TextLeft1"]
  local name = line and line:GetText()
  if readable(name) and L.IsPoolName(name, known) then learn(name) end
end

if GameTooltip and GameTooltip.HookScript then
  -- Runs for every tooltip in the game, so a tooltip it cannot read must never raise an error.
  GameTooltip:HookScript("OnShow", function(tt) pcall(onTooltip, tt) end)
end
