local env = select(2, ...)
local L = env.L
local Config = env.Config
local CallbackRegistry = env.modules:Import("packages\\callback-registry")
local SavedVariables = env.modules:Import("packages\\saved-variables")
local MapPin = env.modules:Import("@\\MapPin")
local Waypoint_DataProvider = env.modules:Import("@\\Waypoint\\DataProvider")
local Waypoint_Director = env.modules:Await("@\\Waypoint\\Director")
local Navigation_Preload = env.modules:Import("@\\Navigation\\Preload")
local Navigation_Shared = env.modules:Import("@\\Navigation\\Shared")
local Navigation_WorldMap = env.modules:Await("@\\Navigation\\WorldMap")
local Navigation_Pathlab = env.modules:New("@\\Navigation\\Pathlab")

local IsAddOnLoaded = C_AddOns.IsAddOnLoaded
local IsSuperTrackingAnything = C_SuperTrack.IsSuperTrackingAnything
local IsSuperTrackingUserWaypoint = C_SuperTrack.IsSuperTrackingUserWaypoint
local GetBestMapForUnit = C_Map.GetBestMapForUnit
local GetMapInfoAtPosition = C_Map.GetMapInfoAtPosition
local GetMapPosFromWorldPos = C_Map.GetMapPosFromWorldPos
local GetPlayerMapPosition = C_Map.GetPlayerMapPosition
local GetUserWaypoint = C_Map.GetUserWaypoint
local GetUserWaypointHyperlink = C_Map.GetUserWaypointHyperlink
local GetWorldPosFromMapPos = C_Map.GetWorldPosFromMapPos
local CanSetUserWaypointOnMap = C_Map.CanSetUserWaypointOnMap
local CreateVector2D = CreateVector2D
local GetTime = GetTime
local UnitPosition = UnitPosition
local UnitOnTaxi = UnitOnTaxi
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local issecretvalue = issecretvalue
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local floor = math.floor
local sqrt = math.sqrt
local format = string.format


local ROUTE_UPDATE_INTERVAL = 1
local ROUTE_TIMEOUT = 20
local MIN_POINT_AHEAD = 5
local DESTINATION_FLAG = "Pathlab_Destination"
local RIDE_ARRIVAL_DISTANCE = 35
local PATHLAB_GOAL_DISTANCE = 3
local PATHLAB_UNITS_PER_YARD = 60
local TRANSPORT_STOP_DISTANCE = 20
local Navigation_DataProvider = nil
local Session = nil

Navigation_Pathlab.managesRoute = true


local function IsNear(x, y, targetX, targetY, radius)
    local dx, dy = x - targetX, y - targetY
    return dx * dx + dy * dy <= radius * radius
end

local function IsReadablePosition(mapID, x, y)
    if issecretvalue and (issecretvalue(mapID) or issecretvalue(x) or issecretvalue(y)) then return false end
    return mapID ~= nil and x ~= nil and y ~= nil
end

local function GetPlayerWorldPosition()
    local x, y, _, worldMapID = UnitPosition("player")
    if IsReadablePosition(worldMapID, x, y) then return worldMapID, x, y end

    local playerMapID = GetBestMapForUnit("player")
    local playerPosition = playerMapID and GetPlayerMapPosition(playerMapID, "player")
    if (issecretvalue and issecretvalue(playerPosition)) or not playerPosition then return end

    local mapID, worldPosition = GetWorldPosFromMapPos(playerMapID, playerPosition)
    if (issecretvalue and issecretvalue(worldPosition)) or not worldPosition then return end

    x, y = worldPosition:GetXY()
    if IsReadablePosition(mapID, x, y) then return mapID, x, y end
end

local function GetGoal()
    local saved = _G.PathlabSaved
    local goal = type(saved) == "table" and saved.goal or nil
    if type(goal) == "table" and type(goal[1]) == "number" and type(goal[2]) == "number" and type(goal[3]) == "number" then
        return goal
    end
end

