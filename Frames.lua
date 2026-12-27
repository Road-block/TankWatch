--[[---------------------------------------------------------------------------
  TankWatch - Frames.lua
  Die Tank-Frames selbst: Anker, zwei sichere Gruppen-Header und das Aussehen
  eines einzelnen Tank-Frames (Label, Name, Lebensbalken, Status, Marker).

  Aufbau
    TankWatchAnchor            normaler Frame; traegt Position und Skalierung
     +- TankWatchHeaderAuto    SecureGroupHeader: Main-Tank-Zuweisung ODER Rolle TANK
     +- TankWatchHeaderManual  SecureGroupHeader: manuell hinzugefuegte Namen

  Warum SecureGroupHeader?
  Der Header ist Blizzard-Code und darf seine Kinder auch im Kampf neu
  zuordnen. Wechselt also mitten im Kampf ein Tank oder aendert sich die
  Raid-Reihenfolge, zeigen die Frames sofort die richtige Einheit und bleiben
  anklickbar. Eigener Addon-Code duerfte das im Kampf nicht.

  Die Kinder sind SecureUnitButtons mit dem Attribut "unit". Dadurch
  funktionieren Linksklick (anvisieren), Rechtsklick (Einheitenmenue) und
  Mouseover-Makros ohne weiteres Zutun.
-----------------------------------------------------------------------------]]

local _, TW = ...
local Loc = TW.Loc
local L = TW.L
local issecret = TW.issecret

local WHITE = "Interface\\Buttons\\WHITE8x8"
local FONT  = STANDARD_TEXT_FONT
local MARKER_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"

-- Farben (r, g, b)
local COLOR_HEALTH   = { 0.20, 0.62, 0.32 }  -- ruhiges Gruen
local COLOR_INACTIVE = { 0.32, 0.32, 0.34 }  -- tot oder offline
local COLOR_TRACK    = { 0.09, 0.09, 0.10 }  -- leerer Teil des Balkens
local COLOR_TAG      = { 0.14, 0.14, 0.16 }  -- Feld hinter "MT1"
local COLOR_GOLD     = { 1.00, 0.82, 0.00 }

local MARKER_SIZE     = 14
local OUT_OF_RANGE    = 0.45  -- Deckkraft ausser Reichweite
local TARGET_INTERVAL = 0.25  -- Sekunden zwischen zwei Aktualisierungen der Ziel-Frames

-- Farben des Ressourcenbalkens nach Ressourcenart (etwas heller als Standard,
-- damit der schmale Balken lesbar bleibt).
local POWER_COLORS = {
    MANA   = { 0.25, 0.50, 1.00 },
    RAGE   = { 0.90, 0.20, 0.20 },
    ENERGY = { 1.00, 0.90, 0.30 },
    FOCUS  = { 1.00, 0.55, 0.25 },
}
local COLOR_POWER_OTHER  = { 0.55, 0.55, 0.60 }
local COLOR_TARGET_OTHER = { 0.75, 0.25, 0.25 }

-- Breite des Textfeldes rechts im Balken, je nach Format. Fest vorgegeben,
-- weil der Text secret sein kann und sich nichts an seiner tatsaechlichen
-- Breite ausrichten darf. Mindestens so breit, dass "OFFLINE" passt.
local TEXT_WIDTH = { percent = 56, curmax = 96, both = 138, deficit = 60 }

-- Kurve fuer UnitHealthPercent: rechnet 0..1 clientseitig in 0..100 um.
local PERCENT_CURVE = CurveConstants and CurveConstants.ScaleTo100

local anchor, headerAuto, headerManual

-------------------------------------------------------------------------------
-- Kleine Helfer
-------------------------------------------------------------------------------
local function ForEachChild(header, fn)
    local index = 1
    while true do
        local child = header:GetAttribute("child" .. index)
        if not child then
            break
        end
        fn(child, index)
        index = index + 1
    end
end

local function ForEachButton(fn)
    if headerAuto then
        ForEachChild(headerAuto, fn)
    end
    if headerManual then
        ForEachChild(headerManual, fn)
    end
end

-- Setzt ein Attribut nur, wenn es sich wirklich aendert. Jede Aenderung
-- laesst den Header seine Kinder neu aufbauen.
local function SetAttributeIfChanged(frame, name, value)
    if frame:GetAttribute(name) ~= value then
        frame:SetAttribute(name, value)
    end
end

-------------------------------------------------------------------------------
-- Lebenstext
-- Die Werte bleiben die ganze Zeit im Client: Blizzards Funktionen liefern
-- sie (ggf. secret), kuerzen sie und schreiben sie in den Text. Das Addon
-- rechnet nicht damit. Alle hier benutzten Funktionen sind laut Blizzards
-- API-Dokumentation fuer Secrets aus Addon-Code freigegeben:
--   AbbreviateNumbers, BreakUpLargeNumbers, UnitHealthPercent (mit Kurve),
--   FontString:SetFormattedText.
-------------------------------------------------------------------------------
local function Number(value)
    if TW.db.abbreviate then
        return AbbreviateNumbers(value)   -- z. B. 10,2k
    end
    return BreakUpLargeNumbers(value)     -- z. B. 10.234
