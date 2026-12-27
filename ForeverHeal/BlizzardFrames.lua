-- Optionally hides Blizzard's own party and raid frames, so they do not
-- show up next to ForeverHeal's frames. The frames are moved onto a hidden
-- parent (and moved back when the option is switched off). Changing the
-- parent of these frames is locked in combat, so it waits until combat ends.

local _, ns = ...

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

-- Frames that exist depend on the client; missing ones are skipped.
local FRAME_NAMES = {
    "PartyFrame",                -- party frames (Edit Mode)
    "CompactPartyFrame",         -- raid-style party frames
    "CompactRaidFrameContainer", -- raid frames
    "CompactRaidFrameManager",   -- the small raid manager on the left side
    "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3", "PartyMemberFrame4", -- older clients
}

local originalParents = {}

local function Apply()
    local hide = ns.db and ns.db.hideBlizzardFrames
    for _, name in ipairs(FRAME_NAMES) do
        local frame = _G[name]
        if frame and frame.SetParent then
            local parent = frame:GetParent()
            if hide then
                if parent ~= hiddenParent then
                    originalParents[name] = parent or UIParent
                    pcall(frame.SetParent, frame, hiddenParent)
                end
            elseif parent == hiddenParent then
                pcall(frame.SetParent, frame, originalParents[name] or UIParent)
            end
        end
    end
end

-- Returns false when it has to wait until combat ends.
function ns.ApplyBlizzardFrames()
    return ns.RunOutOfCombat("blizzardFrames", Apply)
end

local function Reapply()
    if ns.db and ns.db.hideBlizzardFrames then ns.ApplyBlizzardFrames() end
end

table.insert(ns.loginTasks, ns.ApplyBlizzardFrames)
-- Blizzard creates some of these frames later (e.g. on the first group).
ns.On("PLAYER_ENTERING_WORLD", Reapply)
ns.On("GROUP_ROSTER_UPDATE", Reapply)