local function IsRouteAvailable()
    local api = _G.PathlabAPI
    return api ~= nil and type(api.HasRoute) == "function" and type(api.GetRoute) == "function"
end

local function GetActiveRoute()
    local api = _G.PathlabAPI
    local mapID, x, y = GetPlayerWorldPosition()
    if not mapID then return end

    local legs = not UnitOnTaxi("player") and api.HasRoute() and api.GetRoute()
    if not legs or not legs[1] or legs[1].map ~= mapID then legs = nil end

    return legs, mapID, x, y
end

local function GetNextPoint(leg)
    if not leg or leg.kind ~= "walk" or leg.later then return end

    local points = leg.points
    if not points then return end
    local distance = 0
    for index = 2, #points do
        local previous, point = points[index - 1], points[index]
        local dx, dy = point.x - previous.x, point.y - previous.y
        distance = distance + sqrt(dx * dx + dy * dy)
        if distance >= MIN_POINT_AHEAD or index == #points then
            return point
        end
    end
end

local function GetRouteDirection()
    local legs, mapID, x, y = GetActiveRoute()
    local point = GetNextPoint(legs and legs[1])
    local north, west
    if point then north, west = point.x - x, point.y - y end

    local goal = GetGoal()
    if goal and goal[1] == mapID then return north, west, goal[2] - x, goal[3] - y end
    return north, west
end

Waypoint_DataProvider.RouteProviders[env.Enum.RouteProvider.Pathlab] = {
    name         = L["PATHLAB"],
    addonName    = "Pathlab",
    IsAvailable  = IsRouteAvailable,
    GetDirection = GetRouteDirection
}

local function GetWaypointPosition(worldMapID, point, mapHint)
    local mapID, position = GetMapPosFromWorldPos(worldMapID, point, mapHint)
    if not mapID or not position then return end

    local x, y = position:GetXY()
    if x < 0 or x > 1 or y < 0 or y > 1 then return end
    if CanSetUserWaypointOnMap(mapID) then return mapID, x, y end
    if mapHint then return end

    local child = GetMapInfoAtPosition(mapID, x, y)
    if child and child.mapID ~= mapID then return GetWaypointPosition(worldMapID, point, child.mapID) end
end

local function GetPathPoint(worldMapID, x, y, destinationMapID)
    local playerMapID = GetBestMapForUnit("player")
    local point = CreateVector2D(x, y)
    local mapID, mapX, mapY
    if playerMapID then mapID, mapX, mapY = GetWaypointPosition(worldMapID, point, playerMapID) end
    if not mapID and destinationMapID and destinationMapID ~= playerMapID then
        mapID, mapX, mapY = GetWaypointPosition(worldMapID, point, destinationMapID)
    end

    if mapID then return mapID, mapX, mapY end
    return GetWaypointPosition(worldMapID, point)
end

local function IsAtGoal(worldMapID, point, goal)
    return point and worldMapID == goal[1] and IsNear(point.x, point.y, goal[2], goal[3], PATHLAB_GOAL_DISTANCE)
end

local function DoesWaypointMatchGoal(goal)
    local waypoint = GetUserWaypoint()
    if not waypoint or not waypoint.position then return false end

    local worldMapID, position = GetWorldPosFromMapPos(waypoint.uiMapID, waypoint.position)
    return IsAtGoal(worldMapID, position, goal)
end

local function IsGoalNativeWaypoint(goal)
    local success, matches = pcall(DoesWaypointMatchGoal, goal)
    return not success or matches == true
end

local function SetOptionDisabled(key, disabled)
    local options = _G.PathlabOptions
    local previous = Session.options[key]
    if previous and (not disabled or previous.options ~= options) then
        if previous.options[key] == false then previous.options[key] = previous.value end
        Session.options[key] = nil
    end
    if disabled and (not Session.options[key] or options[key] ~= false) then
        Session.options[key] = { options = options, value = options[key] }
        options[key] = false
    end
end

