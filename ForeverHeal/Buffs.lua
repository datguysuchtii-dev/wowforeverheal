-- ForeverHeal buff button: one click casts the next missing buff on the next
-- group member that needs it. Paladins get the most useful blessing per
-- target (by class and tank role). The button can only be prepared out of
-- combat, which is when buffing happens anyway.

local _, ns = ...
local IsSecret = ns.IsSecret

local REFRESH_SECONDS = 60     -- buffs with less time left count as missing

-- id = single target spell (rank 1), group = group version (counts as present)
local CLASS_BUFFS = {
    PRIEST = {
        { key = "fort", id = 1243, group = 21562 },
        { key = "spirit", id = 14752, group = 27681, manaOnly = true },
        { key = "shadow", id = 976, group = 27683 },
    },
    MAGE = {
        { key = "int", id = 1459, group = 23028, manaOnly = true },
    },
    DRUID = {
        { key = "motw", id = 1126, group = 21849 },
    },
}

local BLESSINGS = {
    might = { id = 19740, group = 25782 },
    wisdom = { id = 19742, group = 25894 },
    kings = { id = 20217, group = 25898 },
    salvation = { id = 1038, group = 25895 },
    light = { id = 19977, group = 25890 },
    sanctuary = { id = 20911, group = 25899 },
}

-- Which blessing makes most sense, best first. The first one the paladin
-- knows and the target does not have yet is used.
local BLESSING_PRIORITY = {
    TANK = { "kings", "sanctuary", "might", "light" },
    WARRIOR = { "might", "kings", "light" },
    ROGUE = { "might", "kings", "light" },
    HUNTER = { "kings", "wisdom", "might" },
    MAGE = { "wisdom", "kings", "light" },
    WARLOCK = { "kings", "wisdom", "light" },
    PRIEST = { "wisdom", "kings", "light" },
    DRUID = { "wisdom", "kings", "might" },
    SHAMAN = { "wisdom", "kings", "might" },
    PALADIN = { "wisdom", "kings", "might" },
    DEFAULT = { "kings", "might", "wisdom" },
}

-- In raids, damage dealers profit most from Salvation (less threat).
local SALVATION_CLASSES = { WARRIOR = true, ROGUE = true, MAGE = true, WARLOCK = true, HUNTER = true }

local function IsTrue(value)
    return not IsSecret(value) and value and true or false
end

local function PlayerClass()
    return select(2, UnitClass("player"))
end

---------------------------------------------------------------------------
-- Aura checks (out of combat, values are not secret there)
---------------------------------------------------------------------------

local function Remaining(aura)
    local expires = aura.expirationTime
    if IsSecret(expires) or not expires or expires == 0 then return math.huge end
    return expires - GetTime()
end

local function FindBuff(unit, name)
    -- Looked up by the game itself, so it also works when aura names are secret.
    if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
        if ok then return aura end
    end
    return ns.FindAuraByName(unit, name, "HELPFUL")
end

local function HasBuff(unit, def)
    for _, id in ipairs({ def.id, def.group }) do
        local name = id and ns.SpellName(id)
        if name then
            local aura = FindBuff(unit, name)
            if aura and Remaining(aura) > REFRESH_SECONDS then return true end
        end
    end
    return false
end

local blessingByName

local function BlessingNames()
    if blessingByName then return blessingByName end
    blessingByName = {}
    for key, def in pairs(BLESSINGS) do
        for _, id in ipairs({ def.id, def.group }) do
            local name = ns.SpellName(id)
            if name then blessingByName[name] = key end
        end
    end
    return blessingByName
end

-- Blessing the player has put on this unit: key, remaining seconds.
local function MyBlessingOn(unit)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return nil end
    local names = BlessingNames()
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL|PLAYER")
        if not aura then return nil end
        if not IsSecret(aura.name) and names[aura.name] then
            return names[aura.name], Remaining(aura)
        end
    end
    return nil
end

