--[[---------------------------------------------------------------------------
  TankWatch - Core.lua
  Grundgeruest: Einstellungen, Layout-Berechnung, Kampf-Warteschlange,
  Tank-Quellen, Slash-Befehle und die zentrale Ereignisverteilung.

  Client: World of Warcraft: Forever (Interface 16001, moderner 12.x-Unterbau).

  Wichtige Regeln, an die sich das ganze Addon haelt:
    * Secret Values: Werte wie UnitHealth koennen im Kampf "secret" sein. Mit
      ihnen wird nie gerechnet, verglichen oder verzweigt. Sie gehen nur an
      Funktionen, die Blizzard dafuer freigegeben hat.
    * Sichere Frames: Im Kampf (InCombatLockdown) werden keine Attribute,
      Positionen oder Groessen geschuetzter Frames geaendert. Solche
      Aenderungen landen in einer Warteschlange und laufen nach dem Kampf.
-----------------------------------------------------------------------------]]

local ADDON, TW = ...
local Loc = TW.Loc
_G.TankWatch = TW

-------------------------------------------------------------------------------
-- Einstellungen: Standardwerte und erlaubte Bereiche
-- Gespeichert pro Charakter in TankWatchDB. Alles hier ist im Menue
-- einstellbar (/tw).
-------------------------------------------------------------------------------
local defaults = {
    scale        = 1.0,       -- Gesamtgroesse
    locked       = false,     -- false = Menuebalken ueber der Leiste sichtbar
    width        = 210,       -- Breite eines Tank-Frames
    hpFormat     = "curmax",  -- percent | curmax | both | deficit
    abbreviate   = true,      -- Zahlen kuerzen (10,2k) statt ausschreiben
    barColor     = "green",   -- green | class | health
    rangeFade    = true,      -- Tank ausser Reichweite halbtransparent
    debuffSize   = 24,
    buffSize     = 18,
    maxDebuffs   = 7,
    maxBuffs     = 9,
    showBuffs    = true,
    dispelOnly   = false,     -- nur Debuffs, die ich selbst bannen kann
    ownBuffsOnly = false,     -- nur Buffs, die von mir stammen
    showPower      = true,    -- Ressourcenbalken (Wut/Mana) unter dem Lebensbalken
    showTarget     = true,    -- kleines Frame rechts: Ziel des Tanks
    targetWidth    = 90,
    showDefensives = true,    -- grosse Verteidigungs-Cooldowns links als eigenes Icon
    defSize        = 30,
    useMainTank  = true,      -- Quelle 1: Raid-Zuweisung "Main Tank"
    useRole      = true,      -- Quelle 2: Gruppenrolle TANK
    -- x, y  : Position der oberen linken Ecke (wird beim ersten Start gesetzt)
    -- manual: Liste manuell hinzugefuegter Namen (Quelle 3)
}

TW.LIMITS = {
    scale      = { 0.6, 2.0 },
    width      = { 180, 320 },
    debuffSize = { 16, 36 },
    buffSize   = { 12, 30 },
    maxDebuffs = { 0, 10 },
    maxBuffs   = { 0, 10 },
    targetWidth = { 60, 160 },
    defSize     = { 20, 44 },
}

TW.CHOICES = {
    hpFormat = { percent = true, curmax = true, both = true, deficit = true },
    barColor = { green = true, class = true, health = true },
}

TW.SCALE_STEP = 0.1

-------------------------------------------------------------------------------
-- Layout (Pixel bei Skalierung 1.0)
-- Die Tabelle L wird von allen Dateien gelesen. RecalcLayout rechnet sie aus
-- den Einstellungen neu aus.
-------------------------------------------------------------------------------
local L = {
    barHeight = 26,  -- Hoehe der Leiste mit Name und Lebensbalken
    powerHeight = 4, -- Hoehe des Ressourcenbalkens (liegt innerhalb der Leiste)
    sideGap   = 4,   -- Abstand der Zusatzelemente links und rechts der Leiste
    tagWidth  = 30,  -- Breite des Feldes "MT1"
    spacing   = 2,   -- Abstand zwischen zwei Icons
    rowGap    = 3,   -- Abstand Leiste -> Debuffs -> Buffs
    frameGap  = 8,   -- Abstand zum naechsten Tank
    -- Die folgenden Werte kommen aus den Einstellungen:
    width = defaults.width, debuffSize = defaults.debuffSize, buffSize = defaults.buffSize,
    maxDebuffs = defaults.maxDebuffs, maxBuffs = defaults.maxBuffs, showBuffs = defaults.showBuffs,
    defSize = defaults.defSize, showDefensives = defaults.showDefensives,
}
TW.L = L

