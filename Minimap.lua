local _, ns = ...

-- Toggleable minimap launcher via LibDataBroker + LibDBIcon (matching Marketplace).
local Minimap = {}
ns.Minimap = Minimap

local registered = false

function Minimap.Init()
    local LibStub = _G.LibStub
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    local icon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (ldb and icon) then
        return
    end
    local launcher = ldb:NewDataObject("Dancouncil", {
        type = "launcher",
        text = ns.TITLE,
        icon = ns.ICON,
        OnClick = function(_, button)
            if button == "RightButton" then
                ns.Settings.Open()
            elseif IsShiftKeyDown and IsShiftKeyDown() then
                ns.CouncilWindow.Toggle()
            else
                ns.HistoryWindow.Toggle()
            end
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine(ns.TITLE, 1, 1, 1)
            tooltip:AddLine("Left-click: Loot History", 0.75, 0.75, 0.75)
            tooltip:AddLine("Shift-click: Council Window", 0.75, 0.75, 0.75)
            tooltip:AddLine("Right-click: Settings", 0.75, 0.75, 0.75)
        end,
    })
    ns.db.settings.minimap = ns.db.settings.minimap or { hide = false }
    icon:Register("Dancouncil", launcher, ns.db.settings.minimap)
    ns.minimapIcon = icon
    registered = true
end

function Minimap.SetShown(show)
    if not (ns.db and ns.db.settings) then
        return false
    end
    ns.db.settings.minimap = ns.db.settings.minimap or {}
    ns.db.settings.minimap.hide = not show
    if registered and ns.minimapIcon then
        if ns.db.settings.minimap.hide then
            ns.minimapIcon:Hide("Dancouncil")
        else
            ns.minimapIcon:Show("Dancouncil")
        end
    end
    return registered
end
