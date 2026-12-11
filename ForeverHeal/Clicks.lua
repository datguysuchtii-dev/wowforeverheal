-- ForeverHeal click-casting.
--
-- Mouse buttons are set as attributes on the secure unit buttons
-- ("shift-type1" = "spell", "shift-spell1" = "Blitzheilung", ...).
-- Keyboard keys work while the mouse is over a frame: a secure OnEnter
-- snippet binds the key to a virtual button of that frame, OnLeave removes
-- the binding again. Everything here may only change out of combat.

local _, ns = ...

ns.MOUSE_BUTTONS = {
    BUTTON1 = { index = 1, label = "Linksklick" },
    BUTTON2 = { index = 2, label = "Rechtsklick" },
    BUTTON3 = { index = 3, label = "Mittelklick" },
    BUTTON4 = { index = 4, label = "Maustaste 4" },
    BUTTON5 = { index = 5, label = "Maustaste 5" },
}

ns.MODIFIERS = { "", "SHIFT", "CTRL", "ALT" }
ns.MODIFIER_LABELS = { [""] = "", SHIFT = "Shift", CTRL = "Strg", ALT = "Alt" }

ns.ACTIONS = { "spell", "target", "menu" }
ns.ACTION_LABELS = { spell = "Zauber", target = "Ziel auswählen", menu = "Menü öffnen" }

local MOD_PREFIX = { [""] = "", SHIFT = "shift-", CTRL = "ctrl-", ALT = "alt-" }
local MAX_KEYS = 20

-- Human readable name of a binding, e.g. "Shift + Linksklick".
function ns.BindingLabel(binding)
    local mouse = ns.MOUSE_BUTTONS[binding.key]
    local keyText = mouse and mouse.label or (GetBindingText and GetBindingText(binding.key)) or binding.key
    local mod = ns.MODIFIER_LABELS[binding.mod or ""]
    if mod and mod ~= "" then
        return mod .. " + " .. keyText
    end
    return keyText
end

local secureHandler = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")

local ENTER_SNIPPET = [[
    local count = self:GetAttribute("hr-keycount") or 0
    for i = 1, count do
        local key = self:GetAttribute("hr-key" .. i)
        if key then
            self:SetBindingClick(true, key, self, "hrkey" .. i)
        end
    end
]]

local LEAVE_SNIPPET = [[
    self:ClearBindings()
]]

local function ActionType(action)
    if action == "target" then return "target" end
    if action == "menu" then return "togglemenu" end
    return "spell"
end

local function ApplyBindings(b)
    -- Remove everything we set last time.
    if b.hrAttributes then
        for _, name in ipairs(b.hrAttributes) do
            b:SetAttribute(name, nil)
        end
    end
    local set = {}
    local function Set(name, value)
        b:SetAttribute(name, value)
        set[#set + 1] = name
    end

    -- Defaults for plain left/right click, can be overridden below.
    Set("type1", "target")
    Set("type2", "togglemenu")

    local keyCount = 0
    for _, binding in ipairs(ns.db.bindings) do
        local valid = binding.action ~= "spell" or (binding.spell and binding.spell ~= "")
        if valid then
            local actionType = ActionType(binding.action)
            local mouse = ns.MOUSE_BUTTONS[binding.key]
            if mouse then
                local prefix = MOD_PREFIX[binding.mod or ""] or ""
                Set(prefix .. "type" .. mouse.index, actionType)
                if actionType == "spell" then
                    Set(prefix .. "spell" .. mouse.index, binding.spell)
                end
            elseif keyCount < MAX_KEYS then
                keyCount = keyCount + 1
                local suffix = "-hrkey" .. keyCount
                Set("*type" .. suffix, actionType)
                if actionType == "spell" then
                    Set("*spell" .. suffix, binding.spell)
                end
                local mod = binding.mod or ""
                Set("hr-key" .. keyCount, mod ~= "" and (mod .. "-" .. binding.key) or binding.key)
            end
        end
    end
    Set("hr-keycount", keyCount)
    b.hrAttributes = set
end

function ns.SetupButtonClicks(b)
    if not b.hrWrapped then
        SecureHandlerWrapScript(b, "OnEnter", secureHandler, ENTER_SNIPPET)
        SecureHandlerWrapScript(b, "OnLeave", secureHandler, LEAVE_SNIPPET)
        SecureHandlerWrapScript(b, "OnHide", secureHandler, LEAVE_SNIPPET)
        b.hrWrapped = true
    end
    ApplyBindings(b)
end

-- Applies the saved bindings to all frames. Returns false when it has to
-- wait for the end of combat.
function ns.ApplyAllBindings()
    return ns.RunOutOfCombat("bindings", function()
        for _, b in ipairs(ns.buttons) do
            ns.SetupButtonClicks(b)
        end
    end)
end