local function UpdateOptions()
    if not Session or type(_G.PathlabOptions) ~= "table" then return false end

    local hideStatus = Config.DBGlobal:GetVariable("PathlabHideStatus")
    SetOptionDisabled("guides", true)
    SetOptionDisabled("text", hideStatus)
    SetOptionDisabled("eta", hideStatus)
    return true
end

local function ClearGoal(goal)
    if not goal or goal ~= GetGoal() then return false end

    local success, cleared = pcall(_G.PathlabAPI.ClearGoal)
    return success and cleared == true
end

local function SetGoal(mapID, x, y, name, resetPinnedGoal)
    if not UpdateOptions() then return nil end

    local previous = GetGoal()
    if resetPinnedGoal and previous then
        local success, worldMapID, position = pcall(GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
        if success and IsAtGoal(worldMapID, position, previous) then
            ClearGoal(previous)
        end
    end

    local success, accepted = pcall(_G.PathlabAPI.SetGoal, mapID, x, y, name)
    if not success or accepted ~= true then return nil end

    local goal = GetGoal()
    return goal, goal ~= previous
end

local function GetGoalPosition(goal)
    local success, mapID, x, y = pcall(GetPathPoint, goal[1], goal[2], goal[3])
    if success then return mapID, x, y end
end

local function GetTransportStopDistance(stop, point)
    if type(stop) ~= "table" or type(stop[1]) ~= "string" or type(stop[2]) ~= "number" or type(stop[3]) ~= "number" then return nil end

    local dx = stop[2] / PATHLAB_UNITS_PER_YARD - point.x
    local dy = stop[3] / PATHLAB_UNITS_PER_YARD - point.y
    local distance = dx * dx + dy * dy
    if distance <= TRANSPORT_STOP_DISTANCE * TRANSPORT_STOP_DISTANCE then return distance end
end

local function GetNearestFlightNode(nodes, point)
    local nearestNode, nearestDistance
    for _, node in pairs(nodes or {}) do
        local distance = GetTransportStopDistance(node, point)
        if distance and (not nearestDistance or distance < nearestDistance) then
            nearestNode, nearestDistance = node, distance
        end
    end
    return nearestNode
end

local function GetTransportStepName(ride)
    local boardingMapID, landingMapID = ride.boardingMapID, ride.landingMapID
    local boarding, landing = ride.boarding, ride.landing
    local rides = _G.PathlabRides
    local source = rides and rides[boardingMapID]
    local destination = rides and rides[landingMapID]
    if not source or not destination then return L["PATHLAB_BOARD_TRANSPORT"] end

    local boats = source.boats or {}
    local nearestSource, nearestDestination, nearestDistance
    for index = 1, #boats, 5 do
        if boats[index + 2] == landingMapID then
            local from = source.stops and source.stops[boats[index]]
            local to = destination.stops and destination.stops[boats[index + 1]]
            local boardingDistance = GetTransportStopDistance(from, boarding)
            local landingDistance = GetTransportStopDistance(to, landing)
            local distance = boardingDistance and landingDistance and (boardingDistance + landingDistance)
            if distance and (not nearestDistance or distance < nearestDistance) then
                nearestSource, nearestDestination, nearestDistance = from, to, distance
            end
        end
    end
    if nearestDestination then
        if boardingMapID == landingMapID and nearestSource[7] == 1 then return L["PATHLAB_TAKE_THE_PORTAL"] end
        if boardingMapID == landingMapID and nearestSource[7] == 2 then
            return format(L["PATHLAB_TAKE_THE_TRAM_TO"], nearestDestination[1])
        end
        return format(L["PATHLAB_RIDE_TO"], nearestDestination[1])
    end

    if boardingMapID == landingMapID then
        local from = GetNearestFlightNode(source.nodes, boarding)
        local to = GetNearestFlightNode(destination.nodes, landing)
        if from and to and from ~= to then return format(L["PATHLAB_FLY_TO"], to[1]) end
    end
    return L["PATHLAB_BOARD_TRANSPORT"]
end

local function GetRide(legs, index)
    local firstLeg = legs[index]
    local lastLeg = firstLeg
    for nextIndex = index + 1, #legs do
        local leg = legs[nextIndex]
        if leg.kind ~= "ride" or leg.map ~= (lastLeg.endMap or lastLeg.map) then break end

        local previous, nextPoint = lastLeg.points[#lastLeg.points], leg.points[1]
        if previous.x ~= nextPoint.x or previous.y ~= nextPoint.y then break end
        lastLeg = leg
    end

    return {
        boardingMapID = firstLeg.map,
        boarding      = firstLeg.points[1],
        landingMapID  = lastLeg.endMap or lastLeg.map,
        landing       = lastLeg.points[#lastLeg.points]
    }
end

local function IsSameRide(a, b)
    return a and a.boardingMapID == b.boardingMapID and a.landingMapID == b.landingMapID
        and IsNear(a.boarding.x, a.boarding.y, b.boarding.x, b.boarding.y, PATHLAB_GOAL_DISTANCE)
        and IsNear(a.landing.x, a.landing.y, b.landing.x, b.landing.y, PATHLAB_GOAL_DISTANCE)
end

local function CreatePathStep(mapID, x, y, ride)
    return {
        name        = ride and GetTransportStepName(ride) or nil,
        mapID       = mapID,
        normalizedX = x,
        normalizedY = y,
        method      = Navigation_Preload.Enum.NavigationMethod.Direct,
        showOverlay = ride ~= nil,
        ride        = ride
    }
end

local function HasArrived(ride)
    if UnitOnTaxi("player") then
        ride.tookTaxi = true
        return false
    end
    if ride.tookTaxi then return true end

    local worldMapID, x, y = GetPlayerWorldPosition()
    return worldMapID == ride.landingMapID and IsNear(x, y, ride.landing.x, ride.landing.y, RIDE_ARRIVAL_DISTANCE)
end

local function BuildPath(mapID, x, y, currentStep)
    local goal = GetGoal()
    if not goal or UnitIsDeadOrGhost("player") then return nil end

    local legs, playerWorldMapID = GetActiveRoute()
    if not legs then return nil end

    local steps = {}
    for index, leg in ipairs(legs) do
        if leg.map ~= playerWorldMapID or leg.later then break end
        if leg.kind == "ride" then
            local ride = GetRide(legs, index)
            if currentStep and IsSameRide(currentStep.ride, ride) then return nil end

            if IsAtGoal(ride.boardingMapID, ride.boarding, goal) or HasArrived(ride) then return nil end

            local stepMapID, stepX, stepY = GetPathPoint(ride.boardingMapID, ride.boarding.x, ride.boarding.y, mapID)
            if not stepMapID then return nil end
            steps[1] = CreatePathStep(stepMapID, stepX, stepY, ride)
            break
        end
    end

    steps[#steps + 1] = CreatePathStep(mapID, x, y)
    return {
        metadata = {
            providerName = L["PATHLAB"]
        },
        steps    = steps
    }
end

local function IsDestinationPin()
    return Session.destination ~= nil and Session.destination == MapPin.GetUserNavigation()
end

local function ReleaseGoal()
    if Session.ownsGoal and ClearGoal(Session.goal) then Session.goal = nil end
    Session.ownsGoal = false
    Session.routeDeadline = nil
    Session.tracked = nil
end

local function RestoreTrackedDestination()
    if not Session.tracked or not Navigation_DataProvider:HasPath() then return end

    Navigation_DataProvider:StopPathfinding({ preserveNativeDestination = true })
    Navigation_WorldMap:SuperTrackDestination(Navigation_DataProvider)
end

local function SetDestinationGoal(snapshot)
    local pin = snapshot.userNavigation
    local resetPinnedGoal = pin and MapPin.ClearNativeUserNavigation()
    MapPin.SetUserNavigationSuperTracked(pin ~= nil, false)

    local goal, ownsGoal = SetGoal(snapshot.mapID, snapshot.normalizedX, snapshot.normalizedY, snapshot.name, resetPinnedGoal)
    if not goal then
        ReleaseGoal()
        if pin then MapPin.SyncUserNavigationToNativeWaypoint() end
    elseif goal ~= Session.goal then
        Session.ownsGoal = ownsGoal and (not pin or pin.flags ~= DESTINATION_FLAG)
    end
    Session.goal = goal or GetGoal()
    return goal
end

local function ClearDestination(clearPin)
    Navigation_DataProvider:ClearSessionData({ preserveNativeDestination = true })
    if clearPin or MapPin.IsUserNavigationFlagged(DESTINATION_FLAG) then MapPin.ClearUserNavigation(true, true) end
end

local function ApplyRoute(path, pin, mapID, x, y)
    if not pin and not Session.tracked then
        local goal = Session.goal
        pin = MapPin.SetUserNavigation({
            name         = type(goal[4]) == "string" and goal[4] or MapPin.GeneratePinName(mapID),
            mapID        = mapID,
            x            = x,
            y            = y,
            flags        = DESTINATION_FLAG,
            superTracked = true
        })
    end

    local hasNewDestination = pin and Navigation_DataProvider:GetDestinationPinSnapshot().userNavigation ~= pin
    if hasNewDestination then
        Navigation_DataProvider:CaptureDestinationPinSnapshot(Navigation_WorldMap:GetUserWaypointDestinationState())
    end

    Session.routeDeadline = nil
    if Navigation_DataProvider:HasPath() then
        local playerX, playerY, playerMapID = Navigation_Shared.GetPlayerPathPosition()
        Navigation_DataProvider:SetPath(path, playerMapID, playerX, playerY)
    else
        Navigation_DataProvider:StartPathfinding(path)
    end
    Session.destination = pin
    if hasNewDestination then CallbackRegistry.Trigger("Navigation_DataProvider.OnDestinationSet") end
end

local function UpdateRoute()
    if not UpdateOptions() then return end

    local goal = GetGoal()
    if goal ~= Session.goal then
        Session.updating = true
        RestoreTrackedDestination()
        local clearPin = IsDestinationPin()
        Session.destination = nil
        if Session.goal or clearPin then ClearDestination(clearPin) end

        ReleaseGoal()
        Session.goal = goal
        Session.routeDeadline = goal and (GetTime() + ROUTE_TIMEOUT) or nil
        Session.updating = false
    end
    if not goal then return end

    if Navigation_DataProvider:HasPath() then Navigation_DataProvider:ValidatePathStepArrival() end
    local currentStep = Navigation_DataProvider:GetCurrentPathStep()
    local tracked = Session.tracked
    local pin = Session.destination
    local trackingDestination = not tracked and not currentStep and not Session.routeDeadline
    if pin and pin ~= MapPin.GetUserNavigation() then return end
    if trackingDestination then
        if not pin or not pin.superTracked or not MapPin.IsUserNavigationTracked() then return end
    elseif not tracked and not currentStep and IsGoalNativeWaypoint(goal) then
        return
    end

    local mapID, x, y
    if tracked then
        mapID, x, y = tracked.mapID, tracked.normalizedX, tracked.normalizedY
    elseif pin then
        mapID, x, y = pin.mapID, pin.x, pin.y
    else
        mapID, x, y = GetGoalPosition(goal)
    end
    if not mapID then return end

    local path = Navigation_Pathlab.PathBuilder(mapID, x, y, currentStep)
    if not path then
        if pin and Session.routeDeadline and GetTime() >= Session.routeDeadline then
            Session.routeDeadline = nil
            Session.updating = true
            MapPin.SyncUserNavigationToNativeWaypoint()
            Session.updating = false
        end
        return
    end
    if trackingDestination and (not path.steps[1].ride or not IsGoalNativeWaypoint(goal)) then return end

    Session.updating = true
    if tracked and not path.steps[1].ride then
        RestoreTrackedDestination()
    elseif not trackingDestination or SetDestinationGoal(Navigation_DataProvider:GetDestinationPinSnapshot()) then
        ApplyRoute(path, pin, mapID, x, y)
    end
    Session.updating = false
end


function Navigation_Pathlab.IsAvailable()
    local api = _G.PathlabAPI
    return IsAddOnLoaded("Pathlab") and IsRouteAvailable()
        and type(api.SetGoal) == "function" and type(api.ClearGoal) == "function"
end

function Navigation_Pathlab.PathBuilder(mapID, x, y, currentStep)
    local success, path = pcall(BuildPath, mapID, x, y, currentStep)
    return success and path or nil
end

function Navigation_Pathlab.OnEnable(dataProvider, destination)
    Navigation_DataProvider = dataProvider
    Session = { updating = true, options = {} }
    if dataProvider:HasPath() and not Navigation_WorldMap:IsUserWaypointSnapshot(dataProvider:GetDestinationPinSnapshot()) then
        Navigation_WorldMap:SuperTrackDestination(dataProvider)
    end
    ClearDestination()
    UpdateOptions()
    Session.ticker = C_Timer.NewTicker(ROUTE_UPDATE_INTERVAL, UpdateRoute)
    Session.updating = false

    if destination then
        Navigation_Pathlab.OnDestinationSet(destination)
    elseif MapPin.IsUserNavigationTracked() then
        Navigation_DataProvider:SetUserWaypointDestination()
    elseif IsSuperTrackingAnything() then
        Navigation_Pathlab.OnTrackingChanged()
    end
end

function Navigation_Pathlab.OnDisable(restoreNativeWaypoint)
    local pin = Session.destination
    local shouldRestoreNative = restoreNativeWaypoint ~= false and IsDestinationPin() and pin.superTracked and pin.flags ~= DESTINATION_FLAG

    Session.updating = true
    Session.destination = nil
    Session.ticker:Cancel()
    if restoreNativeWaypoint ~= false then RestoreTrackedDestination() end
    ReleaseGoal()
    for key in pairs(Session.options) do
        SetOptionDisabled(key, false)
    end
    ClearDestination()
    if shouldRestoreNative and not MapPin.IsUserNavigationTracked() then MapPin.SyncUserNavigationToNativeWaypoint() end
    Session = nil
    Navigation_DataProvider = nil
end

function Navigation_Pathlab.ShouldDeferNativeWaypoint(userNavigation)
    return userNavigation ~= nil and userNavigation.superTracked == true and userNavigation.flags ~= "Mapzeroth_Waypoint"
end

function Navigation_Pathlab.OnDestinationSet(destination)
    if Session.updating or Navigation_DataProvider.blockPathfinding or not destination then return false end
    if destination.userNavigation and not Navigation_Pathlab.ShouldDeferNativeWaypoint(destination.userNavigation) then return false end

    Session.updating = true
    Navigation_DataProvider:ClearSessionData({ preserveNativeDestination = true })
    Navigation_DataProvider:CaptureDestinationPinSnapshot(destination)

    local snapshot = Navigation_DataProvider:GetDestinationPinSnapshot()
    local goal = SetDestinationGoal(snapshot)
    Session.destination = snapshot.userNavigation
    Session.tracked = goal and not Session.destination and snapshot or nil
    Session.routeDeadline = goal and Session.destination and (GetTime() + ROUTE_TIMEOUT) or nil
    Session.updating = false

    CallbackRegistry.Trigger("Navigation_DataProvider.OnDestinationSet")
    return Session.destination ~= nil or Session.tracked ~= nil
end

function Navigation_Pathlab.GetWaypointHyperlink(pin, pinID)
    if not pinID and MapPin.IsUserNavigationTracked() then return GetUserWaypointHyperlink() end
    if not pin then return end

    local x, y = floor(pin.x * 10000 + 0.5), floor(pin.y * 10000 + 0.5)
    return format("|cffffff00|Hworldmap:%d:%d:%d|h[%s]|h|r", pin.mapID, x, y, MAP_PIN)
end

function Navigation_Pathlab.OnUserWaypointUntracked()
    if not IsDestinationPin() then return false end

    ReleaseGoal()
    Navigation_DataProvider:ClearSessionData({ preserveNativeDestination = true })
    MapPin.SetUserNavigationSuperTracked(false, true)
    return true
end

function Navigation_Pathlab.OnUserWaypointRemoved(userNavigation)
    if not Session.destination or userNavigation ~= Session.destination then return end

    ReleaseGoal()
    Session.destination = nil
    return { preserveNativeDestination = true }
end

local function UpdateTrackedDestination()
    if not Waypoint_Director.IsTrackingEnabled() then return false end

    local metadata = Navigation_WorldMap:GetSuperTrackedMetadata()
    if not metadata.pinType then return false end

    local pin = Navigation_WorldMap:FindSuperTrackedPin(metadata)
    local destination = Navigation_WorldMap:GetTrackedDestinationState(pin, metadata)
    local tracked = Session.tracked
    if tracked and Navigation_WorldMap:DoesDestinationMetadataMatch(tracked.metadata, metadata) then
        if not destination then return true end
        if tracked.mapID == destination.mapID
            and Navigation_Shared.AreNumbersEquivalent(tracked.normalizedX, destination.normalizedX)
            and Navigation_Shared.AreNumbersEquivalent(tracked.normalizedY, destination.normalizedY) then return true end
    end

    if not destination then return false end
    Navigation_Pathlab.OnDestinationSet(destination)
    return true
end

function Navigation_Pathlab.OnTrackingChanged(event)
    if Session.updating or Navigation_DataProvider.blockPathfinding then return end
    if Navigation_DataProvider:IsSuperTrackingPathStepWaypoint() then return end
    if IsSuperTrackingAnything() and not IsSuperTrackingUserWaypoint() then
        if UpdateTrackedDestination() then return end
    elseif event == "USER_WAYPOINT_UPDATED" or IsSuperTrackingUserWaypoint() then
        if MapPin.IsCurrentPathStepWaypoint() then return end

        local destination = Navigation_WorldMap:GetLiveUserWaypointDestinationState()
        if destination then
            if not destination.userNavigation then
                Navigation_Pathlab.OnDestinationSet(destination)
            elseif Session.tracked and IsSuperTrackingUserWaypoint() then
                MapPin.SetUserNavigationSuperTracked(true, false)
                Navigation_Pathlab.OnDestinationSet(destination)
            end
            return
        end
    end

    if not Session.tracked then
        if not IsSuperTrackingAnything() then return end
        if not Navigation_DataProvider:HasPath() and not Session.routeDeadline then return end
    end

    Session.updating = true
    ReleaseGoal()
    Navigation_DataProvider:ClearSessionData({ preserveNativeDestination = true })
    if IsDestinationPin() then MapPin.SetUserNavigationSuperTracked(false, false) end
    Session.updating = false
end

function Navigation_Pathlab.ValidatePathStepArrival(step)
    if not step.ride or Session.goal ~= GetGoal() or not HasArrived(step.ride) then return end

    if Session.tracked then
        Session.updating = true
        RestoreTrackedDestination()
        Session.updating = false
        return
    end

    Session.routeDeadline = GetTime() + ROUTE_TIMEOUT
    Navigation_DataProvider:StopPathfinding({ preserveNativeDestination = true })
end

Navigation_Pathlab.OnPathAborted = ReleaseGoal

CallbackRegistry.Add("Waypoint.ContextUpdate", function()
    if not Session or (Session.goal and not Session.tracked) then return end
    if IsSuperTrackingAnything() and not IsSuperTrackingUserWaypoint() then
        Navigation_Pathlab.OnTrackingChanged()
    end
end)

SavedVariables.OnChange("WaypointDB_Global", "PathlabHideStatus", UpdateOptions)
