local env = select(2, ...)
local L = env.L
local Config = env.Config
local Path = env.modules:Import("packages\\path")
local CallbackRegistry = env.modules:Import("packages\\callback-registry")
local LazyTimer = env.modules:Import("packages\\lazy-timer")
local SavedVariables = env.modules:Import("packages\\saved-variables")
local MapPin = env.modules:Import("@\\MapPin")
local Waypoint_DataProvider = env.modules:Import("@\\Waypoint\\DataProvider")
local SupportedAddons = env.modules:Import("@\\SupportedAddons")
local SupportedAddons_Polestar = env.modules:New("@\\SupportedAddons\\Polestar")
local function IsModuleEnabled() return Config.DBGlobal:GetVariable("PolestarSupportEnabled") == true end

local PolestarNav = nil
local PolestarArrow = nil
local PolestarWaypointInfo = {}


local function IsRouteAvailable()
    local nav = Polestar and Polestar.Nav
    return nav ~= nil and type(nav.Sample) == "function" and type(nav.TargetOffset) == "function"
end

local function GetRouteDirection()
    local nav = Polestar.Nav
    if not (nav.HandedOff and nav.HandedOff()) then
        local state, _, _, north, west = nav.Sample()
        if state == "travel" then return north, west, nav.TargetOffset() end
    end
    return nil, nil, nav.TargetOffset()
end

Waypoint_DataProvider.RouteProviders[env.Enum.RouteProvider.Polestar] = {
    name         = L["CONFIG_EXTENSIONS_POLESTARSUPPORT"],
    addonName    = "Polestar",
    IsAvailable  = IsRouteAvailable,
    GetDirection = GetRouteDirection
}


local function HandleAccept()
    SupportedAddons_Polestar.PlaceWaypointAtSession()
end

local REPLACE_PROMPT_INFO = {
    text         = L["POLESTAR_REPLACEPROMPT"],
    options      = {
        {
            text     = L["REPLACE"],
            callback = HandleAccept
        },
        {
            text     = L["CANCEL"],
            callback = nil
        }
    },
    hideOnEscape = true,
    timeout      = 10
}


local function ResetWaypointInfo()
    wipe(PolestarWaypointInfo)

    if MapPin.IsUserNavigationFlagged("Polestar_Waypoint") then
        MapPin.ClearUserNavigation()
    end
end

local function GetActiveTarget()
    if not PolestarNav or not IsModuleEnabled() or not PolestarArrow:IsShown() then return end
    return PolestarNav.GetTarget()
end

function SupportedAddons_Polestar.PlaceWaypointAtSession()
    local target = GetActiveTarget()
    if not target or target ~= PolestarWaypointInfo.target then return end

    local waypoint = MapPin.NewUserNavigation({
        name = PolestarWaypointInfo.name,
        mapID = PolestarWaypointInfo.mapID,
        x = PolestarWaypointInfo.x,
        y = PolestarWaypointInfo.y,
        flags = "Polestar_Waypoint",
        iconTexture = Path.Root .. "\\Art\\Icons\\TomTomArrow",
        requestRecolor = true
    })
    if not waypoint and MapPin.IsUserNavigationFlagged("Polestar_Waypoint") then
        MapPin.ClearUserNavigation()
    end
end

local function RefreshSessionWaypoint()
    local target = GetActiveTarget()
    local mapID, x, y = nil, nil, nil
    if target then
        mapID, x, y = PolestarNav.LiveCoords(target)
    end
    if not mapID or not x or not y then
        ResetWaypointInfo()
        return
    end

    local previousTarget = PolestarWaypointInfo.target
    local name = target.label and target.label ~= "" and target.label or L["CONFIG_EXTENSIONS_POLESTARSUPPORT"]
    local waypointChanged = not previousTarget or previousTarget.stepIndex ~= target.stepIndex or previousTarget.goalIndex ~= target.goalIndex or PolestarWaypointInfo.mapID ~= mapID or PolestarWaypointInfo.x ~= x or PolestarWaypointInfo.y ~= y
    local nameChanged = PolestarWaypointInfo.name ~= name
    local isTrackingPolestar = MapPin.IsUserNavigationFlagged("Polestar_Waypoint")

    PolestarWaypointInfo.target = target
    PolestarWaypointInfo.name = name
    PolestarWaypointInfo.mapID = mapID
    PolestarWaypointInfo.x = x
    PolestarWaypointInfo.y = y

    if not waypointChanged then
        if nameChanged and isTrackingPolestar then
            local currentWaypoint = MapPin.GetUserNavigation()
            currentWaypoint.name = name
            MapPin.SetUserNavigation(currentWaypoint)
            CallbackRegistry.Trigger("MapPin.NewUserNavigation", currentWaypoint, { suppressPathfinding = true })
        end
        return
    end

    if Config.DBGlobal:GetVariable("PolestarAutoReplaceWaypoint") == true or not C_SuperTrack.IsSuperTrackingAnything() or isTrackingPolestar then
        SupportedAddons_Polestar.PlaceWaypointAtSession()
    else
        WUISharedPrompt:Open(REPLACE_PROMPT_INFO, name)
    end
end

local RefreshTimer = LazyTimer.New()
RefreshTimer:SetAction(RefreshSessionWaypoint)

local function QueueRefresh()
    RefreshTimer:Start(0)
end

local function OnAddonLoad()
    local nav = Polestar and Polestar.Nav
    local arrow = PolestarNavArrow
    if not nav or not arrow or type(Polestar.On) ~= "function" or type(nav.GetTarget) ~= "function" or type(nav.LiveCoords) ~= "function" then return end

    PolestarNav = nav
    PolestarArrow = arrow
    Polestar.On("WAYPOINT_CHANGED", QueueRefresh)
    arrow:HookScript("OnShow", QueueRefresh)
    arrow:HookScript("OnHide", QueueRefresh)

    SavedVariables.OnChange("WaypointDB_Global", "PolestarSupportEnabled", RefreshSessionWaypoint)

    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDONS_UNLOADING")
    f:SetScript("OnEvent", function()
        RefreshTimer:Stop()
        ResetWaypointInfo()
    end)

    QueueRefresh()
end

SupportedAddons.Add("Polestar", OnAddonLoad)
