-- Lebenszahlen: shows unit health as numbers and/or percent on the
-- target, focus, boss frames and enemy nameplates.
--
-- The Forever client is based on the Midnight client. During combat some
-- unit values may be "secret": addons can display them, but not do math or
-- comparisons with them. Every place that touches health values therefore
-- either checks issecretvalue() or runs inside pcall, so the addon degrades
-- gracefully instead of throwing Lua errors.

local ADDON_NAME, ns = ...

local DEFAULTS = {
    mode = "beides",          -- "zahl", "prozent" or "beides"
    nameplates = true,
    fontSize = 11,
    plateFontSize = 9,
    hideBlizzardText = true,
}

local db
local displays = {}           -- unit token -> { text = FontString, compact = bool }

local PREFIX = "|cff33ff99Lebenszahlen|r: "

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

---------------------------------------------------------------------------
-- Number formatting (only used for non-secret values)
---------------------------------------------------------------------------

local function GroupThousands(n)
    local s = tostring(math.floor(n + 0.5))
    local grouped = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if grouped:sub(1, 1) == "." then
        grouped = grouped:sub(2)
    end
    return grouped
end

local function Decimal(fmt, value)
    return (string.format(fmt, value):gsub("%.", ","))
end

local function ShortNumber(n)
    if n >= 1e9 then
        return Decimal("%.1f", n / 1e9) .. " Mrd"
    elseif n >= 1e6 then
        return Decimal("%.1f", n / 1e6) .. " Mio"
    elseif n >= 1e5 then
        return string.format("%.0f", n / 1e3) .. " Tsd"
    end
    return GroupThousands(n)
end

local function PercentText(hp, maxHp)
    local pct = hp / maxHp * 100
    local shown = math.floor(pct + 0.5)
    if hp < maxHp and shown >= 100 then shown = 99 end
    if hp > 0 and shown <= 0 then shown = 1 end
    return shown .. " %"
end

---------------------------------------------------------------------------
-- Building the text
---------------------------------------------------------------------------

-- Returns the pieces (current, max, percent) as strings. With secret values
-- the strings come from Blizzard functions and are secret themselves; they
-- can still be passed to string.format and FontString:SetText.
local function HealthPieces(unit, compact)
    local wantNumbers = db.mode ~= "prozent"
    local wantPercent = db.mode ~= "zahl"
    local hp, maxHp = UnitHealth(unit), UnitHealthMax(unit)
    local cur, max, pct

    if not IsSecret(hp) and not IsSecret(maxHp) then
        if not maxHp or maxHp <= 0 then return end
        if wantNumbers then
            cur = ShortNumber(hp)
            if not compact then max = ShortNumber(maxHp) end
        end
        if wantPercent then pct = PercentText(hp, maxHp) end
        return cur, max, pct
    end

    -- Secret path: let Blizzard do the formatting.
    if wantNumbers and AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, hp)
        if ok then cur = s end
        if not compact then
            ok, s = pcall(AbbreviateNumbers, maxHp)
            if ok then max = s end
        end
    end
    if wantPercent and UnitHealthPercent then
        local curve = CurveConstants and CurveConstants.ScaleTo100
        local ok, p = pcall(UnitHealthPercent, unit, false, curve)
        if ok and p ~= nil then
            local okFmt, s = pcall(string.format, "%.0f %%", p)
            if okFmt then pct = s end
        end
    end
    return cur, max, pct
end

