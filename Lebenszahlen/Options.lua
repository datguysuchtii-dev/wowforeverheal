-- Options window for Lebenszahlen, opened with /life.
-- Changes apply immediately and are stored in LebenszahlenDB.

local _, ns = ...

local WINDOW_NAME = "LebenszahlenOptionsFrame"
local MODE_ORDER = { "beides", "zahl", "prozent" }

local window
local controls = {}

---------------------------------------------------------------------------
-- Small widget helpers (built by hand so they do not depend on templates
-- that may differ between client versions)
---------------------------------------------------------------------------

local function CreateLabel(parent, text, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    label:SetText(text)
    label:SetJustifyH("LEFT")
    return label
end

local function CreateCheck(parent, text, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    local label = CreateLabel(parent, text)
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
    check:SetHitRectInsets(0, -(label:GetStringWidth() + 8), 0, 0)
    check:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return check
end

local function CreateSlider(parent, minValue, maxValue, onChange)
    local slider = CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(190, 17)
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

    local valueText = CreateLabel(parent, "", "GameFontNormal")
    valueText:SetWidth(24)
    valueText:SetJustifyH("CENTER")

    local minus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    minus:SetSize(22, 20)
    minus:SetText("-")
    minus:SetPoint("RIGHT", slider, "LEFT", -6, 0)

    local plus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    plus:SetSize(22, 20)
    plus:SetText("+")
    plus:SetPoint("LEFT", slider, "RIGHT", 6, 0)
    valueText:SetPoint("LEFT", plus, "RIGHT", 6, 0)

    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        valueText:SetText(value)
        if not self.silent then onChange(value) end
    end)
    minus:SetScript("OnClick", function()
        slider:SetValue(math.max(minValue, math.floor(slider:GetValue() + 0.5) - 1))
    end)
    plus:SetScript("OnClick", function()
        slider:SetValue(math.min(maxValue, math.floor(slider:GetValue() + 0.5) + 1))
    end)

    function slider:SetValueSilently(value)
        self.silent = true
        self:SetValue(value)
        valueText:SetText(value)
        self.silent = false
    end

    return slider
end

-- A fake health bar that shows how the text will look.
local function CreatePreview(parent, width, height)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(width, height)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.1, 0.8, 0.1)
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(68)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0, 0, 0, 0.6)
    local text = bar:CreateFontString(nil, "OVERLAY")
    text:SetPoint("CENTER")
    text:SetTextColor(1, 1, 1)
    bar.text = text
    return bar
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function RefreshPreviews()
    local db = ns.GetSettings()
    controls.framePreview.text:SetFont(STANDARD_TEXT_FONT, db.fontSize, "OUTLINE")
    controls.framePreview.text:SetText(ns.PreviewText(false))
    controls.platePreview.text:SetFont(STANDARD_TEXT_FONT, db.plateFontSize, "OUTLINE")
    controls.platePreview.text:SetText(ns.PreviewText(true))
    controls.platePreview:SetAlpha(db.nameplates and 1 or 0.35)
end

local function RefreshControls()
    local db = ns.GetSettings()
    for mode, radio in pairs(controls.modes) do
        radio:SetChecked(db.mode == mode)
    end
    controls.fontSize:SetValueSilently(db.fontSize)
    controls.plateFontSize:SetValueSilently(db.plateFontSize)
    controls.nameplates:SetChecked(db.nameplates)
    RefreshPreviews()
end

local function CreateWindow()
    local ok, frame = pcall(CreateFrame, "Frame", WINDOW_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        frame = CreateFrame("Frame", WINDOW_NAME .. "Plain", UIParent)
    end
    if not frame.CloseButton then
        -- Template missing on this client: draw a simple background ourselves.
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(frame)
        bg:SetColorTexture(0.05, 0.05, 0.08, 0.92)
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end

    frame:SetSize(380, 420)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetScript("OnShow", RefreshControls)
    frame:Hide()
    tinsert(UISpecialFrames, frame:GetName())   -- closes with Escape

    local title = CreateLabel(frame, "Lebenszahlen – Optionen", "GameFontNormal")
    title:SetPoint("TOP", frame, "TOP", 0, -6)

    local left = 24

    -- What to show
    local header = CreateLabel(frame, "Was soll angezeigt werden?", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", left, -40)

    controls.modes = {}
    local y = -66
    for _, mode in ipairs(MODE_ORDER) do
        local radio = CreateCheck(frame, ns.MODE_NAMES[mode], function()
            ns.SetMode(mode)
            RefreshControls()
        end)
        radio:SetPoint("TOPLEFT", left, y)
        controls.modes[mode] = radio
        y = y - 26
    end

    -- Frame font size
    local sizeHeader = CreateLabel(frame, "Schriftgröße an Ziel, Fokus und Bossen", "GameFontNormal")
    sizeHeader:SetPoint("TOPLEFT", left, -158)
    controls.fontSize = CreateSlider(frame, ns.FONT_SIZE_RANGE[1], ns.FONT_SIZE_RANGE[2], function(value)
        ns.SetFontSize(value)
        RefreshPreviews()
    end)
    controls.fontSize:SetPoint("TOPLEFT", left + 30, -182)

    controls.framePreview = CreatePreview(frame, 230, 22)
    controls.framePreview:SetPoint("TOPLEFT", left + 30, -212)

    -- Nameplates
    controls.nameplates = CreateCheck(frame, "Lebenszahlen an Namensplaketten von Gegnern", function(checked)
        ns.SetNameplates(checked)
        RefreshPreviews()
    end)
    controls.nameplates:SetPoint("TOPLEFT", left, -252)

    local plateHeader = CreateLabel(frame, "Schriftgröße an Namensplaketten", "GameFontNormal")
    plateHeader:SetPoint("TOPLEFT", left, -290)
    controls.plateFontSize = CreateSlider(frame, ns.PLATE_FONT_SIZE_RANGE[1], ns.PLATE_FONT_SIZE_RANGE[2], function(value)
        ns.SetPlateFontSize(value)
        RefreshPreviews()
    end)
    controls.plateFontSize:SetPoint("TOPLEFT", left + 30, -314)

    controls.platePreview = CreatePreview(frame, 140, 12)
    controls.platePreview:SetPoint("TOPLEFT", left + 30, -344)

    local closeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    closeButton:SetSize(110, 24)
    closeButton:SetText("Schließen")
    closeButton:SetPoint("BOTTOM", 0, 16)
    closeButton:SetScript("OnClick", function() frame:Hide() end)

    return frame
end

local function ToggleWindow()
    if not ns.GetSettings() then return end
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
end

ns.ToggleOptions = ToggleWindow

SLASH_LEBENSZAHLEN1 = "/life"
SLASH_LEBENSZAHLEN2 = "/lz"
SLASH_LEBENSZAHLEN3 = "/lebenszahlen"
SlashCmdList.LEBENSZAHLEN = ToggleWindow
