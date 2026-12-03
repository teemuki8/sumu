-- Events, saved settings, the minimap button and the /sumu command.
local addonName, ns = ...

local frame = CreateFrame("Frame")
local handlers = {}

local function say(text) print("|cff9aa3b0Sumu|r: " .. text) end

local function toggleMarkers()
  ns.db.shown = not ns.db.shown
  ns.Map.Refresh()
  say(ns.db.shown and "kartan merkit näkyvissä" or "kartan merkit piilossa")
end

local function togglePools()
  ns.db.pools = not ns.db.pools
  ns.Map.Refresh()
  ns.Panel.Refresh()
  say(ns.db.pools and "kalaparvet näkyvissä" or "kalaparvet piilossa")
end
ns.TogglePools = togglePools

function handlers.ADDON_LOADED(name)
  if name ~= addonName then return end
  SumuDB = type(SumuDB) == "table" and SumuDB or {}
  if SumuDB.shown == nil then SumuDB.shown = true end
  if SumuDB.pools == nil then SumuDB.pools = true end
  SumuDB.learned = type(SumuDB.learned) == "table" and SumuDB.learned or {}
  SumuDB.minimap = type(SumuDB.minimap) == "table" and SumuDB.minimap or {}
  ns.db = SumuDB
end

function handlers.PLAYER_LOGIN()
  ns.Map.Init()
  ns.MinimapButton.Create({
    name = "SumuMinimapButton", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", title = "Sumu",
    settings = ns.db.minimap,
    left = { text = "tutkimattomat alueet", fn = ns.Panel.Toggle },
    right = { text = "kartan merkit päälle/pois", fn = toggleMarkers },
  })
end

-- The game paints a newly explored overlay; its marker and its panel count follow.
handlers.MAP_EXPLORATION_UPDATED = function()
  ns.Map.Refresh()
  ns.Panel.Refresh()
end
handlers.ZONE_CHANGED = handlers.MAP_EXPLORATION_UPDATED
handlers.ZONE_CHANGED_NEW_AREA = handlers.MAP_EXPLORATION_UPDATED
handlers.CRITERIA_UPDATE = function() ns.Panel.Refresh() end

frame:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if fn then fn(...) end
end)
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end

SLASH_SUMU1 = "/sumu"
SlashCmdList.SUMU = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "merkit" then
    toggleMarkers()
  elseif msg == "parvet" then
    togglePools()
  elseif msg == "nappi" then
    local shown = ns.MinimapButton.Toggle()
    say(shown and "minimap-nappi näkyvissä" or "minimap-nappi piilossa, /sumu nappi tuo takaisin")
  elseif msg == "" then
    ns.Panel.Toggle()
  else
    say("/sumu – tutkimattomat alueet, /sumu merkit – kartan merkit, /sumu parvet – kalaparvet, /sumu nappi – minimap-nappi")
  end
end

function Sumu_OnCompartmentClick()
  ns.Panel.Toggle()
end