end

local WRITERS = {
    percent = function(text, unit)
        text:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, PERCENT_CURVE))
    end,
    curmax = function(text, unit)
        text:SetFormattedText("%s / %s", Number(UnitHealth(unit)), Number(UnitHealthMax(unit)))
    end,
    both = function(text, unit)
        text:SetFormattedText("%s / %s  %.0f%%", Number(UnitHealth(unit)), Number(UnitHealthMax(unit)),
            UnitHealthPercent(unit, true, PERCENT_CURVE))
    end,
    deficit = function(text, unit)
        text:SetFormattedText("-%s", Number(UnitHealthMissing(unit)))
    end,
}

local function WriteHealthText(button)
    local unit = button.unit
    local format = TW.db.hpFormat
    local ok = pcall(WRITERS[format] or WRITERS.percent, button.percent, unit)
    if not ok and format ~= "percent" then
        ok = pcall(WRITERS.percent, button.percent, unit) -- Rueckfall 1: Prozent
    end
    if not ok then
        button.percent:SetText("")                        -- Rueckfall 2: nur der Balken
    end
end

-------------------------------------------------------------------------------
-- Balkenfarbe: fest Gruen, Klassenfarbe oder nach Leben (Gruen -> Gelb -> Rot)
-------------------------------------------------------------------------------
local healthCurve -- nil = noch nicht versucht, false = nicht verfuegbar

local function BuildHealthCurve()
    local curve = C_CurveUtil.CreateColorCurve()
    if curve.SetType and Enum and Enum.LuaCurveType then
        curve:SetType(Enum.LuaCurveType.Linear)
    end
    curve:AddPoint(0.0, CreateColor(0.85, 0.20, 0.20, 1))
    curve:AddPoint(0.5, CreateColor(0.90, 0.75, 0.15, 1))
    curve:AddPoint(1.0, CreateColor(COLOR_HEALTH[1], COLOR_HEALTH[2], COLOR_HEALTH[3], 1))
    return curve
end

local function GetHealthCurve()
    if healthCurve == nil then
        local ok, curve = pcall(BuildHealthCurve)
        healthCurve = (ok and curve) or false
    end
    return healthCurve or nil
end

-- Der Client wertet die Kurve mit dem (ggf. geheimen) Lebensanteil aus und
-- liefert eine Farbe, die direkt an den Balken geht.
local function WriteHealthColor(bar, unit, curve)
    local color = UnitHealthPercent(unit, true, curve)
    bar:SetStatusBarColor(color:GetRGB())
end

local function ApplyBarColor(button)
    local bar = button.health
    if button.inactive then
        bar:SetStatusBarColor(COLOR_INACTIVE[1], COLOR_INACTIVE[2], COLOR_INACTIVE[3])
        return
    end
    local mode = TW.db.barColor
    if mode == "class" and button.classColor then
        local color = button.classColor
        bar:SetStatusBarColor(color.r, color.g, color.b)
        return
    end
    if mode == "health" then
        local curve = GetHealthCurve()
        if curve and pcall(WriteHealthColor, bar, button.unit, curve) then
            return
        end
    end
    bar:SetStatusBarColor(COLOR_HEALTH[1], COLOR_HEALTH[2], COLOR_HEALTH[3])
end

-------------------------------------------------------------------------------
-- Anzeige eines Tank-Frames aktualisieren
-------------------------------------------------------------------------------
local function UpdateHealth(button)
    local unit = button.unit
    if not unit then
        return
    end
    -- Rohwerte direkt in den Balken. Keine Rechnung, kein Vergleich.
    button.health:SetMinMaxValues(0, UnitHealthMax(unit))
    button.health:SetValue(UnitHealth(unit))
    ApplyBarColor(button)

    if not button.inactive then -- sonst bleibt das Statuswort stehen
        WriteHealthText(button)
    end
end

local function UpdateStatus(button)
    local unit = button.unit
    if not unit then
        return
    end
    local connected = UnitIsConnected(unit)
    local dead      = UnitIsDeadOrGhost(unit)
    local ghost     = UnitIsGhost(unit)

    local word
    -- Sollte einer dieser Werte secret sein, wird er nicht ausgewertet.
    if not issecret(connected) and connected == false then
        word = "OFFLINE"
    elseif not issecret(dead) and dead then
        word = (not issecret(ghost) and ghost) and Loc["GEIST"] or Loc["TOT"]
    end

    button.inactive = word ~= nil
    if word then
        button.percent:SetText(word)
        button.percent:SetTextColor(1, 0.35, 0.30)
    else
        button.percent:SetTextColor(1, 1, 1)
    end
    UpdateHealth(button)
