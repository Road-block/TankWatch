--[[---------------------------------------------------------------------------
  TankWatch - Auras.lua
  Buff- und Debuff-Leiste unter jedem Tank.

  Warum kein C_UnitAuras-Auslesen?
  Seit Patch 12.1 (und damit in Forever) loesen Aura-Abfragen per Index, Slot
  oder Instanz-ID fuer Addons einen Lua-Fehler aus, solange Auren "secret"
  sind (Kampf, Begegnungen, PvP). Blizzard stellt dafuer den AuraContainer
  bereit: Das Addon beschreibt nur, WELCHE Gruppe von Auren es sehen will und
  WIE ein Icon aussieht. Der Client liest die Auren in seinem eigenen,
  sicheren Code und befuellt die Icons selbst. Das Addon fasst nie einen
  Aura-Wert an, deshalb funktioniert die Anzeige auch im Kampf.

  Quelle der verwendeten Schnittstellen: Blizzard_AuraContainer im
  Forever-Client (Build 1.60.1), u. a. AddAuraGroup, SetAuraGroupFilterString,
  SetAuraGroupMaxFrameCount, SetIcon, SetDurationCooldown,
  SetApplicationCount, AddDispelTypeTexture.

  Folge fuer den Funktionsumfang: Welche Auren in welcher Reihenfolge
  erscheinen, bestimmt der Client ueber Filter. Eigenes Sortieren oder
  Filtern nach Zaubernamen ist nicht moeglich.
-----------------------------------------------------------------------------]]

local _, TW = ...
local Loc = TW.Loc
local L = TW.L

local Auras = {}
TW.Auras = Auras

local WHITE = "Interface\\Buttons\\WHITE8x8"
local FONT  = STANDARD_TEXT_FONT

local GROUP_DEBUFFS = "TankWatchDebuffs"
local GROUP_BUFFS   = "TankWatchBuffs"
-- Grosse Verteidigungs-Cooldowns: zwei Filter des Clients.
--   BIG_DEFENSIVE      = eigene grosse Verteidigungszauber des Tanks
--   EXTERNAL_DEFENSIVE = Schutzzauber, die andere auf den Tank wirken
-- Welche Zauber darunter fallen, legt der Client fest, nicht das Addon.
local GROUP_BIG_DEFENSIVE = "TankWatchBigDefensive"
local GROUP_EXT_DEFENSIVE = "TankWatchExternalDefensive"
local FILTER_BIG_DEFENSIVE = "HELPFUL|BIG_DEFENSIVE"
local FILTER_EXT_DEFENSIVE = "HELPFUL|EXTERNAL_DEFENSIVE"
local MAX_PER_DEFENSIVE_GROUP = 2

-- "PreserveAsset": Die Rahmentextur behaelt ihr Bild und wird vom Client nur
-- in der Farbe des Dispel-Typs eingefaerbt (Magie blau, Gift gruen ...).
-- Der Zahlenwert 3 ist der dokumentierte Wert, falls das Enum fehlen sollte.
local STYLE_PRESERVE = (Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset) or 3

local warned = false
local function WarnOnce(reason)
    if not warned then
        warned = true
        TW:Print(Loc["Buff-/Debuff-Leiste nicht verfügbar: "] .. tostring(reason))
    end
end

-------------------------------------------------------------------------------
-- Filter und Anordnung aus den Einstellungen
-------------------------------------------------------------------------------

-- Filter-Bausteine des Clients:
--   HARMFUL = Debuffs, HELPFUL = Buffs
--   RAID    = zusammen mit HARMFUL: Debuffs, die ich selbst bannen kann
--   PLAYER  = von mir (oder meinem Begleiter) gewirkt
local function DebuffFilter()
    return (TW.db and TW.db.dispelOnly) and "HARMFUL|RAID" or "HARMFUL"
end

local function BuffFilter()
    return (TW.db and TW.db.ownBuffsOnly) and "HELPFUL|PLAYER" or "HELPFUL"
end

local function DebuffLayout()
    return { elementSpacing = L.spacing, lineSpacing = L.spacing }
end

local function BuffLayout()
    return {
        elementSpacing   = L.spacing,
        lineSpacing      = L.spacing,
        forceNewLine     = true,       -- Buffs immer in einer eigenen Reihe
        groupLineSpacing = L.rowGap,
    }
end

