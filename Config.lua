--[[---------------------------------------------------------------------------
  TankWatch - Config.lua
  Das Einstellungsfenster. Oeffnen mit /tw oder ueber [Menü] am Balken.

  Fuenf Reiter:
    Allgemein  Gesamtgroesse, Breite, Fixieren, Reichweite, Zuruecksetzen
    Leben      Lebenstext (Prozent, Aktuell / Max, beides, Defizit), Farbe
    Auren      Groesse und Anzahl von Debuffs und Buffs, Filter
    Tanks      Tank-Quellen und die manuelle Liste
    Extras     Ressourcenbalken, Ziel des Tanks, grosse Verteidigungs-Icons

  Das Fenster ist ein gewoehnlicher, ungeschuetzter Frame und laesst sich
  jederzeit oeffnen. Jede Aenderung geht ueber TW:Set(). Dort wird
  entschieden, ob sie sofort wirkt oder (im Kampf) bis nach dem Kampf wartet.

  Alle Bedienelemente sind aus einfachen Grundbausteinen gebaut (Frame,
  Button, Slider, Textur). Es werden keine Blizzard-Vorlagen fuer
  Optionsfenster benutzt, damit ein Patch am Optionsmenue des Spiels dieses
  Fenster nicht bricht.
-----------------------------------------------------------------------------]]

local _, TW = ...
local Loc = TW.Loc

local FONT = STANDARD_TEXT_FONT

local WINDOW_WIDTH  = 384
local WINDOW_HEIGHT = 352
local PADDING       = 16
local CONTENT_WIDTH = WINDOW_WIDTH - 2 * PADDING
local MANUAL_ROWS   = 5

local GOLD  = { 1.00, 0.82, 0.00 }
local MUTED = { 0.65, 0.65, 0.68 }

local window
local controls = {}        -- alles, was sich aus den Einstellungen neu fuellt
local panels, tabs = {}, {}

-------------------------------------------------------------------------------
-- Grundbausteine
-------------------------------------------------------------------------------
local function NewText(parent, size, color)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, size or 11, "")
    if color then
        text:SetTextColor(color[1], color[2], color[3])
    else
        text:SetTextColor(1, 1, 1)
    end
    text:SetJustifyH("LEFT")
    return text
end

local function NewFill(parent, layer, sublevel, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer, nil, sublevel or 0)
    texture:SetColorTexture(r, g, b, a)
    return texture
end

-- Setzt ein Element unter das vorherige im Reiter.
local function Place(panel, frame, height, gap)
    frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -panel.cursor)
    panel.cursor = panel.cursor + height + (gap or 8)
end

-- Schlichter Knopf. selected = hervorgehoben (fuer Reiter und Auswahl).
local function NewButton(parent, label, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height or 20)

    button.ground = NewFill(button, "BACKGROUND", 0, 1, 1, 1, 0.08)
    button.ground:SetAllPoints(button)

    local glow = NewFill(button, "HIGHLIGHT", 0, 1, 1, 1, 0.12)
    glow:SetAllPoints(button)

    button.text = NewText(button, 11)
    button.text:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.text:SetJustifyH("CENTER")
    button.text:SetText(label)

    function button:SetSelected(selected)
        if selected then
            self.ground:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.22)
            self.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        else
            self.ground:SetColorTexture(1, 1, 1, 0.08)
            self.text:SetTextColor(1, 1, 1)
        end
    end

    button:SetScript("OnClick", onClick)
    return button
end

-------------------------------------------------------------------------------
-- Bedienelemente. Jedes bekommt eine Funktion Refresh(), die den aktuellen
-- Wert aus TW.db anzeigt.
-------------------------------------------------------------------------------