end

local function UpdateName(button)
    local unit = button.unit
    if not unit then
        return
    end
    local name = UnitName(unit)
    if issecret(name) then
        button.name:SetText(name)      -- SetText nimmt Secrets an
    else
        button.name:SetText(name or "")
    end

    local _, classFile = UnitClass(unit)
    local color = (not issecret(classFile)) and classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    button.classColor = color or nil
    if color then
        button.name:SetTextColor(color.r, color.g, color.b)
    else
        button.name:SetTextColor(1, 1, 1)
    end
end

-- Die Marker-Textur ist ein 4x4-Raster; Zelle 1..8 = Stern..Totenkopf.
-- Blizzards eigenes Zielframe setzt den Marker auf genau diesem Weg.
local MARKER_ROWS    = RAID_TARGET_TEXTURE_ROWS or 4
local MARKER_COLUMNS = RAID_TARGET_TEXTURE_COLUMNS or 4

local function WriteMarker(texture, index)
    texture:SetSpriteSheetCell(index, MARKER_ROWS, MARKER_COLUMNS)
end

local function UpdateMarker(button)
    local unit = button.unit
    if not unit then
        return
    end
    local index = GetRaidTargetIndex(unit)
    local show = false
    -- Ist der Wert secret, geht er unbesehen an die Textur (die Funktion
    -- nimmt Secrets an). Nur ein lesbarer Wert wird auf "vorhanden" geprueft.
    if issecret(index) or index then
        show = pcall(WriteMarker, button.marker, index)
    end
    button.marker:SetShown(show)
end

-- Ausser Reichweite: Leiste und Icons halbtransparent.
-- UnitInRange liefert im Kampf geheime Wahrheitswerte. SetAlphaFromBoolean
-- nimmt sie an und waehlt die Deckkraft im Client.
local function WriteRangeAlpha(region, inRange)
    region:SetAlphaFromBoolean(inRange, 1, OUT_OF_RANGE)
end

local function SetPlainAlpha(button, alpha)
    button.card:SetAlpha(alpha)
    if button.auraContainer then
        pcall(button.auraContainer.SetAlpha, button.auraContainer, alpha)
    end
end

local function UpdateRange(button)
    local unit = button.unit
    if not unit then
        return
    end
    if not TW.db.rangeFade or unit == "player" or button.isSelf then
        SetPlainAlpha(button, 1)
        return
    end
    local inRange, checked = UnitInRange(unit)
    -- Lesbar und "nicht pruefbar" (z. B. andere Zone): voll anzeigen.
    if not issecret(checked) and not checked then
        SetPlainAlpha(button, 1)
        return
    end
    if not pcall(WriteRangeAlpha, button.card, inRange) then
        SetPlainAlpha(button, 1)
        return
    end
    if button.auraContainer then
        pcall(WriteRangeAlpha, button.auraContainer, inRange)
    end
end

-------------------------------------------------------------------------------
-- Ressourcenbalken (Wut, Mana, Energie) unter dem Lebensbalken
-------------------------------------------------------------------------------
local function UpdatePowerColor(button)
    local unit = button.unit
    if not unit or not TW.db.showPower then
        return
    end
    local _, token = UnitPowerType(unit)
    local color = (not issecret(token)) and token and POWER_COLORS[token]
    if not color and not issecret(token) and token and PowerBarColor and PowerBarColor[token] then
        local info = PowerBarColor[token]
        if info.r then
            button.power:SetStatusBarColor(info.r, info.g, info.b)
            return
        end
    end
    color = color or COLOR_POWER_OTHER
    button.power:SetStatusBarColor(color[1], color[2], color[3])
end

local function UpdatePower(button)
    local unit = button.unit
    if not unit or not TW.db.showPower then
        return
    end
    -- Rohwerte direkt in den Balken, wie beim Leben.
    button.power:SetMinMaxValues(0, UnitPowerMax(unit))
    button.power:SetValue(UnitPower(unit))
end

-------------------------------------------------------------------------------
-- Ziel des Tanks: kleines Frame rechts neben der Leiste (nur Anzeige).
-- Fuer Einheiten wie "raid3target" meldet der Client keine Lebens-Ereignisse.
-- Der Zielwechsel kommt ueber UNIT_TARGET; das Leben des Ziels wird in einem
-- gemeinsamen Takt (TARGET_INTERVAL) nachgefuehrt.
-------------------------------------------------------------------------------
local function WriteSelectionColor(bar, unit)
    -- Farbe wie beim Anvisieren im Spiel: rot feindlich, gelb neutral, gruen freundlich.
    local r, g, b = UnitSelectionColor(unit)
    bar:SetStatusBarColor(r, g, b)
