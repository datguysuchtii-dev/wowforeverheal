-- ForeverHeal frames: one secure group header for the whole group/raid and
-- a second one for tanks. Each unit button shows health (with incoming
-- heals), name, an urgent-heal pulse, dispellable debuffs, aggro and range.

local _, ns = ...
local IsSecret = ns.IsSecret

local BAR_TEXTURE = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT
local MAX_AURAS = 6

---------------------------------------------------------------------------
-- Designs (skins). Purely visual, so they can switch even in combat.
---------------------------------------------------------------------------

ns.SKINS = {
    {
        key = "schlicht", label = "Schlicht",
        info = "Flache Balken, Text in der Mitte (Standard).",
        texture = BAR_TEXTURE, background = { 0, 0, 0, 0.8 }, missing = { 0.12, 0.12, 0.12, 1 },
        textLayout = "center",
    },
    {
        key = "dunkel", label = "Dunkel",
        info = "Leben dunkelgrau, fehlendes Leben leuchtet in Klassenfarbe – Verletzte fallen sofort auf.",
        texture = BAR_TEXTURE, background = { 0, 0, 0, 0.9 }, missing = { 0.12, 0.12, 0.12, 1 },
        textLayout = "center", darkBar = true,
    },
    {
        key = "klassisch", label = "Klassisch",
        info = "Blizzard-Balken mit Glanz und hellem Rand, wie die Standard-Raidrahmen.",
        texture = "Interface\\TargetingFrame\\UI-StatusBar", background = { 0, 0, 0, 0.75 },
        missing = { 0.1, 0.1, 0.1, 0.9 }, textLayout = "center", frameBorder = { 0.55, 0.55, 0.55, 1 },
    },
    {
        key = "modern", label = "Modern",
        info = "Verlauf im Balken, Name oben links, Leben unten rechts, feiner Rand.",
        texture = BAR_TEXTURE, background = { 0.05, 0.05, 0.07, 0.95 }, missing = { 0.08, 0.08, 0.1, 1 },
        textLayout = "split", gradient = true, frameBorder = { 0, 0, 0, 1 },
    },
    {
        key = "transparent", label = "Durchsichtig",
        info = "Halb durchsichtig, damit der Bildschirm frei bleibt – nur Verletzte stechen heraus.",
        texture = BAR_TEXTURE, background = { 0, 0, 0, 0.25 }, missing = { 0.3, 0, 0, 0.35 },
        textLayout = "center", barAlpha = 0.55,
    },
}

function ns.CurrentSkin()
    for _, skin in ipairs(ns.SKINS) do
        if skin.key == ns.db.skin then return skin end
    end
    return ns.SKINS[1]
end

local buttons = {}
local headers = {}
ns.buttonInitHooks = {}   -- functions(b) run once per new unit button
ns.buttons = buttons
ns.headers = headers

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- A frame with four edge textures; color via :SetColor(r, g, b, a).
local function CreateBorder(parent, size, inset)
    local border = CreateFrame("Frame", nil, parent)
    border:SetPoint("TOPLEFT", inset, -inset)
    border:SetPoint("BOTTOMRIGHT", -inset, inset)
    local edges = {}
    for i = 1, 4 do
        edges[i] = border:CreateTexture(nil, "OVERLAY")
    end
    edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(size)
    edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(size)
    edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(size)
    edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(size)
    function border:SetColor(r, g, b, a)
        for _, edge in ipairs(edges) do edge:SetColorTexture(r, g, b, a or 1) end
    end
    return border
end

local function Short(n)
    if n >= 1e6 then
        return (string.format("%.1fM", n / 1e6):gsub("%.", ","))
    elseif n >= 1e4 then
        return string.format("%.0fk", n / 1e3)
    elseif n >= 1e3 then
        return (string.format("%.1fk", n / 1e3):gsub("%.", ","))
    end
    return tostring(math.floor(n + 0.5))
end

local function SafeAbbreviate(value)
    if not AbbreviateNumbers then return nil end
    local ok, text = pcall(AbbreviateNumbers, value)
    if ok then return text end
end

local function SecretPercentText(unit)
    if not UnitHealthPercent then return nil end
    local curve = CurveConstants and CurveConstants.ScaleTo100
    local ok, pct = pcall(UnitHealthPercent, unit, false, curve)
    if not ok or pct == nil then return nil end
    local okFmt, text = pcall(string.format, "%.0f%%", pct)
    if okFmt then return text end
end

-- Text mode for a unit: main and second tank can have their own.
local function TextModeFor(unit)
    local rank = unit and ns.TankRank and ns.TankRank(unit)
    local own = rank == "main" and ns.db.textModeMain or rank == "second" and ns.db.textModeSecond
    if own and own ~= "gruppe" then return own end
    return ns.db.textMode
end
ns.TextModeFor = TextModeFor

