-- ForeverHeal options window (/foreverheal, /fh) with three tabs:
-- "Anzeige", "Klicks" and "Tanks & Buffs". Changes apply immediately;
-- things that are locked in combat are applied when combat ends.

local _, ns = ...

local window
local tabs = {}
local panels = {}

local function CombatNote(applied)
    if applied == false then
        ns.Print("Im Kampf gesperrt – wird nach dem Kampf übernommen.")
    end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function Label(parent, text, font, x, y)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    label:SetText(text)
    label:SetJustifyH("LEFT")
    if x then label:SetPoint("TOPLEFT", x, y) end
    return label
end

local function Check(panel, text, x, y, get, set)
    local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", x, y)
    check.label = Label(panel, text)
    check.label:SetPoint("LEFT", check, "RIGHT", 3, 0)
    check:SetHitRectInsets(0, -(check.label:GetStringWidth() + 6), 0, 0)
    check:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        panel:Refresh()
    end)
    check.Refresh = function(self) self:SetChecked(get() and true or false) end
    table.insert(panel.controls, check)
    return check
end

local function Slider(panel, text, x, y, minValue, maxValue, get, set, suffix)
    Label(panel, text, "GameFontNormal", x, y)
    local slider = CreateFrame("Slider", nil, panel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(150, 16)
    slider:SetPoint("TOPLEFT", x + 28, y - 20)
    slider:SetHitRectInsets(0, 0, -8, -8)
    if slider.SetBackdrop then
        slider:SetBackdrop({
            bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
            edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
            tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 3, right = 3, top = 6, bottom = 6 },
        })
    end
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end

    local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    minus:SetSize(22, 20)
    minus:SetText("-")
    minus:SetPoint("RIGHT", slider, "LEFT", -4, 0)
    local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    plus:SetSize(22, 20)
    plus:SetText("+")
    plus:SetPoint("LEFT", slider, "RIGHT", 4, 0)
    local value = Label(panel, "", "GameFontNormal")
    value:SetPoint("LEFT", plus, "RIGHT", 6, 0)

    local function Show(v) value:SetText(v .. (suffix or "")) end
    slider:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v + 0.5)
        Show(v)
        if not self.silent and v ~= get() then set(v) end
    end)
    minus:SetScript("OnClick", function() slider:SetValue(math.max(minValue, get() - 1)) end)
    plus:SetScript("OnClick", function() slider:SetValue(math.min(maxValue, get() + 1)) end)

    slider.Refresh = function(self)
        self.silent = true
        self:SetValue(get())
        self.silent = false
        Show(get())
    end
    table.insert(panel.controls, slider)
    return slider
end

local function Radio(panel, text, x, y, isSelected, select)
    local radio = Check(panel, text, x, y, isSelected, function() select() end)
    return radio
end