end

local function UpdateTarget(button)
    local frame = button.target
    local unit = button.unit
    if not unit or not TW.db.showTarget then
        frame:Hide()
        return
    end
    local targetUnit = unit .. "target"
    local exists = UnitExists(targetUnit)
    -- Nur ein lesbares "nein" blendet das Frame aus.
    if not issecret(exists) and not exists then
        frame:Hide()
        return
    end
    frame:Show()

    local name = UnitName(targetUnit)
    if issecret(name) then
        frame.name:SetText(name)
    else
        frame.name:SetText(name or "")
    end

    frame.bar:SetMinMaxValues(0, UnitHealthMax(targetUnit))
    frame.bar:SetValue(UnitHealth(targetUnit))
    if not (UnitSelectionColor and pcall(WriteSelectionColor, frame.bar, targetUnit)) then
        frame.bar:SetStatusBarColor(COLOR_TARGET_OTHER[1], COLOR_TARGET_OTHER[2], COLOR_TARGET_OTHER[3])
    end

    local index = GetRaidTargetIndex(targetUnit)
    local show = false
    if issecret(index) or index then
        show = pcall(WriteMarker, frame.marker, index)
    end
    frame.marker:SetShown(show)
end

local function UpdateAll(button)
    if not button.unit then
        return
    end
    UpdateName(button)
    UpdateStatus(button) -- ruft UpdateHealth mit auf
    UpdateMarker(button)
    UpdateRange(button)
    UpdatePowerColor(button)
    UpdatePower(button)
    UpdateTarget(button)
end

-------------------------------------------------------------------------------
-- Ereignisse pro Tank-Frame (nur fuer die jeweils angezeigte Einheit)
-------------------------------------------------------------------------------
local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_CONNECTION", "UNIT_FLAGS", "UNIT_NAME_UPDATE",
    "UNIT_IN_RANGE_UPDATE",
    "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_TARGET",
}

local function OnUnitEvent(watcher, event)
    local button = watcher.button
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        UpdateStatus(button) -- Tod und Wiederbelebung kommen ueber UNIT_HEALTH
    elseif event == "UNIT_CONNECTION" or event == "UNIT_FLAGS" then
        UpdateStatus(button)
        UpdateRange(button)
    elseif event == "UNIT_NAME_UPDATE" then
        UpdateName(button)
    elseif event == "UNIT_IN_RANGE_UPDATE" then
        UpdateRange(button)
    elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        UpdatePower(button)
    elseif event == "UNIT_DISPLAYPOWER" then
        UpdatePowerColor(button) -- z. B. Druide wechselt die Gestalt
        UpdatePower(button)
    elseif event == "UNIT_TARGET" then
        UpdateTarget(button)
    end
end

-- Wird aufgerufen, wenn der Header einem Frame eine (andere) Einheit zuweist.
-- Das passiert auch im Kampf. Hier wird nichts Geschuetztes veraendert.
local function OnUnitChanged(button)
    local unit = button:GetAttribute("unit")
    button.unit = unit

    local watcher = button.watcher
    watcher:UnregisterAllEvents()
    if unit then
        for _, event in ipairs(UNIT_EVENTS) do
            pcall(watcher.RegisterUnitEvent, watcher, event, unit)
        end
        -- Ist das mein eigenes Frame? Dann nie abdunkeln. Nur merken, wenn
        -- der Vergleich lesbar ist.
        local same = UnitIsUnit(unit, "player")
        if issecret(same) then
            button.isSelf = nil
        else
            button.isSelf = same and true or false
        end
        TW.Auras:SetUnit(button, unit)
        UpdateAll(button)
    end
    TW:RefreshLabels()
end

-------------------------------------------------------------------------------
-- Aussehen eines Tank-Frames
--
--            {Marker}
--             +----+----------------------------------+  +-------------+
--  [Def][Def] |MT1 | Name                 10,2k / 12k |  | Ziel-Name   |
--             |    | ==== Ressource ================  |  +-------------+
--             +----+----------------------------------+
--             [Debuff][Debuff][Debuff] ...                 <- Reihe 1
--             [Buff][Buff][Buff][Buff] ...                 <- Reihe 2
--
--  Def  = grosse Verteidigungs-Cooldowns (links, siehe Auras.lua)
--  Ziel = was der Tank gerade angreift (rechts, nur Anzeige)
-------------------------------------------------------------------------------