local function JoinSecret(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if part then parts[#parts + 1] = part end
    end
    if #parts == 0 then return nil end
    local ok, text = pcall(function()
        local out = parts[1]
        for i = 2, #parts do out = string.format("%s · %s", out, parts[i]) end
        return out
    end)
    if ok then return text end
    return parts[1]
end

local function HealthText(unit)
    local mode = TextModeFor(unit)
    if mode == "keine" then return nil end
    local hp, maxHp = UnitHealth(unit), UnitHealthMax(unit)

    if not IsSecret(hp) and not IsSecret(maxHp) then
        if not maxHp or maxHp <= 0 then return nil end
        local pct = math.floor(hp / maxHp * 100 + 0.5)
        if hp < maxHp and pct >= 100 then pct = 99 end
        if hp > 0 and pct <= 0 then pct = 1 end
        if mode == "prozent" then
            return pct .. "%"
        elseif mode == "zahl" then
            return Short(hp)
        elseif mode == "defizit" then
            local deficit = maxHp - hp
            if deficit <= 0 then return "" end
            return "-" .. Short(deficit)
        elseif mode == "defizitprozent" then
            local deficit = maxHp - hp
            if deficit <= 0 then return pct .. "%" end
            return "-" .. Short(deficit) .. " · " .. pct .. "%"
        elseif mode == "lebendefizit" then
            local deficit = maxHp - hp
            if deficit <= 0 then return Short(hp) end
            return Short(hp) .. " · -" .. Short(deficit)
        elseif mode == "alles" then
            local deficit = maxHp - hp
            if deficit <= 0 then return Short(hp) .. " · " .. pct .. "%" end
            return "-" .. Short(deficit) .. " · " .. Short(hp) .. " · " .. pct .. "%"
        end
        return Short(hp) .. " · " .. pct .. "%"
    end

    -- Secret values: let Blizzard functions do the formatting.
    local function SecretDeficitText()
        if not UnitHealthMissing then return nil end
        local ok, missing = pcall(UnitHealthMissing, unit)
        local text = ok and SafeAbbreviate(missing)
        if not text then return nil end
        local okFmt, s = pcall(string.format, "-%s", text)
        if okFmt then return s end
    end

    if mode == "prozent" then
        return SecretPercentText(unit)
    elseif mode == "zahl" then
        return SafeAbbreviate(hp)
    elseif mode == "defizit" then
        return SecretDeficitText() or SecretPercentText(unit)
    elseif mode == "defizitprozent" then
        local deficit, pct = SecretDeficitText(), SecretPercentText(unit)
        if deficit and pct then
            local ok, s = pcall(string.format, "%s · %s", deficit, pct)
            if ok then return s end
        end
        return deficit or pct
    elseif mode == "lebendefizit" then
        return JoinSecret(SafeAbbreviate(hp), SecretDeficitText())
    elseif mode == "alles" then
        return JoinSecret(SecretDeficitText(), SafeAbbreviate(hp), SecretPercentText(unit))
    end
    local number, pct = SafeAbbreviate(hp), SecretPercentText(unit)
    if number and pct then
        local ok, s = pcall(string.format, "%s · %s", number, pct)
        if ok then return s end
    end
    return number or pct
end

local function SafeSetText(fontString, text)
    if text == nil then
        fontString:SetText("")
    elseif not pcall(fontString.SetText, fontString, text) then
        fontString:SetText("")
    end
end

local function IsTrue(value)
    return not IsSecret(value) and value and true or false
end

---------------------------------------------------------------------------
-- Urgent heal effect
---------------------------------------------------------------------------

local urgentCurve, urgentCurveFor

-- With secret health we cannot compare, so we ask Blizzard to map the
-- health percentage through a step curve: 1 below the threshold, 0 above.
local function GetUrgentCurve()
    local threshold = ns.db.urgentThreshold / 100
    if urgentCurve and urgentCurveFor == threshold then return urgentCurve end
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
    local ok, curve = pcall(C_CurveUtil.CreateCurve)
    if not ok or not curve then return nil end
    local built = pcall(function()
        if curve.SetType and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then
            curve:SetType(Enum.LuaCurveType.Step)
        end
        curve:AddPoint(0, 1)
        curve:AddPoint(threshold, 0)
        curve:AddPoint(1, 0)
    end)
    if not built then return nil end
    urgentCurve, urgentCurveFor = curve, threshold
    return curve
end

local function UpdateUrgent(b, unit, hp, maxHp, alive)
    if not alive then
        b.urgent:SetAlpha(0)
        return
    end
    if not IsSecret(hp) and not IsSecret(maxHp) then
        local low = maxHp and maxHp > 0 and hp / maxHp * 100 < ns.db.urgentThreshold
        b.urgent:SetAlpha(low and 1 or 0)
        return
    end
    local curve = GetUrgentCurve()
    if curve and UnitHealthPercent then
        local ok, alpha = pcall(UnitHealthPercent, unit, false, curve)
        if ok and alpha ~= nil and pcall(b.urgent.SetAlpha, b.urgent, alpha) then
            return
        end
    end
    b.urgent:SetAlpha(0)
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------

local function UpdateName(b)
    local unit = b.unit
    SafeSetText(b.nameText, UnitName(unit))
    local _, class = UnitClass(unit)
    local color = class and not IsSecret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    local skin = ns.CurrentSkin()
    if skin.darkBar then
        -- Health dark, the missing part glows in the class color.
        b.health:SetStatusBarColor(0.2, 0.2, 0.2)
        local c = (ns.db.classColors and color) or { r = 0.8, g = 0.1, b = 0.1 }
        b.missing:SetColorTexture(c.r * 0.75, c.g * 0.75, c.b * 0.75, 1)
        if color then b.nameText:SetTextColor(color.r, color.g, color.b) else b.nameText:SetTextColor(1, 1, 1) end
    elseif ns.db.classColors and color then
        b.health:SetStatusBarColor(color.r * 0.85, color.g * 0.85, color.b * 0.85)
        b.nameText:SetTextColor(1, 1, 1)
    else
        b.health:SetStatusBarColor(0.2, 0.65, 0.25)
        if color then
            b.nameText:SetTextColor(color.r, color.g, color.b)
        else
            b.nameText:SetTextColor(1, 1, 1)
        end
    end

    -- Main tank / second tank: colored border and a small MT/ST tag,
    -- optionally the whole bar in the tank color.
    local rank = ns.TankRank(unit)
    local tankColor = rank and ns.db.tankColors[rank]
    if tankColor then
        b.tankBorder:SetColor(tankColor[1], tankColor[2], tankColor[3], 1)
        b.tankBorder:Show()
        b.tankTag:SetText(rank == "main" and "MT" or "ST")
        b.tankTag:SetTextColor(tankColor[1], tankColor[2], tankColor[3])
        b.tankTag:Show()
        if ns.db.tankColorBars then
            b.health:SetStatusBarColor(tankColor[1], tankColor[2], tankColor[3])
            b.nameText:SetTextColor(1, 1, 1)
        end
    else
        b.tankBorder:Hide()
        b.tankTag:Hide()
    end
end

local ApplyButtonFonts

local function UpdateHealth(b)
    local unit = b.unit
    if b.layoutNoText ~= nil and b.layoutNoText ~= (TextModeFor(unit) == "keine") then
        ApplyButtonFonts(b)
    end
    local hp, maxHp = UnitHealth(unit), UnitHealthMax(unit)
    pcall(b.health.SetMinMaxValues, b.health, 0, maxHp)
    pcall(b.health.SetValue, b.health, hp)

    if ns.db.showIncoming and UnitGetIncomingHeals then
        local incoming = UnitGetIncomingHeals(unit)
        pcall(b.incoming.SetMinMaxValues, b.incoming, 0, maxHp)
        if not pcall(b.incoming.SetValue, b.incoming, incoming or 0) then
            b.incoming:SetValue(0)
        end
        b.incoming:Show()
    else
        b.incoming:Hide()
    end

    local connected = UnitIsConnected(unit)
    local alive = true
    if not IsSecret(connected) and not connected then
        b.healthText:SetText("Offline")
        b.healthText:SetTextColor(0.6, 0.6, 0.6)
        alive = false
    elseif IsTrue(UnitIsGhost(unit)) then
        b.healthText:SetText("Geist")
        b.healthText:SetTextColor(0.8, 0.8, 0.8)
        alive = false
    elseif IsTrue(UnitIsDead(unit)) then
        b.healthText:SetText("Tot")
        b.healthText:SetTextColor(1, 0.3, 0.3)
        alive = false
    else
        b.healthText:SetTextColor(1, 1, 1)
        SafeSetText(b.healthText, HealthText(unit))
    end
    UpdateUrgent(b, unit, hp, maxHp, alive)
end

local function SetStackText(icon, count)
    local ok = pcall(function()
        if count and count > 1 then icon.count:SetText(count) else icon.count:SetText("") end
    end)
    if not ok then pcall(icon.count.SetText, icon.count, "") end
end

-- Fills the icons with auras matching the filter; returns the first aura.
local function FillAuras(unit, icons, filter, limit, colorize)
    local shown, first = 0, nil
    if limit > 0 and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            if not ok or not aura then break end
            shown = shown + 1
            first = first or aura
            local icon = icons[shown]
            pcall(icon.texture.SetTexture, icon.texture, aura.icon)
            SetStackText(icon, aura.applications)
            if colorize then
                local dispelType = aura.dispelName
                if IsSecret(dispelType) or not dispelType then dispelType = "none" end
                local color = DebuffTypeColor and (DebuffTypeColor[dispelType] or DebuffTypeColor.none)
                    or { r = 0.8, g = 0, b = 0 }
                icon.background:SetColorTexture(color.r, color.g, color.b)
            else
                icon.background:SetColorTexture(0, 0, 0)
            end
            icon:Show()
            if shown >= limit then break end
        end
    end
    for i = shown + 1, MAX_AURAS do icons[i]:Hide() end
    return first
end

local AURA_FILTERS = {
    debuffs = { entfernbar = "HARMFUL|RAID", alle = "HARMFUL" },
    buffs = { eigene = "HELPFUL|PLAYER", alle = "HELPFUL" },
}

local function UpdateAuras(b)
    local unit, a = b.unit, ns.db.auras
    local debuffLimit = ns.db.showDebuffs and a.debuffCount or 0
    FillAuras(unit, b.debuffs, AURA_FILTERS.debuffs[a.debuffFilter] or "HARMFUL|RAID", debuffLimit, true)
    FillAuras(unit, b.buffs, AURA_FILTERS.buffs[a.buffFilter] or "HELPFUL|PLAYER",
        a.showBuffs and a.buffCount or 0, false)

    -- The colored border only marks debuffs you can remove.
    local dispellable
    if ns.db.showDebuffs and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, 1, "HARMFUL|RAID")
        if ok then dispellable = aura end
    end
    if dispellable then
        local dispelType = dispellable.dispelName
        if IsSecret(dispelType) or not dispelType then dispelType = "none" end
        local color = DebuffTypeColor and (DebuffTypeColor[dispelType] or DebuffTypeColor.none)
            or { r = 0.8, g = 0, b = 0 }
        b.dispelBorder:SetColor(color.r, color.g, color.b, 1)
    end
    b.dispelBorder:SetShown(dispellable ~= nil)
end

-- 0 = nothing, 1 = threat above the threshold, 2 = has aggro
local function ThreatLevel(unit)
    local status = UnitThreatSituation(unit)
    if IsSecret(status) then return 0 end
    if status and status >= 2 then return 2 end
    if status == 1 then return 1 end
    if not UnitDetailedThreatSituation then return 0 end
    for _, mob in ipairs({ unit .. "target", "target" }) do
        if UnitExists(mob) and IsTrue(UnitCanAttack(unit, mob)) then
            local ok, _, _, scaled = pcall(UnitDetailedThreatSituation, unit, mob)
            if ok and scaled and not IsSecret(scaled) and scaled >= ns.db.aggroThreshold then
                return 1
            end
        end
    end
    return 0
end

local function UpdateThreat(b)
    local level = 0
    if ns.db.aggroEnabled and not (ns.db.aggroIgnoreTanks and ns.IsTank(b.unit)) then
        level = ThreatLevel(b.unit)
    end
    if level == 2 then
        b.aggroBorder:SetColor(1, 0.1, 0.1, 1)
        b.aggroBorder:Show()
    elseif level == 1 then
        b.aggroBorder:SetColor(1, 0.65, 0, 1)
        b.aggroBorder:Show()
    else
        b.aggroBorder:Hide()
    end
end

local function UpdateRange(b)
    local unit = b.unit
    local faded = ns.db.rangeAlpha / 100
    if not ns.db.rangeFade or IsTrue(UnitIsUnit(unit, "player")) then
        b:SetAlpha(1)
        return
    end
    local connected = UnitIsConnected(unit)
    if not IsSecret(connected) and not connected then
        b:SetAlpha(faded)
        return
    end
    local inRange, checked = UnitInRange(unit)
    if IsSecret(inRange) or IsSecret(checked) then
        if b.SetAlphaFromBoolean and pcall(b.SetAlphaFromBoolean, b, inRange, 1, faded) then return end
        b:SetAlpha(1)
        return
    end
    if checked and not inRange then
        b:SetAlpha(faded)
    else
        b:SetAlpha(1)
    end
end

local function UpdateTarget(b)
    b.targetBorder:SetShown(IsTrue(UnitIsUnit(b.unit, "target")))
end

local function HasUnit(b)
    return b.unit and b:IsVisible() and UnitExists(b.unit)
end

function ns.UpdateButton(b)
    if not HasUnit(b) then return end
    UpdateName(b)
    UpdateHealth(b)
    UpdateAuras(b)
    UpdateThreat(b)
    UpdateRange(b)
    UpdateTarget(b)
    if ns.UpdateCooldowns then ns.UpdateCooldowns(b) end
end

function ns.UpdateAllButtons()
    for _, b in ipairs(buttons) do
        ns.UpdateButton(b)
    end
end

local function ForUnit(unit, fn)
    if not unit or IsSecret(unit) then return end
    for _, b in ipairs(buttons) do
        if b.unit == unit and HasUnit(b) then fn(b) end
    end
end

---------------------------------------------------------------------------
-- Button creation and layout
---------------------------------------------------------------------------

local function ApplySkin(b, skin)
    b.bg:SetColorTexture(unpack(skin.background))
    -- The dark design colors the missing part per unit (UpdateName).
    if not skin.darkBar then b.missing:SetColorTexture(unpack(skin.missing)) end
    if b.skinTexture ~= skin.texture then
        b.skinTexture = skin.texture
        b.health:SetStatusBarTexture(skin.texture)
        b.incoming:SetStatusBarTexture(skin.texture)
        -- keep incoming heals glued to the end of the health fill
        local fill = b.health:GetStatusBarTexture()
        b.incoming:ClearAllPoints()
        b.incoming:SetPoint("TOPLEFT", fill, "TOPRIGHT")
        b.incoming:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
    end
    b.health:SetAlpha(skin.barAlpha or 1)
    b.gradient:SetShown(skin.gradient == true)
    if skin.frameBorder then
        b.frameBorder:SetColor(unpack(skin.frameBorder))
        b.frameBorder:Show()
    else
        b.frameBorder:Hide()
    end
end

function ApplyButtonFonts(b)
    local height = b:GetHeight()
    local nameSize = math.max(8, math.floor(height * 0.28 + 0.5))
    local textSize = math.max(7, math.floor(height * 0.26 + 0.5))
    b.nameText:SetFont(FONT, nameSize, "OUTLINE")
    b.healthText:SetFont(FONT, textSize, "OUTLINE")
    b.nameText:SetWidth(b:GetWidth() - 6)
    b.nameText:ClearAllPoints()
    b.healthText:ClearAllPoints()
    local skin = ns.CurrentSkin()
    local noText = TextModeFor(b.unit) == "keine"
    b.layoutNoText = noText
    if skin.textLayout == "split" then
        b.nameText:SetJustifyH("LEFT")
        b.nameText:SetPoint("TOPLEFT", 4, -3)
        b.nameText:SetWidth(b:GetWidth() - 22)
        b.healthText:SetJustifyH("RIGHT")
        b.healthText:SetPoint("BOTTOMRIGHT", -4, 3)
        b.healthText:SetShown(not noText)
    elseif noText then
        b.nameText:SetJustifyH("CENTER")
        b.nameText:SetPoint("CENTER", 0, 0)
        b.healthText:Hide()
    else
        b.nameText:SetJustifyH("CENTER")
        b.healthText:SetJustifyH("CENTER")
        b.nameText:SetPoint("CENTER", 0, height * 0.16)
        b.healthText:SetPoint("CENTER", 0, -height * 0.18)
        b.healthText:Show()
    end
    ApplySkin(b, skin)
    local iconSize = math.max(8, math.floor(height * 0.3 * (ns.db.auras.iconScale or 100) / 100))
    for _, icons in ipairs({ b.debuffs, b.buffs }) do
        for _, icon in ipairs(icons) do icon:SetSize(iconSize, iconSize) end
    end
end

local function InitButton(b, header)
    if b.hrInit then return end
    b.hrInit = true
    b.header = header
    buttons[#buttons + 1] = b

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetColorTexture(0, 0, 0, 0.8)
    b.bg = bg

    local health = CreateFrame("StatusBar", nil, b)
    health:SetPoint("TOPLEFT", 1, -1)
    health:SetPoint("BOTTOMRIGHT", -1, 1)
    health:SetStatusBarTexture(BAR_TEXTURE)
    health:SetMinMaxValues(0, 1)
    health:SetValue(1)
    local missing = health:CreateTexture(nil, "BACKGROUND")
    missing:SetAllPoints(health)
    missing:SetColorTexture(0.12, 0.12, 0.12, 1)
    b.missing = missing
    b.health = health

    -- Incoming heals: a second bar that starts where the health fill ends.
    -- It is clipped at the end of the health bar, so no math is needed.
    local clip = CreateFrame("Frame", nil, health)
    clip:SetAllPoints(health)
    clip:SetClipsChildren(true)
    local incoming = CreateFrame("StatusBar", nil, clip)
    incoming:SetStatusBarTexture(BAR_TEXTURE)
    incoming:SetStatusBarColor(0.4, 1, 0.4, 0.5)
    local fill = health:GetStatusBarTexture()
    incoming:SetPoint("TOPLEFT", fill, "TOPRIGHT")
    incoming:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
    incoming:SetWidth(math.max(1, health:GetWidth()))
    incoming:SetMinMaxValues(0, 1)
    incoming:SetValue(0)
    health:SetScript("OnSizeChanged", function(_, width) incoming:SetWidth(math.max(1, width)) end)
    b.incoming = incoming

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints(b)
    overlay:SetFrameLevel(health:GetFrameLevel() + 5)

    -- Skin extras: a dark gradient over the bar and a 1px frame border.
    local gradient = overlay:CreateTexture(nil, "BACKGROUND")
    gradient:SetPoint("TOPLEFT", 1, -1)
    gradient:SetPoint("BOTTOMRIGHT", -1, 1)
    gradient:SetColorTexture(1, 1, 1, 1)
    if gradient.SetGradient and CreateColor then
        gradient:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0.45), CreateColor(1, 1, 1, 0.12))
    else
        gradient:SetColorTexture(0, 0, 0, 0.2)
    end
    gradient:Hide()
    b.gradient = gradient
    b.frameBorder = CreateBorder(overlay, 1, 0)
    b.frameBorder:Hide()

    b.nameText = overlay:CreateFontString(nil, "OVERLAY")
    b.nameText:SetWordWrap(false)
    b.nameText:SetJustifyH("CENTER")
    b.healthText = overlay:CreateFontString(nil, "OVERLAY")
    b.healthText:SetJustifyH("CENTER")

    -- Urgent effect: outer frame alpha = "is health low", inner frame pulses.
    local urgent = CreateFrame("Frame", nil, b)
    urgent:SetAllPoints(b)
    urgent:SetFrameLevel(overlay:GetFrameLevel() - 1)
    urgent:SetAlpha(0)
    local pulse = CreateFrame("Frame", nil, urgent)
    pulse:SetAllPoints(urgent)
    local tint = pulse:CreateTexture(nil, "ARTWORK")
    tint:SetPoint("TOPLEFT", 1, -1)
    tint:SetPoint("BOTTOMRIGHT", -1, 1)
    tint:SetColorTexture(1, 0, 0, 0.22)
    local urgentBorder = CreateBorder(pulse, 2, 0)
    urgentBorder:SetColor(1, 0.15, 0.15, 1)
    local anim = pulse:CreateAnimationGroup()
    anim:SetLooping("BOUNCE")
    local fade = anim:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.2)
    fade:SetDuration(0.45)
    anim:Play()
    b.urgent = urgent

    b.tankBorder = CreateBorder(overlay, 2, 4)
    b.tankBorder:Hide()
    b.tankTag = overlay:CreateFontString(nil, "OVERLAY")
    b.tankTag:SetFont(FONT, 9, "OUTLINE")
    b.tankTag:SetPoint("TOPRIGHT", -3, -3)
    b.tankTag:Hide()
    b.dispelBorder = CreateBorder(overlay, 2, 2)
    b.dispelBorder:Hide()
    b.aggroBorder = CreateBorder(overlay, 2, 0)
    b.aggroBorder:SetFrameLevel(b.tankBorder:GetFrameLevel() + 2)
    b.aggroBorder:Hide()
    b.targetBorder = CreateBorder(overlay, 1, 0)
    b.targetBorder:SetColor(1, 1, 1, 0.9)
    b.targetBorder:Hide()

    local function AuraIcon(icons, i, corner, grow)
        local icon = CreateFrame("Frame", nil, overlay)
        icon:SetSize(12, 12)
        if i == 1 then
            icon:SetPoint(corner, corner == "BOTTOMRIGHT" and -3 or 3, 3)
        elseif grow == "LEFT" then
            icon:SetPoint("RIGHT", icons[i - 1], "LEFT", -1, 0)
        else
            icon:SetPoint("LEFT", icons[i - 1], "RIGHT", 1, 0)
        end
        icon.background = icon:CreateTexture(nil, "BACKGROUND")
        icon.background:SetAllPoints(icon)
        icon.texture = icon:CreateTexture(nil, "ARTWORK")
        icon.texture:SetPoint("TOPLEFT", 1, -1)
        icon.texture:SetPoint("BOTTOMRIGHT", -1, 1)
        icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon.count = icon:CreateFontString(nil, "OVERLAY")
        icon.count:SetFont(FONT, 8, "OUTLINE")
        icon.count:SetPoint("BOTTOMRIGHT", 1, -1)
        icon:Hide()
        icons[i] = icon
    end
    b.debuffs, b.buffs = {}, {}
    for i = 1, MAX_AURAS do
        AuraIcon(b.debuffs, i, "BOTTOMRIGHT", "LEFT")
        AuraIcon(b.buffs, i, "BOTTOMLEFT", "RIGHT")
    end

    b:HookScript("OnAttributeChanged", function(self, name, value)
        if name == "unit" then
            self.unit = value
            ns.UpdateButton(self)
        end
    end)
    b:HookScript("OnShow", ns.UpdateButton)
    b:HookScript("OnSizeChanged", ApplyButtonFonts)
    b:HookScript("OnEnter", function(self)
        if not self.unit then return end
        GameTooltip_SetDefaultAnchor(GameTooltip, self)
        GameTooltip:SetUnit(self.unit)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)

    b.unit = b:GetAttribute("unit")
    b.overlay = overlay
    for _, hook in ipairs(ns.buttonInitHooks) do hook(b) end
    ApplyButtonFonts(b)
    ns.RunOutOfCombat("clicks-" .. b:GetName(), function()
        b:RegisterForClicks("AnyDown", "AnyUp")
        if ns.SetupButtonClicks then ns.SetupButtonClicks(b) end
    end)
    ns.UpdateButton(b)
