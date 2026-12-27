-- DoesItDie inside ForeverHeal.
--
-- DoesItDie (MIT license, Copyright (c) 2026 Joe Greive, see LICENSE in this
-- folder) marks the damage your DoTs still have left on the target's health
-- bar and shows a kill icon when they will finish it. Its files in this
-- folder run unchanged apart from their first line, which gives them their
-- own table (ns.did) instead of ForeverHeal's, plus the texture path and the
-- saved settings name (ForeverHealDotsDB).
--
-- If the separate DoesItDie addon is still switched on, this copy stays off
-- (otherwise everything would show twice).

local _, ns = ...

local standalone = DoesItDie ~= nil
if not standalone and C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "DoesItDie")
    standalone = ok and loaded == true
end

if standalone then
    ns.didStandalone = true
    table.insert(ns.loginTasks, function()
        ns.Print("Das separate Addon DoesItDie ist noch aktiv – die DoT-Anzeige in ForeverHeal bleibt deshalb aus. "
            .. "Schalte DoesItDie in der Addon-Liste ab, dann übernimmt ForeverHeal.")
        -- Offer to switch over. The old addon's settings and learned tick
        -- sizes are in memory right now, so they can be taken along.
        StaticPopupDialogs["FOREVERHEAL_DOESITDIE"] = {
            text = "ForeverHeal enthält DoesItDie bereits.\n\nDas separate Addon DoesItDie jetzt abschalten, "
                .. "seine Einstellungen übernehmen und die Oberfläche neu laden?",
            button1 = "Ja, umstellen",
            button2 = "Später",
            OnAccept = function()
                if ForeverHealDotsDB == nil and type(DoesItDieDB) == "table" then
                    ForeverHealDotsDB = CopyTable(DoesItDieDB)
                end
                C_AddOns.DisableAddOn("DoesItDie")
                ReloadUI()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        C_Timer.After(3, function() StaticPopup_Show("FOREVERHEAL_DOESITDIE") end)
    end)
else
    ns.did = {}
end

-- Opens the DoT options (also /did).
function ns.OpenDotOptions()
    if ns.did and ns.did.openOptions then
        ns.did.openOptions()
    elseif ns.didStandalone and SlashCmdList and SlashCmdList.DOESITDIE then
        SlashCmdList.DOESITDIE("")
    end
end
