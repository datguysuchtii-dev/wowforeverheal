-- ForeverHeal tick numbers: own, colored numbers for the ticks of YOUR
-- bleeds and DoTs on your target.
--
-- The combat log is blocked on WoW Forever, so the real hits cannot be
-- read. What addons can still see: your own debuffs on the target with
-- their start and end time, and the debuff tooltip ("... 47 Schaden alle
-- 2 Sek."). From that the ticks are worked out: the number is the value
-- from the tooltip, shown on the moment the tick is due. It is an
-- estimate, not the real hit (resists, absorbs or a dying target are not
-- known).

local _, ns = ...
local IsSecret = ns.IsSecret

local BLEED_IDS = {}
for _, id in ipairs({
    1079, 9492, 9493, 9752, 9894, 9896,           -- Rip
    1822, 1823, 1824, 9904,                       -- Rake
    9007, 9824, 9826,                             -- Pounce bleed
    1943, 8639, 8640, 11273, 11274, 11275,        -- Rupture
    703, 8631, 8632, 8633, 11289, 11290,          -- Garrote
    772, 6546, 6547, 6548, 11572, 11573, 11574,   -- Rend
    12721,                                        -- Deep Wounds
}) do BLEED_IDS[id] = true end

-- Typical tick intervals when the tooltip names only a total.
local DEFAULT_INTERVAL = 3

local tracked = {}        -- auraInstanceID -> info
local stats = { scans = 0, auras = 0, secret = 0, noValue = 0, shown = 0 }

---------------------------------------------------------------------------
-- Reading the debuff tooltip
---------------------------------------------------------------------------

local function ToNumber(text)
    if not text then return nil end
    return tonumber((text:gsub("[%.,](%d%d%d)", "%1"):gsub(",", ".")))
end

local function AuraTooltipText(unit, aura, index, filter)
    if not C_TooltipInfo then return nil end
    local ok, data
    if C_TooltipInfo.GetUnitAuraByAuraInstanceID and aura.auraInstanceID and not IsSecret(aura.auraInstanceID) then
        ok, data = pcall(C_TooltipInfo.GetUnitAuraByAuraInstanceID, unit, aura.auraInstanceID)
    end
    if (not ok or not data) and C_TooltipInfo.GetUnitDebuff then
        ok, data = pcall(C_TooltipInfo.GetUnitDebuff, unit, index, filter or "HARMFUL|PLAYER")
    end
    if not ok or not data or not data.lines then return nil end
    local parts = {}
    for _, line in ipairs(data.lines) do
        local left = line.leftText
        if left and not IsSecret(left) then parts[#parts + 1] = left end
    end
    return table.concat(parts, " ")
end

-- Returns damage per tick and interval in seconds, or nil.
local function ParseTick(text, duration)
    if not text then return nil end
    local lower = text:lower()
    local interval = ToNumber(lower:match("alle%s+([%d%.,]+)%s*sek"))
        or ToNumber(lower:match("every%s+([%d%.,]+)%s*sec"))
    if not interval and (lower:find("jede sekunde") or lower:find("every second")) then interval = 1 end

    -- "47 Schaden", "47 Blutungsschaden", "47 Naturschaden", "47 damage"
    local amount = ToNumber(lower:match("([%d%.,]+)%s*%a*schaden"))
        or ToNumber(lower:match("([%d%.,]+)%s+%a*%s*damage"))
    if not amount then return nil end

    if interval then return amount, interval end
    -- Only a total ("120 Schaden über 12 Sek."): split it into ticks.
    local total = ToNumber(lower:match("über%s+([%d%.,]+)%s*sek")) or ToNumber(lower:match("over%s+([%d%.,]+)%s*sec"))
        or duration
    if total and total > 0 then
        local ticks = math.max(1, math.floor(total / DEFAULT_INTERVAL + 0.5))
        return math.floor(amount / ticks + 0.5), total / ticks
    end
end

local function KindOf(aura, text)
    local id = aura.spellId
    if id and not IsSecret(id) and BLEED_IDS[id] then return "bleed" end
    local lower = text and text:lower() or ""
    if lower:find("blut") or lower:find("bleed") then return "bleed" end
    local dispel = aura.dispelName
    if dispel and not IsSecret(dispel) and dispel == "Poison" then return "poison" end
    return "dot"
end

---------------------------------------------------------------------------
-- Floating numbers
---------------------------------------------------------------------------

local holder = CreateFrame("Frame", "ForeverHealTickHolder", UIParent)
holder:SetSize(1, 1)
holder:SetFrameStrata("HIGH")
local pool, active = {}, {}

-- Where the numbers appear: a fixed, movable spot (default) or above the
-- target's nameplate if the game allows it.
local function PlaceFixed()
    local pos = ns.db.ticks.position
    holder:ClearAllPoints()
    holder:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)
end

local function PlaceHolder()
    if ns.db.ticks.anchor == "gegner" and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local ok = pcall(function()
            local plate = C_NamePlate.GetNamePlateForUnit("target")
            if not plate or not plate:IsVisible() then error("no plate") end
            holder:ClearAllPoints()
            holder:SetPoint("BOTTOM", plate, "TOP", 0, 10)
        end)
        if ok then return end
    end
    PlaceFixed()
end

-- A box to drag the fixed spot around (from the options).
local moverBox = CreateFrame("Frame", nil, UIParent)
moverBox:SetSize(160, 40)
moverBox:SetFrameStrata("DIALOG")
moverBox:SetMovable(true)
moverBox:EnableMouse(true)
moverBox:RegisterForDrag("LeftButton")
moverBox:SetClampedToScreen(true)
local moverBg = moverBox:CreateTexture(nil, "BACKGROUND")
moverBg:SetAllPoints()
moverBg:SetColorTexture(0.8, 0.1, 0.1, 0.5)
local moverText = moverBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
moverText:SetPoint("CENTER")
moverText:SetText("Tick-Zahlen\n(ziehen, Rechtsklick = fertig)")
moverBox:SetScript("OnDragStart", moverBox.StartMoving)
moverBox:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local cx, cy = self:GetCenter()
    local ux, uy = UIParent:GetCenter()
    local scale = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
    ns.db.ticks.position = { x = math.floor(cx * scale - ux + 0.5), y = math.floor(cy * scale - uy + 0.5) }
    PlaceFixed()
end)
moverBox:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then self:Hide() end
end)
moverBox:Hide()