function TW:RecalcLayout()
    local db = self.db
    if db then
        L.width      = db.width
        L.debuffSize = db.debuffSize
        L.buffSize   = db.buffSize
        L.showBuffs  = db.showBuffs
        L.defSize        = db.defSize
        L.showDefensives = db.showDefensives
        -- Jede Icon-Art bleibt in einer Reihe: hoechstens so viele, wie in
        -- die Breite passen (und nie mehr als 10).
        local function Fits(size)
            return math.floor((L.width + L.spacing) / (size + L.spacing))
        end
        L.maxDebuffs = math.max(0, math.min(db.maxDebuffs, Fits(L.debuffSize), 10))
        L.maxBuffs   = math.max(0, math.min(db.maxBuffs, Fits(L.buffSize), 10))
    end
    -- Platz unter der Leiste, der fuer die Icon-Reihen reserviert ist.
    local rows = 0
    if L.maxDebuffs > 0 then
        rows = rows + L.rowGap + L.debuffSize
    end
    if L.showBuffs and L.maxBuffs > 0 then
        rows = rows + L.rowGap + L.buffSize
    end
    L.reserve = rows + L.frameGap
    -- Gesamthoehe, die ein Tank in der Liste belegt.
    L.stride = L.barHeight + L.reserve
end
TW:RecalcLayout()

-------------------------------------------------------------------------------
-- Hilfsfunktionen
-------------------------------------------------------------------------------

-- issecretvalue gibt es nur auf Clients mit Secret Values. Fehlt die Funktion,
-- gibt es auch keine Secrets, also ist die Antwort immer "nein".
local issecret = issecretvalue or function() return false end
TW.issecret = issecret

function TW:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffc800TankWatch:|r " .. tostring(msg))
end

local function Clamp(value, limit)
    return math.max(limit[1], math.min(limit[2], value))
end

-- Ruft fn fuer jede Einheit der eigenen Gruppe auf (solo: nur "player").
function TW:IterateGroup(fn)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            fn("raid" .. i)
        end
    else
        fn("player")
        if IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do
                fn("party" .. i)
            end
        end
    end
end

