-- ForeverHeal cooldowns: shows important long cooldowns (Shield Wall, Last
-- Stand, Divine Shield, Innervate, Tranquility …) as a big icon on the
-- frame of the player who uses them, so a healer keeps the overview.
--
-- The combat log is blocked on WoW Forever, so this works with what addons
-- may still see: buffs on group members (UNIT_AURA) and spell casts of
-- group members (UNIT_SPELLCAST_*) for spells that leave no buff.

local _, ns = ...
local IsSecret = ns.IsSecret

local MAX_ICONS = 2
local CAST_SHOW_SECONDS = 10

-- kind: "def" = defensive, "heal" = healing/mana, "dmg" = damage burst
-- cast = true: the spell leaves no buff on the caster, it is seen as a cast.
local TRACKED = {
    -- Warrior
    { ids = { 871 }, kind = "def" },                       -- Shield Wall
    { ids = { 12975, 12976 }, kind = "def" },              -- Last Stand
    { ids = { 20230 }, kind = "def" },                     -- Retaliation
    { ids = { 1719 }, kind = "dmg" },                      -- Recklessness
    { ids = { 12328 }, kind = "dmg" },                     -- Death Wish
    -- Paladin
    { ids = { 642, 1020 }, kind = "def" },                 -- Divine Shield
    { ids = { 498, 5573 }, kind = "def" },                 -- Divine Protection
    { ids = { 1022, 5599, 10278 }, kind = "def" },         -- Blessing of Protection
    { ids = { 633, 2800, 10310 }, kind = "heal", cast = true }, -- Lay on Hands
    { ids = { 19752 }, kind = "def" },                     -- Divine Intervention
    -- Druid
    { ids = { 29166 }, kind = "heal" },                    -- Innervate
    { ids = { 740, 8918, 9862, 9863 }, kind = "heal", cast = true }, -- Tranquility
    { ids = { 22812 }, kind = "def" },                     -- Barkskin
    { ids = { 22842, 22895, 22896 }, kind = "def" },       -- Frenzied Regeneration
    { ids = { 17116 }, kind = "heal" },                    -- Nature's Swiftness (druid)
    { ids = { 20484, 20739, 20742, 20747, 20748 }, kind = "heal", cast = true }, -- Rebirth
    -- Priest
    { ids = { 10060 }, kind = "dmg" },                     -- Power Infusion
    { ids = { 14751 }, kind = "heal" },                    -- Inner Focus
    { ids = { 6346 }, kind = "def" },                      -- Fear Ward
    -- Shaman
    { ids = { 16188 }, kind = "heal" },                    -- Nature's Swiftness (shaman)
    { ids = { 16190 }, kind = "heal", cast = true },       -- Mana Tide Totem
    { ids = { 2825, 32182 }, kind = "dmg" },               -- Bloodlust / Heroism
    -- Mage
    { ids = { 11958, 45438 }, kind = "def" },              -- Ice Block
    { ids = { 12042 }, kind = "dmg" },                     -- Arcane Power
    { ids = { 11129 }, kind = "dmg" },                     -- Combustion
    { ids = { 12051 }, kind = "heal", cast = true },       -- Evocation
    -- Rogue
    { ids = { 5277 }, kind = "def" },                      -- Evasion
    { ids = { 13750 }, kind = "dmg" },                     -- Adrenaline Rush
    { ids = { 13877 }, kind = "dmg" },                     -- Blade Flurry
    -- Hunter
    { ids = { 19263 }, kind = "def" },                     -- Deterrence
    { ids = { 3045 }, kind = "dmg" },                      -- Rapid Fire
    { ids = { 19574 }, kind = "dmg" },                     -- Bestial Wrath
    -- Items
    { ids = { 3169 }, kind = "def" },                      -- Limited Invulnerability Potion
    { ids = { 23725 }, kind = "def" },                     -- Lifegiving Gem
}