-- Anzeige-Einstellungen auf ein Frame anwenden: Textbreiten, Ressourcen-
-- balken, Ziel-Frame. Beruehrt nur ungeschuetzte Kinder und darf deshalb
-- auch im Kampf laufen.
local function LayoutTexts(button)
    local db = TW.db
    local width = TEXT_WIDTH[db.hpFormat] or TEXT_WIDTH.percent
    button.percent:SetWidth(width)
    button.name:ClearAllPoints()
    button.name:SetPoint("LEFT", button.health, "LEFT", 5, 0)
    button.name:SetPoint("RIGHT", button.health, "RIGHT", -(5 + width + 4), 0)

    -- Mit Ressourcenbalken endet der Lebensbalken etwas hoeher.
    local lift = db.showPower and (L.powerHeight + 1) or 0
    button.health:ClearAllPoints()
    button.health:SetPoint("TOPLEFT", button.tag, "TOPRIGHT", 1, 0)
    button.health:SetPoint("BOTTOMRIGHT", button.card, "BOTTOMRIGHT", -1, 1 + lift)
    button.power:SetShown(db.showPower and true or false)

    button.target:SetWidth(db.targetWidth)
end

local function StyleUnitButton(button)
    -- Die Leiste belegt nur den oberen Teil des Buttons. Darunter liegt der
    -- reservierte Platz fuer die Icon-Reihen.
    local card = CreateFrame("Frame", nil, button)
    card:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    card:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
    card:SetHeight(L.barHeight)

    -- Schwarzer Grund: ergibt 1 Pixel Rahmen um Label und Balken.
    local ground = card:CreateTexture(nil, "BACKGROUND", nil, 0)
    ground:SetAllPoints(card)
    ground:SetColorTexture(0, 0, 0, 0.9)

    -- Feld "MT1"
    local tag = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    tag:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    tag:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    tag:SetWidth(L.tagWidth)
    tag:SetColorTexture(COLOR_TAG[1], COLOR_TAG[2], COLOR_TAG[3], 1)

    local label = card:CreateFontString(nil, "OVERLAY")
    label:SetFont(FONT, 10, "")
    label:SetPoint("CENTER", tag, "CENTER", 0, 0)
    label:SetTextColor(COLOR_GOLD[1], COLOR_GOLD[2], COLOR_GOLD[3])
    label:SetText("MT")

    -- Lebensbalken, flach und ohne Verzierung
    local health = CreateFrame("StatusBar", nil, card)
    health:SetPoint("TOPLEFT", tag, "TOPRIGHT", 1, 0)
    health:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1) -- endgueltig in LayoutTexts
    health:SetStatusBarTexture(WHITE)
    health:SetStatusBarColor(COLOR_HEALTH[1], COLOR_HEALTH[2], COLOR_HEALTH[3])
    health:SetMinMaxValues(0, 1)
    health:SetValue(1)

    local track = health:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(health)
    track:SetColorTexture(COLOR_TRACK[1], COLOR_TRACK[2], COLOR_TRACK[3], 1)

    -- Lebenstext bzw. Statuswort, rechtsbuendig in fester Breite
    local percent = health:CreateFontString(nil, "OVERLAY")
    percent:SetFont(FONT, 11, "")
    percent:SetShadowColor(0, 0, 0, 1)
    percent:SetShadowOffset(1, -1)
    percent:SetPoint("RIGHT", health, "RIGHT", -5, 0)
    percent:SetJustifyH("RIGHT")
    percent:SetWordWrap(false)

    -- Name in Klassenfarbe, wird bei Platzmangel abgeschnitten
    local name = health:CreateFontString(nil, "OVERLAY")
    name:SetFont(FONT, 11, "")
    name:SetShadowColor(0, 0, 0, 1)
    name:SetShadowOffset(1, -1)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)

    -- Raid-Marker sitzt auf der oberen linken Ecke und kostet keinen Platz
    -- im Balken.
    local marker = health:CreateTexture(nil, "OVERLAY", nil, 6)
    marker:SetSize(MARKER_SIZE, MARKER_SIZE)
    marker:SetPoint("CENTER", card, "TOPLEFT", 3, -3)
    marker:SetTexture(MARKER_TEXTURE)
    marker:Hide()

    -- Aufhellung, wenn die Maus ueber der Leiste ist
    local glow = health:CreateTexture(nil, "OVERLAY", nil, 7)
    glow:SetAllPoints(card)
    glow:SetColorTexture(1, 1, 1, 0.10)
    glow:Hide()
    button:HookScript("OnEnter", function() glow:Show() end)
    button:HookScript("OnLeave", function() glow:Hide() end)

    -- Ressourcenbalken: schmaler Streifen am unteren Rand der Leiste
    local power = CreateFrame("StatusBar", nil, card)
    power:SetPoint("BOTTOMLEFT", tag, "BOTTOMRIGHT", 1, 0)
    power:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
    power:SetHeight(L.powerHeight)
    power:SetStatusBarTexture(WHITE)
    power:SetStatusBarColor(COLOR_POWER_OTHER[1], COLOR_POWER_OTHER[2], COLOR_POWER_OTHER[3])
    power:SetMinMaxValues(0, 1)
    power:SetValue(0)

    local powerTrack = power:CreateTexture(nil, "BACKGROUND")
    powerTrack:SetAllPoints(power)
    powerTrack:SetColorTexture(COLOR_TRACK[1], COLOR_TRACK[2], COLOR_TRACK[3], 1)

    -- Ziel des Tanks: eigenes kleines Frame rechts neben der Leiste.
    -- Haengt am Button (nicht an der Leiste), damit es beim Abdunkeln ausser
    -- Reichweite voll sichtbar bleibt.
    local target = CreateFrame("Frame", nil, button)
    target:SetPoint("TOPLEFT", card, "TOPRIGHT", L.sideGap, 0)
    target:SetSize(TW.db.targetWidth, L.barHeight)
    target:Hide()

    local targetGround = target:CreateTexture(nil, "BACKGROUND", nil, 0)
    targetGround:SetAllPoints(target)
    targetGround:SetColorTexture(0, 0, 0, 0.9)

    local targetBar = CreateFrame("StatusBar", nil, target)
    targetBar:SetPoint("TOPLEFT", target, "TOPLEFT", 1, -1)
    targetBar:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", -1, 1)
    targetBar:SetStatusBarTexture(WHITE)
    targetBar:SetStatusBarColor(COLOR_TARGET_OTHER[1], COLOR_TARGET_OTHER[2], COLOR_TARGET_OTHER[3])
    targetBar:SetMinMaxValues(0, 1)
    targetBar:SetValue(1)

    local targetTrack = targetBar:CreateTexture(nil, "BACKGROUND")
    targetTrack:SetAllPoints(targetBar)
    targetTrack:SetColorTexture(COLOR_TRACK[1], COLOR_TRACK[2], COLOR_TRACK[3], 1)

    local targetName = targetBar:CreateFontString(nil, "OVERLAY")
    targetName:SetFont(FONT, 10, "")
    targetName:SetShadowColor(0, 0, 0, 1)
    targetName:SetShadowOffset(1, -1)
    targetName:SetPoint("LEFT", targetBar, "LEFT", 4, 0)
    targetName:SetPoint("RIGHT", targetBar, "RIGHT", -4, 0)
    targetName:SetJustifyH("LEFT")
    targetName:SetWordWrap(false)

    local targetMarker = targetBar:CreateTexture(nil, "OVERLAY", nil, 6)
    targetMarker:SetSize(MARKER_SIZE, MARKER_SIZE)
    targetMarker:SetPoint("CENTER", target, "TOPRIGHT", -3, -3)
    targetMarker:SetTexture(MARKER_TEXTURE)
    targetMarker:Hide()

    target.bar, target.name, target.marker = targetBar, targetName, targetMarker

    button.card, button.tag, button.label, button.health = card, tag, label, health
    button.percent, button.marker, button.name = percent, marker, name
    button.power, button.target = power, target
    LayoutTexts(button)
