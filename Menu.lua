--[[---------------------------------------------------------------------------
  TankWatch - Menu.lua
  Der Menuebalken ueber der Tankleiste. Sichtbar, solange entsperrt ist.

     +--------------------------------------------------+
     | TankWatch                  [-] [+]  [Menü] [Fix] |
     +--------------------------------------------------+

    * Balken mit der linken Maustaste ziehen  = verschieben
    * [-] und [+] oder Mausrad auf dem Balken = kleiner / groesser
    * [Menü]                                  = Einstellungsfenster (auch /tw)
    * [Fix]                                   = fixieren, Balken ausblenden
    * /tw unlock holt den Balken zurueck

  Der Anker traegt geschuetzte Kinder (die Tank-Frames). Deshalb sind
  Verschieben und Skalieren im Kampf gesperrt; der Balken sagt dann Bescheid
  und holt die Groessenaenderung nach dem Kampf nach.
-----------------------------------------------------------------------------]]

local _, TW = ...
local Loc = TW.Loc
local L = TW.L

local FONT = STANDARD_TEXT_FONT
local HANDLE_HEIGHT = 20

local handle, ghost
local dragging = false

-------------------------------------------------------------------------------
-- Verschieben
-------------------------------------------------------------------------------
local function StartDragging()
    if InCombatLockdown() then
        TW:Print(Loc["Verschieben geht nur außerhalb des Kampfes."])
        return
    end
    dragging = true
    TW.anchor:StartMoving()
end

function TW:StopDragging()
    if not dragging then
        return
    end
    dragging = false
    self.anchor:StopMovingOrSizing()
    -- Der Client soll die Position nicht selbst speichern; das macht TankWatchDB.
    self.anchor:SetUserPlaced(false)
    self:SavePosition()
    -- Einheitlich neu verankern (obere linke Ecke).
    self:AfterCombat("position", function() self:ApplyPosition() end, true)
end

-------------------------------------------------------------------------------
-- Bausteine
-------------------------------------------------------------------------------
local function MakeButton(parent, text, width, tooltip, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, HANDLE_HEIGHT - 6)

    local ground = button:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(button)
    ground:SetColorTexture(1, 1, 1, 0.10)

    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints(button)
    glow:SetColorTexture(1, 1, 1, 0.18)

    local label = button:CreateFontString(nil, "OVERLAY")
    label:SetFont(FONT, 11, "")
    label:SetPoint("CENTER", button, "CENTER", 0, 0)
    label:SetText(text)
    button.label = label

    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

-------------------------------------------------------------------------------
-- Anzeige aktualisieren
-------------------------------------------------------------------------------

-- Breite von Balken und Platzhalter an die Frame-Breite anpassen.
function TW:LayoutMenu()
    if handle then
        handle:SetWidth(L.width)
        ghost:SetSize(L.width, L.barHeight)
    end
end

function TW:SetLocked(locked)
    locked = locked and true or false
    self.db.locked = locked
    if locked then
        self:StopDragging()
    end
    if handle then
        handle:SetShown(not locked)
        ghost:SetShown(not locked)
    end
    self:RefreshConfig()
end

-------------------------------------------------------------------------------
-- Aufbau (einmal beim Login, nach BuildFrames)
-------------------------------------------------------------------------------
function TW:BuildMenu()
    if handle then
        return
    end
    local anchor = self.anchor

    -- Menuebalken direkt ueber dem ersten Tank-Frame. Er ist ein Kind des
    -- Ankers und skaliert mit.
    handle = CreateFrame("Frame", "TankWatchHandle", anchor)
    handle:SetSize(L.width, HANDLE_HEIGHT)
    handle:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
    handle:SetFrameStrata("MEDIUM")
    handle:EnableMouse(true)
    handle:EnableMouseWheel(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", StartDragging)
    handle:SetScript("OnDragStop", function() TW:StopDragging() end)
    handle:SetScript("OnHide", function() TW:StopDragging() end)
    handle:SetScript("OnMouseWheel", function(_, delta) TW:StepScale(delta) end)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("TankWatch", 1, 0.82, 0)
        GameTooltip:AddLine(Loc["Ziehen: verschieben"], 1, 1, 1)
        GameTooltip:AddLine(Loc["Mausrad oder - / +: kleiner, größer"], 1, 1, 1)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local ground = handle:CreateTexture(nil, "BACKGROUND", nil, 0)
    ground:SetAllPoints(handle)
    ground:SetColorTexture(0, 0, 0, 0.9)

    local fill = handle:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetPoint("TOPLEFT", handle, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", handle, "BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(0.14, 0.14, 0.16, 1)

    local title = handle:CreateFontString(nil, "OVERLAY")
    title:SetFont(FONT, 11, "")
    title:SetPoint("LEFT", handle, "LEFT", 6, 0)
    title:SetTextColor(1, 0.82, 0)
    title:SetText("TankWatch")

    -- Von rechts nach links: [Fix] [Menü] [+] [-]
    local lockButton = MakeButton(handle, Loc["Fix"], 28, Loc["Fixieren und Balken ausblenden (/tw unlock holt ihn zurück)"], function()
        TW:SetLocked(true)
        TW:Print(Loc["Fixiert. Mit /tw unlock wieder verschieben, mit /tw die Einstellungen öffnen."])
    end)
    lockButton:SetPoint("RIGHT", handle, "RIGHT", -3, 0)

    local menuButton = MakeButton(handle, Loc["Menü"], 36, Loc["Einstellungen öffnen (auch /tw)"], function()
        TW:ToggleConfig()
    end)
    menuButton:SetPoint("RIGHT", lockButton, "LEFT", -3, 0)

    local plusButton = MakeButton(handle, "+", 16, Loc["Größer"], function() TW:StepScale(1) end)
    plusButton:SetPoint("RIGHT", menuButton, "LEFT", -6, 0)

    local minusButton = MakeButton(handle, "-", 16, Loc["Kleiner"], function() TW:StepScale(-1) end)
    minusButton:SetPoint("RIGHT", plusButton, "LEFT", -2, 0)

    -- Platzhalter: zeigt beim Platzieren, wo der erste Tank erscheint.
    -- Liegt hinter den echten Frames und faengt keine Klicks ab.
    ghost = CreateFrame("Frame", nil, anchor)
    ghost:SetFrameStrata("BACKGROUND")
    ghost:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    ghost:SetSize(L.width, L.barHeight)

    local ghostGround = ghost:CreateTexture(nil, "BACKGROUND")
    ghostGround:SetAllPoints(ghost)
    ghostGround:SetColorTexture(1, 1, 1, 0.08)

    local ghostText = ghost:CreateFontString(nil, "OVERLAY")
    ghostText:SetFont(FONT, 10, "")
    ghostText:SetPoint("CENTER", ghost, "CENTER", 0, 0)
    ghostText:SetTextColor(1, 1, 1, 0.45)
    ghostText:SetText(Loc["Hier erscheinen die Tanks"])

    self.handle = handle
end
