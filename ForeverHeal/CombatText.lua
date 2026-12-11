-- ForeverHeal combat text: own floating damage and heal numbers, colored by
-- type (melee, physical abilities, spells, bleeds, magic DoTs, misses,
-- direct heals, HoTs). Data comes from the combat log. If the client does
-- not let addons read the combat log, the feature stays off and Blizzard's
-- own numbers are left alone.

local _, ns = ...

local FONT = STANDARD_TEXT_FONT
local DURATION = 1.4          -- seconds a number stays visible
local RISE = 70               -- pixels it floats upwards
local CRIT_SCALE = 1.5

ns.COMBAT_CATEGORIES = {
    { key = "melee", label = "Normale Angriffe (Nah-/Fernkampf)", group = "damage" },
    { key = "ability", label = "Körperliche Fähigkeiten", group = "damage" },
    { key = "spell", label = "Zauberschaden (direkt)", group = "damage" },
    { key = "bleed", label = "Blutung", group = "damage" },
    { key = "dot", label = "DoT (magisch, Gift, Krankheit)", group = "damage" },
    { key = "miss", label = "Verfehlt, Ausweichen, Parieren …", group = "damage" },
    { key = "heal", label = "Direkte Heilung", group = "heal" },
    { key = "hot", label = "HoT (Heilung über Zeit)", group = "heal" },
}

local SCHOOL_COLORS = {
    [2] = { 1, 0.9, 0.5 },    -- holy
    [4] = { 1, 0.5, 0 },      -- fire
    [8] = { 0.3, 1, 0.3 },    -- nature
    [16] = { 0.5, 1, 1 },     -- frost
    [32] = { 0.6, 0.3, 1 },   -- shadow
    [64] = { 1, 0.5, 1 },     -- arcane
}

local BLIZZARD_CVARS = {
    "floatingCombatTextCombatDamage",   -- your damage over enemies
    "floatingCombatTextCombatHealing",  -- your heals over targets
    "enableFloatingCombatText",         -- numbers around your character
}

-- nil = not known yet, true = works, false = not available on this client
ns.combatLogStatus = nil

local function Settings()
    return ns.db.combatText
end

---------------------------------------------------------------------------
-- Blizzard's own numbers
---------------------------------------------------------------------------

local function GetCVarValue(name)
    if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
    return GetCVar(name)
end

local function SetCVarValue(name, value)
    if value == nil then return end
    if C_CVar and C_CVar.SetCVar then
        pcall(C_CVar.SetCVar, name, value)
    else
        pcall(SetCVar, name, value)
    end
end

function ns.ApplyBlizzardCombatText()
    if not ns.db then return end
    ns.RunOutOfCombat("blizzard-fct", function()
        local s = Settings()
        local hide = s.enabled and s.hideBlizzard and ns.combatLogStatus == true
        if hide then
            if not s.savedCVars then
                s.savedCVars = {}
                for _, name in ipairs(BLIZZARD_CVARS) do
                    s.savedCVars[name] = GetCVarValue(name)
                end
            end
            for _, name in ipairs(BLIZZARD_CVARS) do
                SetCVarValue(name, "0")
            end
        elseif s.savedCVars then
            for name, value in pairs(s.savedCVars) do
                SetCVarValue(name, value)
            end
            s.savedCVars = nil
        end
    end)
end

---------------------------------------------------------------------------
-- Areas for incoming / outgoing numbers (movable while frames are unlocked)
---------------------------------------------------------------------------

local holder = CreateFrame("Frame", nil, UIParent)
holder:SetAllPoints(UIParent)
holder:SetFrameStrata("HIGH")

local areas = {}

local function CreateArea(key, label, defaultX)
    local area = CreateFrame("Frame", nil, UIParent)
    area:SetSize(150, 20)
    area:SetMovable(true)
    area:SetClampedToScreen(true)
    area:EnableMouse(true)
    area:RegisterForDrag("LeftButton")
    local bg = area:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(area)
    bg:SetColorTexture(0.1, 0.4, 0.8, 0.85)
    local text = area:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    text:SetText(label)
    area.background, area.label = bg, text

    local function ApplyPosition()
        area:ClearAllPoints()
        local pos = Settings()[key]
        if pos then
            area:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
        else
            area:SetPoint("CENTER", UIParent, "CENTER", defaultX, 60)
        end
    end
    area.ApplyPosition = ApplyPosition
    area:SetScript("OnDragStart", area.StartMoving)
    area:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Settings()[key] = { x = self:GetLeft(), y = self:GetBottom() }
    end)
    areas[key] = area
    return area
