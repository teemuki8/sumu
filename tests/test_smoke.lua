-- Loads the addon against a small WoW API mock: markers appear on unexplored overlays of the
-- shown map and disappear once the game reports them explored.
-- Run: luajit tests/test_smoke.lua  (from the repo root)

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; io.write("FAIL " .. name .. ": " .. tostring(err) .. "\n") end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

---------------------------------------------------------------------------
-- Mock
---------------------------------------------------------------------------
local frames = {}
local printed = {}

local function newObject(kind)
  local o = { _kind = kind, _shown = true, _scripts = {}, _events = {}, _w = 1002, _h = 668, _points = {} }
  local m = {}
  function m.SetScript(self, name, fn) self._scripts[name] = fn end
  function m.HookScript(self, name, fn)
    local old = self._scripts[name]
    self._scripts[name] = function(...) if old then old(...) end fn(...) end
  end
  function m.RegisterEvent(self, e)
    if e == "NO_SUCH_EVENT" then error("unknown event") end
    self._events[e] = true
  end
  function m.UnregisterAllEvents(self) self._events = {} end
  function m.Show(self) self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end
  function m.Hide(self) self._shown = false end
  function m.IsShown(self) return self._shown end
  function m.GetSize(self) return self._w, self._h end
  function m.GetFrameLevel() return 1 end
  function m.SetPoint(self, ...) self._points = { ... } end
  function m.ClearAllPoints(self) self._points = {} end
  function m.CreateTexture(self)
    local t = newObject("Texture")
    local list = rawget(self, "_textures") or {}
    rawset(self, "_textures", list)
    list[#list + 1] = t
    return t
  end
  function m.SetOwner(self, o) self._owner = o end
  function m.GetOwner(self) return self._owner end
  function m.AddLine(self, t) self._lines = self._lines or {}; self._lines[#self._lines + 1] = t end
  function m.ClearLines(self) self._lines = {} end
  function m.SetText(self, t) self._text = t end
  function m.GetText(self) return self._text end
  function m.SetShown(self, v) if v then self:Show() else self:Hide() end end
  function m.CreateFontString() return newObject("FontString") end
  return setmetatable(o, { __index = function(_, k)
    if m[k] then return m[k] end
    return function() end
  end })
end

_G.CreateFrame = function(kind, name)
  local f = newObject(kind)
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
_G.UIParent = newObject("Frame")
_G.GameTooltip = newObject("GameTooltip")
_G.GameTooltip.GetName = function() return "GameTooltip" end
_G.GameTooltipTextLeft1 = newObject("FontString")
_G.WorldFrame = newObject("Frame")
_G.Minimap = newObject("Frame")
Minimap.GetWidth = function() return 140 end
Minimap.GetHeight = function() return 140 end
Minimap.GetCenter = function() return 500, 400 end
Minimap.GetEffectiveScale = function() return 1 end
_G.GetCursorPosition = function() return 400, 400 end
_G.InCombatLockdown = function() return false end
local openedMap
_G.OpenWorldMap = function(id) openedMap = id end
local criteriaAsked = {}
_G.GetAchievementCriteriaInfoByID = function(ach, crit)
  criteriaAsked[crit] = ach
  return "name", 43, true
end
_G.SlashCmdList = {}
_G.hooksecurefunc = function(t, name, fn)
  local old = t[name]
  t[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
end
_G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) printed[#printed + 1] = t end }

local HYJAL_MAP, HYJAL_ART = 2482, 1997
local WESTFALL = 1436
playerMap, playerX, playerY = nil, 0, 0
local explored = {}
_G.C_Map = {
  GetMapArtID = function(id) if id == HYJAL_MAP then return HYJAL_ART end return nil end,
  GetAreaInfo = function() return nil end,
  GetBestMapForUnit = function() return playerMap end,
  GetPlayerMapPosition = function() return { GetXY = function() return playerX, playerY end } end,
}
_G.C_MapExplorationInfo = {
  GetExploredMapTextures = function(id)
    if id ~= HYJAL_MAP then return {} end
    local out = {}
    for _, e in ipairs(explored) do out[#out + 1] = e end
    return out
  end,
}

local ns = {}
for line in io.lines("Sumu/Sumu.toc") do
  if line:match("%.lua$") then
    local chunk = assert(loadfile("Sumu/" .. line))
    chunk("Sumu", ns)
  end
end

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

local function shownPins()
  local n, list = 0, {}
  for _, f in ipairs(frames) do
    if rawget(f, "sumuEntry") and f._shown then n = n + 1; list[#list + 1] = f end
  end
  return n, list
end

local canvas = newObject("Frame")
local function openMap(mapID)
  local first = not _G.WorldMapFrame
  _G.WorldMapFrame = _G.WorldMapFrame or newObject("Frame")
  WorldMapFrame._shown = false
  WorldMapFrame.GetMapID = function() return mapID end
  WorldMapFrame.GetCanvas = function() return canvas end
  WorldMapFrame.GetCanvasScale = function() return 2 end
  WorldMapFrame.OnMapChanged = WorldMapFrame.OnMapChanged or function() end
  -- The map is load-on-demand: it appears after login, announced by its ADDON_LOADED.
  if first then fire("ADDON_LOADED", "Blizzard_WorldMap") end
  WorldMapFrame:Show()
end

local hyjal = ns.Data and ns.Data.arts[HYJAL_ART]

---------------------------------------------------------------------------
-- Tests
---------------------------------------------------------------------------
test("data covers Mount Hyjal", function()
  assert(hyjal and #hyjal > 0, "no Hyjal overlays")
  for _, e in ipairs(hyjal) do
    assert(e.k:match("^%d+:%d+:%-?%d+:%-?%d+$"), "bad key " .. tostring(e.k))
    assert(e.x > 0 and e.x < 1 and e.y > 0 and e.y < 1, "position outside the map")
    assert(#e.a > 0, "no area ids")
  end
end)

test("loads and initialises saved data", function()
  fire("ADDON_LOADED", "Sumu")
  fire("PLAYER_LOGIN")
  assert(SumuDB and SumuDB.shown == true, "no db")
end)

test("every unexplored overlay gets a marker", function()
  openMap(HYJAL_MAP)
  eq(shownPins(), #hyjal)
end)

test("marker sits on the overlay's position, scaled against the canvas", function()
  local _, pins = shownPins()
  local pin = pins[1]
  local e = pin.sumuEntry
  local p = pin._points
  eq(p[1], "CENTER"); eq(p[3], "TOPLEFT")
  local scale = 0.5 -- 1 / canvas scale
  assert(math.abs(p[4] - e.x * 1002 / scale) < 1e-6, "x")
  assert(math.abs(p[5] + e.y * 668 / scale) < 1e-6, "y")
end)

local function triggerRects()
  for _, f in ipairs(frames) do
    if rawget(f, "sumuTriggers") then
      local n = 0
      for _, t in ipairs(rawget(f, "_textures") or {}) do if t._shown then n = n + 1 end end
      return n, f
    end
  end
  return 0
end

local function rectsOf(list)
  local n = 0
  for _, e in ipairs(list) do n = n + #e.t / 4 end
  return n
end

test("every Hyjal overlay has a trigger area on the map, with its marker inside", function()
  for _, e in ipairs(hyjal) do
    assert(#e.t >= 4 and #e.t % 4 == 0, "no trigger rects for " .. e.k)
    local inside = false
    for i = 1, #e.t, 4 do
      local l, t, r, b = e.t[i], e.t[i + 1], e.t[i + 2], e.t[i + 3]
      assert(0 <= l and l < r and r <= 1 and 0 <= t and t < b and b <= 1, "rect off the map")
      if l <= e.x and e.x <= r and t <= e.y and e.y <= b then inside = true end
    end
    assert(inside, "marker outside the trigger area of " .. e.k)
  end
end)

test("unexplored overlays' trigger areas are drawn as map rectangles", function()
  local n, holder = triggerRects()
  eq(n, rectsOf(hyjal))
  local e = hyjal[1]
  local found = false
  for _, t in ipairs(rawget(holder, "_textures")) do
    local p = t._points
    if t._shown and p[1] == "TOPLEFT" and math.abs(p[4] - e.t[1] * 1002) < 1e-6 and math.abs(p[5] + e.t[2] * 668) < 1e-6 then
      found = true
    end
  end
  assert(found, "no rectangle at the first trigger rect's corner")
end)

test("explored overlay's marker disappears on MAP_EXPLORATION_UPDATED", function()
  local w, h, x, y = hyjal[1].k:match("^(%d+):(%d+):(%-?%d+):(%-?%d+)$")
  explored[1] = { textureWidth = tonumber(w), textureHeight = tonumber(h), offsetX = tonumber(x), offsetY = tonumber(y), fileDataIDs = { 1 } }
  fire("MAP_EXPLORATION_UPDATED")
  local n, pins = shownPins()
  eq(n, #hyjal - 1)
  for _, pin in ipairs(pins) do assert(pin.sumuEntry.k ~= hyjal[1].k, "explored marker still shown") end
end)

test("an explored overlay's trigger area is no longer drawn", function()
  eq(triggerRects(), rectsOf(hyjal) - #hyjal[1].t / 4)
end)

test("hiding markers hides the trigger areas too", function()
  SlashCmdList.SUMU("merkit")
  eq(triggerRects(), 0)
  SlashCmdList.SUMU("merkit")
  eq(triggerRects(), rectsOf(hyjal) - #hyjal[1].t / 4)
end)

test("tooltip names the area, from the client when it knows it", function()
  local _, pins = shownPins()
  C_Map.GetAreaInfo = function() return "Localized" end
  GameTooltip:ClearLines()
  pins[1]._scripts.OnEnter(pins[1])
  eq(GameTooltip._lines[1], "Localized")
  C_Map.GetAreaInfo = function() return nil end
  GameTooltip:ClearLines()
  pins[1]._scripts.OnEnter(pins[1])
  assert(type(GameTooltip._lines[1]) == "string" and not GameTooltip._lines[1]:match("^#"), "fallback name from data")
end)

test("a map without data shows no markers", function()
  openMap(1414)
  eq(shownPins(), 0)
end)

test("/sumu merkit hides and shows markers", function()
  openMap(HYJAL_MAP)
  SlashCmdList.SUMU("merkit")
  eq(SumuDB.shown, false); eq(shownPins(), 0)
  SlashCmdList.SUMU("merkit")
  eq(SumuDB.shown, true); eq(shownPins(), #hyjal - 1)
end)

test("closed map draws nothing", function()
  WorldMapFrame:Hide()
  fire("MAP_EXPLORATION_UPDATED")
  -- markers live on the map canvas, so they hide with it; Refresh must not error.
end)


---------------------------------------------------------------------------
-- Fishing pools
---------------------------------------------------------------------------
local function poolPins()
  local list = {}
  for _, f in ipairs(frames) do
    if rawget(f, "sumuPool") and f._shown then list[#list + 1] = f end
  end
  return list
end

-- A world object under the cursor: the game shows its name in GameTooltip, owned by no addon frame.
local function hoverWorldObject(name, owner)
  GameTooltip:ClearLines()
  GameTooltip._owner = owner or UIParent
  GameTooltipTextLeft1:SetText(name)
  GameTooltip:Show()
end

test("pool data covers Westfall with names", function()
  local spots = ns.Pools and ns.Pools.maps[WESTFALL]
  assert(spots and #spots > 0, "no Westfall pools")
  for _, p in ipairs(spots) do
    assert(p[1] > 0 and p[1] < 1 and p[2] > 0 and p[2] < 1, "pool off the map")
    assert(#p >= 3 and ns.Pools.names[p[3]], "pool without a name")
  end
  assert(ns.Pools.size[WESTFALL][1] > 1000, "no zone size")
end)

test("a zone map shows every pool place of the data", function()
  openMap(WESTFALL)
  local pins = poolPins()
  eq(#pins, #ns.Pools.maps[WESTFALL])
  local p, pos = pins[1].sumuPool, pins[1]._points
  eq(pos[1], "CENTER")
  assert(math.abs(pos[4] - p[1] * 1002 / 0.5) < 1e-6 and math.abs(pos[5] + p[2] * 668 / 0.5) < 1e-6, "pin position")
end)

test("pool tooltip names the kinds of pool that appear there", function()
  local pin = poolPins()[1]
  pin._scripts.OnEnter(pin)
  eq(GameTooltip._lines[1], ns.Pools.names[pin.sumuPool[3]])
  eq(#GameTooltip._lines, #pin.sumuPool - 2)
end)

test("hovering the map's own pins learns nothing", function()
  local pin = poolPins()[1]
  GameTooltipTextLeft1:SetText("Sagefish School")
  pin._scripts.OnEnter(pin)
  eq(next(SumuDB.learned), nil)
end)

test("/sumu parvet hides and shows the pools", function()
  SlashCmdList.SUMU("parvet")
  eq(SumuDB.pools, false); eq(#poolPins(), 0)
  SlashCmdList.SUMU("parvet")
  eq(SumuDB.pools, true); eq(#poolPins(), #ns.Pools.maps[WESTFALL])
end)

test("hiding exploration markers keeps the pools", function()
  SlashCmdList.SUMU("merkit")
  eq(#poolPins(), #ns.Pools.maps[WESTFALL])
  SlashCmdList.SUMU("merkit")
end)

test("a pool seen in the world goes on the map where you stand", function()
  playerMap, playerX, playerY = WESTFALL, 0.02, 0.02
  hoverWorldObject("Firefin Snapper School")
  local learned = SumuDB.learned[WESTFALL]
  assert(learned and #learned == 1, "not learned")
  eq(learned[1][1], 0.02); eq(learned[1][3], "Firefin Snapper School")
  eq(#poolPins(), #ns.Pools.maps[WESTFALL] + 1)
end)

test("a learned pool's tooltip says it was seen", function()
  for _, pin in ipairs(poolPins()) do
    if pin.sumuLearned then
      pin._scripts.OnEnter(pin)
      eq(GameTooltip._lines[1], "Firefin Snapper School")
      eq(GameTooltip._lines[2], "Itse nähty")
      return
    end
  end
  error("no learned pin")
end)

test("the same pool seen again is not added twice", function()
  playerX = 0.021
  hoverWorldObject("Firefin Snapper School")
  eq(#SumuDB.learned[WESTFALL], 1)
end)

test("units, other names and secret names are not learned", function()
  playerX, playerY = 0.5, 0.02
  GameTooltip.GetUnit = function() return "Murloc", "target" end
  hoverWorldObject("Murloc School")
  GameTooltip.GetUnit = nil
  hoverWorldObject("Peacebloom")
  _G.issecretvalue = function() return true end
  hoverWorldObject("Oil Spill")
  _G.issecretvalue = nil
  eq(#SumuDB.learned[WESTFALL], 1)
end)

test("no position (an instance) learns nothing and does not error", function()
  local old = C_Map.GetPlayerMapPosition
  C_Map.GetPlayerMapPosition = function() return nil end
  hoverWorldObject("Oil Spill")
  C_Map.GetPlayerMapPosition = old
  eq(#SumuDB.learned[WESTFALL], 1)
end)

---------------------------------------------------------------------------
-- Legacy panel
---------------------------------------------------------------------------
local function legacyCounts()
  local zones, areas, noOverlay = 0, 0, 0
  for _, cont in ipairs(ns.Data.legacy) do
    for _, z in ipairs(cont.zones) do
      zones = zones + 1
      for _, a in ipairs(z.areas) do
        areas = areas + 1
        if not a.k then noOverlay = noOverlay + 1 end
      end
    end
  end
  return zones, areas, noOverlay
end

local function shownRows()
  local list = {}
  for _, f in ipairs(frames) do
    if rawget(f, "sumuZone") and f._shown then list[#list + 1] = f end
  end
  return list
end

local function rowFor(map)
  for _, r in ipairs(shownRows()) do
    if r.sumuZone.zone.map == map then return r end
  end
end

test("Legacy data: Explore Azeroth's 43 zones and 549 areas", function()
  eq(ns.Data.legacy.achievement, 62053)
  eq(#ns.Data.legacy, 2)
  local zones, areas, noOverlay = legacyCounts()
  eq(zones, 43); eq(areas, 549)
  assert(noOverlay <= 3, "too many areas without an overlay: " .. noOverlay)
end)

test("minimap button exists and left click opens the panel", function()
  local b = _G.SumuMinimapButton
  assert(b, "no minimap button")
  b._scripts.OnClick(b, "LeftButton")
  assert(_G.SumuPanel and SumuPanel:IsShown(), "panel not shown")
end)

test("panel lists unfinished zones with their progress", function()
  local rows = shownRows()
  eq(#rows, 43, "nothing is finished, so every zone is listed")
  local r = rowFor(HYJAL_MAP)
  assert(r, "no Hyjal row")
  eq(r.label:GetText(), "Mount Hyjal")
  eq(r.count:GetText(), "1/9")
end)

test("areas without an overlay come from the achievement criteria", function()
  local asked = 0
  for _ in pairs(criteriaAsked) do asked = asked + 1 end
  local _, _, noOverlay = legacyCounts()
  eq(asked, noOverlay)
end)

test("row tooltip lists the unexplored areas", function()
  local r = rowFor(HYJAL_MAP)
  GameTooltip:ClearLines()
  r._scripts.OnEnter(r)
  eq(GameTooltip._lines[1], "Mount Hyjal")
  eq(#GameTooltip._lines, 1 + 8 + 1, "title, 8 missing areas, click hint")
end)

test("row click opens the world map at the zone", function()
  local r = rowFor(HYJAL_MAP)
  r._scripts.OnClick(r, "LeftButton")
  eq(openedMap, HYJAL_MAP)
end)

test("finishing a zone removes it from the panel", function()
  explored = {}
  for _, e in ipairs(hyjal) do
    local w, h, x, y = e.k:match("^(%d+):(%d+):(%-?%d+):(%-?%d+)$")
    explored[#explored + 1] = { textureWidth = tonumber(w), textureHeight = tonumber(h), offsetX = tonumber(x), offsetY = tonumber(y) }
  end
  fire("MAP_EXPLORATION_UPDATED")
  eq(rowFor(HYJAL_MAP), nil)
  eq(#shownRows(), 42)
end)

test("/sumu toggles the panel, right click toggles markers", function()
  SlashCmdList.SUMU("")
  eq(SumuPanel:IsShown(), false)
  SlashCmdList.SUMU("")
  eq(SumuPanel:IsShown(), true)
  local b = _G.SumuMinimapButton
  b._scripts.OnClick(b, "RightButton")
  eq(SumuDB.shown, false)
  b._scripts.OnClick(b, "RightButton")
  eq(SumuDB.shown, true)
end)

test("panel has a switch for the pools", function()
  local box
  for _, f in ipairs(frames) do if rawget(f, "sumuPoolSwitch") then box = f end end
  assert(box, "no switch")
  box._scripts.OnClick(box)
  eq(SumuDB.pools, false)
  box._scripts.OnClick(box)
  eq(SumuDB.pools, true)
end)

test("addon compartment opens the panel", function()
  SumuPanel:Hide()
  Sumu_OnCompartmentClick()
  eq(SumuPanel:IsShown(), true)
end)

io.write(string.format("%d passed, %d failed\n", passed, failed))
os.exit(failed == 0 and 0 or 1)
