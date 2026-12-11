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

local function AuraTooltipText(unit, aura, index)
    if not C_TooltipInfo then return nil end
    local ok, data
    if C_TooltipInfo.GetUnitAuraByAuraInstanceID and aura.auraInstanceID and not IsSecret(aura.auraInstanceID) then
        ok, data = pcall(C_TooltipInfo.GetUnitAuraByAuraInstanceID, unit, aura.auraInstanceID)
    end
    if (not ok or not data) and C_TooltipInfo.GetUnitDebuff then
        ok, data = pcall(C_TooltipInfo.GetUnitDebuff, unit, index, "HARMFUL|PLAYER")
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

local function PlaceHolder()
    holder:ClearAllPoints()
    local plate
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local ok, frame = pcall(C_NamePlate.GetNamePlateForUnit, "target")
        if ok and frame then plate = frame end
    end
    if plate then
        holder:SetPoint("BOTTOM", plate, "TOP", 0, 10)
    else
        holder:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    end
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

local function Scan()
    stats.scans = stats.scans + 1
    local seen = {}
    if ns.db.ticks.enabled and UnitExists("target") and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL|PLAYER")
            if not ok or not aura then break end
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
                    local text = AuraTooltipText("target", aura, i)
                    local amount, interval = ParseTick(text, aura.duration)
                    if not amount and info then amount, interval = info.amount, info.interval end
                    if amount and interval and interval > 0 then
                        local now = GetTime()
                        info = {
                            start = start, finish = finish, amount = amount, interval = interval,
                            kind = KindOf(aura, text), icon = aura.icon,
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
    for key in pairs(tracked) do
        if not seen[key] then tracked[key] = nil end
    end
end

local ticker = CreateFrame("Frame")
local throttle = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    throttle = throttle + elapsed
    if throttle < 0.05 then return end
    throttle = 0
    if not next(tracked) then return end
    local now = GetTime()
    local placed = false
    for _, info in pairs(tracked) do
        local due = info.start + info.nextTick * info.interval
        while due <= now + 0.02 and due <= info.finish + 0.1 do
            if now - due < 0.5 then
                if not placed then PlaceHolder(); placed = true end
                ShowNumber(info.amount, info.kind, info.icon)
            end
            info.nextTick = info.nextTick + 1
            due = info.start + info.nextTick * info.interval
        end
    end
end)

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