-- Plain true/false, or nil when the game does not tell (secret or no answer).
local function Known(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or value == nil or IsSecret(value) then return nil end
    return value and true or false
end

-- Whether the unit can get a buff now; false plus a reason when not.
-- Values the game keeps secret count as "yes": the cast itself then tells
-- (Forever hides some of them for group members even out of combat, which
-- used to skip everyone but yourself).
local function CanBuff(unit, spellID)
    if not UnitExists(unit) then return false, "fehlt" end
    if Known(UnitIsDeadOrGhost, unit) == true then return false, "tot" end
    if Known(UnitIsConnected, unit) == false then return false, "offline" end
    if Known(UnitIsUnit, unit, "player") == true then return true end
    if Known(UnitIsVisible, unit) == false then return false, "zu weit weg" end
    -- The buff's own range is the best check; UnitInRange (about 40 m) is the fallback.
    local name = spellID and ns.SpellName(spellID)
    if name and C_Spell and C_Spell.IsSpellInRange then
        local inSpellRange = Known(C_Spell.IsSpellInRange, name, unit)
        if inSpellRange ~= nil then
            if inSpellRange then return true end
            return false, "außer Reichweite"
        end
    end
    if UnitInRange then
        local ok, inRange, checked = pcall(UnitInRange, unit)
        if ok and not IsSecret(inRange) and not IsSecret(checked) and checked and not inRange then
            return false, "außer Reichweite"
        end
    end
    return true
end

local function UsesMana(unit)
    local powerType = UnitPowerType(unit)
    return not IsSecret(powerType) and powerType == 0
end

---------------------------------------------------------------------------
-- Choosing what to cast
---------------------------------------------------------------------------

function ns.ChooseBlessing(unit)
    local myKey, remaining = MyBlessingOn(unit)
    if myKey then
        if remaining > REFRESH_SECONDS then return nil end
        if ns.KnowsSpell(BLESSINGS[myKey].id) then return myKey end
    end
    local _, class = UnitClass(unit)
    local isTank = ns.IsTank(unit)
    local list = isTank and BLESSING_PRIORITY.TANK or BLESSING_PRIORITY[class] or BLESSING_PRIORITY.DEFAULT
    if ns.db.buffs.raidSalvation and IsInRaid() and not isTank and SALVATION_CLASSES[class] then
        list = { "salvation", unpack(list) }
    end
    for _, key in ipairs(list) do
        local def = BLESSINGS[key]
        if ns.KnowsSpell(def.id) and not HasBuff(unit, def) then
            return key
        end
    end
    return nil
end

function ns.BlessingSpellID(key)
    return BLESSINGS[key] and BLESSINGS[key].id
end

-- Buffs this character can give, for the options window.
function ns.AvailableBuffs()
    local list = {}
    local class = PlayerClass()
    if class == "PALADIN" then
        for _, def in pairs(BLESSINGS) do
            if ns.KnowsSpell(def.id) then
                list[1] = { key = "blessing", label = "Passenden Segen automatisch wählen" }
                break
            end
        end
    end
    for _, def in ipairs(CLASS_BUFFS[class] or {}) do
        if ns.KnowsSpell(def.id) then
            list[#list + 1] = { key = def.key, label = ns.SpellName(def.id) or def.key }
        end
    end
    return list
end

-- Returns the next cast { spellID, unit } and how many buffs are missing.
-- unitNeeds maps unit -> spellID for the small icons on the raid frames.
-- skipped maps unit -> reason for members that need a buff but can't get it now.
local function FindMissing()
    local first, missing, unitNeeds, skipped = nil, 0, {}, {}
    local units = ns.GroupUnits()
    local disabled = ns.db.buffs.disabled

    if PlayerClass() == "PALADIN" and not disabled.blessing then
        for _, unit in ipairs(units) do
            local key = UnitExists(unit) and ns.ChooseBlessing(unit)
            if key then
                local spellID = BLESSINGS[key].id
                local ok, reason = CanBuff(unit, spellID)
                if ok then
                    missing = missing + 1
                    unitNeeds[unit] = unitNeeds[unit] or spellID
                    first = first or { spellID = spellID, unit = unit }
                else
                    skipped[unit] = skipped[unit] or reason
                end
            end
        end
    end

    for _, def in ipairs(CLASS_BUFFS[PlayerClass()] or {}) do
        if ns.KnowsSpell(def.id) and not disabled[def.key] then
            for _, unit in ipairs(units) do
                if UnitExists(unit) and (not def.manaOnly or UsesMana(unit)) and not HasBuff(unit, def) then
                    local ok, reason = CanBuff(unit, def.id)
                    if ok then
                        missing = missing + 1
                        unitNeeds[unit] = unitNeeds[unit] or def.id
                        first = first or { spellID = def.id, unit = unit }
                    else
                        skipped[unit] = skipped[unit] or reason
                    end
                end
            end
        end
    end
    return first, missing, unitNeeds, skipped
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------

local button

local function SavePosition(self)
    ns.db.buffs.position = { x = self:GetLeft(), y = self:GetBottom() }
end

local function ApplyPosition()
    button:ClearAllPoints()
    local pos = ns.db.buffs.position
    if pos then
        button:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        button:SetPoint("CENTER", UIParent, "CENTER", -300, 0)
    end
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("ForeverHeal – Buff-Knopf")
    local nextCast = self.nextCast
    if nextCast then
        GameTooltip:AddLine(string.format("Nächster: %s auf %s",
            ns.SpellName(nextCast.spellID) or "?", UnitName(nextCast.unit) or "?"), 1, 1, 1)
        GameTooltip:AddLine(string.format("Noch %d fehlende Buffs", self.missing or 0), 0.8, 0.8, 0.8)
    elseif next(self.skipped or {}) then
        GameTooltip:AddLine("Alle erreichbaren sind gebufft.", 0.4, 1, 0.4)
    else
        GameTooltip:AddLine("Alle sind gebufft.", 0.4, 1, 0.4)
    end
    if next(self.skipped or {}) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Fehlt noch, gerade nicht möglich:")
        for unit, reason in pairs(self.skipped) do
            local name = UnitName(unit)
            if IsSecret(name) or not name then name = unit end
            GameTooltip:AddDoubleLine(name, reason, 1, 1, 1, 1, 0.5, 0.3)
        end
    end
    if PlayerClass() == "PALADIN" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Segen-Plan:")
        for _, unit in ipairs(ns.GroupUnits()) do
            if UnitExists(unit) then
                local key = ns.ChooseBlessing(unit)
                local myKey = MyBlessingOn(unit)
                local shown = key or myKey
                local text = shown and ns.SpellName(BLESSINGS[shown].id) or "–"
                local r, g, b = 0.6, 0.6, 0.6
                if key then r, g, b = 1, 0.8, 0.2 elseif myKey then r, g, b = 0.4, 1, 0.4 end
                GameTooltip:AddDoubleLine(UnitName(unit) or unit, text, 1, 1, 1, r, g, b)
            end
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Klick: Buff wirken", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Shift + Ziehen: verschieben", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function CreateButton()
    button = CreateFrame("Button", "ForeverHealBuffButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(38, 38)
    button:SetFrameStrata("MEDIUM")
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetMovable(true)
    button:SetClampedToScreen(true)
    button:RegisterForDrag("LeftButton")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(button)
    bg:SetColorTexture(0, 0, 0, 0.8)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 2, -2)
    button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(button.icon)
    highlight:SetColorTexture(1, 1, 1, 0.15)

    button.count = button:CreateFontString(nil, "OVERLAY")
    button.count:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
    button.count:SetPoint("BOTTOMRIGHT", -2, 2)
    button.label = button:CreateFontString(nil, "OVERLAY")
    button.label:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    button.label:SetPoint("TOP", button, "BOTTOM", 0, -2)

    button:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
    end)
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:HookScript("PostClick", function() C_Timer.After(0.4, ns.RefreshBuffs) end)

    ApplyPosition()
end

local function UpdateFrameIcons(unitNeeds)
    for _, b in ipairs(ns.buttons or {}) do
        if not b.buffIcon and b.nameText then
            b.buffIcon = b.nameText:GetParent():CreateTexture(nil, "OVERLAY")
            b.buffIcon:SetPoint("TOPLEFT", 3, -3)
            b.buffIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        if b.buffIcon then
            local spellID = b.unit and unitNeeds[b.unit]
            if spellID then
                local size = math.max(8, math.floor(b:GetHeight() * 0.3))
                b.buffIcon:SetSize(size, size)
                b.buffIcon:SetTexture(ns.SpellIcon(spellID))
                b.buffIcon:Show()
            else
                b.buffIcon:Hide()
            end
        end
    end
end

local function HasAnyBuff()
    return #ns.AvailableBuffs() > 0
end

function ns.RefreshBuffs()
    if not button then return end
    ns.RunOutOfCombat("buffs", function()
        if not ns.db.buffs.showButton or not HasAnyBuff() then
            button:Hide()
            UpdateFrameIcons({})
            return
        end
        button:Show()
        local nextCast, missing, unitNeeds, skipped = FindMissing()
        button.nextCast, button.missing, button.skipped = nextCast, missing, skipped
        UpdateFrameIcons(unitNeeds)
        if nextCast then
            button:SetAttribute("type1", "spell")
            button:SetAttribute("spell1", ns.SpellName(nextCast.spellID))
            button:SetAttribute("unit", nextCast.unit)
            button.icon:SetTexture(ns.SpellIcon(nextCast.spellID))
            button.icon:SetDesaturated(false)
            button.count:SetText(missing)
            button.label:SetText(UnitName(nextCast.unit) or "")
        else
            button:SetAttribute("type1", nil)
            button:SetAttribute("spell1", nil)
            button:SetAttribute("unit", nil)
            local available = ns.AvailableBuffs()[1]
            local iconID = PlayerClass() == "PALADIN" and BLESSINGS.might.id
            if not iconID then
                for _, def in ipairs(CLASS_BUFFS[PlayerClass()] or {}) do
                    if def.key == available.key then iconID = def.id end
                end
            end
            button.icon:SetTexture(iconID and ns.SpellIcon(iconID) or 134400)
            button.icon:SetDesaturated(true)
            button.count:SetText("")
            button.label:SetText(next(skipped) and "Rest außer Reichweite" or "Alles gebufft")
        end
        if GameTooltip:GetOwner() == button then ShowTooltip(button) end
    end)
end

local refreshPending = false

local function RequestRefresh()
    if refreshPending or InCombatLockdown() then return end
    refreshPending = true
    C_Timer.After(0.3, function()
        refreshPending = false
        ns.RefreshBuffs()
    end)
end

table.insert(ns.loginTasks, function()
    CreateButton()
    ns.RefreshBuffs()
    -- Range changes produce no events, so check every few seconds.
    C_Timer.NewTicker(3, RequestRefresh)
end)

ns.On("UNIT_AURA", RequestRefresh)
ns.On("GROUP_ROSTER_UPDATE", RequestRefresh)
ns.On("SPELLS_CHANGED", function()
    blessingByName = nil
    RequestRefresh()
end)
ns.On("PLAYER_ENTERING_WORLD", RequestRefresh)

BINDING_HEADER_FOREVERHEAL = "ForeverHeal"
_G["BINDING_NAME_CLICK ForeverHealBuffButton:LeftButton"] = "Nächsten Buff wirken"