-------------------------------------------------------------------------------
-- Aussehen eines einzelnen Icons.
-- Wird vom Client einmal pro Icon direkt nach dessen Erzeugung aufgerufen.
-- Im Kampf sind die Icons danach fuer Addons gesperrt; die Groesse wird
-- deshalb nur ausserhalb des Kampfes nachgestellt (siehe ApplyLayout).
--
-- Jeder Baustein ist einzeln abgesichert: Scheitert einer (z. B. weil eine
-- Methode in einem spaeteren Patch anders heisst), bleiben die anderen
-- erhalten und es entsteht kein Lua-Fehler.
-------------------------------------------------------------------------------
local function SetupIcon(button, size, isDebuff)
    button:SetSize(size, size)

    -- Schwarzer Grund = 1 Pixel Rahmen um das Icon.
    local ground = button:CreateTexture(nil, "BACKGROUND", nil, 0)
    ground:SetAllPoints(button)
    ground:SetColorTexture(0, 0, 0, 1)

    -- Das eigentliche Zauber-Icon, leicht beschnitten (ohne den Standardrand).
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pcall(button.SetIcon, button, icon)

    -- Debuffs: Rahmen in der Farbe des Dispel-Typs. Debuffs ohne Typ
    -- bekommen die Standardfarbe (rot).
    if isDebuff then
        local border = button:CreateTexture(nil, "BACKGROUND", nil, 1)
        border:SetAllPoints(button)
        border:SetTexture(WHITE)
        border:Hide()
        pcall(button.AddDispelTypeTexture, button, border, {
            style                 = STYLE_PRESERVE,
            showWhenHarmful       = true,
            showWhenHelpful       = false,
            showWithoutDispelType = true,
        })
    end

    -- Restdauer als dunkler Kreis-Wischer ueber dem Icon.
    local okCooldown, cooldown = pcall(CreateFrame, "Cooldown", nil, button, "CooldownFrameTemplate")
    if okCooldown and cooldown then
        cooldown:SetAllPoints(icon)
        pcall(cooldown.SetReverse, cooldown, true)
        pcall(cooldown.SetDrawEdge, cooldown, false)
        pcall(cooldown.SetHideCountdownNumbers, cooldown, true)
        pcall(cooldown.SetSwipeColor, cooldown, 0, 0, 0, 0.65)
        pcall(button.SetDurationCooldown, button, cooldown)
    end

    -- Texte liegen auf einer eigenen Ebene ueber dem Wischer.
    local overlay = CreateFrame("Frame", nil, button)
    overlay:SetAllPoints(button)
    if okCooldown and cooldown then
        overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)
    end

    -- Stapelzahl unten rechts (der Client zeigt sie erst ab 2).
    local count = overlay:CreateFontString(nil, "OVERLAY")
    count:SetFont(FONT, isDebuff and 10 or 9, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 1, 0)
    count:SetJustifyH("RIGHT")
    pcall(button.SetApplicationCount, button, count)

    -- Debuffs zusaetzlich mit Restzeit als Text (z. B. "12s").
    if isDebuff then
        local duration = overlay:CreateFontString(nil, "OVERLAY")
        duration:SetFont(FONT, 9, "OUTLINE")
        duration:SetPoint("TOP", overlay, "TOP", 0, -1)
        duration:SetTextColor(1, 0.95, 0.6)
        pcall(button.SetDurationText, button, duration)
    end
end

local function SetupDebuffIcon(button)
    SetupIcon(button, L.debuffSize, true)
end

-- Grosses Verteidigungs-Icon: goldener Rahmen, Wischer und gut lesbare Restzeit.
local function SetupDefensiveIcon(button)
    local size = L.defSize
    button:SetSize(size, size)

    local frame = button:CreateTexture(nil, "BACKGROUND", nil, 0)
    frame:SetAllPoints(button)
    frame:SetColorTexture(1.00, 0.82, 0.00, 1)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pcall(button.SetIcon, button, icon)

    local okCooldown, cooldown = pcall(CreateFrame, "Cooldown", nil, button, "CooldownFrameTemplate")
    if okCooldown and cooldown then
        cooldown:SetAllPoints(icon)
        pcall(cooldown.SetReverse, cooldown, true)
        pcall(cooldown.SetDrawEdge, cooldown, false)
        pcall(cooldown.SetHideCountdownNumbers, cooldown, true)
        pcall(cooldown.SetSwipeColor, cooldown, 0, 0, 0, 0.6)
        pcall(button.SetDurationCooldown, button, cooldown)
    end

    local overlay = CreateFrame("Frame", nil, button)
    overlay:SetAllPoints(button)
    if okCooldown and cooldown then
        overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)
    end

    local duration = overlay:CreateFontString(nil, "OVERLAY")
    duration:SetFont(FONT, 12, "OUTLINE")
    duration:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    duration:SetTextColor(1, 1, 1)
    pcall(button.SetDurationText, button, duration)

    local count = overlay:CreateFontString(nil, "OVERLAY")
    count:SetFont(FONT, 10, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 1, 0)
    count:SetJustifyH("RIGHT")
    pcall(button.SetApplicationCount, button, count)
