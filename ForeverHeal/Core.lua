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
    textMode = "prozent",     -- "keine", "prozent", "zahl", "defizit", "beides", "defizitprozent", "lebendefizit", "alles"
    textModeMain = "gruppe",  -- main tank: own text mode, "gruppe" = same as the group
    textModeSecond = "gruppe",
    titles = {
        show = true,
        group = "ForeverHeal – Gruppe",
        tank = "ForeverHeal – Tanks",
        style = "balken",     -- "balken" (filled bar) or "text" (text only)
        align = "mitte",      -- "mitte" or "links"
        color = { 0.1, 0.4, 0.8, 0.85 },
        textColor = { 1, 1, 1 },
    },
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
    hideBlizzardFrames = false, -- hide Blizzard's own party/raid frames
    locked = false,
    position = nil,           -- { x, y } top-left in UIParent coordinates

    showTanks = true,
    tankScale = 125,          -- percent of the normal frame size
    tankPosition = nil,
    manualTanks = {},         -- name -> "main", "second" or true (plain tank)
    tankColors = {
        main = { 1, 0.85, 0.1 },
        second = { 0, 0.9, 0.9 },
    },
    tankColorBars = false,
    skin = "schlicht",
    ticks = {
        enabled = true,       -- own numbers for the ticks of your bleeds/DoTs on the target
        showIcon = true,
        fontSize = 20,
        anchor = "fest",      -- "fest" (movable spot) or "gegner" (target nameplate)
        position = { x = 0, y = 160 },
        colors = {
            bleed = { 1, 0.15, 0.15 },
            dot = { 0.75, 0.4, 1 },
            poison = { 0.3, 0.9, 0.2 },
        },
    },
    cooldowns = {
        enabled = true,
        kinds = { def = true, heal = true, dmg = false },
        chat = false,         -- short note in your chat window
        size = 55,            -- icon size in % of the frame height
    },
    auras = {
        debuffFilter = "entfernbar", -- "entfernbar" or "alle"
        debuffCount = 3,
        showBuffs = false,
        buffFilter = "eigene",       -- "eigene" (yours, e.g. HoTs) or "alle"
        buffCount = 3,
        iconScale = 100,
    },        -- design, see ns.SKINS in Frames.lua    -- color the whole health bar instead of a border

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

    rogue = {
        finisherDamage = true,
        fontSize = 12,
    },

    combo = {                 -- combo points for rogues and cat druids
        nameplate = true,     -- under the target's nameplate
        targetFrame = false,  -- above the name on the target frame
        size = 10,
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

-- "main" or "second" for tanks given that role by hand, otherwise nil.
function ns.TankRank(unit)
    if not unit or not UnitExists(unit) then return nil end
    local name = ShortName(unit)
    local value = name and ns.db.manualTanks[name]
    if value == "main" or value == "second" then return value end
    return nil
end

-- Gives a manually marked tank a role; only one player per role.
function ns.SetTankRole(name, role)
    if role == "main" or role == "second" then
        for other, value in pairs(ns.db.manualTanks) do
            if value == role then ns.db.manualTanks[other] = true end
        end
        ns.db.manualTanks[name] = role
    else
        ns.db.manualTanks[name] = true
    end
end

-- Role for a newly added tank: main first, then second, then plain.
function ns.NextFreeTankRole()
    local used = {}
    for _, value in pairs(ns.db.manualTanks) do used[value] = true end
    if not used.main then return "main" end
    if not used.second then return "second" end
    return nil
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
    -- The colored combat text was removed (combat log is blocked on
    -- Forever). Give Blizzard's numbers back if they were switched off.
    local oldCombatText = ForeverHealDB.combatText
    if oldCombatText then
        for name, value in pairs(oldCombatText.savedCVars or {}) do
            pcall(SetCVar, name, value)
        end
        ForeverHealDB.combatText = nil
    end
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
