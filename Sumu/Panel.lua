-- Legacy exploration window: the zones of Explore Azeroth this character has not finished,
-- one column per continent. Hover a zone for its unexplored areas, click it to open its map.
local addonName, ns = ...
local L = ns.Logic

local Panel = {}
ns.Panel = Panel

local PAD, COL_W, GAP, ROW_H, HEAD_Y = 10, 200, 16, 16, 34
local C = {
  bg = { 0.04, 0.05, 0.07, 0.94 },
  edge = { 0.52, 0.56, 0.62, 1 },  -- fog grey, apart from Apaja's teal
  text = { 0.92, 0.92, 0.9 },
  dim = { 0.58, 0.6, 0.64 },
  hint = { 0.55, 0.8, 0.55 },
}

local SWITCH_H = 22
local panel, title, total, poolSwitch
local columns = {}

local function fs(parent, font, color, justify)
  local f = parent:CreateFontString(nil, "OVERLAY", font)
  if color then f:SetTextColor(color[1], color[2], color[3]) end
  f:SetJustifyH(justify or "LEFT")
  return f
end

local function zoneName(zone)
  if C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, zone.map)
    if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
  end
  return zone.name
end

-- Areas with no overlay on the current map: what the achievement says, nil when it cannot say.
local function criterionDone(achievementID, criteriaID)
  if not GetAchievementCriteriaInfoByID then return nil end
  local ok, _, _, completed = pcall(GetAchievementCriteriaInfoByID, achievementID, criteriaID)
  if not ok or completed == nil then return nil end
  return completed and true or false
end

local function rowEnter(row)
  local z = row.sumuZone
  if not z then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:ClearLines()
  GameTooltip:AddLine(zoneName(z.zone))
  for _, area in ipairs(z.missing) do
    local name = (area.a and area.a[1] and ns.Map.AreaName(area.a[1])) or area.n
    if not area.k and criterionDone(z.zone.achievement, area.c) == nil then name = name .. " (?)" end
    GameTooltip:AddLine(name, 1, 1, 1)
  end
  GameTooltip:AddLine("Klikkaa: avaa kartta", C.hint[1], C.hint[2], C.hint[3])
  GameTooltip:Show()
end

local function rowClick(row)
  if row.sumuZone then ns.Map.Open(row.sumuZone.zone.map) end
end

local function createRow(col)
  local b = CreateFrame("Button", nil, panel)
  b:SetSize(COL_W, ROW_H)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.06)
  b.count = fs(b, "GameFontHighlightSmall", C.dim, "RIGHT")
  b.count:SetPoint("RIGHT", -2, 0)
  b.count:SetWidth(44)
  b.label = fs(b, "GameFontHighlightSmall", C.text)
  b.label:SetPoint("LEFT", 2, 0)
  b.label:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
  b:SetScript("OnEnter", rowEnter)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", rowClick)
  col.rows[#col.rows + 1] = b
  return b
end

local function createColumn(i)
  local x = PAD + (i - 1) * (COL_W + GAP)
  local col = { rows = {}, x = x }
  col.name = fs(panel, "GameFontNormalSmall")
  col.name:SetPoint("TOPLEFT", panel, "TOPLEFT", x + 2, -HEAD_Y)
  col.done = fs(panel, "GameFontDisableSmall", C.dim, "RIGHT")
  col.done:SetPoint("TOPRIGHT", panel, "TOPLEFT", x + COL_W - 2, -HEAD_Y)
  col.empty = fs(panel, "GameFontDisableSmall", C.dim)
  col.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", x + 2, -(HEAD_Y + 18))
  col.empty:SetText("Kaikki tutkittu")
  columns[i] = col
  return col
end

local function create()
  panel = CreateFrame("Frame", "SumuPanel", UIParent, "BackdropTemplate")
  panel:SetSize(PAD * 2 + COL_W * 2 + GAP, 200)
  panel:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  panel:SetFrameStrata("HIGH")
  panel:SetClampedToScreen(true)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", panel.StartMoving)
  panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
  if panel.SetBackdrop then
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    panel:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], C.bg[4])
    panel:SetBackdropBorderColor(C.edge[1], C.edge[2], C.edge[3], C.edge[4])
  end
  panel:Hide()
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "SumuPanel") end

  local icon = panel:CreateTexture(nil, "ARTWORK")
  icon:SetSize(16, 16)
  icon:SetPoint("TOPLEFT", PAD, -PAD + 1)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  title = fs(panel, "GameFontNormal")
  title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
  title:SetText("Sumu · Explore Azeroth")
  total = fs(panel, "GameFontDisableSmall", C.dim, "RIGHT")
  total:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -30, -PAD - 2)
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetScale(0.7)
  close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)

  poolSwitch = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  poolSwitch.sumuPoolSwitch = true
  poolSwitch:SetSize(20, 20)
  poolSwitch:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PAD - 2, PAD - 4)
  poolSwitch:SetScript("OnClick", function() ns.TogglePools() end)
  local label = fs(panel, "GameFontHighlightSmall", C.text)
  label:SetPoint("LEFT", poolSwitch, "RIGHT", 2, 0)
  label:SetText("Kalaparvet kartalla")

  panel:SetScript("OnShow", function() Panel.Refresh() end)
end

function Panel.Refresh()
  if not (panel and panel:IsShown()) then return end
  local s = L.Summary(ns.Data.legacy, ns.Map.ExploredFor, criterionDone)
  total:SetText(string.format("%d/%d aluetta", s.done, s.total))
  local tallest = 0
  for i, cont in ipairs(s) do
    local col = columns[i] or createColumn(i)
    col.name:SetText(cont.name)
    col.done:SetText(string.format("%d/%d valmis", cont.finished, cont.zones))
    col.empty:SetShown(#cont.open == 0)
    for n, z in ipairs(cont.open) do
      local row = col.rows[n] or createRow(col)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", panel, "TOPLEFT", col.x, -(HEAD_Y + 14 + (n - 1) * ROW_H))
      row.sumuZone = z
      row.label:SetText(zoneName(z.zone))
      row.count:SetText(z.done .. "/" .. z.total)
      local c = z.done == 0 and C.dim or C.text
      row.count:SetTextColor(c[1], c[2], c[3])
      row:Show()
    end
    for n = #cont.open + 1, #col.rows do
      col.rows[n].sumuZone = nil
      col.rows[n]:Hide()
    end
    tallest = math.max(tallest, math.max(#cont.open, 1))
  end
  poolSwitch:SetChecked(ns.db.pools and true or false)
  panel:SetHeight(HEAD_Y + 14 + tallest * ROW_H + PAD + 4 + SWITCH_H)
  if GameTooltip:IsShown() and GameTooltip.GetOwner then
    local owner = GameTooltip:GetOwner()
    if owner and rawget(owner, "sumuZone") then rowEnter(owner) end
  end
end

function Panel.Toggle()
  if not panel then create() end
  if panel:IsShown() then panel:Hide() else panel:Show() end
end