local function Button(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function NewPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetPoint("TOPLEFT", 12, -62)
    panel:SetPoint("BOTTOMRIGHT", -12, 44)
    panel.controls = {}
    function panel:Refresh()
        for _, control in ipairs(self.controls) do control:Refresh() end
        if self.OnRefresh then self:OnRefresh() end
    end
    panel:SetScript("OnShow", function(self) self:Refresh() end)
    panel:Hide()
    return panel
end

---------------------------------------------------------------------------
-- Tab: Anzeige
---------------------------------------------------------------------------

local TEXT_MODES = {
    { "keine", "Nur Name" },
    { "prozent", "Prozent" },
    { "zahl", "Lebenszahl" },
    { "defizit", "Fehlendes Leben (Defizit)" },
    { "beides", "Lebenszahl + Prozent" },
    { "defizitprozent", "Fehlendes Leben + Prozent" },
}

local function BuildDisplayPanel(panel)
    local db = ns.db
    local L = db.layout
    local function Layout() CombatNote(ns.ApplyLayout()) end
    local function Visuals() ns.RefreshVisuals() end

    Label(panel, "Text im Rahmen", "GameFontNormalLarge", 8, -4)
    for i, mode in ipairs(TEXT_MODES) do
        Radio(panel, mode[2], 8, -24 - (i - 1) * 24,
            function() return db.textMode == mode[1] end,
            function() db.textMode = mode[1]; Visuals() end)
    end

    Label(panel, "Größe", "GameFontNormalLarge", 8, -182)
    Slider(panel, "Breite", 8, -204, 50, 200, function() return L.width end, function(v) L.width = v; Layout() end)
    Slider(panel, "Höhe", 8, -250, 20, 80, function() return L.height end, function(v) L.height = v; Layout() end)
    Slider(panel, "Abstand", 8, -296, 0, 10, function() return L.spacing end, function(v) L.spacing = v; Layout() end)
    Slider(panel, "Gesamtgröße", 8, -342, 50, 200, function() return L.scale end, function(v) L.scale = v; Layout() end, " %")
    Check(panel, "Rahmen sperren (Verschiebe-Leiste ausblenden)", 8, -392,
        function() return db.locked end, function(v) db.locked = v; ns.ApplyLock() end)
    Check(panel, "Auch alleine anzeigen", 8, -418,
        function() return db.showSolo end, function(v) db.showSolo = v; Layout() end)

    local right = 310
    Label(panel, "Effekte", "GameFontNormalLarge", right, -4)
    Slider(panel, "Dringend-Effekt (rotes Pulsieren) unter", right, -24, 10, 80,
        function() return db.urgentThreshold end, function(v) db.urgentThreshold = v; Visuals() end, " % Leben")
    Check(panel, "Klassenfarben", right, -72,
        function() return db.classColors end, function(v) db.classColors = v; Visuals() end)
    Check(panel, "Eingehende Heilung anzeigen", right, -96,
        function() return db.showIncoming end, function(v) db.showIncoming = v; Visuals() end)
    Check(panel, "Entfernbare Debuffs anzeigen", right, -120,
        function() return db.showDebuffs end, function(v) db.showDebuffs = v; Visuals() end)
    Check(panel, "Außer Reichweite abdunkeln", right, -144,
        function() return db.rangeFade end, function(v) db.rangeFade = v; Visuals() end)
    Slider(panel, "Deckkraft außer Reichweite", right, -170, 10, 90,
        function() return db.rangeAlpha end, function(v) db.rangeAlpha = v; Visuals() end, " %")

    Label(panel, "Aggro", "GameFontNormalLarge", right, -224)
    Check(panel, "Aggro-Warnung anzeigen", right, -244,
        function() return db.aggroEnabled end, function(v) db.aggroEnabled = v; Visuals() end)
    Slider(panel, "Warnen ab Bedrohung von", right, -270, 10, 100,
        function() return db.aggroThreshold end, function(v) db.aggroThreshold = v; Visuals() end, " %")
    Check(panel, "Bei Tanks ignorieren", right, -318,
        function() return db.aggroIgnoreTanks end, function(v) db.aggroIgnoreTanks = v; Visuals() end)
    local hint = Label(panel, "Orange = Bedrohung über dem Wert, Rot = hat Aggro.", "GameFontDisableSmall", right, -346)
    hint:SetWidth(280)
end

---------------------------------------------------------------------------
-- Tab: Klicks
---------------------------------------------------------------------------

local MAX_ROWS = 13
local MOUSE_FROM_FRAME = {
    LeftButton = "BUTTON1", RightButton = "BUTTON2", MiddleButton = "BUTTON3",
    Button4 = "BUTTON4", Button5 = "BUTTON5",
}
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true }

local function CurrentModifier()
    if IsShiftKeyDown() then return "SHIFT" end
    if IsControlKeyDown() then return "CTRL" end
    if IsAltKeyDown() then return "ALT" end
    return ""
end

local function SpellFromCursor()
    local kind, info1, _, info3 = GetCursorInfo()
    if kind ~= "spell" then return nil end
    local spellID = info3 or info1
    local name = spellID and ns.SpellName(spellID)
    if not name then return nil end
    local subtext
    if C_Spell and C_Spell.GetSpellSubtext then
        subtext = C_Spell.GetSpellSubtext(spellID)
    elseif GetSpellSubtext then
        subtext = GetSpellSubtext(spellID)
    end
    ClearCursor()
    if subtext and subtext:find("%d") then
        return name .. "(" .. subtext .. ")"
    end
    return name