end

-------------------------------------------------------------------------------
-- Ein neues Kind eines Headers einrichten.
-- Kann auch im Kampf laufen (wenn der Header ein weiteres Frame braucht).
-- Alles Geschuetzte wird darum ueber die Warteschlange erledigt.
-------------------------------------------------------------------------------
local buttonCount = 0

function TW:InitUnitButton(button, header)
    if not button or button.twInit then
        return
    end
    button.twInit = true
    button.header = header
    buttonCount = buttonCount + 1
    local id = buttonCount

    StyleUnitButton(button)

    -- Eigener, ungeschuetzter Ereignis-Empfaenger pro Frame.
    local watcher = CreateFrame("Frame", nil, button)
    watcher.button = button
    watcher:SetScript("OnEvent", OnUnitEvent)
    button.watcher = watcher

    -- Buff-/Debuff-Leiste und grosse Verteidigungs-Icons
    self.Auras:Attach(button)
    self.Auras:AttachDefensives(button)

    -- Der Header setzt das Attribut "unit". Darauf reagieren.
    button:HookScript("OnAttributeChanged", function(self, name)
        if name == "unit" then
            OnUnitChanged(self)
        end
    end)

    -- Geschuetzte Feineinstellungen. Entsteht das Frame im Kampf, werden sie
    -- nach dem Kampf nachgeholt. Linksklick funktioniert schon vorher.
    self:AfterCombat("button" .. id, function()
        button:RegisterForClicks("AnyUp")
        -- Klickflaeche auf die Leiste begrenzen; der Platz unter der Leiste
        -- soll Klicks in die Spielwelt nicht abfangen.
        button:SetHitRectInsets(0, 0, 0, L.reserve)
    end, true)

    -- Click-Casting-Addons (z. B. Clique) lesen diese Tabelle.
    ClickCastFrames = ClickCastFrames or {}
    ClickCastFrames[button] = true

    OnUnitChanged(button)
