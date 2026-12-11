-- ForeverHeal rogue helper: shows on the action buttons how much damage a
-- finisher (Eviscerate, Rupture) would do with the current combo points.
-- The values come from the spell description, which lists the damage per
-- combo point ("1 Punkt: 6-10 Schaden", "2 Punkte: ..."). Bonuses that the
-- description does not contain (attack power, talents) are not included.

local _, ns = ...

local FINISHER_IDS = {
    2098,   -- Eviscerate / Ausweiden
    1943,   -- Rupture / Blutung
}

local finisherNames
local damageCache = {}      -- spellID -> { [points] = { low, high } }
local actionButtons = {}

local function IsRogue()
    return select(2, UnitClass("player")) == "ROGUE"
end

local function FinisherNames()
    if finisherNames then return finisherNames end
    finisherNames = {}
    for _, id in ipairs(FINISHER_IDS) do
        local name = ns.SpellName(id)
        if name then finisherNames[name] = true end
    end
    return finisherNames
end

local function SpellDescription(spellID)
    if C_Spell and C_Spell.GetSpellDescription then
        return C_Spell.GetSpellDescription(spellID)
    end
    if GetSpellDescription then return GetSpellDescription(spellID) end
end

local function ToNumber(text)
    return tonumber((text:gsub("[%.,]", "")))
end

-- Reads "1 Punkt: 6-10 Schaden" style lines into { [1] = { 6, 10 }, ... }.
local function ParseDamage(spellID)
    if damageCache[spellID] then return damageCache[spellID] end
    local description = SpellDescription(spellID)
    if not description or ns.IsSecret(description) then return nil end
    local damage = {}
    for line in description:gmatch("[^\r\n]+") do
        local points, rest = line:match("^%s*(%d)%D-:%s*(.+)$")
        if points then
            local low, high = rest:match("([%d%.,]+)%s*%-%s*([%d%.,]+)")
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
    damageCache[spellID] = damage
    return damage
end

local function ComboPoints()
    local points
    if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
        points = UnitPower("player", Enum.PowerType.ComboPoints)
    end
    if (points == nil or points == 0) and GetComboPoints then
        local ok, value = pcall(GetComboPoints, "player", "target")
        if ok and value then points = value end
    end
    if ns.IsSecret(points) then return nil end
    return points or 0
end

---------------------------------------------------------------------------
-- Action buttons (Blizzard bars and bar addons such as RazerNaga)
---------------------------------------------------------------------------

local function ButtonSlot(button)
    local slot = button.action
    if type(slot) ~= "number" and button.GetAttribute then
        slot = button:GetAttribute("action")
    end
    if type(slot) == "number" and slot > 0 then return slot end
end

local function IsActionButton(frame)
    if frame:IsForbidden() then return false end
    local kind = frame:GetObjectType()
    if kind ~= "CheckButton" and kind ~= "Button" then return false end
    return (frame.icon or frame.Icon) ~= nil and ButtonSlot(frame) ~= nil
end

local function CollectButtons()
    wipe(actionButtons)
    local frame = EnumerateFrames()
    while frame do
        local ok, isButton = pcall(IsActionButton, frame)
        if ok and isButton then actionButtons[#actionButtons + 1] = frame end
        frame = EnumerateFrames(frame)
    end
end

local function ButtonText(button)
    if not button.fhFinisherText then
        local text = button:CreateFontString(nil, "OVERLAY")
        text:SetPoint("TOP", button, "TOP", 0, -2)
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
    if kind ~= "spell" or not id then return nil end
    local name = ns.SpellName(id)
    if name and FinisherNames()[name] then return id end
end

local function Update()
    if not ns.db then return end
    local enabled = ns.db.rogue.finisherDamage and IsRogue()
    local points = enabled and ComboPoints() or 0
    for _, button in ipairs(actionButtons) do
        local spellID = enabled and FinisherSpellOn(button)
        local damage = spellID and points > 0 and ParseDamage(spellID)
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

local rescanPending = false
local function Rescan()
    if rescanPending then return end
    rescanPending = true
    C_Timer.After(1, function()
        rescanPending = false
        if not IsRogue() then return end
        CollectButtons()
        Update()
    end)
end

table.insert(ns.loginTasks, function()
    if not IsRogue() then return end
    Rescan()
end)

ns.On("PLAYER_ENTERING_WORLD", Rescan)
ns.On("ACTIONBAR_SLOT_CHANGED", Rescan)
ns.On("UPDATE_BONUS_ACTIONBAR", Update)
ns.On("ACTIONBAR_PAGE_CHANGED", Update)
ns.On("PLAYER_TARGET_CHANGED", Update)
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
