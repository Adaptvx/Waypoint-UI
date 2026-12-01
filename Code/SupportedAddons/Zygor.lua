local env = select(2, ...)
local L = env.L
local Config = env.Config
local Path = env.modules:Import("packages\\path")
local CallbackRegistry = env.modules:Import("packages\\callback-registry")
local LazyTimer = env.modules:Import("packages\\lazy-timer")
local SavedVariables = env.modules:Import("packages\\saved-variables")
local MapPin = env.modules:Import("@\\MapPin")
local SupportedAddons = env.modules:Import("@\\SupportedAddons")
local SupportedAddons_Zygor = env.modules:New("@\\SupportedAddons\\Zygor")
local function IsModuleEnabled() return Config.DBGlobal:GetVariable("ZygorSupportEnabled") == true end

local Zygor = nil
local ZygorWaypointInfo = {}


local function HandleAccept()
    SupportedAddons_Zygor.PlaceWaypointAtSession()
end

local REPLACE_PROMPT_INFO = {
    text         = L["ZYGOR_REPLACEPROMPT"],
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
    wipe(ZygorWaypointInfo)

    if MapPin.IsUserNavigationFlagged("Zygor_Waypoint") then
        MapPin.ClearUserNavigation()
    end
end

local function GetActiveWaypoint()
    if not Zygor or not IsModuleEnabled() then return end

    local arrow = Zygor.Pointer.ArrowFrame
    local waypoint = arrow and arrow:IsShown() and arrow.waypoint
    if not waypoint then return end

    return waypoint, tonumber(waypoint.m), tonumber(waypoint.x), tonumber(waypoint.y)
end

local function GetWaypointName(waypoint)
    local name = waypoint:GetArrowTitle() or waypoint:GetTitle() or ""
    name = name:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")
    name = strtrim(name)
    return name ~= "" and name or L["CONFIG_EXTENSIONS_ZYGORSUPPORT"]
end

function SupportedAddons_Zygor.PlaceWaypointAtSession()
    local _, mapID, x, y = GetActiveWaypoint()
    if not mapID or mapID ~= ZygorWaypointInfo.mapID or x ~= ZygorWaypointInfo.x or y ~= ZygorWaypointInfo.y or Zygor.CurrentStep ~= ZygorWaypointInfo.step then return end

    local waypoint = MapPin.NewUserNavigation({
        name = ZygorWaypointInfo.name,
        mapID = mapID,
        x = x * 100,
        y = y * 100,
        flags = "Zygor_Waypoint",
        iconTexture = Path.Root .. "\\Art\\Icons\\TomTomArrow",
        requestRecolor = true
    })
    if not waypoint and MapPin.IsUserNavigationFlagged("Zygor_Waypoint") then
        MapPin.ClearUserNavigation()
    end
end

local function RefreshSessionWaypoint()
    local waypoint, mapID, x, y = GetActiveWaypoint()
    if not mapID or not x or not y then
        ResetWaypointInfo()
        return
    end

    local step = Zygor.CurrentStep
    local name = GetWaypointName(waypoint)
    local waypointChanged = ZygorWaypointInfo.step ~= step or ZygorWaypointInfo.mapID ~= mapID or ZygorWaypointInfo.x ~= x or ZygorWaypointInfo.y ~= y
    local nameChanged = ZygorWaypointInfo.name ~= name
    local isTrackingZygor = MapPin.IsUserNavigationFlagged("Zygor_Waypoint")

    ZygorWaypointInfo.step = step
    ZygorWaypointInfo.name = name
    ZygorWaypointInfo.mapID = mapID
    ZygorWaypointInfo.x = x
    ZygorWaypointInfo.y = y

    if not waypointChanged then
        if nameChanged and isTrackingZygor then
            local currentWaypoint = MapPin.GetUserNavigation()
            currentWaypoint.name = name
            MapPin.SetUserNavigation(currentWaypoint)
            CallbackRegistry.Trigger("MapPin.NewUserNavigation", currentWaypoint, { suppressPathfinding = true })
        end
        return
    end

    if Config.DBGlobal:GetVariable("ZygorAutoReplaceWaypoint") == true or not C_SuperTrack.IsSuperTrackingAnything() or isTrackingZygor then
        SupportedAddons_Zygor.PlaceWaypointAtSession()
    else
        WUISharedPrompt:Open(REPLACE_PROMPT_INFO, name)
    end
end

local RefreshTimer = LazyTimer.New()
RefreshTimer:SetAction(RefreshSessionWaypoint)

local function QueueRefresh()
    RefreshTimer:Start(0)
end

local hookedArrowFrames = {}
local function OnArrowSetup(pointer)
    local arrow = pointer.ArrowFrame
    if arrow and not hookedArrowFrames[arrow] then
        hookedArrowFrames[arrow] = true
        arrow:HookScript("OnShow", QueueRefresh)
        arrow:HookScript("OnHide", QueueRefresh)
    end
    QueueRefresh()
end

local function OnAddonLoad()
    if Zygor then return end
    local viewer = ZygorGuidesViewer
    local pointer = viewer and viewer.Pointer
    if not pointer or type(pointer.ShowArrow) ~= "function" or type(pointer.HideArrow) ~= "function" or type(pointer.SetupArrow) ~= "function" then return end
    Zygor = viewer

    hooksecurefunc(pointer, "ShowArrow", QueueRefresh)
    hooksecurefunc(pointer, "HideArrow", QueueRefresh)
    hooksecurefunc(pointer, "SetupArrow", OnArrowSetup)

    SavedVariables.OnChange("WaypointDB_Global", "ZygorSupportEnabled", RefreshSessionWaypoint)

    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDONS_UNLOADING")
    f:SetScript("OnEvent", function()
        RefreshTimer:Stop()
        ResetWaypointInfo()
    end)

    OnArrowSetup(pointer)
end

SupportedAddons.Add("ZygorGuidesViewer", OnAddonLoad)
SupportedAddons.Add("ZygorGuidesViewerForever", OnAddonLoad)