-- Liefert den Namen so, wie ihn der SecureGroupHeader in "nameList" erwartet:
-- "Name" auf dem eigenen Realm, sonst "Name-Realm". Gibt nil zurueck, wenn der
-- Name gerade nicht lesbar (secret) ist.
function TW:GetListName(unit)
    local ok, name = pcall(GetUnitName, unit, true)
    if not ok or issecret(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    return name
end

-- Platzhalter; Menu.lua und Config.lua ersetzen sie durch die echten.
function TW:UpdateMenu() end
function TW:RefreshConfig() end

-------------------------------------------------------------------------------
-- Kampf-Warteschlange
-- Jede Aufgabe hat einen Schluessel. Wird dieselbe Aufgabe im Kampf mehrfach
-- angefordert, laeuft nach dem Kampf nur die letzte Fassung.
-------------------------------------------------------------------------------
local queue, queueOrder = {}, {}
local queueWarned = false

function TW:AfterCombat(key, fn, silent)
    if not InCombatLockdown() then
        fn()
        return true
    end
    if not queue[key] then
        queueOrder[#queueOrder + 1] = key
    end
    queue[key] = fn
    if not silent and not queueWarned then
        queueWarned = true
        self:Print(Loc["Im Kampf gesperrt. Die Änderung wird nach dem Kampf übernommen."])
    end
    return false
end

local function FlushQueue()
    local order, jobs = queueOrder, queue
    queueOrder, queue = {}, {}
    queueWarned = false
    for _, key in ipairs(order) do
        local fn = jobs[key]
        if fn then
            local ok, err = pcall(fn)
            if not ok then
                geterrorhandler()(err)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Einstellungen laden und setzen
-------------------------------------------------------------------------------
local function InitDB()
    if type(TankWatchDB) ~= "table" then
        TankWatchDB = {}
    end
    local db = TankWatchDB
    for key, value in pairs(defaults) do
        if type(db[key]) ~= type(value) then
            db[key] = value
        end
    end
    for key, limit in pairs(TW.LIMITS) do
        db[key] = Clamp(db[key], limit)
    end
    for key, allowed in pairs(TW.CHOICES) do
        if not allowed[db[key]] then
            db[key] = defaults[key]
        end
    end
    if type(db.manual) ~= "table" then
        db.manual = {}
    end
    TW.db = db
    TW:RecalcLayout()
end

-- Welche Einstellung loest was aus.
local LAYOUT_KEYS = {
    width = true, debuffSize = true, buffSize = true, maxDebuffs = true, maxBuffs = true,
    showBuffs = true, dispelOnly = true, ownBuffsOnly = true,
    showDefensives = true, defSize = true, -- Icons sind im Kampf gesperrt
}
local DISPLAY_KEYS = {
    hpFormat = true, abbreviate = true, barColor = true, rangeFade = true,
    showPower = true, showTarget = true, targetWidth = true,
}

-- Zentrale Stelle zum Aendern einer Einstellung (Menue und Slash-Befehle).
function TW:Set(key, value)
    if key == "scale" then
        return self:SetScale(value)
    elseif key == "locked" then
        return self:SetLocked(value)
    end
    if defaults[key] == nil then
        return
    end
    local limit = self.LIMITS[key]
    if limit then
        value = Clamp(math.floor((tonumber(value) or defaults[key]) + 0.5), limit)
    end
    local allowed = self.CHOICES[key]
    if allowed and not allowed[value] then
        return
    end
    if self.db[key] == value then
        return
    end
    self.db[key] = value

    if LAYOUT_KEYS[key] then
        -- Groessen geschuetzter Frames: nur ausserhalb des Kampfes.
        self:AfterCombat("layout", function() self:ApplyLayout() end)
    elseif DISPLAY_KEYS[key] then
        self:ApplyDisplay()
    elseif key == "useMainTank" or key == "useRole" then
        self:ApplySources()
    end
    self:RefreshConfig()
end

function TW:SetScale(value)
    value = tonumber(value)
    if not value then
        return
    end
    value = math.floor(value * 20 + 0.5) / 20 -- auf 0.05 runden
    value = Clamp(value, self.LIMITS.scale)
    if self.db.scale == value then
        return
    end
    self.db.scale = value
    -- SetScale auf einem Frame mit geschuetzten Kindern ist im Kampf gesperrt.
    self:AfterCombat("position", function() self:ApplyPosition() end)
    self:UpdateMenu()
    self:RefreshConfig()
end

function TW:StepScale(direction)
    self:SetScale(self.db.scale + (direction > 0 and self.SCALE_STEP or -self.SCALE_STEP))
end

function TW:ResetPosition()
    self.db.scale = defaults.scale
    self.db.x, self.db.y = nil, nil
    self:AfterCombat("position", function() self:ApplyPosition() end)
    self:UpdateMenu()
    self:RefreshConfig()
end

-- Alle Einstellungen auf Standard. Die manuelle Tankliste bleibt erhalten.
function TW:ResetAll()
    local db = self.db
    for key, value in pairs(defaults) do
        db[key] = value
    end
    db.x, db.y = nil, nil
    self:AfterCombat("position", function() self:ApplyPosition() end)
    self:AfterCombat("layout", function() self:ApplyLayout() end)
    self:ApplySources()
    self:ApplyDisplay()
    self:SetLocked(db.locked)
    self:RefreshConfig()
end

-------------------------------------------------------------------------------
-- Tank-Quelle 3: manuelle Liste
-------------------------------------------------------------------------------
local function FindManual(name)
    for index, entry in ipairs(TW.db.manual) do
        if entry == name then
            return index
        end
    end
end

function TW:AddManual()
    local exists, isPlayer = UnitExists("target"), UnitIsPlayer("target")
    if issecret(exists) or issecret(isPlayer) then
        self:Print(Loc["Das Ziel ist gerade nicht lesbar (Kampf). Bitte außerhalb des Kampfes wiederholen."])
        return
    end
    if not exists or not isPlayer then
        self:Print(Loc["Kein Spieler im Ziel. Erst den Tank anvisieren, dann hinzufügen."])
        return
    end
    local name = self:GetListName("target")
    if not name then
        self:Print(Loc["Der Name des Ziels ist gerade nicht lesbar (Kampf). Bitte außerhalb des Kampfes wiederholen."])
        return
    end
    if FindManual(name) then
        self:Print(name .. Loc[" steht schon auf der Liste."])
        return
    end
    table.insert(self.db.manual, name)
    -- Wer schon über Zuweisung oder Rolle erscheint, wird nicht doppelt gezeigt.
    local listed = false
    for _, entry in ipairs(self:EffectiveManualList()) do
        if entry == name then
            listed = true
            break
        end
    end
    if listed then
        self:Print(name .. Loc[" hinzugefügt. Angezeigt wird er, sobald er in deiner Gruppe ist."])
    else
        self:Print(name .. Loc[" hinzugefügt. Er wird bereits über Zuweisung oder Rolle angezeigt."])
    end
    self:ApplySources()
    self:RefreshConfig()
end

function TW:RemoveManual(arg)
    local name = (arg and arg ~= "") and arg or nil
    if not name then
        local exists = UnitExists("target")
        if not issecret(exists) and exists then
            name = self:GetListName("target")
        end
    end
    if not name then
        self:Print(Loc["Kein Ziel und kein Name angegeben. Beispiel: /tw remove Name"])
        return
    end
    local index = FindManual(name)
    if not index then
        -- Gross-/Kleinschreibung beim getippten Namen tolerieren.
        local lowered = name:lower()
        for i, entry in ipairs(self.db.manual) do
            if entry:lower() == lowered then
                index, name = i, entry
                break
            end
        end
    end
    if not index then
        self:Print(name .. Loc[" steht nicht auf der manuellen Liste."])
        return
    end
    table.remove(self.db.manual, index)
    self:Print(name .. Loc[" entfernt."])
    self:ApplySources()
    self:RefreshConfig()
end

function TW:ClearManual()
    wipe(self.db.manual)
    self:Print(Loc["Manuelle Tankliste geleert."])
    self:ApplySources()
    self:RefreshConfig()
end

-- Manuelle Namen, die nicht schon ueber Quelle 1 oder 2 angezeigt werden.
-- So erscheint niemand doppelt. Liest nur Werte, die nicht secret sind.
function TW:EffectiveManualList()
    local db = self.db
    local shownAutomatically = {}
    self:IterateGroup(function(unit)
        local isTank = false
        if db.useMainTank and GetPartyAssignment then
            local assigned = GetPartyAssignment("MAINTANK", unit)
            if not issecret(assigned) and assigned then
                isTank = true
            end
        end
        if not isTank and db.useRole and UnitGroupRolesAssigned then
            local role = UnitGroupRolesAssigned(unit)
            if not issecret(role) and role == "TANK" then
                isTank = true
            end
        end
        if isTank then
            local name = self:GetListName(unit)
            if name then
                shownAutomatically[name] = true
            end
        end
    end)
    local list = {}
    for _, name in ipairs(db.manual) do
        if not shownAutomatically[name] then
            list[#list + 1] = name
        end
    end
    return list
end

-------------------------------------------------------------------------------
-- Slash-Befehle
-------------------------------------------------------------------------------
local function PrintHelp()
    TW:Print(Loc["Befehle:"])
    TW:Print(Loc["  /tw          – Einstellungen öffnen oder schließen"])
    TW:Print(Loc["  /tw unlock   – Menübalken zeigen (verschieben, kleiner, größer)"])
    TW:Print(Loc["  /tw lock     – fixieren und Menübalken ausblenden"])
    TW:Print(Loc["  /tw +  /tw - – größer / kleiner   (/tw scale 1.2 = fester Wert)"])
    TW:Print(Loc["  /tw add      – aktuelles Ziel als Tank hinzufügen"])
    TW:Print(Loc["  /tw remove   – Ziel (oder /tw remove Name) entfernen"])
    TW:Print(Loc["  /tw clear    – manuelle Liste leeren"])
    TW:Print(Loc["  /tw mt       – Quelle Raid-Zuweisung Main Tank an/aus"])
    TW:Print(Loc["  /tw role     – Quelle Gruppenrolle Tank an/aus"])
    TW:Print(Loc["  /tw reset    – Position und Größe zurücksetzen"])
end

local function OnOff(flag)
    return flag and Loc["|cff40ff40an|r"] or Loc["|cffff4040aus|r"]
end

local function PrintScale()
    TW:Print((Loc["Größe: %d %%"]):format(math.floor(TW.db.scale * 100 + 0.5)))
end

SLASH_TANKWATCH1 = "/tw"
SLASH_TANKWATCH2 = "/tankwatch"
SlashCmdList["TANKWATCH"] = function(input)
    if not TW.db or not TW.built then
        return
    end
    input = strtrim(input or "")
    local command, rest = input:match("^(%S*)%s*(.-)$")
    command = (command or ""):lower()

    if command == "" or command == "config" or command == "menu" or command == "options" then
        TW:ToggleConfig()
    elseif command == "help" or command == "?" or command == "hilfe" then
        PrintHelp()
    elseif command == "unlock" or command == "move" then
        TW:SetLocked(false)
        TW:Print(Loc["Entsperrt. Balken oben ziehen zum Verschieben, - und + für die Größe."])
    elseif command == "lock" then
        TW:SetLocked(true)
        TW:Print(Loc["Fixiert."])
    elseif command == "+" or command == "bigger" or command == "größer" or command == "groesser" then
        TW:StepScale(1)
        PrintScale()
    elseif command == "-" or command == "smaller" or command == "kleiner" then
        TW:StepScale(-1)
        PrintScale()
    elseif command == "scale" or command == "size" then
        local value = tonumber((rest:gsub(",", ".")))
        if value then
            if value > 10 then -- "120" als Prozent verstehen
                value = value / 100
            end
            TW:SetScale(value)
            PrintScale()
        else
            TW:Print(Loc["Beispiel: /tw scale 1.2   (erlaubt 0.6 bis 2.0)"])
        end
    elseif command == "add" then
        TW:AddManual()
    elseif command == "remove" or command == "del" then
        TW:RemoveManual(rest)
    elseif command == "clear" then
        TW:ClearManual()
    elseif command == "mt" then
        TW:Set("useMainTank", not TW.db.useMainTank)
        TW:Print(Loc["Quelle Main-Tank-Zuweisung: "] .. OnOff(TW.db.useMainTank))
    elseif command == "role" or command == "rolle" then
        TW:Set("useRole", not TW.db.useRole)
        TW:Print(Loc["Quelle Gruppenrolle Tank: "] .. OnOff(TW.db.useRole))
    elseif command == "reset" then
        TW:ResetPosition()
        TW:Print(Loc["Position und Größe zurückgesetzt."])
    else
        PrintHelp()
    end
end

-------------------------------------------------------------------------------
-- Ereignisse
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
TW.events = events

local function SafeRegister(event)
    -- Unbekannte Ereignisnamen wuerden einen Fehler ausloesen. Der Client
    -- mischt Classic-Inhalt mit modernem Unterbau, darum hier abgesichert.
    pcall(events.RegisterEvent, events, event)
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then
            InitDB()
            events:UnregisterEvent("ADDON_LOADED")
        end

    elseif event == "PLAYER_LOGIN" then
        if not TW.db then
            InitDB()
        end
        -- Reihenfolge: erst Frames, dann Menuebalken, dann Position und Quellen.
        TW:BuildFrames()
        TW:BuildMenu()
        TW.built = true
        TW:ApplyPosition()
        TW:ApplySources()
        TW:SetLocked(TW.db.locked)

        SafeRegister("PLAYER_ENTERING_WORLD")
        SafeRegister("PLAYER_REGEN_ENABLED")
        SafeRegister("PLAYER_REGEN_DISABLED")
        SafeRegister("GROUP_ROSTER_UPDATE")
        SafeRegister("PLAYER_ROLES_ASSIGNED")
        SafeRegister("RAID_TARGET_UPDATE")

    elseif not TW.built then
        return

    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Kampfbeginn: ein laufendes Verschieben sauber beenden. In diesem
        -- Moment ist die Sperre noch nicht aktiv.
        TW:StopDragging()

    elseif event == "PLAYER_REGEN_ENABLED" then
        FlushQueue()
        TW:ScanChildren()
        TW:RefreshAll()

    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
        TW:ScanChildren()
        -- Die Header aktualisieren sich selbst (auch im Kampf). Hier wird nur
        -- die manuelle Liste nachgezogen, das geht erst ausserhalb des Kampfes.
        TW:AfterCombat("sources", function() TW:ApplySourcesNow() end, true)
        TW:RefreshLabels()

    elseif event == "RAID_TARGET_UPDATE" then
        TW:RefreshMarkers()

    elseif event == "PLAYER_ENTERING_WORLD" then
        TW:ScanChildren()
        TW:AfterCombat("sources", function() TW:ApplySourcesNow() end, true)
        TW:RefreshAll()
    end
end)
