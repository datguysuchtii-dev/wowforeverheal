-- ForeverHeal core: saved settings, event dispatch and shared helpers.
--
-- The Forever client is based on the Midnight client: during combat some
-- unit values can be "secret" (displayable, but no math or comparisons).
-- All modules check ns.IsSecret() or use pcall before working with them.

local ADDON_NAME, ns = ...

ns.DEFAULTS = {
    layout = {
        width = 84,
        height = 38,
        spacing = 3,
        scale = 100,          -- percent
    },
    textMode = "prozent",     -- "keine", "prozent", "zahl", "defizit", "beides", "defizitprozent"
    classColors = true,
    urgentThreshold = 35,     -- percent health below which the frame pulses
    aggroEnabled = true,
    aggroThreshold = 50,      -- percent threat at which the warning appears
    aggroIgnoreTanks = true,
    showDebuffs = true,
    showIncoming = true,
    rangeFade = true,
    rangeAlpha = 35,          -- percent opacity for players out of range
    showSolo = true,
    locked = false,
    position = nil,           -- { x, y } top-left in UIParent coordinates

    showTanks = true,
    tankScale = 125,          -- percent of the normal frame size
    tankPosition = nil,
    manualTanks = {},         -- player names marked as tank by hand

    bindings = {
        { key = "BUTTON1", mod = "", action = "target" },
        { key = "BUTTON2", mod = "", action = "menu" },
    },

    buffs = {
        showButton = true,
        disabled = {},        -- buff key -> true when switched off
        raidSalvation = true,
        position = nil,
    },

    combatText = {
        enabled = true,
        hideBlizzard = true,
        outgoing = true,
        incoming = true,
        onNameplates = true,
        schoolColors = false, -- color direct spell damage by magic school
        fontSize = 18,
        incomingPosition = nil,
        outgoingPosition = nil,
        savedCVars = nil,     -- Blizzard settings before we hid their numbers
        categories = {
            melee = { show = true, color = { 1, 1, 1 } },
            ability = { show = true, color = { 1, 0.85, 0.4 } },
            spell = { show = true, color = { 0.4, 0.7, 1 } },
            bleed = { show = true, color = { 0.9, 0.1, 0.1 } },
            dot = { show = true, color = { 0.7, 0.35, 1 } },
            miss = { show = true, color = { 0.6, 0.6, 0.6 } },
            heal = { show = true, color = { 0.2, 1, 0.2 } },
            hot = { show = true, color = { 0.4, 1, 0.8 } },
        },
    },

    rogue = {
        finisherDamage = true,
        fontSize = 12,
    },
}

local PREFIX = "|cff66ccffForeverHeal|r: "

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Copies missing default values into the saved table (recursively for
-- plain settings tables; lists such as bindings are only copied whole).
local LIST_KEYS = { bindings = true, manualTanks = true, disabled = true }

local function CopyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            if type(value) == "table" then
                target[key] = CopyTable(value)
            else
                target[key] = value
            end
        elseif type(value) == "table" and type(target[key]) == "table" and not LIST_KEYS[key] then
            CopyDefaults(target[key], value)
        end
    end
end

---------------------------------------------------------------------------
-- Events: modules register handlers with ns.On(event, fn)
---------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}

-- Lua errors are hidden by default in WoW, so ForeverHeal reports its own
-- errors once in the chat and keeps them for /fh test.
ns.errorList = {}
local seenErrors = {}

function ns.ReportError(err)
    local msg = tostring(err)
    if seenErrors[msg] then return end
    seenErrors[msg] = true
    table.insert(ns.errorList, msg)
    ns.Print("|cffff5555Fehler:|r " .. msg)
end

function ns.Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then ns.ReportError(err) end
end

-- event -> true when registered, or the error text when it failed
ns.eventRegistration = {}

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        local ok, err = pcall(eventFrame.RegisterEvent, eventFrame, event)
        ns.eventRegistration[event] = ok or tostring(err)
    end
    table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then ns.ReportError(err) end
    end
end)

---------------------------------------------------------------------------
-- Work that is not allowed in combat is queued until combat ends
---------------------------------------------------------------------------

local queued = {}

function ns.RunOutOfCombat(key, fn)
    if InCombatLockdown() then
        queued[key] = fn
        return false
    end
    fn()
    return true
end

ns.On("PLAYER_REGEN_ENABLED", function()
    for key, fn in pairs(queued) do
        queued[key] = nil
        ns.Safe(fn)
    end
end)

---------------------------------------------------------------------------
-- Spell helpers
---------------------------------------------------------------------------

function ns.SpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(spellID)
    end
    return (GetSpellInfo(spellID))
end

function ns.SpellIcon(spellID)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(spellID)
    end
    return select(3, GetSpellInfo(spellID))
end

function ns.KnowsSpell(spellID)
    if IsPlayerSpell and IsPlayerSpell(spellID) then return true end
    if IsSpellKnown and IsSpellKnown(spellID) then return true end
    return false
end

-- Returns the aura data of a helpful/harmful aura by name, or nil.
function ns.FindAuraByName(unit, name, filter)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return nil end
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, filter)
        if not aura then return nil end
        if not ns.IsSecret(aura.name) and aura.name == name then
            return aura
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Group helpers
---------------------------------------------------------------------------

function ns.GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            units[#units + 1] = "raid" .. i
        end
    else
        units[1] = "player"
        for i = 1, GetNumSubgroupMembers() do
            units[#units + 1] = "party" .. i
        end
    end
    return units
end

local function ShortName(unit)
    local name = UnitName(unit)
    if ns.IsSecret(name) then return nil end
    return name
end

function ns.IsTank(unit)
    if not unit or not UnitExists(unit) then return false end
    local name = ShortName(unit)
    if name and ns.db.manualTanks[name] then return true end
    if UnitGroupRolesAssigned then
        local role = UnitGroupRolesAssigned(unit)
        if not ns.IsSecret(role) and role == "TANK" then return true end
    end
    if GetPartyAssignment then
        local ok, isMainTank = pcall(GetPartyAssignment, "MAINTANK", unit)
        if ok and not ns.IsSecret(isMainTank) and isMainTank then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    ForeverHealDB = ForeverHealDB or {}
    CopyDefaults(ForeverHealDB, ns.DEFAULTS)
    ns.db = ForeverHealDB
end)

-- Modules add their setup functions here; they run once at PLAYER_LOGIN.
ns.loginTasks = {}

ns.On("PLAYER_LOGIN", function()
    for _, task in ipairs(ns.loginTasks) do
        ns.Safe(task)
    end
end)