local function BuildText(unit, compact)
    if not UnitExists(unit) then return nil end

    local dead = UnitIsDeadOrGhost(unit)
    if not IsSecret(dead) and dead then
        return "Tot"
    end

    local ok, cur, max, pct = pcall(HealthPieces, unit, compact)
    if not ok then return nil end

    local fmt, args = {}, {}
    if cur and max then
        fmt[#fmt + 1] = "%s / %s"
        args[#args + 1] = cur
        args[#args + 1] = max
    elseif cur then
        fmt[#fmt + 1] = "%s"
        args[#args + 1] = cur
    end
    if pct then
        fmt[#fmt + 1] = "%s"
        args[#args + 1] = pct
    end
    if #args == 0 then return nil end

    local okFmt, text = pcall(string.format, table.concat(fmt, "  ·  "), unpack(args))
    if okFmt then return text end
    return nil
end

---------------------------------------------------------------------------
-- Display handling
---------------------------------------------------------------------------

local function UpdateUnit(unit)
    local display = displays[unit]
    if not display then return end
    local text = BuildText(unit, display.compact)
    if text == nil then
        display.text:SetText("")
        return
    end
    if not pcall(display.text.SetText, display.text, text) then
        display.text:SetText("")
    end
end

local function UpdateAll()
    for unit in pairs(displays) do
        UpdateUnit(unit)
    end
end

local function CreateText(bar, size)
    local holder = CreateFrame("Frame", nil, bar)
    holder:SetAllPoints(bar)
    holder:SetFrameLevel(bar:GetFrameLevel() + 5)
    local text = holder:CreateFontString(nil, "OVERLAY")
    text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    text:SetPoint("CENTER", holder, "CENTER", 0, 0)
    text:SetTextColor(1, 1, 1)
    text:SetWordWrap(false)
    return text
end

local BLIZZARD_TEXT_KEYS = { "TextString", "HealthBarText", "LeftText", "RightText" }

local function HideBlizzardText(bar)
    for _, owner in ipairs({ bar, bar:GetParent() }) do
        if owner then
            for _, key in ipairs(BLIZZARD_TEXT_KEYS) do
                local region = owner[key]
                if type(region) == "table" and region.SetAlpha then
                    region:SetAlpha(0)
                end
            end
        end
    end
end

local function FindHealthBar(frame)
    if not frame then return nil end
    local bar = frame.healthbar or frame.HealthBar
    if not bar and frame.GetName and frame:GetName() then
        bar = _G[frame:GetName() .. "HealthBar"]
    end
    if not bar then
        local content = frame.TargetFrameContent
        local main = content and content.TargetFrameContentMain
        local container = main and main.HealthBarsContainer
        bar = container and container.HealthBar
    end
    return bar
end

local function AttachToFrame(frame, unit)
    local bar = FindHealthBar(frame)
    if not bar then return false end
    if db.hideBlizzardText then HideBlizzardText(bar) end
    displays[unit] = { text = CreateText(bar, db.fontSize), compact = false }
    return true
end

local function AttachStaticFrames()
    AttachToFrame(TargetFrame, "target")
    AttachToFrame(FocusFrame, "focus")
    for i = 1, (MAX_BOSS_FRAMES or 5) do
        AttachToFrame(_G["Boss" .. i .. "TargetFrame"], "boss" .. i)
    end
end

local function IsForbidden(frame)
    return frame and frame.IsForbidden and frame:IsForbidden()
end

local function AttachNameplate(unit)
    if not db.nameplates or not C_NamePlate then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or IsForbidden(plate) then return end
    local uf = plate.UnitFrame
    if not uf or IsForbidden(uf) then return end

    local canAttack = UnitCanAttack("player", unit)
    if IsSecret(canAttack) or not canAttack then
        if plate.LebenszahlenText then plate.LebenszahlenText:SetText("") end
        return
    end

    local bar = uf.healthBar or uf.HealthBar
        or (uf.HealthBarsContainer and (uf.HealthBarsContainer.healthBar or uf.HealthBarsContainer.HealthBar))
    if not bar then return end

    if not plate.LebenszahlenText then
        plate.LebenszahlenText = CreateText(bar, db.plateFontSize)
    end
    displays[unit] = { text = plate.LebenszahlenText, compact = true }
    UpdateUnit(unit)
end

local function DetachNameplate(unit)
    local display = displays[unit]
    if display then
        display.text:SetText("")
        displays[unit] = nil
    end
end

local function RefreshNameplates()
    for unit in pairs(displays) do
        if unit:find("^nameplate") then DetachNameplate(unit) end
    end
    if db.nameplates and C_NamePlate and C_NamePlate.GetNamePlates then
        for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
            local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
            if unit and not IsSecret(unit) then AttachNameplate(unit) end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")

local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= ADDON_NAME then return end
    LebenszahlenDB = LebenszahlenDB or {}
    for key, value in pairs(DEFAULTS) do
        if LebenszahlenDB[key] == nil then LebenszahlenDB[key] = value end
    end
    db = LebenszahlenDB
    events:UnregisterEvent("ADDON_LOADED")
end

function handlers.PLAYER_LOGIN()
    AttachStaticFrames()
    UpdateAll()
end

function handlers.PLAYER_ENTERING_WORLD()
    RefreshNameplates()
    UpdateAll()
end

function handlers.UNIT_HEALTH(unit)
    if unit and not IsSecret(unit) then UpdateUnit(unit) end
end
handlers.UNIT_MAXHEALTH = handlers.UNIT_HEALTH

function handlers.PLAYER_TARGET_CHANGED() UpdateUnit("target") end
function handlers.PLAYER_FOCUS_CHANGED() UpdateUnit("focus") end

function handlers.INSTANCE_ENCOUNTER_ENGAGE_UNIT()
    for i = 1, (MAX_BOSS_FRAMES or 5) do UpdateUnit("boss" .. i) end
end

function handlers.NAME_PLATE_UNIT_ADDED(unit)
    if unit and not IsSecret(unit) then AttachNameplate(unit) end
end

function handlers.NAME_PLATE_UNIT_REMOVED(unit)
    if unit and not IsSecret(unit) then DetachNameplate(unit) end
end

events:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end)

for event in pairs(handlers) do
    -- Some events may not exist on every client build; ignore those.
    pcall(events.RegisterEvent, events, event)
end

---------------------------------------------------------------------------
-- Settings API (used by the options window in Options.lua)
---------------------------------------------------------------------------

ns.MODE_NAMES = { zahl = "Nur Lebenszahlen", prozent = "Nur Prozent", beides = "Lebenszahlen und Prozent" }
ns.FONT_SIZE_RANGE = { 8, 20 }
ns.PLATE_FONT_SIZE_RANGE = { 6, 16 }

function ns.GetSettings()
    return db
end

local function ApplyFontSizes()
    for unit, display in pairs(displays) do
        local size = unit:find("^nameplate") and db.plateFontSize or db.fontSize
        display.text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
end

function ns.SetMode(mode)
    if not ns.MODE_NAMES[mode] then return end
    db.mode = mode
    UpdateAll()
end

function ns.SetFontSize(size)
    db.fontSize = size
    ApplyFontSizes()
end

function ns.SetPlateFontSize(size)
    db.plateFontSize = size
    ApplyFontSizes()
end

function ns.SetNameplates(enabled)
    db.nameplates = enabled and true or false
    RefreshNameplates()
end

-- Builds an example text in the current mode, for the options preview.
function ns.PreviewText(compact)
    local hp, maxHp = 12450, 18300
    local parts = {}
    if db.mode ~= "prozent" then
        parts[#parts + 1] = compact and ShortNumber(hp) or (ShortNumber(hp) .. " / " .. ShortNumber(maxHp))
    end
    if db.mode ~= "zahl" then
        parts[#parts + 1] = PercentText(hp, maxHp)
    end
    return table.concat(parts, "  ·  ")
end