end

local function ButtonSize(header)
    local layout = ns.db.layout
    local scale = header.isTank and ns.db.tankScale / 100 or 1
    return math.floor(layout.width * scale + 0.5), math.floor(layout.height * scale + 0.5)
end

local function ApplyHeaderLayout(header)
    local layout = ns.db.layout
    local width, height = ButtonSize(header)
    header:SetAttribute("hr-width", width)
    header:SetAttribute("hr-height", height)
    header:SetAttribute("yOffset", -layout.spacing)
    header:SetAttribute("columnSpacing", layout.spacing)
    header:SetAttribute("showSolo", ns.db.showSolo)
    header:SetScale(layout.scale / 100)
    for _, b in ipairs(buttons) do
        if b.header == header then
            b:SetSize(width, height)
            ApplyButtonFonts(b)
        end
    end
    -- Changing an attribute makes the header lay out its buttons again.
    header:SetAttribute("unitsPerColumn", 5)
end

---------------------------------------------------------------------------
-- Moving the frames (only out of combat)
---------------------------------------------------------------------------

local function ApplyPosition(header)
    local pos = header.isTank and ns.db.tankPosition or ns.db.position
    local scale = header:GetScale()
    header:ClearAllPoints()
    if pos then
        header:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x / scale, pos.y / scale)
    elseif header.isTank then
        header:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30 / scale, -150 / scale)
    else
        header:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30 / scale, -330 / scale)
    end