local KIND_COLORS = {
    def = { 0.3, 0.6, 1 },
    heal = { 0.3, 1, 0.4 },
    dmg = { 1, 0.4, 0.2 },
}
ns.COOLDOWN_KINDS = {
    { key = "def", label = "Verteidigung (Schildwall, Letztes Gefecht, Gottesschild …)" },
    { key = "heal", label = "Heilung & Mana (Anregen, Gelassenheit, Handauflegung …)" },
    { key = "dmg", label = "Schaden (Tollkühnheit, Todeswunsch, Kampfrausch …)" },
}

local byId, byName = {}, {}

local function BuildLookup()
    wipe(byId); wipe(byName)
    for _, entry in ipairs(TRACKED) do
        for _, id in ipairs(entry.ids) do
            byId[id] = entry
            local ok, name = pcall(ns.SpellName, id)
            if ok and name and not IsSecret(name) then
                byName[name] = entry
                entry.name = entry.name or name
            end
        end
    end
end

local function Lookup(spellId, name)
    if spellId and not IsSecret(spellId) and byId[spellId] then return byId[spellId] end
    if name and not IsSecret(name) and byName[name] then return byName[name] end
end

local function Enabled(entry)
    local c = ns.db.cooldowns
    return c.enabled and c.kinds[entry.kind]
end

---------------------------------------------------------------------------
-- Icons on the unit frames
---------------------------------------------------------------------------

local function CreateIcons(b)
    b.cdIcons = {}
    for i = 1, MAX_ICONS do
        local icon = CreateFrame("Frame", nil, b.overlay)
        icon:SetFrameLevel(b.overlay:GetFrameLevel() + 3)
        icon.border = icon:CreateTexture(nil, "BACKGROUND")
        icon.border:SetAllPoints(icon)
        icon.texture = icon:CreateTexture(nil, "ARTWORK")
        icon.texture:SetPoint("TOPLEFT", 1, -1)
        icon.texture:SetPoint("BOTTOMRIGHT", -1, 1)
        icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon.cooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
        icon.cooldown:SetAllPoints(icon.texture)
        icon.cooldown:SetReverse(true)
        icon.cooldown:SetDrawEdge(false)
        if icon.cooldown.SetHideCountdownNumbers then icon.cooldown:SetHideCountdownNumbers(false) end
        icon:Hide()
        b.cdIcons[i] = icon
    end
    b.castCooldowns = {}
end

local function LayoutIcons(b)
    if not b.cdIcons then return end
    local size = math.max(12, math.floor(b:GetHeight() * (ns.db.cooldowns.size or 55) / 100))
    for i, icon in ipairs(b.cdIcons) do
        icon:SetSize(size, size)
        icon:ClearAllPoints()
        if i == 1 then
            icon:SetPoint("TOP", b, "TOP", 0, -2)
        else
            icon:SetPoint("RIGHT", b.cdIcons[i - 1], "LEFT", -2, 0)
        end
    end
end

local function SetIcon(icon, texture, entry, start, duration)
    pcall(icon.texture.SetTexture, icon.texture, texture)
    local c = KIND_COLORS[entry.kind]
    icon.border:SetColorTexture(c[1], c[2], c[3], 1)
    icon.cooldown:Hide()
    if start and duration then
        if pcall(icon.cooldown.SetCooldown, icon.cooldown, start, duration) then icon.cooldown:Show() end
    end
    icon:Show()
end

-- Announce each new cooldown once (a unit can have several frames).
local announced = {}

local function Announce(unit, entry)
    if not ns.db.cooldowns.chat then return end
    local name = UnitName(unit)
    if not name or IsSecret(name) then return end
    local key = name .. ":" .. (entry.name or "?")
    local now = GetTime()
    if announced[key] and now - announced[key] < 15 then return end
    announced[key] = now
    local c = KIND_COLORS[entry.kind]
    ns.Print(string.format("|cff%02x%02x%02x%s|r: %s", c[1] * 255, c[2] * 255, c[3] * 255,
        entry.name or "Cooldown", name))
end