end

local function SetupBuffIcon(button)
    SetupIcon(button, L.buffSize, false)
end

-------------------------------------------------------------------------------
-- Haengt die Leiste an ein Tank-Frame. Reihe 1: Debuffs, Reihe 2: Buffs.
-- Gibt es keine Debuffs, rutschen die Buffs automatisch nach oben.
-------------------------------------------------------------------------------
function Auras:Attach(unitButton)
    if unitButton.auraContainer or unitButton.auraFailed then
        return
    end

    local ok, container = pcall(CreateFrame, "AuraContainer", nil, unitButton, "CustomAuraContainerTemplate")
    if not ok or not container then
        unitButton.auraFailed = true
        WarnOnce(Loc["Der Client kennt keinen AuraContainer."])
        return
    end

    -- Erst positionieren, dann Gruppen anlegen (danach verwaltet der Client
    -- die Groesse des Containers selbst).
    container:SetPoint("TOPLEFT", unitButton, "TOPLEFT", 0, -(L.barHeight + L.rowGap))
    container:SetSize(L.width, 1)

    -- Zeilenumbruch nach der Frame-Breite.
    if container.SetFlowLayoutMaximumLineSize then
        pcall(container.SetFlowLayoutMaximumLineSize, container, L.width + 1)
    end

    local okDebuffs, errDebuffs = pcall(container.AddAuraGroup, container, GROUP_DEBUFFS, DebuffFilter(), {
        maxFrameCount   = L.maxDebuffs,
        initializeFrame = SetupDebuffIcon,
        layout          = DebuffLayout(),
    })

    local okBuffs, errBuffs = pcall(container.AddAuraGroup, container, GROUP_BUFFS, BuffFilter(), {
        maxFrameCount   = L.maxBuffs,
        initializeFrame = SetupBuffIcon,
        layout          = BuffLayout(),
    })

    if not okDebuffs or not okBuffs then
        WarnOnce(errDebuffs or errBuffs)
    end

    unitButton.auraContainer = container

    -- Buffs ausgeschaltet? Die Gruppe gleich stilllegen.
    if okBuffs and container.SetAuraGroupEnabled and not L.showBuffs then
        pcall(container.SetAuraGroupEnabled, container, GROUP_BUFFS, false)
    end
end

-------------------------------------------------------------------------------
-- Grosse Verteidigungs-Cooldowns: eigener kleiner Container links neben der
-- Leiste. Er ist rechts verankert und waechst mit jedem Icon nach links.
-- Bewusst getrennt von der normalen Leiste: Kennt der Client die Filter
-- nicht, faellt nur dieses Extra weg.
-------------------------------------------------------------------------------
local defensivesWarned = false

local function PlaceDefensives(container, unitButton)
    container:ClearAllPoints()
    -- Senkrecht zur Leiste zentriert.
    container:SetPoint("TOPRIGHT", unitButton, "TOPLEFT", -L.sideGap, (L.defSize - L.barHeight) / 2)
end

function Auras:AttachDefensives(unitButton)
    if unitButton.defContainer or unitButton.defFailed then
        return
    end
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, unitButton, "CustomAuraContainerTemplate")
    if not ok or not container then
        unitButton.defFailed = true
        return
    end
    PlaceDefensives(container, unitButton)
    container:SetSize(1, 1)

    local layout = { elementSpacing = L.spacing, lineSpacing = L.spacing }
    local okBig, errBig = pcall(container.AddAuraGroup, container, GROUP_BIG_DEFENSIVE, FILTER_BIG_DEFENSIVE, {
        maxFrameCount   = MAX_PER_DEFENSIVE_GROUP,
        initializeFrame = SetupDefensiveIcon,
        layout          = layout,
    })
    local okExt, errExt = pcall(container.AddAuraGroup, container, GROUP_EXT_DEFENSIVE, FILTER_EXT_DEFENSIVE, {
        maxFrameCount   = MAX_PER_DEFENSIVE_GROUP,
        initializeFrame = SetupDefensiveIcon,
        layout          = layout,
    })
    if (not okBig or not okExt) and not defensivesWarned then
        defensivesWarned = true
        TW:Print(Loc["Große Verteidigungs-Icons nicht (vollständig) verfügbar: "] .. tostring(errBig or errExt))
    end

    unitButton.defContainer = container
    container:SetShown(L.showDefensives and true or false)
