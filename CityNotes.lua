-- CityNotes: one free-text notepad per character. Opens on its own when you enter a city and the
-- notepad has text. "City" = any rested area (capitals, inn towns), or only the major cities when the
-- "Only major cities" box is ticked. Open by hand with /cn, /citynotes or the minimap button.

-- Capitals as UiMap IDs (classic numbering), so the check works on any client language.
local CAPITALS = {
  [1453] = true, -- Stormwind City
  [1454] = true, -- Orgrimmar
  [1455] = true, -- Ironforge
  [1456] = true, -- Thunder Bluff
  [1457] = true, -- Darnassus
  [1458] = true, -- Undercity
  [1947] = true, -- The Exodar
  [1954] = true, -- Silvermoon City
  [1955] = true, -- Shattrath City
}

-- UI text: Spanish on esES/esMX clients, English otherwise.
local L = {
  onlyCap = "Only major cities (off: any rested area)",
  click = "Click: open / close",
  drag = "Drag: move",
}
local locale = GetLocale()
if locale == "esES" or locale == "esMX" then
  L = {
    onlyCap = "Solo ciudades principales (desactivado: cualquier zona de descanso)",
    click = "Clic: abrir / cerrar",
    drag = "Arrastrar: mover",
  }
end

local function db()
  CityNotesDB = CityNotesDB or {}
  local d = CityNotesDB
  if d.text == nil then d.text = "" end
  if d.minimapAngle == nil then d.minimapAngle = 200 end
  return d
end

-- Window ------------------------------------------------------------------------------------------

local win, edit, onlyCap

local function build()
  win = CreateFrame("Frame", "CityNotesFrame", UIParent, "BasicFrameTemplateWithInset")
  win:SetSize(360, 300)
  win:SetPoint("CENTER")
  win:SetFrameStrata("DIALOG")
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:SetMovable(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  win:Hide()
  tinsert(UISpecialFrames, "CityNotesFrame") -- Esc closes it

  local title = win.TitleText or win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not win.TitleText then title:SetPoint("TOP", 0, -5) end
  title:SetText("CityNotes")

  local scroll = CreateFrame("ScrollFrame", "CityNotesScroll", win, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, -32)
  scroll:SetPoint("BOTTOMRIGHT", -32, 40)

  edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal)
  edit:SetWidth(310)
  edit:SetHeight(200)
  edit:SetScript("OnEscapePressed", edit.ClearFocus)
  edit:SetScript("OnTextChanged", function(self) db().text = self:GetText() end)
  if ScrollingEdit_OnCursorChanged then -- keeps the cursor line in view while typing
    edit:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
    edit:SetScript("OnUpdate", function(self, el) ScrollingEdit_OnUpdate(self, el, scroll) end)
  end
  scroll:SetScrollChild(edit)
  scroll:EnableMouse(true)
  scroll:SetScript("OnMouseDown", function() edit:SetFocus() end) -- click anywhere in the box to type

  onlyCap = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
  onlyCap:SetSize(24, 24)
  onlyCap:SetPoint("BOTTOMLEFT", 12, 10)
  local label = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", onlyCap, "RIGHT", 2, 0)
  label:SetText(L.onlyCap)
  onlyCap:SetScript("OnClick", function(self) db().capitalsOnly = self:GetChecked() and true or false end)

  win:SetScript("OnShow", function()
    edit:SetText(db().text)
    onlyCap:SetChecked(db().capitalsOnly)
  end)
end

local function show()
  if not win then build() end
  win:Show()
end

local function toggle()
  if win and win:IsShown() then win:Hide() else show() end
end

-- Minimap button (click: open/close, drag: move) -------------------------------------------------

local mm

local function placeMinimap()
  local a = math.rad(db().minimapAngle)
  local r = Minimap:GetWidth() / 2 + 5
  mm:ClearAllPoints()
  mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function buildMinimap()
  mm = CreateFrame("Button", "CityNotesMinimapButton", Minimap)
  mm:SetSize(31, 31)
  mm:SetFrameStrata("MEDIUM")
  mm:SetFrameLevel(8)
  mm:RegisterForClicks("AnyUp")
  mm:RegisterForDrag("LeftButton")
  mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local icon = mm:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  local border = mm:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  mm:SetScript("OnClick", toggle)
  mm:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      db().minimapAngle = math.deg(math.atan2(py / s - my, px / s - mx))
      placeMinimap()
    end)
  end)
  mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  mm:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("CityNotes")
    GameTooltip:AddLine(L.click, 1, 1, 1)
    GameTooltip:AddLine(L.drag, 1, 1, 1)
    GameTooltip:Show()
  end)
  mm:SetScript("OnLeave", GameTooltip_Hide)
  placeMinimap()
end

-- City detection ----------------------------------------------------------------------------------

local inCity = false

local function cityNow()
  if db().capitalsOnly then
    -- Walk up the parents, so a sub-map inside a capital (e.g. Cleft of Shadow) still counts.
    local id = C_Map.GetBestMapForUnit("player")
    for _ = 1, 8 do
      if not id or id == 0 then return false end
      if CAPITALS[id] then return true end
      local info = C_Map.GetMapInfo(id)
      id = info and info.parentMapID
    end
    return false
  end
  return IsResting() and true or false
end

-- Opens only on the step from outside to inside a city, so it doesn't reopen after you close it.
local function check(noOpen)
  local now = cityNow()
  if now and not inCity and not noOpen and db().text:find("%S") then show() end
  inCity = now
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("PLAYER_UPDATE_RESTING")
ev:SetScript("OnEvent", function(_, event, _, isReload)
  if event == "PLAYER_LOGIN" then
    buildMinimap()
  elseif event == "PLAYER_ENTERING_WORLD" then
    check(isReload) -- /reload in a city doesn't reopen the window
  else
    check()
  end
end)

SLASH_CITYNOTES1 = "/cn"
SLASH_CITYNOTES2 = "/citynotes"
SlashCmdList.CITYNOTES = toggle
