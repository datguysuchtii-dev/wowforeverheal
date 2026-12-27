-- Combo points for rogues and feral druids (cat form), shown as small pips
-- under the target's nameplate and/or above the name on the target frame.
--
-- On Forever the combo point count can be secret in combat (no comparisons
-- in Lua). Each pip is therefore a tiny StatusBar with the range i-1..i:
-- the bar itself fills when points >= i, which works with secret values.

local _, ns = ...

local DEFAULT_MAX = 5
local FILL = { 1, 0.82, 0.1 }

local function IsComboClass()
    local _, class = UnitClass("player")
    if class == "ROGUE" then return true end
    if class == "DRUID" then
        local ok, powerType = pcall(UnitPowerType, "player")
        -- cat form uses energy (power type 3)
        return ok and not ns.IsSecret(powerType) and powerType == 3
    end
    return false
end

-- A plain number or a secret value; never nil.
local function ReadPoints()
    local points
    if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
        local ok, value = pcall(UnitPower, "player", Enum.PowerType.ComboPoints)
        if ok then points = value end
    end
    if ns.IsSecret(points) then return points end
    if (points == nil or points == 0) and GetComboPoints then
        local ok, value = pcall(GetComboPoints, "player", "target")
        if ok and value ~= nil then return value end
    end
    return points or 0
end

local function MaxPoints()
    if UnitPowerMax and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
        local ok, value = pcall(UnitPowerMax, "player", Enum.PowerType.ComboPoints)
        if ok and type(value) == "number" and not ns.IsSecret(value) and value >= 3 and value <= 10 then
            return value
        end
    end
    return DEFAULT_MAX
end

---------------------------------------------------------------------------
-- Pip rows
---------------------------------------------------------------------------

local function CreateRow()
    local row = CreateFrame("Frame", nil, UIParent)
    row:SetFrameStrata("HIGH")
    row.pips = {}
    row:Hide()
    return row
end