end

local function CreateMover(header, label)
    local mover = CreateFrame("Frame", nil, UIParent)
    mover:SetSize(170, 18)
    mover:SetPoint("BOTTOMLEFT", header, "TOPLEFT", 0, 2)
    mover:SetFrameStrata("HIGH")
    mover:EnableMouse(true)
    mover:SetMovable(true)
    mover:SetClampedToScreen(true)
    mover:RegisterForDrag("LeftButton")
    local bg = mover:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(mover)
    bg:SetColorTexture(0.1, 0.4, 0.8, 0.85)
    local text = mover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    text:SetText(label)
    mover.bg = bg
    mover.text = text
    mover:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        self:StartMoving()
    end)
    mover:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pos = { x = self:GetLeft(), y = self:GetBottom() - 2 }
        if header.isTank then ns.db.tankPosition = pos else ns.db.position = pos end
        ns.RunOutOfCombat("position", function()
            ApplyPosition(header)
            self:ClearAllPoints()
            self:SetPoint("BOTTOMLEFT", header, "TOPLEFT", 0, 2)
        end)
    end)
    header.mover = mover
end

-- The bar above each section is both its title and its drag handle.
-- Unlocked it is always shown (to move the frames); locked it is only a
-- title and can be hidden or emptied.
function ns.ApplyLock()
    local t = ns.db.titles
    for _, header in ipairs(headers) do
        local mover = header.mover
        local label = header.isTank and t.tank or t.group
        local unlocked = not ns.db.locked
        local hasText = label ~= nil and strtrim(label) ~= ""
        mover.text:SetText(hasText and label or (unlocked and "(verschieben)" or ""))
        mover.text:SetTextColor(t.textColor[1], t.textColor[2], t.textColor[3])
        local c = t.color
        if t.style == "text" and not unlocked then
            mover.bg:Hide()
        else
            mover.bg:SetColorTexture(c[1], c[2], c[3], c[4] or 0.85)
            mover.bg:Show()
        end
        mover.text:ClearAllPoints()
        if t.align == "links" then
            mover.text:SetPoint("LEFT", 4, 0)
        else
            mover.text:SetPoint("CENTER")
        end
        mover:SetWidth(math.max(170, (mover.text:GetStringWidth() or 0) + 16))
        mover:EnableMouse(unlocked)
        local sectionOn = not header.isTank or ns.db.showTanks
        local show = sectionOn and (unlocked or (t.show and hasText))
        mover:SetShown(show and true or false)
    end
