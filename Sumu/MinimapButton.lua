-- A button on the minimap edge: drag it along the edge, click it to open the addon's windows. Display only.
-- The same file ships in Apaja, Lähetti and Sumu; each copy lives in its own addon namespace.
local addonName, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local DEFAULT_ANGLE = 225 -- lower left of the map

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Round maps keep the button on the circle; square ones (GetMinimapShape, set by some UI addons) on the edge.
local function place(b, angle)
  local rad = math.rad(angle)
  local x, y = math.cos(rad), math.sin(rad)
  local w = (Minimap:GetWidth() or 140) / 2 + 5
  local h = (Minimap:GetHeight() or 140) / 2 + 5
  local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
  if shape == "SQUARE" then
    x, y = clamp(x * w * 1.42, -w, w), clamp(y * h * 1.42, -h, h)
  else
    x, y = x * w, y * h
  end
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function cursorAngle()
  local mx, my = Minimap:GetCenter()
  local px, py = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale() or 1
  px, py = px / scale, py / scale
  return math.deg(math.atan2(py - my, px - mx)) % 360
end

-- o = { name, icon, title, settings = table with angle/hide, left = {text, fn}, right = {text, fn} }
function MinimapButton.Create(o)
  if not Minimap or MinimapButton.button then return MinimapButton.button end
  local s = o.settings
  local b = CreateFrame("Button", o.name, Minimap)
  MinimapButton.button, MinimapButton.settings = b, s
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture(o.icon)
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")

  b:SetScript("OnClick", function(_, button)
    local action = button == "RightButton" and o.right or o.left
    if action then action.fn() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(o.title)
    if o.left then GameTooltip:AddLine("Klikkaa: " .. o.left.text, 1, 1, 1) end
    if o.right then GameTooltip:AddLine("Oikea: " .. o.right.text, 1, 1, 1) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local function follow(self)
    s.angle = cursorAngle()
    place(self, s.angle)
  end
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", follow)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    follow(self)
  end)

  place(b, s.angle or DEFAULT_ANGLE)
  b:SetShown(not s.hide)
  return b
end

-- Hide or bring back the button; returns whether it is shown now.
function MinimapButton.Toggle()
  local b, s = MinimapButton.button, MinimapButton.settings
  if not b then return false end
  s.hide = not s.hide
  b:SetShown(not s.hide)
  return not s.hide
end
