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

-- A small colored square that opens Blizzard's color picker.
local function ColorSwatch(panel, text, x, y, color, onChange)
    local swatch = CreateFrame("Button", nil, panel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    swatch:SetSize(20, 20)
    swatch:SetPoint("TOPLEFT", x, y)
    local border = swatch:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.8, 0.8, 0.8)
    local fill = swatch:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    local label = Label(swatch, text, "GameFontHighlight")
    label:SetPoint("LEFT", swatch, "RIGHT", 6, 0)

    function swatch:Update()
        local c = color()
        fill:SetColorTexture(c[1], c[2], c[3])
    end

    swatch:SetScript("OnClick", function()
        local c = color()
        local previous = { c[1], c[2], c[3] }
        local function apply(r, g, b)
            c[1], c[2], c[3] = r, g, b
            swatch:Update()
            onChange()
        end
        local function picked() apply(ColorPickerFrame:GetColorRGB()) end
        local function cancelled() apply(previous[1], previous[2], previous[3]) end
        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow({
                r = c[1], g = c[2], b = c[3], hasOpacity = false,
                swatchFunc = picked, cancelFunc = cancelled,
            })
        else
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.previousValues = previous
            ColorPickerFrame.func = picked
            ColorPickerFrame.cancelFunc = cancelled
            ColorPickerFrame:SetColorRGB(c[1], c[2], c[3])
            ColorPickerFrame:Hide()
            ShowUIPanel(ColorPickerFrame)
        end
    end)
    swatch:Update()
    return swatch
end