local function LayoutRow(row, count, size)
    local gap = math.max(1, math.floor(size / 4))
    row:SetSize(count * size + (count - 1) * gap, size)
    for i = 1, math.max(count, #row.pips) do
        local pip = row.pips[i]
        if i <= count then
            if not pip then
                pip = CreateFrame("StatusBar", nil, row)
                pip:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                pip:SetStatusBarColor(FILL[1], FILL[2], FILL[3])
                local bg = pip:CreateTexture(nil, "BACKGROUND")
                bg:SetPoint("TOPLEFT", -1, 1)
                bg:SetPoint("BOTTOMRIGHT", 1, -1)
                bg:SetColorTexture(0, 0, 0, 0.85)
                local empty = pip:CreateTexture(nil, "BORDER")
                empty:SetAllPoints()
                empty:SetColorTexture(0.25, 0.25, 0.25, 0.9)
                pip:SetMinMaxValues(i - 1, i)
                row.pips[i] = pip
            end
            pip:ClearAllPoints()
            pip:SetSize(size, size)
            pip:SetPoint("LEFT", (i - 1) * (size + gap), 0)
            pip:Show()
        elseif pip then
            pip:Hide()
        end
    end
    row.count = count
end

local function FillRow(row, points)
    for i = 1, row.count or 0 do
        pcall(row.pips[i].SetValue, row.pips[i], points)
    end
end

local plateRow, frameRow

---------------------------------------------------------------------------
-- Anchors
---------------------------------------------------------------------------

local function TargetPlateBar()
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
    if not ok or not plate then return nil end

    -- Threat Plates draws its own bar and leaves Blizzard's hidden.
    local tp = plate.TPFrame
    if type(tp) == "table" and tp.Active and type(tp.visual) == "table" and tp.visual.Healthbar then
        return tp.visual.Healthbar
    end
    -- DoesItDie's search also knows Plater, Platynator and others.
    if ns.did and ns.did.plateHealthBar then
        local found, bar = pcall(ns.did.plateHealthBar, plate, plate.namePlateUnitToken or "target")
        if found and bar then return bar end
    end

    local unitFrame = plate.UnitFrame
    local bar = unitFrame and (unitFrame.healthBar or unitFrame.HealthBar
        or (unitFrame.HealthBarsContainer and unitFrame.HealthBarsContainer.healthBar))
    return bar or plate
end

local function TargetFrameName()
    local frame = TargetFrame
    if not frame or not frame:IsShown() then return nil end
    local content = frame.TargetFrameContent
    local main = content and content.TargetFrameContentMain
    local name = (main and main.Name) or frame.name or _G.TargetFrameTextureFrameName
    return name or frame
end

local function Place(row, anchor, below)
    if row.anchor == anchor then return true end
    row.anchor = nil
    row:ClearAllPoints()
    local ok
    if below then
        ok = pcall(row.SetPoint, row, "TOP", anchor, "BOTTOM", 0, -3)
    else
        ok = pcall(row.SetPoint, row, "BOTTOM", anchor, "TOP", 0, 2)
    end
    if ok then row.anchor = anchor end
    return ok
end

---------------------------------------------------------------------------
-- Update
---------------------------------------------------------------------------

local function HasEnemyTarget()
    if not UnitExists("target") then return false end
    local ok, canAttack = pcall(UnitCanAttack, "player", "target")
    if not ok or ns.IsSecret(canAttack) then return true end
    return canAttack and true or false
end

function ns.UpdateComboPoints()
    local db = ns.db and ns.db.combo
    if not db then return end
    plateRow = plateRow or CreateRow()
    frameRow = frameRow or CreateRow()

    local active = IsComboClass() and HasEnemyTarget()
    local points = active and ReadPoints() or 0
    local count = MaxPoints()

    local function Show(row, enabled, anchor, below, size)
        if not (active and enabled and anchor) then row:Hide(); return end
        if row.count ~= count or row.size ~= size then
            LayoutRow(row, count, size)
            row.size = size
        end
        if not Place(row, anchor, below) then row:Hide(); return end
        FillRow(row, points)
        row:Show()
    end

    Show(plateRow, db.nameplate, db.nameplate and TargetPlateBar(), true, db.size)
    Show(frameRow, db.targetFrame, db.targetFrame and TargetFrameName(), false, db.size)
end

-- Only the fill changes on power events; no re-anchoring needed.
local function UpdatePoints()
    if not (plateRow and frameRow) then return ns.UpdateComboPoints() end
    if not (plateRow:IsShown() or frameRow:IsShown()) then return ns.UpdateComboPoints() end
    local points = ReadPoints()
    FillRow(plateRow, points)
    FillRow(frameRow, points)
end

local function Full() ns.UpdateComboPoints() end

table.insert(ns.loginTasks, function()
    Full()
    -- Nameplate addons set up or swap their bar after the game's events, so
    -- look again regularly while there is a target.
    C_Timer.NewTicker(0.25, function()
        if UnitExists("target") and IsComboClass() then ns.Safe(Full) end
    end)
end)
ns.On("PLAYER_TARGET_CHANGED", Full)
ns.On("PLAYER_ENTERING_WORLD", Full)
ns.On("UPDATE_SHAPESHIFT_FORM", Full)
ns.On("UNIT_DISPLAYPOWER", function(unit) if unit == "player" then Full() end end)
local function IsTarget(unit)
    local ok, same = pcall(UnitIsUnit, unit, "target")
    return ok and not ns.IsSecret(same) and same == true
end

ns.On("NAME_PLATE_UNIT_ADDED", Full)
ns.On("NAME_PLATE_UNIT_REMOVED", function(unit)
    -- The target's plate may still be returned during this event: hide first.
    if plateRow and unit and IsTarget(unit) then plateRow:Hide() else Full() end
end)
ns.On("UNIT_POWER_UPDATE", function(unit, powerType)
    if unit == "player" and powerType == "COMBO_POINTS" then UpdatePoints() end
end)
ns.On("UNIT_POWER_FREQUENT", function(unit, powerType)
    if unit == "player" and powerType == "COMBO_POINTS" then UpdatePoints() end
end)

---------------------------------------------------------------------------
-- Enemy nameplates switched off in the game
---------------------------------------------------------------------------

-- Combo points and DoT markers sit on the enemy's nameplate. With enemy
-- nameplates off (easily done by accident, the default key is V) neither can
-- show, so offer to switch them on. "Nein" is remembered.
local PLATES_CVAR = "nameplateShowEnemies"

StaticPopupDialogs["FOREVERHEAL_ENEMY_PLATES"] = {
    text = "ForeverHeal: Die gegnerischen Namensplaketten sind im Spiel ausgeschaltet. "
        .. "Combopunkte und DoT-Anzeige über dem Gegner sind deshalb nicht zu sehen.\n\nJetzt einschalten?",
    button1 = "Ja, einschalten",
    button2 = "Nein",
    OnAccept = function()
        local now = ns.RunOutOfCombat("enemyPlates", function() SetCVar(PLATES_CVAR, "1") end)
        if not now then ns.Print("Im Kampf gesperrt – wird nach dem Kampf eingeschaltet.") end
    end,
    OnCancel = function(_, _, reason)
        if reason == "clicked" then ns.db.combo.skipPlatesQuestion = true end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

table.insert(ns.loginTasks, function()
    C_Timer.After(5, function()
        local combo = ns.db.combo
        -- With the old DoesItDie still on, its own question comes first.
        if combo.skipPlatesQuestion or ns.didStandalone or not (combo.nameplate or ns.did) then return end
        local ok, value = pcall(GetCVar, PLATES_CVAR)
        if ok and value == "0" then StaticPopup_Show("FOREVERHEAL_ENEMY_PLATES") end
    end)
end)
