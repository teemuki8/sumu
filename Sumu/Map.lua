-- For each overlay the character has not explored: the terrain where standing reveals it, as
-- amber rectangles of the game's 33-yard terrain chunks (from the map files, see
-- tools/extract_area_chunks.py), and a marker inside that names the area.
-- Fishing pools: every place a pool can appear (Pools.lua) and the ones you have seen (Fishing.lua).
-- Display only: this shows where to go, nothing moves the player.
local addonName, ns = ...
local L = ns.Logic

local Map = {}
ns.Map = Map

local PIN_SIZE = 14
local RING = { 1.0, 0.82, 0.2 }
local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
local pins = {}
local hooked = false

local FILL = { 1.0, 0.76, 0.12, 0.42 }
local POOL_SIZE = 10
local POOL_ICON = "Interface\\Icons\\INV_Misc_Fish_02"
local POOL_RING = { 0.32, 0.78, 0.9 }
local SEEN_RING = { 0.95, 0.95, 0.95 }
local poolPins = {}
local holder
local rects, usedRects = {}, 0

local function areaName(id)
  if C_Map and C_Map.GetAreaInfo then
    local ok, name = pcall(C_Map.GetAreaInfo, id)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return ns.Data.names[id]
end

local function poolEnter(pin)
  local p = pin.sumuPool
  if not p then return end
  GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
  GameTooltip:ClearLines()
  if pin.sumuLearned then
    GameTooltip:AddLine(p[3])
    GameTooltip:AddLine("Itse nähty", 0.8, 0.8, 0.8)
  else
    for i = 3, #p do GameTooltip:AddLine(ns.Pools.names[p[i]] or "?") end
  end
  GameTooltip:Show()
end

local function createPoolPin(canvas)
  local pin = CreateFrame("Frame", nil, canvas)
  pin:SetSize(POOL_SIZE, POOL_SIZE)
  pin.ring = pin:CreateTexture(nil, "BACKGROUND")
  pin.ring:SetPoint("TOPLEFT", -1, 1)
  pin.ring:SetPoint("BOTTOMRIGHT", 1, -1)
  pin.icon = pin:CreateTexture(nil, "ARTWORK")
  pin.icon:SetAllPoints()
  pin.icon:SetTexture(POOL_ICON)
  pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  pin:EnableMouse(true)
  pin:SetScript("OnEnter", poolEnter)
  pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return pin
end

local function onEnter(pin)
  local e = pin.sumuEntry
  if not e then return end
  GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
  GameTooltip:ClearLines()
  GameTooltip:AddLine(L.AreaLabel(e, areaName))
  if not (e.t and #e.t >= 4) then
    GameTooltip:AddLine("Sisätila tai luola: tarkkaa kohtaa ei tiedetä", 0.8, 0.8, 0.8)
  end
  GameTooltip:Show()
end

local function createPin(canvas)
  local pin = CreateFrame("Frame", nil, canvas)
  pin:SetSize(PIN_SIZE, PIN_SIZE)
  pin.ring = pin:CreateTexture(nil, "BACKGROUND")
  pin.ring:SetPoint("TOPLEFT", -2, 2)
  pin.ring:SetPoint("BOTTOMRIGHT", 2, -2)
  pin.ring:SetColorTexture(RING[1], RING[2], RING[3], 1)
  pin.icon = pin:CreateTexture(nil, "ARTWORK")
  pin.icon:SetAllPoints()
  pin.icon:SetTexture(ICON)
  pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  pin:EnableMouse(true)
  pin:SetScript("OnEnter", onEnter)
  pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return pin
end

-- Explored overlays of any zone map for this character; the map need not be open.
local function explored(mapID)
  if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures) then return {} end
  local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapID)
  return L.ExploredSet(ok and list or nil)
end
Map.ExploredFor = explored
Map.AreaName = areaName

-- Opens the world map at a zone. Out of combat only: opening the map is a UI panel change.
function Map.Open(mapID)
  if InCombatLockdown and InCombatLockdown() then return end
  if OpenWorldMap then pcall(OpenWorldMap, mapID) end
end

local function pendingFor(mapID)
  if not (mapID and C_Map and C_Map.GetMapArtID) then return {} end
  local ok, art = pcall(C_Map.GetMapArtID, mapID)
  local entries = ok and art and ns.Data.arts[art]
  if not entries then return {} end
  return L.Pending(entries, explored(mapID))
end

