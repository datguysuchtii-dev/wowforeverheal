-- ForeverHeal finisher helper (rogues, feral druids): shows on the action buttons how much damage a
-- finisher (Eviscerate, Rupture, Ferocious Bite, Rip) would do with the current combo points.
-- The values come from the spell description or tooltip, which lists the
-- damage per combo point ("1 Punkt: 6-10 Schaden", "2 Punkte: ..."). Bonuses
-- that the text does not contain (attack power, talents) are not included.

local _, ns = ...

-- Finishers per class (rank 1 ids; all ranks are matched by name).
local FINISHER_IDS = {
    ROGUE = {
        2098,   -- Eviscerate / Ausweiden
        1943,   -- Rupture / Blutung
    },
    DRUID = {
        22568,  -- Ferocious Bite / Wilder Biss
        1079,   -- Rip / Zerfetzen
    },
}

local EN_DASH = "\226\128\147"

local finisherNames
local damageCache = {}      -- spellID -> { [points] = { low, high } }
local actionButtons = {}

local function ClassFinishers()
    return FINISHER_IDS[select(2, UnitClass("player"))]
end

local function IsRogue()
    return ClassFinishers() ~= nil
end

local function FinisherNames()
    if finisherNames then return finisherNames end
    finisherNames = {}
    for _, id in ipairs(ClassFinishers() or {}) do
        local name = ns.SpellName(id)
        if name then finisherNames[name] = true end
    end
    return finisherNames
end

---------------------------------------------------------------------------
-- Reading the damage per combo point
---------------------------------------------------------------------------

local function SpellDescription(spellID)
    local text
    if C_Spell and C_Spell.GetSpellDescription then
        text = C_Spell.GetSpellDescription(spellID)
    elseif GetSpellDescription then
        text = GetSpellDescription(spellID)
    end
    if text and not ns.IsSecret(text) and text ~= "" then return text end
end