end

-- Sicherheitsnetz: richtet Kinder ein, die der Header erzeugt hat, ohne dass
-- der Rueckruf aus dem Einrichtungs-Schnipsel ankam.
function TW:ScanChildren()
    if headerAuto then
        ForEachChild(headerAuto, function(child) self:InitUnitButton(child, headerAuto) end)
    end
    if headerManual then
        ForEachChild(headerManual, function(child) self:InitUnitButton(child, headerManual) end)
    end
end

-------------------------------------------------------------------------------
-- Beschriftung MT1, MT2, ... in Anzeigereihenfolge
-------------------------------------------------------------------------------
function TW:RefreshLabels()
    local number = 0
    local function NumberHeader(header)
        if not header or not header:IsShown() then
            return
        end
        ForEachChild(header, function(child)
            if child.label and child:GetAttribute("unit") then
                number = number + 1
                child.label:SetText("MT" .. number)
            end
        end)
    end
    NumberHeader(headerAuto)
    NumberHeader(headerManual)
end

function TW:RefreshMarkers()
    ForEachButton(function(child)
        if child.twInit then
            UpdateMarker(child)
        end
    end)
end

function TW:RefreshAll()
    ForEachButton(function(child)
        if child.twInit then
            UpdateAll(child)
        end
    end)
    self:RefreshLabels()
end

-- Anzeige-Einstellungen (Textformat, Farbe, Reichweite) uebernehmen.
-- Beruehrt nichts Geschuetztes und wirkt deshalb sofort, auch im Kampf.
function TW:ApplyDisplay()
    ForEachButton(function(child)
        if child.twInit then
            LayoutTexts(child)
        end
    end)
    self:UpdateTargetTicker()
    self:RefreshAll()
end

-- Gemeinsamer Takt fuer alle Ziel-Frames. Laeuft nur, solange die Funktion
-- eingeschaltet ist. Das Leben der Tanks selbst bleibt rein ereignisgesteuert.
local targetTicker

local function RefreshTargets()
    ForEachButton(function(child)
        if child.twInit and child.unit then
            UpdateTarget(child)
        end
    end)
end

function TW:UpdateTargetTicker()
    local wanted = self.db.showTarget and true or false
    if wanted and not targetTicker then
        if C_Timer and C_Timer.NewTicker then
            targetTicker = C_Timer.NewTicker(TARGET_INTERVAL, RefreshTargets)
        end
    elseif not wanted and targetTicker then
        targetTicker:Cancel()
        targetTicker = nil
    end
end

