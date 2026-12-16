--[[
    WaypointUI API Documentation

    `WaypointUIAPI.Navigation`
        `IsUserNavigationTracked()`                                                                 -- Returns true when the game's supertracked waypoint matches the user destination
        `IsUserNavigationFlagged(flag)`                                                             -- Returns true when the current destination's flags equal flag, even when untracked
        `IsPathStepWaypointTracked()`                                                               -- Returns true when the game's supertracked waypoint matches the current route step

        `ClearDestination()`                                                                        -- Clears any active navigation (user waypoint or supertracked content)
        `ClearUserNavigation(preserveWaypoint?, suppressAdvance?)`                                  -- Clears the destination. Set preserveWaypoint to keep the native pin and suppressAdvance to prevent automatic pin advancement
        `ClearPin(id)`                                                                              -- Removes the pin with the specified ID from storage
        `ClearAllPins()`                                                                            -- Removes all stored pins

        `GetUserNavigation()`                                                                       -- Returns the user destination with normalized x and y (0–1), or nil
        `GetPin(id)`                                                                                -- Returns a stored pin with normalized x and y (0–1), or nil if unavailable
        `GetAllPins()`                                                                              -- Returns stored pins keyed by ID, or nil if unavailable

        `NewUserNavigation(options)`                                                                -- Creates a destination and returns its info or nil. Requires mapID, x and y (0–100). Optional keys include name, flags, iconTexture, r, g, b, requestRecolor, iconType, stripCoordinates, fromWUI, sourcePinID, superTracked, syncNativeWaypoint, suppressAudio and suppressPathfinding
        `NewPin(options)`                                                                           -- Creates or replaces a stored pin when multiple pins are enabled. Returns the pin or nil. Requires id, mapID, x and y (0–100). Optional keys include name, flags, iconTexture, r, g, b, requestRecolor, iconType and stripCoordinates

    `WaypointUIAPI.OpenSettingsUI()`
]]

local env = select(2, ...)
WaypointUIAPI = WaypointUIAPI or {}

do -- @\\MapPin
    local MapPin = env.modules:Await("@\\MapPin")
    WaypointUIAPI.Navigation = {
        IsUserNavigationTracked   = MapPin.IsUserNavigationTracked,
        IsUserNavigationFlagged   = MapPin.IsUserNavigationFlagged,
        IsPathStepWaypointTracked = MapPin.IsPathStepWaypointTracked,

        ClearDestination          = MapPin.ClearDestination,
        ClearUserNavigation       = MapPin.ClearUserNavigation,
        ClearPin                  = MapPin.ClearPin,
        ClearAllPins              = MapPin.ClearAllPins,

        GetUserNavigation         = MapPin.GetUserNavigation,
        GetPin                    = MapPin.GetPin,
        GetAllPins                = MapPin.GetAllPins,

        NewUserNavigation         = MapPin.NewUserNavigation,
        NewPin                    = MapPin.NewPin
    }
end

do -- @\\Settings
    local Setting = env.modules:Await("@\\Settings")
    WaypointUIAPI_OpenSettingsUI = Setting.OpenSettingsUI
    WaypointUIAPI.OpenSettingsUI = Setting.OpenSettingsUI
end