end

-- Shows the move handles while the ForeverHeal frames are unlocked.
function ns.ApplyCombatTextLock()
    if not ns.db then return end
    local s = Settings()
    local unlocked = not ns.db.locked and s.enabled
    for key, area in pairs(areas) do
        local wanted = (key == "incomingPosition" and s.incoming) or (key == "outgoingPosition" and s.outgoing)
        area.background:SetShown(unlocked and wanted)
        area.label:SetShown(unlocked and wanted)
        area:EnableMouse(unlocked and wanted)
    end
end

---------------------------------------------------------------------------
-- Floating numbers
---------------------------------------------------------------------------

local pool, active = {}, {}
local driver = CreateFrame("Frame")
driver:Hide()

local function Release(index)
    local entry = table.remove(active, index)
    entry.text:Hide()
    pool[#pool + 1] = entry.text
end

driver:SetScript("OnUpdate", function(self)
    local now = GetTime()
    for i = #active, 1, -1 do
        local entry = active[i]
        local progress = (now - entry.start) / DURATION
        if progress >= 1 or not entry.anchor:IsShown() then
            Release(i)
        else
            entry.text:ClearAllPoints()
            entry.text:SetPoint("BOTTOM", entry.anchor, entry.point, entry.x, entry.y + progress * RISE)
            entry.text:SetAlpha(progress < 0.65 and 1 or (1 - (progress - 0.65) / 0.35))
        end
    end
    if #active == 0 then self:Hide() end
end)

local function Spawn(text, color, crit, anchor, point)
    local fontString = table.remove(pool) or holder:CreateFontString(nil, "OVERLAY")
    local size = Settings().fontSize * (crit and CRIT_SCALE or 1)
    fontString:SetFont(FONT, size, "OUTLINE")
    fontString:SetTextColor(color[1], color[2], color[3])
    fontString:SetText(text)
    fontString:Show()
    active[#active + 1] = {
        text = fontString,
        start = GetTime(),
        anchor = anchor,
        point = point,
        x = math.random(-30, 30),
        y = math.random(0, 14),
    }
    driver:Show()
end

local function FormatAmount(amount)
    if amount >= 100000 then
        return string.format("%.0fk", amount / 1000)
    elseif amount >= 10000 then
        return (string.format("%.1fk", amount / 1000):gsub("%.", ","))
    end
    return tostring(amount)
end

local function NameplateFor(guid)
    if not C_NamePlate or not C_NamePlate.GetNamePlates then return nil end
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if unit and not ns.IsSecret(unit) and not (plate.IsForbidden and plate:IsForbidden()) then
            local plateGUID = UnitGUID(unit)
            if not ns.IsSecret(plateGUID) and plateGUID == guid then return plate end
        end
    end
    return nil
end

local function Show(direction, category, amountText, crit, school, destGUID)
    local s = Settings()
    local cat = s.categories[category]
    if not cat or not cat.show then return end
    local color = cat.color
    if category == "spell" and s.schoolColors and SCHOOL_COLORS[school] then
        color = SCHOOL_COLORS[school]
    end
    if crit then amountText = amountText .. "!" end

    if direction == "out" then
        if not s.outgoing then return end
        if s.onNameplates and destGUID and category ~= "heal" and category ~= "hot" then
            local plate = NameplateFor(destGUID)
            if plate then
                Spawn(amountText, color, crit, plate, "TOP")
                return
            end
        end
        Spawn(amountText, color, crit, areas.outgoingPosition, "TOP")
    else
        if not s.incoming then return end
        Spawn(amountText, color, crit, areas.incomingPosition, "TOP")
    end
end

-- Lets the options window show what each color looks like.
function ns.PreviewCombatText()
    local samples = { melee = "123", ability = "456", spell = "789", bleed = "87", dot = "64",
        miss = MISS or "Verfehlt", heal = "+512", hot = "+96" }
    for _, def in ipairs(ns.COMBAT_CATEGORIES) do
        local cat = Settings().categories[def.key]
        if cat.show then
            Spawn(samples[def.key], cat.color, def.key == "spell", areas.outgoingPosition, "TOP")
        end
    end
end

---------------------------------------------------------------------------
-- Combat log
---------------------------------------------------------------------------

local playerGUID, petGUID

local function Direction(sourceGUID, destGUID, isHeal)
    local fromMe = sourceGUID == playerGUID or (petGUID and sourceGUID == petGUID)
    local toMe = destGUID == playerGUID
    if isHeal and toMe then return "in" end
    if fromMe and not toMe then return "out" end
    if toMe and not fromMe then return "in" end
    return nil
end

ns.combatLogEventCount = 0

local function OnCombatLog()
    ns.combatLogEventCount = ns.combatLogEventCount + 1
    local s = ns.db and Settings()
    if not s or not s.enabled then return end

    local ok, _, subEvent, _, sourceGUID, _, _, _, destGUID, _, _, _,
        a1, a2, a3, a4, a5, a6, a7, a8, a9, a10 = pcall(CombatLogGetCurrentEventInfo)
    if not ok then
        local _, err = pcall(CombatLogGetCurrentEventInfo)
        ns.combatLogError = tostring(err)
        if ns.combatLogStatus ~= false then
            ns.combatLogStatus = false
            ns.ApplyBlizzardCombatText()
        end
        return
    end
    if ns.combatLogStatus ~= true then
        ns.combatLogStatus = true
        ns.ApplyBlizzardCombatText()
    end
    if ns.IsSecret(subEvent) or ns.IsSecret(sourceGUID) or ns.IsSecret(destGUID) then return end

    local isHeal = subEvent == "SPELL_HEAL" or subEvent == "SPELL_PERIODIC_HEAL"
    local direction = Direction(sourceGUID, destGUID, isHeal)
    if not direction then return end

    if subEvent == "SWING_DAMAGE" then
        Show(direction, "melee", FormatAmount(a1), a7, a3, destGUID)
    elseif subEvent == "RANGE_DAMAGE" then
        Show(direction, "melee", FormatAmount(a4), a10, a6, destGUID)
    elseif subEvent == "SPELL_DAMAGE" or subEvent == "DAMAGE_SHIELD" or subEvent == "DAMAGE_SPLIT" then
        Show(direction, a6 == 1 and "ability" or "spell", FormatAmount(a4), a10, a6, destGUID)
    elseif subEvent == "SPELL_PERIODIC_DAMAGE" then
        Show(direction, a6 == 1 and "bleed" or "dot", FormatAmount(a4), a10, a6, destGUID)
    elseif isHeal then
        local effective = (a4 or 0) - (a5 or 0)
        if effective > 0 then
            Show(direction, subEvent == "SPELL_HEAL" and "heal" or "hot", "+" .. FormatAmount(effective), a7, nil, destGUID)
        end
    elseif subEvent == "SWING_MISSED" then
        Show(direction, "miss", _G[a1] or a1, false, nil, destGUID)
    elseif subEvent == "RANGE_MISSED" or subEvent == "SPELL_MISSED" or subEvent == "SPELL_PERIODIC_MISSED" then
        Show(direction, "miss", _G[a4] or a4, false, nil, destGUID)
    end
end

ns.On("COMBAT_LOG_EVENT_UNFILTERED", OnCombatLog)

local function UpdateGUIDs()
    playerGUID = UnitGUID("player")
    petGUID = UnitExists("pet") and UnitGUID("pet") or nil
    if ns.IsSecret(petGUID) then petGUID = nil end
end

ns.On("UNIT_PET", function(unit)
    if unit == "player" then UpdateGUIDs() end
end)

table.insert(ns.loginTasks, function()
    UpdateGUIDs()
    CreateArea("incomingPosition", "Kampfzahlen – Eingehend", -260)
    CreateArea("outgoingPosition", "Kampfzahlen – Ausgehend", 260)
    for _, area in pairs(areas) do area.ApplyPosition() end
    ns.ApplyCombatTextLock()
    -- Blizzard's numbers are only hidden once our own numbers are known
    -- to work; restore them in case they were hidden by an older session.
    ns.ApplyBlizzardCombatText()
end)