end

local function ApplyBindings()
    CombatNote(ns.ApplyAllBindings())
end

local function BuildClickPanel(panel)
    local intro = Label(panel,
        "Lege fest, was ein Klick oder eine Taste auf einem ForeverHeal-Rahmen macht. Tastatur-Tasten wirken, "
        .. "solange die Maus über einem Rahmen steht. Zauber per Name eintippen oder aus dem Zauberbuch "
        .. "auf das Feld ziehen (z. B. „Heilung(Rang 2)“ für einen bestimmten Rang).",
        "GameFontHighlightSmall", 8, -4)
    intro:SetWidth(580)

    local rows = {}
    local capture

    local function SaveSpell(row)
        local binding = ns.db.bindings[row.index]
        if not binding then return end
        local text = strtrim(row.spell:GetText() or "")
        if binding.spell ~= text then
            binding.spell = text
            ApplyBindings()
        end
    end

    for i = 1, MAX_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(580, 24)
        row:SetPoint("TOPLEFT", 8, -60 - (i - 1) * 26)
        row.keyText = Label(row, "", "GameFontNormal")
        row.keyText:SetPoint("LEFT", 0, 0)
        row.keyText:SetWidth(170)

        row.action = Button(row, "", 120, function()
            local binding = ns.db.bindings[row.index]
            local current = 1
            for n, action in ipairs(ns.ACTIONS) do
                if action == binding.action then current = n end
            end
            binding.action = ns.ACTIONS[current % #ns.ACTIONS + 1]
            ApplyBindings()
            panel:Refresh()
        end)
        row.action:SetPoint("LEFT", 175, 0)

        row.spell = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        row.spell:SetSize(220, 20)
        row.spell:SetPoint("LEFT", row.action, "RIGHT", 12, 0)
        row.spell:SetAutoFocus(false)
        row.spell:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        row.spell:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        row.spell:SetScript("OnEditFocusLost", function() SaveSpell(row) end)
        local function TakeDrop(self)
            local name = SpellFromCursor()
            if name then
                self:SetText(name)
                SaveSpell(row)
            end
        end
        row.spell:SetScript("OnReceiveDrag", TakeDrop)
        row.spell:HookScript("OnMouseDown", TakeDrop)

        row.remove = Button(row, "X", 24, function()
            table.remove(ns.db.bindings, row.index)
            ApplyBindings()
            panel:Refresh()
        end)
        row.remove:SetPoint("LEFT", row.spell, "RIGHT", 6, 0)
        rows[i] = row
    end

    local addButton = Button(panel, "+ Neue Belegung", 150, function()
        if #ns.db.bindings >= MAX_ROWS then
            ns.Print("Es sind höchstens " .. MAX_ROWS .. " Belegungen möglich.")
            return
        end
        capture:Show()
    end)
    addButton:SetPoint("TOPLEFT", 8, -34)

    local status = Label(panel, "", "GameFontDisableSmall")
    status:SetPoint("LEFT", addButton, "RIGHT", 12, 0)

    -- Capture overlay: waits for the next key or mouse button.
    capture = CreateFrame("Button", nil, panel)
    capture:SetAllPoints(panel)
    capture:SetFrameLevel(panel:GetFrameLevel() + 20)
    local shade = capture:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints(capture)
    shade:SetColorTexture(0, 0, 0, 0.88)
    local prompt = Label(capture,
        "Drücke jetzt die gewünschte Taste oder klicke mit der gewünschten Maustaste hier hinein.\n"
        .. "Du kannst dabei Shift, Strg oder Alt gedrückt halten.\n\nEsc bricht ab.",
        "GameFontHighlightLarge")
    prompt:SetPoint("CENTER")
    prompt:SetJustifyH("CENTER")
    prompt:SetWidth(520)
    capture:RegisterForClicks("AnyUp")
    capture:EnableKeyboard(true)
    capture:Hide()

    local function AddBinding(key)
        capture:Hide()
        local mod = CurrentModifier()
        for index, binding in ipairs(ns.db.bindings) do
            if binding.key == key and (binding.mod or "") == mod then
                panel:Refresh()
                rows[index].spell:SetFocus()
                return
            end
        end
        table.insert(ns.db.bindings, { key = key, mod = mod, action = "spell", spell = "" })
        panel:Refresh()
        local row = rows[#ns.db.bindings]
        if row then row.spell:SetFocus() end
    end

    capture:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            self:Hide()
            return
        end
        if MODIFIER_KEYS[key] then return end
        AddBinding(key)
    end)
    capture:SetScript("OnClick", function(_, mouseButton)
        local key = MOUSE_FROM_FRAME[mouseButton]
        if key then AddBinding(key) end
    end)

    function panel:OnRefresh()
        local bindings = ns.db.bindings
        for i, row in ipairs(rows) do
            local binding = bindings[i]
            row.index = i
            if binding then
                row.keyText:SetText(ns.BindingLabel(binding))
                row.action:SetText(ns.ACTION_LABELS[binding.action] or binding.action)
                if binding.action == "spell" then
                    row.spell:Show()
                    if not row.spell:HasFocus() then row.spell:SetText(binding.spell or "") end
                else
                    row.spell:Hide()
                end
                row:Show()
            else
                row:Hide()
            end
        end
        status:SetText(InCombatLockdown() and "Im Kampf: Änderungen gelten nach dem Kampf." or "")
    end
end

---------------------------------------------------------------------------
-- Tab: Tanks & Buffs
---------------------------------------------------------------------------

local MAX_TANK_ROWS = 8
local MAX_BUFF_ROWS = 5

local function TanksChanged()
    ns.UpdateTankList()
    ns.UpdateAllButtons()
    if ns.RefreshBuffs then ns.RefreshBuffs() end
end

local function BuildTankBuffPanel(panel)
    local db = ns.db

    Label(panel, "Tank-Bereich", "GameFontNormalLarge", 8, -4)
    Check(panel, "Tanks zusätzlich in eigenem Bereich anzeigen", 8, -24,
        function() return db.showTanks end, function(v) db.showTanks = v; TanksChanged() end)
    Slider(panel, "Größe der Tank-Rahmen", 8, -52, 100, 200,
        function() return db.tankScale end, function(v) db.tankScale = v; CombatNote(ns.ApplyLayout()) end, " %")
    local info = Label(panel,
        "Automatisch erkannt werden Spieler mit Tank-Rolle oder Haupttank-Markierung im Raid. "
        .. "Weitere Tanks kannst du hier selbst festlegen:",
        "GameFontHighlightSmall", 8, -100)
    info:SetWidth(280)

    local markButton = Button(panel, "Aktuelles Ziel als Tank", 200, function()
        if not UnitExists("target") or not UnitIsPlayer("target") then
            ns.Print("Bitte zuerst einen Spieler ins Ziel nehmen.")
            return
        end
        local name = UnitName("target")
        db.manualTanks[name] = true
        TanksChanged()
        panel:Refresh()
    end)
    markButton:SetPoint("TOPLEFT", 8, -136)

    local tankRows = {}
    for i = 1, MAX_TANK_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(280, 22)
        row:SetPoint("TOPLEFT", 8, -166 - (i - 1) * 24)
        row.name = Label(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", 4, 0)
        row.remove = Button(row, "Entfernen", 90, function()
            db.manualTanks[row.tankName] = nil
            TanksChanged()
            panel:Refresh()
        end)
        row.remove:SetPoint("LEFT", 170, 0)
        tankRows[i] = row
    end

    local right = 310
    Label(panel, "Buff-Knopf", "GameFontNormalLarge", right, -4)
    Check(panel, "Buff-Knopf anzeigen", right, -24,
        function() return db.buffs.showButton end, function(v) db.buffs.showButton = v; ns.RefreshBuffs() end)
    local buffInfo = Label(panel,
        "Jeder Klick wirkt den nächsten fehlenden Buff auf den nächsten Spieler in Reichweite. "
        .. "Kleine Symbole oben links in den Rahmen zeigen, wem was fehlt.",
        "GameFontHighlightSmall", right, -52)
    buffInfo:SetWidth(280)

    local buffChecks = {}
    for i = 1, MAX_BUFF_ROWS do
        local check
        check = Check(panel, "", right, -92 - (i - 1) * 24,
            function() return check.key and not db.buffs.disabled[check.key] end,
            function(v)
                if not check.key then return end
                db.buffs.disabled[check.key] = not v or nil
                ns.RefreshBuffs()
            end)
        buffChecks[i] = check
    end
    local noBuffs = Label(panel, "Dein Charakter kennt noch keine Gruppen-Buffs.", "GameFontDisable", right, -96)

    local salvation = Check(panel, "Im Raid: Segen der Rettung für Schadensklassen", right, -220,
        function() return db.buffs.raidSalvation end, function(v) db.buffs.raidSalvation = v; ns.RefreshBuffs() end)
    local paladinInfo = Label(panel,
        "Segen-Wahl: Tanks Könige/Refugium, Nahkämpfer Macht, Zauberer und Heiler Weisheit. "
        .. "Schon vorhandene Segen anderer Paladine werden übersprungen. Den Plan zeigt der Tooltip des Knopfes.",
        "GameFontHighlightSmall", right, -248)
    paladinInfo:SetWidth(280)

    local keyInfo = Label(panel,
        "Shift + Ziehen verschiebt den Knopf. Eine Taste dafür gibt es unter Optionen → Tastenbelegung → "
        .. "AddOns → ForeverHeal.",
        "GameFontDisableSmall", right, -320)
    keyInfo:SetWidth(280)

    function panel:OnRefresh()
        local names = {}
        for name in pairs(db.manualTanks) do names[#names + 1] = name end
        table.sort(names)
        for i, row in ipairs(tankRows) do
            row.tankName = names[i]
            row.name:SetText(names[i] or "")
            row:SetShown(names[i] ~= nil)
        end

        local buffs = ns.AvailableBuffs()
        for i, check in ipairs(buffChecks) do
            local buff = buffs[i]
            check.key = buff and buff.key
            check.label:SetText(buff and buff.label or "")
            check:SetHitRectInsets(0, -(check.label:GetStringWidth() + 6), 0, 0)
            check:SetShown(buff ~= nil)
            check.label:SetShown(buff ~= nil)
            check:Refresh()
        end
        noBuffs:SetShown(#buffs == 0)

        local isPaladin = select(2, UnitClass("player")) == "PALADIN"
        salvation:SetShown(isPaladin)
        salvation.label:SetShown(isPaladin)
        paladinInfo:SetShown(isPaladin)
    end
end

---------------------------------------------------------------------------
-- Tab: Kampfzahlen (and the rogue helper)
---------------------------------------------------------------------------

local function OpenColorPicker(color, onChange)
    local r, g, b = color[1], color[2], color[3]
    local function Apply()
        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
        onChange({ nr, ng, nb })
    end
    local function Cancel()
        onChange({ r, g, b })
    end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b,
            hasOpacity = false,
            swatchFunc = Apply,
            cancelFunc = Cancel,
        })
    else
        ColorPickerFrame.hasOpacity = false
        ColorPickerFrame.func = Apply
        ColorPickerFrame.cancelFunc = Cancel
        ColorPickerFrame.previousValues = { r, g, b }
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function ColorSwatch(panel, x, y, getColor, setColor)
    local swatch = CreateFrame("Button", nil, panel)
    swatch:SetSize(20, 20)
    swatch:SetPoint("TOPLEFT", x, y)
    local border = swatch:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints(swatch)
    border:SetColorTexture(0.8, 0.8, 0.8, 1)
    local fill = swatch:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    swatch.Refresh = function()
        local c = getColor()
        fill:SetColorTexture(c[1], c[2], c[3], 1)
    end
    swatch:SetScript("OnClick", function()
        OpenColorPicker(getColor(), function(color)
            setColor(color)
            swatch.Refresh()
        end)
    end)
    table.insert(panel.controls, swatch)
    return swatch
end

local function BuildCombatPanel(panel)
    local s = ns.db.combatText
    local function Changed()
        ns.ApplyBlizzardCombatText()
        ns.ApplyCombatTextLock()
    end

    Label(panel, "Kampfzahlen", "GameFontNormalLarge", 8, -4)
    Check(panel, "Eigene farbige Kampfzahlen verwenden", 8, -24,
        function() return s.enabled end, function(v) s.enabled = v; Changed() end)
    Check(panel, "Blizzards Kampfzahlen dafür ausblenden", 8, -48,
        function() return s.hideBlizzard end, function(v) s.hideBlizzard = v; Changed() end)
    Check(panel, "Ausgehend (was du verursachst)", 8, -72,
        function() return s.outgoing end, function(v) s.outgoing = v; Changed() end)
    Check(panel, "Eingehend (was du abbekommst)", 8, -96,
        function() return s.incoming end, function(v) s.incoming = v; Changed() end)
    Check(panel, "Schaden über den Namensplaketten der Gegner", 8, -120,
        function() return s.onNameplates end, function(v) s.onNameplates = v end)
    Slider(panel, "Schriftgröße", 8, -150, 10, 32,
        function() return s.fontSize end, function(v) s.fontSize = v end)

    local status = Label(panel, "", "GameFontHighlightSmall", 8, -200)
    status:SetWidth(280)

    local preview = Button(panel, "Vorschau zeigen", 140, function() ns.PreviewCombatText() end)
    preview:SetPoint("TOPLEFT", 8, -246)
    local moveHint = Label(panel,
        "Die Bereiche verschiebst du an den blauen Leisten, solange die Rahmen nicht gesperrt sind (Reiter „Anzeige“).",
        "GameFontDisableSmall", 8, -274)
    moveHint:SetWidth(280)

    Label(panel, "Schurke & Druide (Katze)", "GameFontNormalLarge", 8, -316)
    Check(panel, "Finisher-Schaden auf den Aktionstasten anzeigen", 8, -336,
        function() return ns.db.rogue.finisherDamage end,
        function(v) ns.db.rogue.finisherDamage = v; if ns.UpdateFinisherDamage then ns.UpdateFinisherDamage() end end)
    Slider(panel, "Schriftgröße auf den Tasten", 8, -364, 8, 20,
        function() return ns.db.rogue.fontSize end,
        function(v) ns.db.rogue.fontSize = v; if ns.UpdateFinisherDamage then ns.UpdateFinisherDamage() end end)
    local rogueHint = Label(panel,
        "Ausweiden, Blutung, Wilder Biss und Zerfetzen zeigen den Schaden für deine Combo-Punkte laut Zauberbeschreibung "
        .. "(ohne Angriffskraft und Talente).",
        "GameFontDisableSmall", 8, -410)
    rogueHint:SetWidth(280)

    local right = 310
    Label(panel, "Anzeigen und Farbe", "GameFontNormalLarge", right, -4)
    local y = -28
    local lastGroup
    for _, def in ipairs(ns.COMBAT_CATEGORIES) do
        if def.group ~= lastGroup then
            Label(panel, def.group == "damage" and "Schaden" or "Heilung", "GameFontNormal", right, y)
            y = y - 20
            lastGroup = def.group
        end
        local cat = s.categories[def.key]
        Check(panel, "", right, y, function() return cat.show end, function(v) cat.show = v end)
        ColorSwatch(panel, right + 28, y - 2, function() return cat.color end, function(c) cat.color = c end)
        Label(panel, def.label, "GameFontHighlight", right + 56, y - 5)
        y = y - 26
    end
    Check(panel, "Zauberschaden nach Magieschule färben", right, y - 6,
        function() return s.schoolColors end, function(v) s.schoolColors = v end)

    function panel:OnRefresh()
        if ns.combatLogStatus == true then
            status:SetText("|cff66ff66Kampflog verfügbar – eigene Kampfzahlen sind aktiv.|r")
        elseif ns.combatLogStatus == false then
            status:SetText("|cffff6666Dein Client lässt Addons das Kampflog nicht lesen. Eigene Kampfzahlen "
                .. "sind hier leider nicht möglich, Blizzards Zahlen bleiben an.|r")
        else
            status:SetText("Kampflog wird geprüft, sobald im Kampf etwas passiert.")
        end
    end
end

---------------------------------------------------------------------------
-- Window and tabs
---------------------------------------------------------------------------

local TAB_NAMES = { "Anzeige", "Klicks", "Tanks & Buffs", "Kampfzahlen" }

local function SelectTab(index)
    for i, panel in ipairs(panels) do
        panel:SetShown(i == index)
        tabs[i]:SetEnabled(i ~= index)
    end
end

local function CreateWindow()
    local ok, frame = pcall(CreateFrame, "Frame", "ForeverHealOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        frame = CreateFrame("Frame", "ForeverHealOptionsFramePlain", UIParent)
    end
    if not frame.CloseButton then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(frame)
        bg:SetColorTexture(0.05, 0.05, 0.08, 0.94)
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    frame:SetSize(640, 560)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, frame:GetName())

    local title = Label(frame, "ForeverHeal – Optionen", "GameFontNormal")
    title:SetPoint("TOP", 0, -6)

    for i, name in ipairs(TAB_NAMES) do
        local tab = Button(frame, name, 130, function() SelectTab(i) end)
        tab:SetPoint("TOPLEFT", 16 + (i - 1) * 136, -30)
        tabs[i] = tab
        panels[i] = NewPanel(frame)
    end

    BuildDisplayPanel(panels[1])
    BuildClickPanel(panels[2])
    BuildTankBuffPanel(panels[3])
    BuildCombatPanel(panels[4])

    local close = Button(frame, "Schließen", 110, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -16, 14)
    local version = Label(frame, "Tipp: Blizzards eigene Gruppen-/Raidfenster kannst du im Bearbeitungsmodus ausblenden.",
        "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", 16, 20)

    SelectTab(1)
    return frame
end

local function ToggleWindow()
    if not ns.db then return end
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
end

ns.ToggleOptions = ToggleWindow

---------------------------------------------------------------------------
-- /fh test: prints what works and what does not
---------------------------------------------------------------------------

local function RunDiagnostics()
    ns.Print("Test – " .. (GetAddOnMetadata and GetAddOnMetadata("ForeverHeal", "Version")
        or (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("ForeverHeal", "Version")) or "?"))

    local registration = ns.eventRegistration.COMBAT_LOG_EVENT_UNFILTERED
    ns.Print("Kampflog angemeldet: " .. (registration == true and "ja" or ("nein – " .. tostring(registration))))
    ns.Print("Kampflog-Ereignisse empfangen: " .. tostring(ns.combatLogEventCount or 0))
    local status = ns.combatLogStatus == true and "funktioniert"
        or ns.combatLogStatus == false and ("gesperrt – " .. tostring(ns.combatLogError))
        or "noch nichts angekommen"
    ns.Print("Kampflog-Status: " .. status)
    ns.Print("Eigene Kampfzahlen eingeschaltet: " .. (ns.db.combatText.enabled and "ja" or "nein"))

    for _, line in ipairs(ns.RogueDiagnostics and ns.RogueDiagnostics() or {}) do
        ns.Print(line)
    end

    if #ns.errorList == 0 then
        ns.Print("Keine Lua-Fehler aufgetreten.")
    else
        ns.Print(#ns.errorList .. " Lua-Fehler:")
        for i = 1, math.min(5, #ns.errorList) do
            ns.Print("  " .. ns.errorList[i])
        end
    end
end

SLASH_FOREVERHEAL1 = "/foreverheal"
SLASH_FOREVERHEAL2 = "/fh"
SlashCmdList.FOREVERHEAL = function(input)
    local command = strtrim(input or ""):lower()
    if command == "test" then
        ns.Safe(RunDiagnostics)
    else
        ToggleWindow()
    end
end