function ns.ToggleTickMover()
    if moverBox:IsShown() then moverBox:Hide() return end
    local pos = ns.db.ticks.position
    moverBox:ClearAllPoints()
    moverBox:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)
    moverBox:Show()
end

local LIFE = 1.4

local function Animate(text, elapsed)
    text.age = text.age + elapsed
    local progress = text.age / LIFE
    if progress >= 1 then
        text:Hide()
        return false
    end
    text:SetPoint("BOTTOM", holder, "CENTER", text.x, progress * 50)
    text:SetAlpha(progress < 0.6 and 1 or (1 - (progress - 0.6) / 0.4))
    return true
end

holder:SetScript("OnUpdate", function(_, elapsed)
    for i = #active, 1, -1 do
        if not Animate(active[i], elapsed) then
            pool[#pool + 1] = table.remove(active, i)
        end
    end
end)

local function ShowNumber(amount, kind, icon)
    local t = ns.db.ticks
    local text = table.remove(pool) or holder:CreateFontString(nil, "OVERLAY")
    text:SetFont(STANDARD_TEXT_FONT, t.fontSize, "OUTLINE")
    local c = t.colors[kind] or t.colors.dot
    text:SetTextColor(c[1], c[2], c[3])
    local label = tostring(amount)
    if t.showIcon and icon and not IsSecret(icon) then
        label = label .. " |T" .. icon .. ":0|t"
    end
    text:SetText(label)
    text.age = 0
    text.x = math.random(-30, 30)
    text:ClearAllPoints()
    text:SetPoint("BOTTOM", holder, "CENTER", text.x, 0)
    text:SetAlpha(1)
    text:Show()
    active[#active + 1] = text
    stats.shown = stats.shown + 1
end

---------------------------------------------------------------------------
-- Following your debuffs on the target
---------------------------------------------------------------------------

-- Your debuffs on a unit as { aura, index } pairs. Tries the PLAYER
-- filter first and otherwise checks who cast each debuff.
local function IsMine(aura)
    local ok, mine = pcall(function()
        if aura.isFromPlayerOrPlayerPet == true then return true end
        local source = aura.sourceUnit
        return source ~= nil and (source == "player" or source == "pet" or UnitIsUnit(source, "player"))
    end)
    return ok and mine == true
end

local function OwnDebuffs(unit)
    local list = {}
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return list end
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL|PLAYER")
        if not ok or not aura then break end
        list[#list + 1] = { aura = aura, index = i, filter = "HARMFUL|PLAYER" }
    end
    if #list > 0 then return list end
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
        if not ok or not aura then break end
        if IsMine(aura) then list[#list + 1] = { aura = aura, index = i, filter = "HARMFUL" } end
    end
    return list
end
ns.OwnDebuffs = OwnDebuffs

local function Scan()
    stats.scans = stats.scans + 1
    local seen = {}
    if ns.db.ticks.enabled and UnitExists("target") then
        for _, entry in ipairs(OwnDebuffs("target")) do
            local aura, i = entry.aura, entry.index
            local key = aura.auraInstanceID
            local okTime, start, finish = pcall(function()
                if aura.duration > 0 then return aura.expirationTime - aura.duration, aura.expirationTime end
            end)
            if IsSecret(key) or not okTime then
                stats.secret = stats.secret + 1
            elseif start then
                seen[key] = true
                local info = tracked[key]
                if not info or info.finish ~= finish then
                    local text = AuraTooltipText("target", aura, i, entry.filter)
                    local amount, interval = ParseTick(text, aura.duration)
                    if not amount and info then amount, interval = info.amount, info.interval end
                    if amount and interval and interval > 0 then
                        local now = GetTime()
                        local name = aura.name
                        if IsSecret(name) then name = nil end
                        info = {
                            start = start, finish = finish, amount = amount, interval = interval,
                            kind = KindOf(aura, text), icon = aura.icon, name = name,
                            -- first tick still to come
                            nextTick = math.max(1, math.floor((now - start) / interval) + 1),
                        }
                        tracked[key] = info
                        stats.auras = stats.auras + 1
                    else
                        stats.noValue = stats.noValue + 1
                        tracked[key] = nil
                    end
                end
            end
        end
    end
    for key, info in pairs(tracked) do
        if not info.fromCast and not seen[key] then tracked[key] = nil end
    end
    -- An aura that could be read wins over the estimate from the cast.
    for key, info in pairs(tracked) do
        if not info.fromCast and info.name then
            for otherKey, other in pairs(tracked) do
                if other.fromCast and other.name == info.name then tracked[otherKey] = nil end
            end
        end
    end
end

local ticker = CreateFrame("Frame")
local throttle = 0
local RunTicks

ticker:SetScript("OnUpdate", function(_, elapsed)
    throttle = throttle + elapsed
    if throttle < 0.05 then return end
    throttle = 0
    if not next(tracked) then return end
    local ok, err = pcall(RunTicks)
    if not ok then ns.ReportError(err) end
end)

function RunTicks()
    local now = GetTime()
    local placed = false
    for _, info in pairs(tracked) do
        local due = info.start + info.nextTick * info.interval
        while due <= now + 0.02 and due <= info.finish + 0.1 do
            if info.fromCast and not info.verify() then
                info.finish = 0
                break
            end
            if now - due < 0.5 then
                if not placed then PlaceHolder(); placed = true end
                ShowNumber(info.amount, info.kind, info.icon)
            end
            info.nextTick = info.nextTick + 1
            due = info.start + info.nextTick * info.interval
        end
    end
end

-- Drop finished cast estimates.
local function Cleanup()
    local now = GetTime()
    for key, info in pairs(tracked) do
        if info.fromCast and now > info.finish + 0.5 then tracked[key] = nil end
    end
end
C_Timer.NewTicker(1, Cleanup)

---------------------------------------------------------------------------
-- Second way: your own casts. If the game hides the debuff's times or
-- tooltip in combat, the ticks are started from the cast instead, with
-- duration and damage from the spell description.
---------------------------------------------------------------------------

-- interval in seconds; perPoint = damage depends on combo points
local DOTS = {}
local function AddDot(ids, kind, interval, duration, perPoint)
    for _, id in ipairs(ids) do
        DOTS[id] = { kind = kind, interval = interval, duration = duration, perPoint = perPoint }
    end
end
AddDot({ 1822, 1823, 1824, 9904 }, "bleed", 3, 9)                       -- Rake
AddDot({ 1079, 9492, 9493, 9752, 9894, 9896 }, "bleed", 2, 12, true)    -- Rip
AddDot({ 9005, 9823, 9827 }, "bleed", 3, 18)                            -- Pounce
AddDot({ 8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835 }, "dot", 3) -- Moonfire
AddDot({ 5570, 24974, 24975, 24976, 24977 }, "dot", 2, 12)              -- Insect Swarm
AddDot({ 1943, 8639, 8640, 11273, 11274, 11275 }, "bleed", 2, nil, true) -- Rupture
AddDot({ 703, 8631, 8632, 8633, 11289, 11290 }, "bleed", 3, 18)         -- Garrote
AddDot({ 772, 6546, 6547, 6548, 11572, 11573, 11574 }, "bleed", 3)      -- Rend
AddDot({ 589, 594, 970, 992, 2767, 10892, 10893, 10894 }, "dot", 3, 18) -- Shadow Word: Pain
AddDot({ 172, 6222, 6223, 7648, 11671, 11672, 25311 }, "dot", 3)        -- Corruption
AddDot({ 980, 1014, 6217, 11711, 11712, 11713 }, "dot", 2, 24)          -- Curse of Agony
AddDot({ 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295 }, "poison", 3, 15) -- Serpent Sting

local DOTS_BY_NAME = {}

local descriptionCache = {}

local function SpellDescription(spellID)
    if descriptionCache[spellID] then return descriptionCache[spellID] end
    local plain
    if C_Spell and C_Spell.GetSpellDescription then
        local ok, value = pcall(C_Spell.GetSpellDescription, spellID)
        if ok then plain = value end
    elseif GetSpellDescription then
        local ok, value = pcall(GetSpellDescription, spellID)
        if ok then plain = value end
    end
    if plain and not IsSecret(plain) and plain ~= "" then
        descriptionCache[spellID] = plain
        return plain
    end
    if not (C_TooltipInfo and C_TooltipInfo.GetSpellByID) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetSpellByID, spellID)
    if not ok or not data or not data.lines then return nil end
    local parts = {}
    for _, line in ipairs(data.lines) do
        local left = line.leftText
        if left and not IsSecret(left) then parts[#parts + 1] = left end
    end
    if #parts == 0 then return nil end
    local text = table.concat(parts, "\n")
    descriptionCache[spellID] = text
    return text
end

-- "39 Schaden über 9 Sek." -> 39, 9 (takes the part of the text that
-- belongs to the effect over time, not the direct hit before it)
local OVER_TIME_PATTERNS = {
    "([%d%.,]+)%s*%a*schaden%s+über%s+([%d%.,]+)%s*sek",
    "([%d%.,]+)%s*%a*schaden%s+im%s+verlauf%s+von%s+([%d%.,]+)%s*sek",
    "([%d%.,]+)%s*%a*schaden%s+innerhalb%s+von%s+([%d%.,]+)%s*sek",
    "([%d%.,]+)%s*%a*schaden%s+während%s+([%d%.,]+)%s*sek",
    "([%d%.,]+)%s+%a*%s*damage%s+over%s+([%d%.,]+)%s*sec",
}

local function OverTime(text)
    local lower = text:lower()
    for _, pattern in ipairs(OVER_TIME_PATTERNS) do
        local amount, seconds = lower:match(pattern)
        if amount then return ToNumber(amount), ToNumber(seconds) end
    end
end

local lastComboPoints = 0

local function CurrentComboPoints()
    local points
    if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
        local ok, value = pcall(UnitPower, "player", Enum.PowerType.ComboPoints)
        if ok and not IsSecret(value) then points = value end
    end
    if (not points or points == 0) and GetComboPoints then
        local ok, value = pcall(GetComboPoints, "player", "target")
        if ok and value and not IsSecret(value) then points = value end
    end
    return points or 0
end

ns.On("UNIT_POWER_UPDATE", function(unit)
    if unit ~= "player" then return end
    local points = CurrentComboPoints()
    if points > 0 then lastComboPoints = points end
end)
ns.On("PLAYER_TARGET_CHANGED", function() lastComboPoints = CurrentComboPoints() end)

-- Damage per tick, interval and duration for one of your casts.
local function TickFromSpell(spellID, dot)
    local text = SpellDescription(spellID)
    if not text then return nil end
    local amount, seconds
    if dot.perPoint then
        local points = math.max(1, math.min(5, lastComboPoints))
        for line in text:gmatch("[^\n]+") do
            local p, rest = line:match("^%s*(%d)%D-:%s*(.+)$")
            if p and tonumber(p) == points then
                amount, seconds = OverTime(rest)
                if not amount then amount = ToNumber(rest:match("([%d%.,]+)")) end
            end
        end
    else
        amount, seconds = OverTime(text)
    end
    local duration = seconds or dot.duration
    if not amount or not duration or duration <= 0 then return nil end
    local ticks = math.max(1, math.floor(duration / dot.interval + 0.5))
    return math.floor(amount / ticks + 0.5), dot.interval, duration
end

-- Is your debuff still on the same target? Once the debuff was found by
-- name, its disappearing ends the ticks (the debuff name can differ from
-- the spell name, so not finding it at all is no reason to stop).
local function StillOnTarget(name)
    local guid = UnitGUID("target")
    local confirmed = false
    return function()
        if not UnitExists("target") then return false end
        local okSame, same = pcall(function() return UnitGUID("target") == guid end)
        if okSame and same == false then return false end
        local okDead, dead = pcall(UnitIsDead, "target")
        if okDead and dead == true then return false end
        if name and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "target", name, "HARMFUL|PLAYER")
            if ok and aura then
                confirmed = true
            elseif ok and confirmed then
                return false
            end
        end
        return true
    end
end

local stats2 = { casts = 0, started = 0 }

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" or not ns.db.ticks.enabled then return end
    if not spellID or IsSecret(spellID) then return end
    local dot = DOTS[spellID]
    if not dot then
        -- different spell ID on this server: match the spell by name
        local castName = ns.SpellName(spellID)
        dot = castName and not IsSecret(castName) and DOTS_BY_NAME[castName]
    end
    if not dot then return end
    stats2.casts = stats2.casts + 1
    local name = ns.SpellName(spellID)
    if name and IsSecret(name) then name = nil end
    -- the debuff was already read from the target: nothing to do
    for _, info in pairs(tracked) do
        if not info.fromCast and info.name and info.name == name then return end
    end
    local amount, interval, duration = TickFromSpell(spellID, dot)
    stats2.lastSpell = (name or tostring(spellID)) .. " (ID " .. spellID .. ")"
    stats2.lastText = SpellDescription(spellID)
    stats2.lastResult = amount and string.format("%s Schaden alle %s Sek., %s Sek. lang", amount, interval, duration)
        or "kein Schaden erkannt"
    if not amount then return end
    local now = GetTime()
    tracked["cast:" .. (name or spellID)] = {
        fromCast = true, name = name, start = now, finish = now + duration,
        amount = amount, interval = interval, kind = dot.kind, icon = ns.SpellIcon(spellID),
        nextTick = 1, verify = StillOnTarget(name),
    }
    stats2.started = stats2.started + 1
end)

-- Read the descriptions out of combat, so they are ready in a fight.
local function PrimeDescriptions()
    for spellID, dot in pairs(DOTS) do
        local ok, name = pcall(ns.SpellName, spellID)
        if ok and name and not IsSecret(name) then DOTS_BY_NAME[name] = dot end
    end
    if InCombatLockdown() then return end
    for spellID in pairs(DOTS) do
        local known = IsPlayerSpell and IsPlayerSpell(spellID)
        if known then SpellDescription(spellID) end
    end
end
table.insert(ns.loginTasks, PrimeDescriptions)
ns.On("PLAYER_REGEN_ENABLED", PrimeDescriptions)

-- /fh tick: shows what ForeverHeal sees on your target right now.
function ns.TickDebug()
    ns.Print("Tick-Diagnose für dein Ziel:")
    if stats2.lastSpell then
        ns.Print("  Letzter DoT-Zauber: " .. stats2.lastSpell .. " – " .. stats2.lastResult)
        ns.Print("  Beschreibung: " .. (stats2.lastText or "(nicht lesbar)"))
    end
    if not UnitExists("target") then ns.Print("  Kein Ziel.") return end
    local any = false
    local allDebuffs = 0
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL")
        if not ok or not aura then break end
        allDebuffs = allDebuffs + 1
    end
    ns.Print("  Debuffs auf dem Ziel insgesamt: " .. allDebuffs)
    for _, entry in ipairs(OwnDebuffs("target")) do
        local aura, i = entry.aura, entry.index
        any = true
        local name = IsSecret(aura.name) and "(geschützt)" or tostring(aura.name)
        local times = (IsSecret(aura.duration) or IsSecret(aura.expirationTime)) and "geschützt"
            or string.format("%.1f Sek.", aura.duration or 0)
        ns.Print(string.format("  %s – Laufzeit: %s, ID: %s", name, times,
            IsSecret(aura.spellId) and "geschützt" or tostring(aura.spellId)))
        local text = AuraTooltipText("target", aura, i, entry.filter)
        ns.Print("  Tooltip: " .. (text and text ~= "" and text or "(nicht lesbar)"))
        local amount, interval = ParseTick(text, not IsSecret(aura.duration) and aura.duration or nil)
        ns.Print("  Erkannt: " .. (amount and string.format("%s Schaden alle %s Sek.", amount, interval) or "nichts"))
    end
    if not any then ns.Print("  Keine eigenen Debuffs auf dem Ziel gefunden.") end
    local n = 0
    for _, info in pairs(tracked) do
        n = n + 1
        ns.Print(string.format("  Verfolgt: %s (%s), %s alle %s Sek.", info.name or "?",
            info.fromCast and "aus Zauber" or "aus Debuff", info.amount, info.interval))
    end
    ns.Print(string.format("  Eigene DoT-Zauber erkannt: %d, daraus gestartet: %d, Combo-Punkte zuletzt: %d",
        stats2.casts, stats2.started, lastComboPoints))
    ns.Print(string.format("  Angezeigte Tick-Zahlen bisher: %d (Ort: %s)", stats.shown,
        ns.db.ticks.anchor == "gegner" and "am Gegner" or "feste Stelle"))
end

ns.On("UNIT_AURA", function(unit)
    if unit == "target" then Scan() end
end)
ns.On("PLAYER_TARGET_CHANGED", function()
    wipe(tracked)
    Scan()
end)

function ns.RefreshTicks()
    wipe(tracked)
    Scan()
end

-- A sample number, so the colors can be tried without a fight.
function ns.PreviewTicks()
    PlaceHolder()
    holder:Show()
    ShowNumber(47, "bleed")
    C_Timer.After(0.4, function() ShowNumber(63, "dot") end)
    C_Timer.After(0.8, function() ShowNumber(28, "poison") end)
end

function ns.TickDiagnostics()
    return {
        string.format("Tick-Zahlen: %s, verfolgte Debuffs: %d, gezeigt: %d, ohne lesbaren Wert: %d, geschützt: %d",
            ns.db.ticks.enabled and "an" or "aus", stats.auras, stats.shown, stats.noValue, stats.secret),
    }
end