local function TooltipText(spellID)
    if not (C_TooltipInfo and C_TooltipInfo.GetSpellByID) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetSpellByID, spellID)
    if not ok or not data or not data.lines then return nil end
    local lines = {}
    for _, line in ipairs(data.lines) do
        local left = line.leftText
        if left and not ns.IsSecret(left) then lines[#lines + 1] = left end
    end
    if #lines == 0 then return nil end
    return table.concat(lines, "\n")
end

local function ToNumber(text)
    return tonumber((text:gsub("[%.,]", "")))
end

-- Turns "1 Punkt: 6-10 Schaden" style lines into { [1] = { 6, 10 }, ... }.
local function ParseText(text)
    local damage = {}
    text = text:gsub(EN_DASH, "-")
    for line in text:gmatch("[^\r\n]+") do
        local points, rest = line:match("^%s*(%d)%D-:%s*(.+)$")
        if points then
            local low, high = rest:match("([%d%.,]+)%s*%-%s*([%d%.,]+)")
            if not low then low, high = rest:match("([%d%.,]+)%s+bis%s+([%d%.,]+)") end
            if not low then
                low = rest:match("([%d%.,]+)")
                high = low
            end
            if low then
                damage[tonumber(points)] = { ToNumber(low), ToNumber(high) }
            end
        end
    end
    if next(damage) == nil then return nil end
    return damage
end

function ns.FinisherDamage(spellID)
    if damageCache[spellID] then return damageCache[spellID] end
    local damage
    local description = SpellDescription(spellID)
    if description then damage = ParseText(description) end
    if not damage then
        local tooltip = TooltipText(spellID)
        if tooltip then damage = ParseText(tooltip) end
    end
    if damage then damageCache[spellID] = damage end
    return damage
end

local function ComboPoints()
    local points
    if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
        points = UnitPower("player", Enum.PowerType.ComboPoints)
    end
    if ns.IsSecret(points) then points = nil end
    if (points == nil or points == 0) and GetComboPoints then
        local ok, value = pcall(GetComboPoints, "player", "target")
        if ok and value and not ns.IsSecret(value) then points = value end
    end
    return points or 0
end

---------------------------------------------------------------------------
-- Action buttons (Blizzard bars and bar addons such as RazerNaga)
---------------------------------------------------------------------------

local function ButtonSlot(button)
    local slot
    if button.GetAttribute then slot = button:GetAttribute("action") end
    if type(slot) ~= "number" or slot <= 0 then slot = button.action end
    if type(slot) == "number" and slot > 0 then return slot end
end

local function LooksLikeActionButton(frame)
    if frame:IsForbidden() then return false end
    local kind = frame:GetObjectType()
    if kind ~= "CheckButton" and kind ~= "Button" then return false end
    if not (frame.icon or frame.Icon) then return false end
    return type(frame.action) == "number" or (frame.GetAttribute and frame:GetAttribute("action") ~= nil)
end

local KNOWN_BUTTON_NAMES = {
    { "RazerNagaActionButton", 120 },
    { "ActionButton", 12 },
    { "MultiBarBottomLeftButton", 12 },
    { "MultiBarBottomRightButton", 12 },
    { "MultiBarRightButton", 12 },
    { "MultiBarLeftButton", 12 },
}

local function CollectButtons()
    wipe(actionButtons)
    local seen = {}
    local function Add(frame)
        if frame and not seen[frame] then
            seen[frame] = true
            actionButtons[#actionButtons + 1] = frame
        end
    end
    for _, entry in ipairs(KNOWN_BUTTON_NAMES) do
        for i = 1, entry[2] do
            Add(_G[entry[1] .. i])
        end
    end
    local frame = EnumerateFrames()
    while frame do
        local ok, isButton = pcall(LooksLikeActionButton, frame)
        if ok and isButton then Add(frame) end
        frame = EnumerateFrames(frame)
    end
end

local function ButtonText(button)
    if not button.fhFinisherText then
        local holder = CreateFrame("Frame", nil, button)
        holder:SetAllPoints(button)
        holder:SetFrameLevel(button:GetFrameLevel() + 10)
        local text = holder:CreateFontString(nil, "OVERLAY")
        text:SetPoint("TOP", holder, "TOP", 0, -2)
        text:SetTextColor(1, 0.85, 0.2)
        button.fhFinisherText = text
    end
    button.fhFinisherText:SetFont(STANDARD_TEXT_FONT, ns.db.rogue.fontSize, "OUTLINE")
    return button.fhFinisherText
end

local function FinisherSpellOn(button)
    local slot = ButtonSlot(button)
    if not slot or not GetActionInfo then return nil end
    local kind, id = GetActionInfo(slot)
    if kind ~= "spell" or not id or ns.IsSecret(id) then return nil end
    local name = ns.SpellName(id)
    if name and FinisherNames()[name] then return id, slot end
end

local function Update()
    if not ns.db then return end
    local enabled = ns.db.rogue.finisherDamage and IsRogue()
    local points = enabled and ComboPoints() or 0
    for _, button in ipairs(actionButtons) do
        local spellID = enabled and FinisherSpellOn(button)
        local damage = spellID and points > 0 and ns.FinisherDamage(spellID)
        local values = damage and damage[math.min(points, 5)]
        if values then
            local average = math.floor((values[1] + values[2]) / 2 + 0.5)
            ButtonText(button):SetText(average)
            button.fhFinisherText:Show()
        elseif button.fhFinisherText then
            button.fhFinisherText:Hide()
        end
    end
end

ns.UpdateFinisherDamage = Update

---------------------------------------------------------------------------
-- Diagnostics for /fh test
---------------------------------------------------------------------------

local function Shorten(text, length)
    text = (text or ""):gsub("[\r\n]+", " | ")
    if #text > length then text = text:sub(1, length) .. "…" end
    return text
end

local function DamageSummary(damage)
    if not damage then return "keine Werte erkannt" end
    local parts = {}
    for points = 1, 5 do
        local v = damage[points]
        if v then parts[#parts + 1] = points .. ": " .. v[1] .. "-" .. v[2] end
    end
    return table.concat(parts, ", ")
end

function ns.RogueDiagnostics()
    local lines = {}
    local function Add(text) lines[#lines + 1] = text end
    if not IsRogue() then
        Add("Finisher: nur für Schurken und Druiden.")
        return lines
    end
    CollectButtons()
    Add(string.format("Finisher: Combo-Punkte %d, Aktionstasten gefunden: %d", ComboPoints(), #actionButtons))
    local found = 0
    for _, button in ipairs(actionButtons) do
        local spellID, slot = FinisherSpellOn(button)
        if spellID and found < 4 then
            found = found + 1
            Add(string.format("  %s: %s (Slot %d, Zauber-ID %d)", button:GetName() or "?",
                ns.SpellName(spellID) or "?", slot, spellID))
            Add("    Werte: " .. DamageSummary(ns.FinisherDamage(spellID)))
            Add("    Beschreibung: " .. Shorten(SpellDescription(spellID) or TooltipText(spellID) or "(leer)", 160))
        end
    end
    if found == 0 then
        local firstID = ClassFinishers()[1]
        Add("  Keine Finisher-Taste gefunden. Gesucht wird u. a.: " .. tostring(ns.SpellName(firstID)))
        Add("  Beschreibung: " .. Shorten(SpellDescription(firstID) or TooltipText(firstID) or "(leer)", 160))
    end
    Update()
    return lines
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local rescanPending = false
local function Rescan()
    if rescanPending then return end
    rescanPending = true
    C_Timer.After(1, function()
        rescanPending = false
        if not IsRogue() then return end
        ns.Safe(CollectButtons)
        ns.Safe(Update)
    end)
end

table.insert(ns.loginTasks, function()
    if not IsRogue() then return end
    Rescan()
end)

ns.On("PLAYER_ENTERING_WORLD", Rescan)
ns.On("ACTIONBAR_SLOT_CHANGED", Rescan)
-- Bar addons switch the action slots right after these events (cat form,
-- bar paging), so check again a moment later.
local function UpdateSoon()
    Update()
    C_Timer.After(0.2, function() ns.Safe(Update) end)
end
ns.On("UPDATE_BONUS_ACTIONBAR", UpdateSoon)
ns.On("ACTIONBAR_PAGE_CHANGED", UpdateSoon)
ns.On("UPDATE_SHAPESHIFT_FORM", UpdateSoon)
ns.On("PLAYER_TARGET_CHANGED", Update)
ns.On("PLAYER_REGEN_ENABLED", Update)
ns.On("SPELLS_CHANGED", function()
    wipe(damageCache)
    finisherNames = nil
    Update()
end)
ns.On("UNIT_POWER_FREQUENT", function(unit, powerType)
    if unit == "player" and powerType == "COMBO_POINTS" then Update() end
end)
ns.On("UNIT_POWER_UPDATE", function(unit, powerType)
    if unit == "player" and powerType == "COMBO_POINTS" then Update() end
end)