end

---------------------------------------------------------------------------
-- Headers
---------------------------------------------------------------------------

local INIT_SNIPPET = [[
    local header = self:GetParent()
    self:SetWidth(header:GetAttribute("hr-width"))
    self:SetHeight(header:GetAttribute("hr-height"))
    self:SetAttribute("type1", "target")
    self:SetAttribute("type2", "togglemenu")
    header:CallMethod("InitButton", self:GetName())
]]

local function CreateHeader(name, isTank, maxButtons)
    local header = CreateFrame("Frame", name, UIParent, "SecureGroupHeaderTemplate")
    header.isTank = isTank
    header.InitButton = function(self, buttonName)
        local b = _G[buttonName]
        if b then InitButton(b, self) end
    end

    header:SetAttribute("template", "SecureActionButtonTemplate")
    header:SetAttribute("templateType", "Button")
    header:SetAttribute("showRaid", true)
    header:SetAttribute("showParty", true)
    header:SetAttribute("showPlayer", true)
    header:SetAttribute("point", "TOP")
    header:SetAttribute("xOffset", 0)
    header:SetAttribute("columnAnchorPoint", "LEFT")
    header:SetAttribute("unitsPerColumn", 5)
    header:SetAttribute("maxColumns", isTank and 2 or 8)
    if isTank then
        header:SetAttribute("nameList", "")
        header:SetAttribute("sortMethod", "NAMELIST")
    else
        header:SetAttribute("groupBy", "GROUP")
        header:SetAttribute("groupingOrder", "1,2,3,4,5,6,7,8")
    end
    headers[#headers + 1] = header

    ApplyHeaderLayout(header)
    header:SetAttribute("initialConfigFunction", INIT_SNIPPET)
    ApplyPosition(header)
    CreateMover(header, isTank and "ForeverHeal – Tanks" or "ForeverHeal – Gruppe")

    -- Create all buttons right away (out of combat), so nobody joining the
    -- raid during a fight ends up without working click-casting.
    header:SetAttribute("startingIndex", -(maxButtons - 1))
    header:Show()
    header:SetAttribute("startingIndex", 1)
    return header
end

---------------------------------------------------------------------------
-- Tank list
---------------------------------------------------------------------------

-- The name exactly as Blizzard's group header compares it: the raid
-- roster name in raids, otherwise "Name" or "Name-Server".
local function RosterName(unit, raidIndex)
    local name, server
    if raidIndex then
        name = GetRaidRosterInfo(raidIndex)
    else
        name, server = UnitName(unit)
        if name and not IsSecret(name) and server and not IsSecret(server) and server ~= "" then
            name = name .. "-" .. server
        end
    end
    if name and not IsSecret(name) then return name end
end

function ns.UpdateTankList()
    if not ns.tankHeader then return end
    ns.RunOutOfCombat("tanks", function()
        local main, second, others = {}, {}, {}
        if ns.db.showTanks then
            for index, unit in ipairs(ns.GroupUnits()) do
                if ns.IsTank(unit) then
                    local name = RosterName(unit, IsInRaid() and index or nil)
                    if name then
                        local rank = ns.TankRank(unit)
                        local list = rank == "main" and main or rank == "second" and second or others
                        list[#list + 1] = name
                    end
                end
            end
        end
        local names = {}
        for _, list in ipairs({ main, second, others }) do
            for _, name in ipairs(list) do names[#names + 1] = name end
        end
        ns.tankNameList = table.concat(names, ",")
        ns.tankHeader:SetAttribute("nameList", ns.tankNameList)
        ns.tankHeader:SetShown(ns.db.showTanks)
        ns.ApplyLock()
    end)
end

---------------------------------------------------------------------------
-- Public layout API (used by the options window)
---------------------------------------------------------------------------

function ns.ApplyLayout()
    return ns.RunOutOfCombat("layout", function()
        for _, header in ipairs(headers) do
            ApplyHeaderLayout(header)
            ApplyPosition(header)
        end
        ns.UpdateAllButtons()
    end)
end

function ns.RefreshVisuals()
    urgentCurve = nil
    for _, b in ipairs(buttons) do
        ApplyButtonFonts(b)
    end
    ns.UpdateAllButtons()
end

---------------------------------------------------------------------------
-- Setup and events
---------------------------------------------------------------------------

table.insert(ns.loginTasks, function()
    ns.raidHeader = CreateHeader("ForeverHealGroupHeader", false, 40)
    ns.tankHeader = CreateHeader("ForeverHealTankHeader", true, 5)
    ns.UpdateTankList()
    ns.ApplyLock()
    ns.UpdateAllButtons()

    C_Timer.NewTicker(0.25, function()
        for _, b in ipairs(buttons) do
            if HasUnit(b) then
                UpdateRange(b)
                UpdateThreat(b)
            end
        end
    end)
end)

local function OnHealthEvent(unit) ForUnit(unit, UpdateHealth) end
ns.On("UNIT_HEALTH", OnHealthEvent)
ns.On("UNIT_MAXHEALTH", OnHealthEvent)
ns.On("UNIT_HEAL_PREDICTION", OnHealthEvent)
ns.On("UNIT_CONNECTION", OnHealthEvent)
ns.On("UNIT_FLAGS", OnHealthEvent)
ns.On("UNIT_AURA", function(unit) ForUnit(unit, UpdateAuras) end)
ns.On("UNIT_NAME_UPDATE", function(unit) ForUnit(unit, UpdateName) end)
ns.On("PLAYER_TARGET_CHANGED", function()
    for _, b in ipairs(buttons) do
        if HasUnit(b) then UpdateTarget(b) end
    end
end)

local function OnRosterChanged()
    ns.UpdateTankList()
    ns.UpdateAllButtons()
end
ns.On("GROUP_ROSTER_UPDATE", OnRosterChanged)
ns.On("PLAYER_ROLES_ASSIGNED", OnRosterChanged)
ns.On("PLAYER_ENTERING_WORLD", OnRosterChanged)