function ns.UpdateCooldowns(b)
    if not b.cdIcons then return end
    local unit = b.unit
    local shown = 0
    local active = {}
    if unit and ns.db.cooldowns.enabled and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
            if not ok or not aura then break end
            local entry = Lookup(aura.spellId, aura.name)
            if entry and Enabled(entry) and not active[entry] then
                active[entry] = true
                shown = shown + 1
                local start, duration
                local okTime = pcall(function()
                    if aura.duration and aura.duration > 0 then
                        start, duration = aura.expirationTime - aura.duration, aura.duration
                    end
                end)
                if not okTime then start, duration = nil, nil end
                SetIcon(b.cdIcons[shown], aura.icon, entry, start, duration)
                if not (b.cdSeen and b.cdSeen[entry]) then Announce(unit, entry) end
                if shown >= MAX_ICONS then break end
            end
        end
    end

    -- Spells without a buff, seen as casts a few seconds ago.
    local now = GetTime()
    for entry, cast in pairs(b.castCooldowns) do
        if cast.unit ~= unit or now - cast.start > cast.duration then
            b.castCooldowns[entry] = nil
        elseif shown < MAX_ICONS and Enabled(entry) and not active[entry] then
            active[entry] = true
            shown = shown + 1
            SetIcon(b.cdIcons[shown], cast.texture, entry, cast.start, cast.duration)
        end
    end

    for i = shown + 1, MAX_ICONS do b.cdIcons[i]:Hide() end
    b.cdSeen = active
end

local function InitButton(b)
    if b.cdIcons then return end
    CreateIcons(b)
    LayoutIcons(b)
    b:HookScript("OnSizeChanged", LayoutIcons)
end

table.insert(ns.buttonInitHooks, InitButton)

function ns.RefreshCooldowns()
    for _, b in ipairs(ns.buttons) do
        LayoutIcons(b)
        ns.UpdateCooldowns(b)
    end
end

---------------------------------------------------------------------------
-- Casts of spells that leave no buff (Tranquility, Lay on Hands …)
---------------------------------------------------------------------------

local function OnCast(unit, _, spellId)
    if not unit or IsSecret(unit) or not spellId or IsSecret(spellId) then return end
    local entry = byId[spellId]
    if not entry or not entry.cast then return end
    local duration = CAST_SHOW_SECONDS
    local okChannel, _, _, _, startMs, endMs = pcall(UnitChannelInfo, unit)
    if okChannel and endMs and not IsSecret(endMs) and not IsSecret(startMs) then
        duration = math.max(duration, (endMs - startMs) / 1000)
    end
    local cast = { unit = unit, start = GetTime(), duration = duration, texture = ns.SpellIcon(spellId) }
    local found = false
    for _, b in ipairs(ns.buttons) do
        if b.unit and b.unit == unit and b.castCooldowns then
            b.castCooldowns[entry] = cast
            ns.UpdateCooldowns(b)
            found = true
        end
    end
    if found and Enabled(entry) then Announce(unit, entry) end
    C_Timer.After(duration + 0.1, function()
        for _, b in ipairs(ns.buttons) do
            if b.castCooldowns and b.castCooldowns[entry] == cast then ns.UpdateCooldowns(b) end
        end
    end)
end

ns.On("UNIT_AURA", function(unit)
    if not unit or IsSecret(unit) then return end
    for _, b in ipairs(ns.buttons) do
        if b.unit == unit then ns.UpdateCooldowns(b) end
    end
end)

ns.castEventsSeen = 0
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(...)
    ns.castEventsSeen = ns.castEventsSeen + 1
    OnCast(...)
end)
ns.On("UNIT_SPELLCAST_CHANNEL_START", OnCast)

table.insert(ns.loginTasks, function()
    BuildLookup()
    for _, b in ipairs(ns.buttons) do InitButton(b) end
    ns.RefreshCooldowns()
end)

function ns.CooldownDiagnostics()
    local known = 0
    for _ in pairs(byName) do known = known + 1 end
    return {
        string.format("Cooldowns: %s, %d Zaubernamen bekannt, Zauber-Ereignisse empfangen: %d",
            ns.db.cooldowns.enabled and "an" or "aus", known, ns.castEventsSeen),
    }
end