-- Schieberegler mit Beschriftung links und Wert rechts.
local function AddSlider(panel, label, key, minimum, maximum, step, formatValue)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(CONTENT_WIDTH, 30)
    Place(panel, row, 30)

    local title = NewText(row, 11)
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    title:SetText(label)

    local value = NewText(row, 11, GOLD)
    value:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    value:SetJustifyH("RIGHT")

    local slider = CreateFrame("Slider", nil, row)
    slider:SetOrientation("HORIZONTAL")
    slider:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    slider:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    slider:SetHeight(14)
    slider:EnableMouse(true)
    slider:SetMinMaxValues(minimum, maximum)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end

    local track = NewFill(slider, "BACKGROUND", 0, 1, 1, 1, 0.12)
    track:SetPoint("LEFT", slider, "LEFT", 0, 0)
    track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    track:SetHeight(4)

    local thumb = NewFill(slider, "OVERLAY", 0, GOLD[1], GOLD[2], GOLD[3], 1)
    thumb:SetSize(8, 14)
    slider:SetThumbTexture(thumb)

    local refreshing = false
    slider:SetScript("OnValueChanged", function(_, raw)
        if refreshing then
            return
        end
        -- Auf die Schrittweite runden; TW:Set begrenzt und speichert.
        local rounded = math.floor(raw / step + 0.5) * step
        TW:Set(key, rounded)
        value:SetText(formatValue(TW.db[key]))
    end)

    function row:Refresh()
        refreshing = true
        slider:SetValue(TW.db[key])
        refreshing = false
        value:SetText(formatValue(TW.db[key]))
    end
    controls[#controls + 1] = row
    return row
end

-- Ankreuzfeld.
local function AddCheck(panel, label, key)
    local button = CreateFrame("Button", nil, panel)
    button:SetSize(CONTENT_WIDTH, 18)
    Place(panel, button, 18, 6)

    local frame = NewFill(button, "BACKGROUND", 0, 1, 1, 1, 0.30)
    frame:SetSize(14, 14)
    frame:SetPoint("LEFT", button, "LEFT", 0, 0)

    local inner = NewFill(button, "BACKGROUND", 1, 0.08, 0.08, 0.09, 1)
    inner:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    inner:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)

    local mark = NewFill(button, "ARTWORK", 0, GOLD[1], GOLD[2], GOLD[3], 1)
    mark:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)

    local glow = NewFill(button, "HIGHLIGHT", 0, 1, 1, 1, 0.06)
    glow:SetAllPoints(button)

    local title = NewText(button, 11)
    title:SetPoint("LEFT", frame, "RIGHT", 7, 0)
    title:SetText(label)

    button:SetScript("OnClick", function()
        TW:Set(key, not TW.db[key])
        button:Refresh()
    end)

    function button:Refresh()
        mark:SetShown(TW.db[key] and true or false)
    end
    controls[#controls + 1] = button
    return button
end

-- Auswahl aus mehreren Moeglichkeiten als Knopfreihe.
-- options = { { wert, "Beschriftung" }, ... }
local function AddChoice(panel, label, key, options)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(CONTENT_WIDTH, 40)
    Place(panel, row, 40, 10)

    local title = NewText(row, 11)
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    title:SetText(label)

    local gap = 3
    local width = (CONTENT_WIDTH - gap * (#options - 1)) / #options
    local buttons = {}
    for index, option in ipairs(options) do
        local button = NewButton(row, option[2], width, 20, function()
            TW:Set(key, option[1])
            row:Refresh()
        end)
        button:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", (index - 1) * (width + gap), 0)
        button.value = option[1]
        buttons[index] = button
    end

    function row:Refresh()
        for _, button in ipairs(buttons) do
            button:SetSelected(TW.db[key] == button.value)
        end
    end
    controls[#controls + 1] = row
    return row
end

-- Kleine graue Erlaeuterung.
local function AddHint(panel, text, height)
    local hint = NewText(panel, 10, MUTED)
    hint:SetWidth(CONTENT_WIDTH)
    hint:SetWordWrap(true)
    hint:SetText(text)
    Place(panel, hint, height or 12, 8)
    return hint
end

local function AddHeading(panel, text)
    local heading = NewText(panel, 11, GOLD)
    heading:SetText(text)
    Place(panel, heading, 12, 6)
    return heading
end

-- Zwei Knoepfe nebeneinander.
local function AddButtonRow(panel, leftLabel, leftClick, rightLabel, rightClick)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(CONTENT_WIDTH, 22)
    Place(panel, row, 22)
    local width = (CONTENT_WIDTH - 6) / 2
    local left = NewButton(row, leftLabel, width, 22, leftClick)
    left:SetPoint("LEFT", row, "LEFT", 0, 0)
    local right = NewButton(row, rightLabel, width, 22, rightClick)
    right:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    return row
end

-------------------------------------------------------------------------------
-- Anzeigeformate fuer die Regler
-------------------------------------------------------------------------------
local function AsPercent(value)
    return ("%d%%"):format(math.floor(value * 100 + 0.5))
end

local function AsPixels(value)
    return ("%d px"):format(value)
end

local function AsCount(value)
    return ("%d"):format(value)
end

-------------------------------------------------------------------------------
-- Reiter
-------------------------------------------------------------------------------
local function BuildGeneral(panel)
    AddSlider(panel, Loc["Gesamtgröße"], "scale", TW.LIMITS.scale[1], TW.LIMITS.scale[2], 0.05, AsPercent)
    AddSlider(panel, Loc["Breite"], "width", TW.LIMITS.width[1], TW.LIMITS.width[2], 5, AsPixels)
    AddCheck(panel, Loc["Menübalken ausblenden (fixieren)"], "locked")
    AddCheck(panel, Loc["Tank außer Reichweite abdunkeln"], "rangeFade")
    panel.cursor = panel.cursor + 6
    AddButtonRow(panel,
        Loc["Position zurücksetzen"], function()
            TW:ResetPosition()
            TW:Print(Loc["Position und Größe zurückgesetzt."])
        end,
        Loc["Alles zurücksetzen"], function()
            TW:ResetAll()
            TW:Print(Loc["Alle Einstellungen zurückgesetzt. Die manuelle Tankliste bleibt erhalten."])
        end)
    AddHint(panel, Loc["Verschieben: den Menübalken über der Leiste ziehen. Ist er ausgeblendet, das Häkchen bei \"fixieren\" entfernen."], 24)
end

local function BuildHealth(panel)
    AddChoice(panel, Loc["Lebenstext"], "hpFormat", {
        { "percent", Loc["Prozent"] },
        { "curmax",  Loc["Akt. / Max"] },
        { "both",    Loc["Beides"] },
        { "deficit", Loc["Defizit"] },
    })
    AddCheck(panel, Loc["Zahlen kürzen (10,2k statt 10.234)"], "abbreviate")
    AddHint(panel, Loc["\"Beides\" braucht Platz. Wird der Name abgeschnitten, unter Allgemein die Breite erhöhen."], 24)
    AddChoice(panel, Loc["Balkenfarbe"], "barColor", {
        { "green",  Loc["Grün"] },
        { "class",  Loc["Klassenfarbe"] },
        { "health", Loc["Nach Leben"] },
    })
    AddHint(panel, Loc["\"Nach Leben\": Grün bei vollem Leben, über Gelb zu Rot."], 12)
end

local function BuildAuras(panel)
    AddSlider(panel, Loc["Debuff-Größe"], "debuffSize", TW.LIMITS.debuffSize[1], TW.LIMITS.debuffSize[2], 1, AsPixels)
    AddSlider(panel, Loc["Debuffs (Anzahl)"], "maxDebuffs", TW.LIMITS.maxDebuffs[1], TW.LIMITS.maxDebuffs[2], 1, AsCount)
    AddSlider(panel, Loc["Buff-Größe"], "buffSize", TW.LIMITS.buffSize[1], TW.LIMITS.buffSize[2], 1, AsPixels)
    AddSlider(panel, Loc["Buffs (Anzahl)"], "maxBuffs", TW.LIMITS.maxBuffs[1], TW.LIMITS.maxBuffs[2], 1, AsCount)
    AddCheck(panel, Loc["Buffs anzeigen"], "showBuffs")
    AddCheck(panel, Loc["Nur Debuffs, die ich bannen kann"], "dispelOnly")
    AddCheck(panel, Loc["Nur meine eigenen Buffs"], "ownBuffsOnly")
    AddHint(panel, Loc["Jede Art bleibt in einer Reihe: Es erscheinen höchstens so viele Icons, wie in die Breite passen."], 24)
end

local function BuildTanks(panel)
    AddHeading(panel, Loc["Automatisch erkennen"])
    AddCheck(panel, Loc["Raid-Zuweisung \"Main Tank\""], "useMainTank")
    AddCheck(panel, Loc["Gruppenrolle Tank"], "useRole")
    panel.cursor = panel.cursor + 6
    AddHeading(panel, Loc["Manuell hinzugefügt"])

    -- Liste der manuellen Namen mit je einem Knopf zum Entfernen.
    local list = CreateFrame("Frame", nil, panel)
    list:SetSize(CONTENT_WIDTH, MANUAL_ROWS * 20)
    Place(panel, list, MANUAL_ROWS * 20)

    local empty = NewText(list, 10, MUTED)
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -3)
    empty:SetWidth(CONTENT_WIDTH)
    empty:SetWordWrap(true)
    empty:SetText(Loc["Noch niemand. Tank anvisieren und \"Ziel hinzufügen\" klicken. Solo testen: sich selbst anvisieren."])

    local rows = {}
    for index = 1, MANUAL_ROWS do
        local row = CreateFrame("Frame", nil, list)
        row:SetSize(CONTENT_WIDTH, 18)
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(index - 1) * 20)

        local ground = NewFill(row, "BACKGROUND", 0, 1, 1, 1, 0.05)
        ground:SetAllPoints(row)

        row.name = NewText(row, 11)
        row.name:SetPoint("LEFT", row, "LEFT", 6, 0)

        row.remove = NewButton(row, "x", 18, 18, function()
            if row.entry then
                TW:RemoveManual(row.entry)
            end
        end)
        row.remove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        rows[index] = row
    end

    function list:Refresh()
        local names = TW.db.manual
        empty:SetShown(#names == 0)
        for index, row in ipairs(rows) do
            local entry = names[index]
            row.entry = entry
            if entry and index == MANUAL_ROWS and #names > MANUAL_ROWS then
                -- Letzte Zeile zeigt an, dass es weitere Eintraege gibt.
                row.entry = nil
                row.name:SetText((Loc["... und %d weitere (/tw remove Name)"]):format(#names - MANUAL_ROWS + 1))
                row.remove:Hide()
                row:Show()
            elseif entry then
                row.name:SetText(entry)
                row.remove:Show()
                row:Show()
            else
                row:Hide()
            end
        end
    end
    controls[#controls + 1] = list

    AddButtonRow(panel,
        Loc["Ziel hinzufügen"], function() TW:AddManual() end,
        Loc["Liste leeren"], function() TW:ClearManual() end)
end

local function BuildExtras(panel)
    AddCheck(panel, Loc["Ressourcenbalken (Wut / Mana) unter dem Leben"], "showPower")
    panel.cursor = panel.cursor + 6
    AddCheck(panel, Loc["Ziel des Tanks anzeigen (rechts neben der Leiste)"], "showTarget")
    AddSlider(panel, Loc["Breite des Ziel-Frames"], "targetWidth", TW.LIMITS.targetWidth[1], TW.LIMITS.targetWidth[2], 5, AsPixels)
    panel.cursor = panel.cursor + 6
    AddCheck(panel, Loc["Große Verteidigungs-Cooldowns (links neben der Leiste)"], "showDefensives")
    AddSlider(panel, Loc["Größe der Verteidigungs-Icons"], "defSize", TW.LIMITS.defSize[1], TW.LIMITS.defSize[2], 1, AsPixels)
    AddHint(panel, Loc["Welche Zauber als großer Verteidigungs-Cooldown zählen, legt das Spiel fest. Gezeigt werden eigene des Tanks und Schutzzauber, die andere auf ihn wirken."], 36)
    AddHint(panel, Loc["Das Ziel-Frame ist eine reine Anzeige und nicht anklickbar."], 12)
end

local TAB_DEFINITIONS = {
    { Loc["Allgemein"], BuildGeneral },
    { Loc["Leben"],     BuildHealth },
    { Loc["Auren"],     BuildAuras },
    { Loc["Tanks"],     BuildTanks },
    { Loc["Extras"],    BuildExtras },
}

local function ShowTab(index)
    for i, panel in ipairs(panels) do
        panel:SetShown(i == index)
        tabs[i]:SetSelected(i == index)
    end
end

-------------------------------------------------------------------------------
-- Fenster
-------------------------------------------------------------------------------
local function BuildWindow()
    window = CreateFrame("Frame", "TankWatchConfig", UIParent)
    window:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    window:Hide()

    -- Escape schliesst das Fenster.
    if UISpecialFrames then
        tinsert(UISpecialFrames, "TankWatchConfig")
    end

    local border = NewFill(window, "BACKGROUND", 0, 0, 0, 0, 0.95)
    border:SetAllPoints(window)
    local ground = NewFill(window, "BACKGROUND", 1, 0.10, 0.10, 0.12, 0.97)
    ground:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -1)
    ground:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -1, 1)

    local title = NewText(window, 13, GOLD)
    title:SetPoint("TOPLEFT", window, "TOPLEFT", PADDING, -12)
    title:SetText("TankWatch")

    local subtitle = NewText(window, 11, MUTED)
    subtitle:SetPoint("LEFT", title, "RIGHT", 8, 0)
    subtitle:SetText(Loc["Einstellungen"])

    local close = NewButton(window, "x", 20, 20, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -8, -8)

    -- Reiter
    local gap = 3
    local tabWidth = (CONTENT_WIDTH - gap * (#TAB_DEFINITIONS - 1)) / #TAB_DEFINITIONS
    for index, definition in ipairs(TAB_DEFINITIONS) do
        local tab = NewButton(window, definition[1], tabWidth, 22, function() ShowTab(index) end)
        tab:SetPoint("TOPLEFT", window, "TOPLEFT", PADDING + (index - 1) * (tabWidth + gap), -36)
        tabs[index] = tab

        local panel = CreateFrame("Frame", nil, window)
        panel:SetPoint("TOPLEFT", window, "TOPLEFT", PADDING, -70)
        panel:SetSize(CONTENT_WIDTH, WINDOW_HEIGHT - 70 - 30)
        panel.cursor = 0
        definition[2](panel)
        panels[index] = panel
    end

    local footer = NewText(window, 10, MUTED)
    footer:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", PADDING, 10)
    footer:SetText(Loc["Im Kampf: Größen und Layout werden erst danach übernommen."])

    ShowTab(1)
end

-------------------------------------------------------------------------------
-- Schnittstelle fuer die anderen Dateien
-------------------------------------------------------------------------------

-- Alle Bedienelemente auf den Stand der Einstellungen bringen.
function TW:RefreshConfig()
    if not window or not window:IsShown() then
        return
    end
    for _, control in ipairs(controls) do
        control:Refresh()
    end
end

function TW:ToggleConfig()
    if not window then
        BuildWindow()
    end
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        self:RefreshConfig()
    end
end