-------------------------------------------------------------------------------
-- Tank-Quellen auf die Header anwenden (nur ausserhalb des Kampfes)
-------------------------------------------------------------------------------
function TW:ApplySourcesNow()
    if not headerAuto then
        return
    end
    local db = self.db

    -- Quelle 1 und 2 in EINEM Header: Mit "roleFilter" (ohne groupFilter)
    -- zeigt der Header jeden, der die Zuweisung MAINTANK ODER die Rolle TANK
    -- hat. Dadurch erscheint niemand doppelt.
    local tokens = {}
    if db.useMainTank then
        tokens[#tokens + 1] = "MAINTANK"
    end
    if db.useRole then
        tokens[#tokens + 1] = "TANK"
    end
    if #tokens > 0 then
        SetAttributeIfChanged(headerAuto, "roleFilter", table.concat(tokens, ","))
        headerAuto:Show()
    else
        -- Ohne Filter wuerde der Header die ganze Gruppe zeigen: ausblenden.
        headerAuto:Hide()
        headerAuto:SetHeight(0.1)
    end

    -- Quelle 3: manuelle Namen, sortiert in der Reihenfolge des Hinzufuegens.
    local names = self:EffectiveManualList()
    if #names > 0 then
        SetAttributeIfChanged(headerManual, "nameList", table.concat(names, ","))
        headerManual:Show()
    else
        headerManual:Hide()
    end

    self:ScanChildren()
    self:RefreshAll()
end

function TW:ApplySources()
    self:AfterCombat("sources", function() self:ApplySourcesNow() end)
end

-------------------------------------------------------------------------------
-- Position und Groesse
-- Gespeichert wird die obere linke Ecke in Bildschirm-Einheiten (db.x, db.y).
-- Beim Skalieren bleibt diese Ecke an ihrem Platz.
-------------------------------------------------------------------------------
function TW:ApplyPosition()
    if not anchor then
        return
    end
    local db = self.db
    if type(db.x) ~= "number" or type(db.y) ~= "number" then
        db.x = 80 -- links bleibt Platz fuer die Verteidigungs-Icons
        db.y = math.max(200, (UIParent:GetHeight() or 768) - 260)
    end
    local scale = db.scale
    anchor:SetScale(scale)
    anchor:ClearAllPoints()
    -- Versatz durch die Skalierung teilen: SetPoint rechnet in den
    -- (skalierten) Einheiten des Ankers.
    anchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x / scale, db.y / scale)
end

-- Nach dem Ziehen: aktuelle Ecke merken.
function TW:SavePosition()
    if not anchor then
        return
    end
    local left, top = anchor:GetLeft(), anchor:GetTop()
    if left and top then
        local scale = anchor:GetScale()
        self.db.x = left * scale
        self.db.y = top * scale
    end
end

-------------------------------------------------------------------------------
-- Layout: Breite, Icon-Groessen und -Anzahl uebernehmen.
-- Aendert Groessen geschuetzter Frames, laeuft daher nur ausserhalb des
-- Kampfes (TW:Set stellt die Aufgabe sonst in die Warteschlange).
-------------------------------------------------------------------------------

-- Dieser Schnipsel laeuft in Blizzards geschuetzter Umgebung fuer jedes neu
-- erzeugte Kind. Er darf Groesse und Attribute setzen, auch im Kampf.
--   *type1 = Linksklick visiert die Einheit an
--   *type2 = Rechtsklick oeffnet das Einheitenmenue
-- Danach ruft er (ungeschuetzt) InitChild auf, um das Aussehen zu bauen.
local function BuildInitSnippet()
    return ([[
    self:SetWidth(%d)
    self:SetHeight(%d)
    self:SetAttribute("*type1", "target")
    self:SetAttribute("*type2", "togglemenu")
    self:GetParent():CallMethod("InitChild", self:GetName())
]]):format(L.width, L.stride)
end

function TW:ApplyLayout()
    if not anchor then
        return
    end
    self:RecalcLayout()
    anchor:SetWidth(L.width)

    -- Bestehende Frames anpassen.
    ForEachButton(function(child)
        child:SetWidth(L.width)
        child:SetHeight(L.stride)
        child:SetHitRectInsets(0, 0, 0, L.reserve)
        if child.twInit then
            LayoutTexts(child)
            self.Auras:ApplyLayout(child)
        end
    end)

    -- Neue Kinder sollen gleich die neue Groesse bekommen. Das geaenderte
    -- Attribut laesst die Header ausserdem ihre Liste neu anordnen.
    local snippet = BuildInitSnippet()
    SetAttributeIfChanged(headerAuto, "initialConfigFunction", snippet)
    SetAttributeIfChanged(headerManual, "initialConfigFunction", snippet)

    if self.LayoutMenu then
        self:LayoutMenu()
    end
    self:RefreshAll()
end

-------------------------------------------------------------------------------
-- Aufbau (einmal beim Login)
-------------------------------------------------------------------------------
local function CreateHeader(name)
    local header = CreateFrame("Frame", name, anchor, "SecureGroupHeaderTemplate")
    header:SetSize(L.width, 0.1)

    -- Alle Attribute setzen, solange der Header noch versteckt ist. So baut
    -- er seine Kinder erst beim Show() einmal auf.
    header:SetAttribute("template", "SecureUnitButtonTemplate")
    header:SetAttribute("templateType", "Button")
    header:SetAttribute("point", "TOP")      -- Kinder wachsen nach unten
    header:SetAttribute("yOffset", 0)        -- Abstand steckt in der Kindhoehe
    header:SetAttribute("showRaid", true)
    header:SetAttribute("showParty", true)
    header:SetAttribute("showPlayer", true)  -- auch man selbst kann Tank sein
    header:SetAttribute("initialConfigFunction", BuildInitSnippet())

    -- Ziel des Rueckrufs aus dem Einrichtungs-Schnipsel.
    header.InitChild = function(self, childName)
        local child = childName and _G[childName]
        if child then
            TW:InitUnitButton(child, self)
        end
    end
    return header
end

function TW:BuildFrames()
    if anchor then
        return
    end

    -- Der Anker ist nur ein Bezugspunkt (1 Pixel hoch). Er wird verschoben
    -- und skaliert; alles andere haengt an ihm.
    anchor = CreateFrame("Frame", "TankWatchAnchor", UIParent)
    anchor:SetSize(L.width, 1)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:SetFrameStrata("LOW")
    self.anchor = anchor

    headerAuto = CreateHeader("TankWatchHeaderAuto")
    headerAuto:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)

    headerManual = CreateHeader("TankWatchHeaderManual")
    headerManual:SetPoint("TOPLEFT", headerAuto, "BOTTOMLEFT", 0, 0)
    headerManual:SetAttribute("showSolo", true)        -- solo testbar: sich selbst hinzufuegen
    headerManual:SetAttribute("sortMethod", "NAMELIST") -- Reihenfolge wie hinzugefuegt

    self.headerAuto, self.headerManual = headerAuto, headerManual
    self:UpdateTargetTicker()
end