end

-- Richtet die Leisten auf eine andere Einheit aus (z. B. "raid7").
-- Wird auch im Kampf aufgerufen, wenn der Header die Reihenfolge aendert.
function Auras:SetUnit(unitButton, unit)
    if type(unit) ~= "string" then
        return
    end
    local container = unitButton.auraContainer
    if container then
        pcall(container.SetUnit, container, unit)
    end
    local defensives = unitButton.defContainer
    if defensives then
        pcall(defensives.SetUnit, defensives, unit)
    end
end

-------------------------------------------------------------------------------
-- Einstellungen auf eine bestehende Leiste anwenden.
-- Laeuft nur ausserhalb des Kampfes (der Aufrufer stellt das sicher), weil
-- die Icons im Kampf fuer Addons gesperrt sind.
-------------------------------------------------------------------------------
local function ResizeIcons(container, groupKey, size)
    if not container.GetAuraGroupFrameCount or not container.GetAuraGroupFrame then
        return
    end
    local okCount, count = pcall(container.GetAuraGroupFrameCount, container, groupKey)
    if not okCount or type(count) ~= "number" then
        return
    end
    for index = 1, count do
        local okFrame, frame = pcall(container.GetAuraGroupFrame, container, groupKey, index)
        if okFrame and frame then
            pcall(frame.SetSize, frame, size, size)
        end
    end
end

-- Ruft eine Container-Methode nur auf, wenn es sie gibt, und faengt Fehler ab.
local function Call(container, method, ...)
    local fn = container[method]
    if fn then
        pcall(fn, container, ...)
    end
end

local function ApplyDefensiveLayout(unitButton)
    local container = unitButton.defContainer
    if not container then
        return
    end
    PlaceDefensives(container, unitButton)
    container:SetShown(L.showDefensives and true or false)
    ResizeIcons(container, GROUP_BIG_DEFENSIVE, L.defSize)
    ResizeIcons(container, GROUP_EXT_DEFENSIVE, L.defSize)
    local layout = { elementSpacing = L.spacing, lineSpacing = L.spacing }
    Call(container, "SetAuraGroupLayout", GROUP_BIG_DEFENSIVE, layout)
    Call(container, "SetAuraGroupLayout", GROUP_EXT_DEFENSIVE, layout)
end

function Auras:ApplyLayout(unitButton)
    ApplyDefensiveLayout(unitButton)

    local container = unitButton.auraContainer
    if not container then
        return
    end

    container:ClearAllPoints()
    container:SetPoint("TOPLEFT", unitButton, "TOPLEFT", 0, -(L.barHeight + L.rowGap))

    Call(container, "SetFlowLayoutMaximumLineSize", L.width + 1)

    Call(container, "SetAuraGroupFilterString", GROUP_DEBUFFS, DebuffFilter())
    Call(container, "SetAuraGroupFilterString", GROUP_BUFFS, BuffFilter())

    Call(container, "SetAuraGroupMaxFrameCount", GROUP_DEBUFFS, L.maxDebuffs)
    Call(container, "SetAuraGroupMaxFrameCount", GROUP_BUFFS, L.maxBuffs)

    Call(container, "SetAuraGroupEnabled", GROUP_BUFFS, L.showBuffs and true or false)

    ResizeIcons(container, GROUP_DEBUFFS, L.debuffSize)
    ResizeIcons(container, GROUP_BUFFS, L.buffSize)

    -- Anordnung neu setzen: stoesst beim Client die Neuverteilung der Icons an.
    Call(container, "SetAuraGroupLayout", GROUP_DEBUFFS, DebuffLayout())
    Call(container, "SetAuraGroupLayout", GROUP_BUFFS, BuffLayout())
end