local function triggerHolder(canvas)
  if not holder then
    holder = CreateFrame("Frame", nil, canvas)
    holder.sumuTriggers = true
    holder:EnableMouse(false)
  end
  holder:SetParent(canvas)
  holder:ClearAllPoints()
  holder:SetAllPoints(canvas)
  -- Same level as the game's own explored overlays when the map says which that is: above the
  -- map art, below quest and other pins.
  local frame = WorldMapFrame
  if frame and frame.GetPinFrameLevelsManager then
    local ok, manager = pcall(frame.GetPinFrameLevelsManager, frame)
    if ok and type(manager) == "table" and manager.GetValidFrameLevel then
      local okLevel, level = pcall(manager.GetValidFrameLevel, manager, "PIN_FRAME_LEVEL_MAP_EXPLORATION")
      if okLevel and type(level) == "number" then holder:SetFrameLevel(level) end
    end
  end
  holder:Show()
  return holder
end

-- e.t holds left, top, right, bottom of each rectangle, 0..1 across the map.
local function drawTrigger(e, w, h)
  local t = e.t
  if not t then return end
  for i = 1, #t - 3, 4 do
    usedRects = usedRects + 1
    local r = rects[usedRects]
    if not r then
      r = holder:CreateTexture(nil, "ARTWORK")
      rects[usedRects] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", holder, "TOPLEFT", t[i] * w, -t[i + 1] * h)
    r:SetSize((t[i + 2] - t[i]) * w, (t[i + 3] - t[i + 1]) * h)
    r:SetColorTexture(FILL[1], FILL[2], FILL[3], FILL[4])
    r:Show()
  end
end

local function placePool(n, canvas, p, learned, w, h, scale)
  local pin = poolPins[n] or createPoolPin(canvas)
  poolPins[n] = pin
  pin:SetParent(canvas)
  pin:SetFrameLevel(canvas:GetFrameLevel() + 1990)
  pin:SetScale(scale)
  pin:ClearAllPoints()
  pin:SetPoint("CENTER", canvas, "TOPLEFT", p[1] * w / scale, -p[2] * h / scale)
  local c = learned and SEEN_RING or POOL_RING
  pin.ring:SetColorTexture(c[1], c[2], c[3], 1)
  pin.sumuPool, pin.sumuLearned = p, learned
  pin:Show()
end

local function drawPools(canvas, mapID, w, h, scale)
  local n = 0
  for _, p in ipairs(ns.Pools and ns.Pools.maps[mapID] or {}) do
    n = n + 1
    placePool(n, canvas, p, false, w, h, scale)
  end
  for _, p in ipairs(ns.db.learned and ns.db.learned[mapID] or {}) do
    n = n + 1
    placePool(n, canvas, p, true, w, h, scale)
  end
  return n
end

function Map.Refresh()
  local n, np = 0, 0
  usedRects = 0
  local frame = WorldMapFrame
  local canvas = ns.db and frame and frame:IsShown() and frame.GetCanvas and frame:GetCanvas()
  if canvas then
    local w, h = canvas:GetSize()
    local scale = 1
    if frame.GetCanvasScale then
      local ok, s = pcall(frame.GetCanvasScale, frame)
      if ok and type(s) == "number" and s > 0 then scale = 1 / s end
    end
    local mapID = frame:GetMapID()
    if ns.db.shown then
      triggerHolder(canvas)
      for _, e in ipairs(pendingFor(mapID)) do
        drawTrigger(e, w, h)
        n = n + 1
        local pin = pins[n] or createPin(canvas)
        pins[n] = pin
        pin:SetParent(canvas)
        pin:SetFrameLevel(canvas:GetFrameLevel() + 2000)
        pin:SetScale(scale)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", canvas, "TOPLEFT", e.x * w / scale, -e.y * h / scale)
        pin.sumuEntry = e
        pin:Show()
      end
    end
    if ns.db.pools then np = drawPools(canvas, mapID, w, h, scale) end
  end
  for i = n + 1, #pins do pins[i]:Hide() end
  for i = usedRects + 1, #rects do rects[i]:Hide() end
  for i = np + 1, #poolPins do
    poolPins[i].sumuPool = nil
    poolPins[i]:Hide()
  end
end

local function hook()
  if hooked or not WorldMapFrame then return end
  hooked = true
  WorldMapFrame:HookScript("OnShow", Map.Refresh)
  if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", Map.Refresh) end
  if WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", Map.Refresh) end
  local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
  if canvas then canvas:HookScript("OnSizeChanged", Map.Refresh) end
end

function Map.Init()
  if WorldMapFrame then hook() return end
  local f = CreateFrame("Frame")
  f:RegisterEvent("ADDON_LOADED")
  f:SetScript("OnEvent", function(self, _, name)
    if name == "Blizzard_WorldMap" then hook(); self:UnregisterAllEvents() end
  end)
end