-- A button that cycles through choices: left click forward, right click back.
local function Selector(panel, text, x, y, width, choices, get, set)
    local label = Label(panel, text, "GameFontHighlight", x, y - 4)
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetPoint("TOPLEFT", x + 100, y)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local function index()
        local current = get()
        for i, choice in ipairs(choices) do
            if choice[1] == current then return i end
        end
        return 1
    end
    button:SetScript("OnClick", function(_, mouse)
        local i = index() + (mouse == "RightButton" and -1 or 1)
        if i < 1 then i = #choices elseif i > #choices then i = 1 end
        set(choices[i][1])
        panel:Refresh()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(text)
        GameTooltip:AddLine("Linksklick: weiter, Rechtsklick: zurück", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button.Refresh = function(self) self:SetText(choices[index()][2]) end
    button.label = label
    table.insert(panel.controls, button)
    return button
end

-- A one-line text field; saves on Enter or when it loses focus.
local function TextField(panel, text, x, y, width, get, set)
    local label = Label(panel, text, "GameFontHighlight", x, y - 4)
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetPoint("TOPLEFT", x + 106, y)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    local function save(self) set(self:GetText()) end
    box:SetScript("OnEnterPressed", function(self) save(self); self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:SetText(get() or ""); self:ClearFocus() end)
    box:SetScript("OnEditFocusLost", save)
    box.Refresh = function(self) if not self:HasFocus() then self:SetText(get() or "") end end
    box.label = label
    table.insert(panel.controls, box)
    return box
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
    { "lebendefizit", "Leben + Fehlendes Leben" },
    { "alles", "Fehlend + Leben + Prozent" },
}
local TANK_TEXT_MODES = { { "gruppe", "Wie Gruppe" } }
for _, mode in ipairs(TEXT_MODES) do TANK_TEXT_MODES[#TANK_TEXT_MODES + 1] = mode end

local function BuildDisplayPanel(panel)
    local db = ns.db
    local L = db.layout
    local function Layout() CombatNote(ns.ApplyLayout()) end
    local function Visuals() ns.RefreshVisuals() end

    Label(panel, "Text im Rahmen", "GameFontNormalLarge", 8, -4)
    Selector(panel, "Gruppe", 8, -28, 190, TEXT_MODES,
        function() return db.textMode end, function(v) db.textMode = v; Visuals() end)
    Selector(panel, "Main Tank", 8, -56, 190, TANK_TEXT_MODES,
        function() return db.textModeMain end, function(v) db.textModeMain = v; Visuals() end)
    Selector(panel, "Second Tank", 8, -84, 190, TANK_TEXT_MODES,
        function() return db.textModeSecond end, function(v) db.textModeSecond = v; Visuals() end)
    local modeHint = Label(panel,
        "Klick wechselt die Anzeige (Rechtsklick zurück). Main/Second Tank gelten für deren Rahmen überall.",
        "GameFontDisableSmall", 8, -112)
    modeHint:SetWidth(290)

    Label(panel, "Größe", "GameFontNormalLarge", 8, -182)
    Slider(panel, "Breite", 8, -204, 50, 200, function() return L.width end, function(v) L.width = v; Layout() end)
    Slider(panel, "Höhe", 8, -250, 20, 80, function() return L.height end, function(v) L.height = v; Layout() end)
    Slider(panel, "Abstand", 8, -296, 0, 10, function() return L.spacing end, function(v) L.spacing = v; Layout() end)
    Slider(panel, "Gesamtgröße", 8, -342, 50, 200, function() return L.scale end, function(v) L.scale = v; Layout() end, " %")
    Check(panel, "Rahmen sperren (nicht mehr verschiebbar)", 8, -392,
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
    Check(panel, "Debuffs anzeigen (Details: Reiter Auren)", right, -120,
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

    Label(panel, "Blizzard-Fenster", "GameFontNormalLarge", right, -376)
    Check(panel, "Blizzards Gruppen-/Raidfenster ausblenden", right, -396,
        function() return db.hideBlizzardFrames end,
        function(v) db.hideBlizzardFrames = v; CombatNote(ns.ApplyBlizzardFrames()) end)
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

local MAX_TANK_ROWS = 6
local MAX_BUFF_ROWS = 5

local function TanksChanged()
    ns.UpdateTankList()
    ns.UpdateAllButtons()
    if ns.RefreshBuffs then ns.RefreshBuffs() end
end

local tankPanel

local function RefreshTankPanel()
    if tankPanel and tankPanel:IsVisible() then tankPanel:Refresh() end
end

-- A name typed after /tank or /rtank, matched against the group (any
-- capitalisation); without a name the current target is used.
local function ResolveTankName(input)
    input = strtrim(input or "")
    if input ~= "" then
        for _, unit in ipairs(ns.GroupUnits()) do
            local name = UnitName(unit)
            if name and not ns.IsSecret(name) and name:lower() == input:lower() then return name, unit end
        end
        return input, nil
    end
    if UnitExists("target") and UnitIsPlayer("target") then
        return UnitName("target"), "target"
    end
end

local function IsInMyGroup(unit)
    return unit and (UnitIsUnit(unit, "player") or UnitInParty(unit) or UnitInRaid(unit)) and true or false
end

local ROLE_WORDS = { mt = "main", main = "main", st = "second", second = "second" }
local ROLE_LABELS = { main = "Main Tank", second = "Second Tank" }

function ns.AddTank(input)
    -- Optional first word: /tank mt [Name] or /tank st [Name]
    local role
    local first, rest = strtrim(input or ""):match("^(%S+)%s*(.*)$")
    if first and ROLE_WORDS[first:lower()] then
        role = ROLE_WORDS[first:lower()]
        input = rest
    end
    local name, unit = ResolveTankName(input)
    if not name then
        ns.Print("Bitte einen Spieler ins Ziel nehmen oder den Namen angeben, z. B. /tank Name")
        return
    end
    for stored in pairs(ns.db.manualTanks) do
        if stored ~= name and stored:lower() == name:lower() then
            ns.db.manualTanks[stored] = nil
        end
    end
    if not role and (ns.db.manualTanks[name] == "main" or ns.db.manualTanks[name] == "second") then
        role = ns.db.manualTanks[name]
    end
    ns.SetTankRole(name, role or ns.NextFreeTankRole())
    role = ns.db.manualTanks[name]
    TanksChanged()
    RefreshTankPanel()
    local roleText = ROLE_LABELS[role] and (" als " .. ROLE_LABELS[role]) or ""
    if IsInMyGroup(unit) then
        ns.Print(name .. " wird jetzt" .. roleText .. " im Tank-Bereich angezeigt.")
    else
        ns.Print(name .. " ist" .. roleText .. " gemerkt, ist aber nicht in deiner Gruppe. "
            .. "Der Tank-Bereich zeigt nur Gruppenmitglieder – sobald ihr zusammen in einer Gruppe seid, erscheint der Rahmen.")
    end
end

function ns.RemoveTank(input)
    local name, unit = ResolveTankName(input)
    if not name then
        ns.Print("Bitte einen Spieler ins Ziel nehmen oder den Namen angeben, z. B. /rtank Name")
        return
    end
    local stored
    for tankName in pairs(ns.db.manualTanks) do
        if tankName:lower() == name:lower() then stored = tankName end
    end
    if not stored then
        ns.Print(name .. " ist nicht von Hand als Tank markiert.")
        return
    end
    ns.db.manualTanks[stored] = nil
    TanksChanged()
    RefreshTankPanel()
    if unit and ns.IsTank(unit) then
        ns.Print(stored .. " ist nicht mehr von Hand markiert, bleibt aber wegen Tank-Rolle oder Haupttank-Markierung im Tank-Bereich.")
    else
        ns.Print(stored .. " wurde aus dem Tank-Bereich entfernt.")
    end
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
        .. "Weitere Tanks: /tank (Ziel) oder /tank Name, entfernen mit /rtank. "
        .. "Der erste wird Main Tank, der zweite Second Tank; /tank mt bzw. /tank st legt es fest. "
        .. "Der Knopf in der Liste wechselt die Rolle.",
        "GameFontHighlightSmall", 8, -100)
    info:SetWidth(280)

    tankPanel = panel
    local markButton = Button(panel, "Aktuelles Ziel als Tank", 200, function() ns.AddTank() end)
    markButton:SetPoint("TOPLEFT", 8, -172)

    local tankRows = {}
    for i = 1, MAX_TANK_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(280, 22)
        row:SetPoint("TOPLEFT", 8, -202 - (i - 1) * 24)
        row.name = Label(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", 4, 0)
        row.name:SetWidth(92)
        row.name:SetWordWrap(false)
        row.role = Button(row, "", 92, function()
            local current = db.manualTanks[row.tankName]
            local nextRole = current == "main" and "second" or current == "second" and nil or "main"
            ns.SetTankRole(row.tankName, nextRole)
            TanksChanged()
            panel:Refresh()
        end)
        row.role:SetPoint("LEFT", 98, 0)
        row.remove = Button(row, "Entfernen", 80, function()
            ns.RemoveTank(row.tankName)
        end)
        row.remove:SetPoint("LEFT", 194, 0)
        tankRows[i] = row
    end

    local colorY = -202 - MAX_TANK_ROWS * 24 - 8
    Label(panel, "Farben Main / Second Tank", "GameFontNormal", 8, colorY)
    local function ColorsChanged() ns.UpdateAllButtons() end
    ColorSwatch(panel, "Main Tank", 8, colorY - 20,
        function() return db.tankColors.main end, ColorsChanged)
    ColorSwatch(panel, "Second Tank", 140, colorY - 20,
        function() return db.tankColors.second end, ColorsChanged)
    Check(panel, "Ganzen Balken in der Tank-Farbe", 8, colorY - 46,
        function() return db.tankColorBars end, function(v) db.tankColorBars = v; ColorsChanged() end)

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
        local order = { main = 1, second = 2 }
        for name in pairs(db.manualTanks) do names[#names + 1] = name end
        table.sort(names, function(a, b)
            local oa, ob = order[db.manualTanks[a]] or 3, order[db.manualTanks[b]] or 3
            if oa ~= ob then return oa < ob end
            return a < b
        end)
        for i, row in ipairs(tankRows) do
            local name = names[i]
            row.tankName = name
            row.name:SetText(name or "")
            local role = name and db.manualTanks[name]
            row.role:SetText(ROLE_LABELS[role] or "Tank")
            local c = ROLE_LABELS[role] and db.tankColors[role]
            if c then row.name:SetTextColor(c[1], c[2], c[3]) else row.name:SetTextColor(1, 1, 1) end
            row:SetShown(name ~= nil)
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
-- Tab: Kampf (finisher damage and Blizzard combat text switches)
---------------------------------------------------------------------------

local function UpdateFinishers()
    if ns.UpdateFinisherDamage then ns.UpdateFinisherDamage() end
end

-- Blizzard's own floating combat text settings (stored by the game itself).
-- Newer clients renamed most of them with a "_v2" suffix; the first name
-- that exists on this client is used.
local BLIZZARD_NUMBER_CVARS = {
    { cvar = "floatingCombatTextCombatDamage", label = "Eigener Schaden über den Gegnern" },
    { cvar = "floatingCombatTextCombatLogPeriodicSpells", label = "Ticks von Blutungen, DoTs und HoTs" },
    { cvar = "floatingCombatTextCombatHealing", label = "Eigene Heilung" },
    { cvar = "floatingCombatTextPetMeleeDamage", label = "Nahkampfschaden deines Begleiters" },
    { cvar = "floatingCombatTextPetSpellDamage", label = "Zauberschaden deines Begleiters" },
    { cvar = "enableFloatingCombatText", label = "Zahlen an deinem eigenen Charakter (eingehend)", plain = true },
}

local function ReadCVar(name)
    if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
    return GetCVar(name)
end

local function CVarExists(name)
    local ok, value = pcall(ReadCVar, name)
    return ok and value ~= nil
end

-- The name this client knows for a setting, or nil.
local function ResolveCVar(def)
    local names = def.plain and { def.cvar } or { def.cvar .. "_v2", def.cvar, def.cvar .. "_V2" }
    for _, name in ipairs(names) do
        if CVarExists(name) then return name end
    end
end

local function GetCVarFlag(name)
    local ok, value = pcall(ReadCVar, name)
    return ok and value == "1"
end

local function SetCVarFlag(name, enabled)
    local value = enabled and "1" or "0"
    local applied = ns.RunOutOfCombat("cvar-" .. name, function()
        if C_CVar and C_CVar.SetCVar then
            pcall(C_CVar.SetCVar, name, value)
        else
            pcall(SetCVar, name, value)
        end
    end)
    CombatNote(applied)
end

local function BuildFinisherPanel(panel)
    Label(panel, "Schurke & Druide (Katze)", "GameFontNormalLarge", 8, -4)
    Check(panel, "Finisher-Schaden auf den Aktionstasten anzeigen", 8, -24,
        function() return ns.db.rogue.finisherDamage end,
        function(v) ns.db.rogue.finisherDamage = v; UpdateFinishers() end)
    Slider(panel, "Schriftgröße auf den Tasten", 8, -52, 8, 20,
        function() return ns.db.rogue.fontSize end,
        function(v) ns.db.rogue.fontSize = v; UpdateFinishers() end)
    local hint = Label(panel,
        "Ausweiden, Blutung, Wilder Biss und Zerfetzen zeigen oben auf der Taste den Schaden für deine "
        .. "aktuellen Combo-Punkte laut Zauberbeschreibung (ohne Angriffskraft und Talente).",
        "GameFontHighlightSmall", 8, -100)
    hint:SetWidth(280)

    -- Own tick numbers for bleeds and DoTs
    local t = ns.db.ticks
    local function Ticks() if ns.RefreshTicks then ns.RefreshTicks() end end
    Label(panel, "Eigene Tick-Zahlen", "GameFontNormalLarge", 8, -160)
    Check(panel, "Ticks deiner Blutungen und DoTs am Ziel anzeigen", 8, -180,
        function() return t.enabled end, function(v) t.enabled = v; Ticks() end)
    Check(panel, "Symbol der Fähigkeit hinter der Zahl", 8, -204,
        function() return t.showIcon end, function(v) t.showIcon = v end)
    ColorSwatch(panel, "Blutung", 12, -234, function() return t.colors.bleed end, function() end)
    ColorSwatch(panel, "DoT (magisch)", 100, -234, function() return t.colors.dot end, function() end)
    ColorSwatch(panel, "Gift", 220, -234, function() return t.colors.poison end, function() end)
    Slider(panel, "Schriftgröße", 8, -264, 10, 36,
        function() return t.fontSize end, function(v) t.fontSize = v end)
    local preview = Button(panel, "Vorschau", 90, function() if ns.PreviewTicks then ns.PreviewTicks() end end)
    preview:SetPoint("TOPLEFT", 8, -312)
    local place = Button(panel, "Position", 90, function() if ns.ToggleTickMover then ns.ToggleTickMover() end end)
    place:SetPoint("LEFT", preview, "RIGHT", 6, 0)
    local where = Button(panel, "", 90, function()
        t.anchor = t.anchor == "gegner" and "fest" or "gegner"
        panel:Refresh()
    end)
    where:SetPoint("LEFT", place, "RIGHT", 6, 0)
    where.Refresh = function(self) self:SetText(t.anchor == "gegner" and "Am Gegner" or "Feste Stelle") end
    table.insert(panel.controls, where)
    local tickHint = Label(panel,
        "Berechnet aus deinem Debuff am Ziel und dem Wert im Tooltip – keine echten Treffer "
        .. "(Widerstehen, Absorbieren oder Talente sieht das Addon nicht). Tipp: rechts Blizzards Ticks "
        .. "ausschalten, sonst siehst du sie doppelt.",
        "GameFontDisableSmall", 8, -342)
    tickHint:SetWidth(280)

    local right = 310
    Label(panel, "Blizzards Kampfzahlen", "GameFontNormalLarge", right, -4)
    local note = Label(panel,
        "Blizzards eigene Zahlen kann kein Addon einfärben (das Kampflog ist gesperrt). "
        .. "Du kannst aber festlegen, welche davon erscheinen.",
        "GameFontDisableSmall", right, -26)
    note:SetWidth(280)

    local y = -70
    for _, def in ipairs(BLIZZARD_NUMBER_CVARS) do
        local check = Check(panel, def.label, right, y,
            function() local name = ResolveCVar(def); return name and GetCVarFlag(name) end,
            function(v) local name = ResolveCVar(def); if name then SetCVarFlag(name, v) end end)
        check.cvarDef = def
        y = y - 26
    end
    local missing = Label(panel, "", "GameFontDisableSmall", right, y - 6)
    missing:SetWidth(280)

    local combo = ns.db.combo
    local function Combo() if ns.UpdateComboPoints then ns.UpdateComboPoints() end end
    Label(panel, "Combo-Punkte (Schurke, Katze)", "GameFontNormalLarge", right, -282)
    Check(panel, "An der Namensplakette des Ziels", right, -302,
        function() return combo.nameplate end, function(v) combo.nameplate = v; Combo() end)
    Check(panel, "Am Zielfenster (über dem Namen)", right, -326,
        function() return combo.targetFrame end, function(v) combo.targetFrame = v; Combo() end)
    Slider(panel, "Punktgröße", right, -352, 6, 20,
        function() return combo.size end, function(v) combo.size = v; Combo() end)

    local dots = Button(panel, "DoT-Anzeige (DoesItDie) einstellen …", 280, function()
        if window then window:Hide() end
        if ns.OpenDotOptions then ns.OpenDotOptions() end
    end)
    dots:SetPoint("TOPLEFT", right, -408)

    function panel:OnRefresh()
        local unavailable = {}
        for _, control in ipairs(self.controls) do
            if control.cvarDef then
                local exists = ResolveCVar(control.cvarDef) ~= nil
                control:SetEnabled(exists)
                control.label:SetFontObject(exists and "GameFontHighlight" or "GameFontDisable")
                if not exists then unavailable[#unavailable + 1] = control.label:GetText() end
            end
        end
        missing:SetText(#unavailable > 0
            and ("Gibt es in diesem Client nicht: " .. table.concat(unavailable, ", ")) or "")
    end
end

---------------------------------------------------------------------------
-- Window and tabs
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Tab: Design
---------------------------------------------------------------------------

local function BuildDesignPanel(panel)
    Label(panel, "Design der Rahmen", "GameFontNormalLarge", 8, -4)
    local intro = Label(panel,
        "Wirkt sofort, auch im Kampf. Dringend-Effekt, Aggro-, Debuff- und Tank-Ränder bleiben in jedem Design gleich.",
        "GameFontHighlightSmall", 8, -26)
    intro:SetWidth(580)

    local y = -56
    for _, skin in ipairs(ns.SKINS) do
        Radio(panel, skin.label, 8, y,
            function() return ns.db.skin == skin.key end,
            function()
                ns.db.skin = skin.key
                ns.RefreshVisuals()
                panel:Refresh()
            end)
        local info = Label(panel, skin.info, "GameFontDisableSmall", 36, y - 22)
        info:SetWidth(550)
        y = y - 44
    end

    local t = ns.db.titles
    local function Titles() ns.ApplyLock() end
    y = y - 8
    Label(panel, "Überschriften der Bereiche", "GameFontNormalLarge", 8, y)
    Check(panel, "Überschriften anzeigen (aus = nur die Mitglieder)", 8, y - 20,
        function() return t.show end, function(v) t.show = v; Titles() end)
    TextField(panel, "Gruppe:", 8, y - 50, 170,
        function() return t.group end, function(v) t.group = v; Titles() end)
    TextField(panel, "Tanks:", 310, y - 50, 170,
        function() return t.tank end, function(v) t.tank = v; Titles() end)
    Selector(panel, "Stil", 8, y - 78, 120, { { "balken", "Balken" }, { "text", "Nur Text" } },
        function() return t.style end, function(v) t.style = v; Titles() end)
    Selector(panel, "Ausrichtung", 310, y - 78, 120, { { "mitte", "Mitte" }, { "links", "Links" } },
        function() return t.align end, function(v) t.align = v; Titles() end)
    ColorSwatch(panel, "Balkenfarbe", 8, y - 108, function() return t.color end, Titles)
    ColorSwatch(panel, "Schriftfarbe", 160, y - 108, function() return t.textColor end, Titles)
    local titleHint = Label(panel,
        "Leeres Textfeld = keine Überschrift. Solange die Rahmen nicht gesperrt sind, bleibt die Leiste zum Verschieben sichtbar.",
        "GameFontDisableSmall", 8, y - 134)
    titleHint:SetWidth(580)
end

---------------------------------------------------------------------------
-- Tab: Auren (buffs and debuffs on the frames)
---------------------------------------------------------------------------

local function BuildAuraPanel(panel)
    local db = ns.db
    local a = db.auras
    local function Visuals() ns.RefreshVisuals() end

    Label(panel, "Debuffs", "GameFontNormalLarge", 8, -4)
    Check(panel, "Debuffs anzeigen (unten rechts)", 8, -24,
        function() return db.showDebuffs end, function(v) db.showDebuffs = v; Visuals() end)
    Selector(panel, "Welche", 8, -56, 190,
        { { "entfernbar", "Nur entfernbare" }, { "alle", "Alle Debuffs" } },
        function() return a.debuffFilter end, function(v) a.debuffFilter = v; Visuals() end)
    Slider(panel, "Höchstens so viele Symbole", 8, -88, 1, 6,
        function() return a.debuffCount end, function(v) a.debuffCount = v; Visuals() end)
    local debuffHint = Label(panel,
        "Der farbige Rand erscheint nur bei Debuffs, die du entfernen kannst – auch wenn alle angezeigt werden.",
        "GameFontDisableSmall", 8, -136)
    debuffHint:SetWidth(280)

    local right = 310
    Label(panel, "Buffs", "GameFontNormalLarge", right, -4)
    Check(panel, "Buffs anzeigen (unten links)", right, -24,
        function() return a.showBuffs end, function(v) a.showBuffs = v; Visuals() end)
    Selector(panel, "Welche", right, -56, 190,
        { { "eigene", "Nur eigene (z. B. HoTs)" }, { "alle", "Alle Buffs" } },
        function() return a.buffFilter end, function(v) a.buffFilter = v; Visuals() end)
    Slider(panel, "Höchstens so viele Symbole", right, -88, 1, 6,
        function() return a.buffCount end, function(v) a.buffCount = v; Visuals() end)
    local buffHint = Label(panel,
        "„Nur eigene“ zeigt, wo deine HoTs (Verjüngung, Nachwachsen …) noch laufen.",
        "GameFontDisableSmall", right, -136)
    buffHint:SetWidth(280)

    Label(panel, "Symbole", "GameFontNormalLarge", 8, -170)
    Slider(panel, "Größe der Buff-/Debuff-Symbole", 8, -192, 50, 200,
        function() return a.iconScale end, function(v) a.iconScale = v; Visuals() end, " %")

    local c = db.cooldowns
    local function Cooldowns() if ns.RefreshCooldowns then ns.RefreshCooldowns() end end
    Label(panel, "Wichtige Cooldowns", "GameFontNormalLarge", 8, -244)
    Check(panel, "Großes Symbol oben im Rahmen, wenn jemand einen wichtigen Cooldown nutzt", 8, -264,
        function() return c.enabled end, function(v) c.enabled = v; Cooldowns() end)
    for i, kind in ipairs(ns.COOLDOWN_KINDS or {}) do
        Check(panel, kind.label, 28, -264 - i * 24,
            function() return c.kinds[kind.key] end, function(v) c.kinds[kind.key] = v; Cooldowns() end)
    end
    Check(panel, "Zusätzlich kurzer Hinweis in deinem Chat (nur für dich sichtbar)", 8, -364,
        function() return c.chat end, function(v) c.chat = v end)
    Slider(panel, "Größe des Cooldown-Symbols", 8, -392, 30, 90,
        function() return c.size end, function(v) c.size = v; Cooldowns() end, " %")
    local cdHint = Label(panel,
        "Rand blau = Verteidigung, grün = Heilung/Mana, orange = Schaden. Die Spirale zeigt die Restdauer.",
        "GameFontDisableSmall", 310, -400)
    cdHint:SetWidth(280)
end

local TAB_NAMES = { "Anzeige", "Design", "Auren", "Klicks", "Tanks & Buffs", "Kampf" }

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
        local tab = Button(frame, name, 96, function() SelectTab(i) end)
        tab:SetPoint("TOPLEFT", 16 + (i - 1) * 100, -30)
        tabs[i] = tab
        panels[i] = NewPanel(frame)
    end

    BuildDisplayPanel(panels[1])
    BuildDesignPanel(panels[2])
    BuildAuraPanel(panels[3])
    BuildClickPanel(panels[4])
    BuildTankBuffPanel(panels[5])
    BuildFinisherPanel(panels[6])

    local close = Button(frame, "Schließen", 110, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -16, 14)
    local version = Label(frame, "Tipp: Blizzards Gruppen-/Raidfenster kannst du unter Anzeige ausblenden.",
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

    local header = ns.tankHeader
    if header then
        local shownFrames = 0
        for _, b in ipairs(ns.buttons) do
            if b.header == header and b:IsVisible() then shownFrames = shownFrames + 1 end
        end
        local manual = {}
        for name in pairs(ns.db.manualTanks) do manual[#manual + 1] = name end
        ns.Print(string.format("Tank-Bereich: %s, sichtbar: %s, angezeigte Rahmen: %d",
            ns.db.showTanks and "an" or "aus", header:IsVisible() and "ja" or "nein", shownFrames))
        ns.Print("  Von Hand markiert: " .. (#manual > 0 and table.concat(manual, ", ") or "–"))
        ns.Print("  Namensliste für den Bereich: " .. ((ns.tankNameList or "") ~= "" and ns.tankNameList or "(leer)"))
        ns.Print("  In Gruppe: " .. (IsInRaid() and "Schlachtzug" or IsInGroup() and "Gruppe" or "alleine")
            .. ", Alleine anzeigen: " .. (ns.db.showSolo and "an" or "aus"))
    end

    for _, line in ipairs(ns.TickDiagnostics and ns.TickDiagnostics() or {}) do
        ns.Print(line)
    end

    for _, line in ipairs(ns.CooldownDiagnostics and ns.CooldownDiagnostics() or {}) do
        ns.Print(line)
    end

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
SLASH_FOREVERHEALTANK1 = "/tank"
SlashCmdList.FOREVERHEALTANK = function(input) ns.Safe(ns.AddTank, input) end

SLASH_FOREVERHEALRTANK1 = "/rtank"
SlashCmdList.FOREVERHEALRTANK = function(input) ns.Safe(ns.RemoveTank, input) end

SlashCmdList.FOREVERHEAL = function(input)
    local command = strtrim(input or ""):lower()
    if command == "test" then
        ns.Safe(RunDiagnostics)
    elseif command == "tick" then
        if ns.TickDebug then ns.Safe(ns.TickDebug) end
    else
        ToggleWindow()
    end
end
