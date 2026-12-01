local env = select(2, ...)
local Utils_LazyTable = env.modules:Import("packages\\utils\\lazy-table")
local UIKit_Define = env.modules:Import("packages\\ui-kit\\define")
local UIKit_FrameCache = env.modules:Import("packages\\ui-kit\\frame-cache")
local UIKit_Utils = env.modules:Import("packages\\ui-kit\\utils")
local UIKit_Primitives_Frame = env.modules:New("packages\\ui-kit\\primitives\\frame")

local Mixin = Mixin
local CreateFrame = CreateFrame
local pairs = pairs
local rawget = rawget
local type = type
local tinsert = table.insert
local tremove = table.remove
local huge = math.huge


local FrameProps = {}
UIKit_Primitives_Frame.FrameProps = FrameProps
local FrameMixin = {}

local function GetParentSize(frame, axis)
    local parent = UIKit_Utils:GetLayoutParent(frame)
    if not parent or not parent.GetWidth then
        parent = UIParent
    end
    return (axis == "width" and parent:GetWidth() or parent:GetHeight()) or 0
end

local function ResolveBoundValue(frame, boundConfig, axis)
    if not boundConfig then return nil end

    if type(boundConfig) == "number" then
        return boundConfig
    end

    if boundConfig == UIKit_Define.Percentage then
        local parentSize = GetParentSize(frame, axis)
        if parentSize == 0 then return 0 end
        return UIKit_Utils:CalculateRelativePercentage(parentSize, boundConfig.value or 0, boundConfig.operator, boundConfig.delta)
    end

    return boundConfig
end

local function ClampWithBoundsAndDelta(size, minBound, maxBound, delta)
    if minBound and size < minBound then size = minBound end
    if maxBound and size > maxBound then size = maxBound end

    size = size + delta

    if minBound and size < minBound then size = minBound end
    if maxBound and size > maxBound + delta then size = maxBound + delta end

    return size > 0 and size or 0
end

local function GetChildBoundsRelativeToParent(parentLeft, parentTop, child)
    local childLeft, childBottom, childWidth, childHeight = child:GetRect()

    if childLeft then
        local relativeLeft = childLeft - parentLeft
        local relativeRight = relativeLeft + childWidth
        local relativeTop = parentTop - (childBottom + childHeight)
        local relativeBottom = relativeTop + childHeight

        if relativeLeft > relativeRight then relativeLeft, relativeRight = relativeRight, relativeLeft end
        if relativeTop > relativeBottom then relativeTop, relativeBottom = relativeBottom, relativeTop end

        return relativeLeft, relativeTop, relativeRight, relativeBottom
    end

    local width = child:GetWidth() or 0
    local height = child:GetHeight() or 0
    local rawLeft = child:GetLeft()
    local rawRight = child:GetRight()
    local rawTop = child:GetTop()
    local rawBottom = child:GetBottom()

    local relativeLeft, relativeRight
    if rawLeft and rawRight then
        relativeLeft = rawLeft - parentLeft
        relativeRight = rawRight - parentLeft
        if relativeLeft > relativeRight then relativeLeft, relativeRight = relativeRight, relativeLeft end
    elseif rawLeft then
        relativeLeft = rawLeft - parentLeft
        relativeRight = relativeLeft + width
    elseif rawRight then
        relativeRight = rawRight - parentLeft
        relativeLeft = relativeRight - width
    else
        relativeLeft, relativeRight = 0, width
    end

    local relativeTop, relativeBottom
    if rawTop and rawBottom then
        relativeTop = parentTop - rawTop
        relativeBottom = parentTop - rawBottom
        if relativeTop > relativeBottom then relativeTop, relativeBottom = relativeBottom, relativeTop end
    elseif rawTop then
        relativeTop = parentTop - rawTop
        relativeBottom = relativeTop + height
    elseif rawBottom then
        relativeBottom = parentTop - rawBottom
        relativeTop = relativeBottom - height
    else
        relativeTop, relativeBottom = 0, height
    end

    return relativeLeft, relativeTop, relativeRight, relativeBottom
end

function FrameMixin:SetFrameParent(parent)
    self.uk_parent = parent
end

function FrameMixin:GetFrameParent()
    return self.uk_parent
end

function FrameMixin:SetFrameChildren(children)
    self.uk_children = children
end

function FrameMixin:GetFrameChildren()
    return UIKit_FrameCache.GetFramesInLazyTable(self, "uk_children")
end

function FrameMixin:AddFrameChild(frame)
    Utils_LazyTable.Insert(self, "uk_children", frame.uk_id)
end

function FrameMixin:RemoveFrameChild(frame)
    local children = self:GetFrameChildren()
    if not children then return end

    for i = 1, #children do
        if children[i] == frame then
            Utils_LazyTable.Remove(self, "uk_children", i)
            return
        end
    end
end

function FrameMixin:GetTextureFrame()
    return self.Background
end

function FrameMixin:GetSpacing()
    return self.uk_prop_layoutSpacing
end

function FrameMixin:GetSpacingH()
    return self.uk_prop_layoutSpacingH
end

function FrameMixin:GetSpacingV()
    return self.uk_prop_layoutSpacingV
end

function FrameMixin:GetMaxWidth()
    return ResolveBoundValue(self, self.uk_prop_maxWidth, "width")
end

function FrameMixin:GetMaxHeight()
    return ResolveBoundValue(self, self.uk_prop_maxHeight, "height")
end

function FrameMixin:GetMinWidth()
    return ResolveBoundValue(self, self.uk_prop_minWidth, "width")
end

function FrameMixin:GetMinHeight()
    return ResolveBoundValue(self, self.uk_prop_minHeight, "height")
end

function FrameMixin:ResolveFitSize(axis, measuredSize, sizeProp)
    local minBound, maxBound
    if axis == "width" then
        minBound, maxBound = self:GetMinWidth(), self:GetMaxWidth()
    else
        minBound, maxBound = self:GetMinHeight(), self:GetMaxHeight()
    end
    local delta = (sizeProp == UIKit_Define.Fit and sizeProp.delta) or 0
    return ClampWithBoundsAndDelta(measuredSize or 0, minBound, maxBound, delta)
end

function FrameMixin:GetFitContent()
    return self.uk_prop_width == UIKit_Define.Fit and self.__layoutNaturalWidth == nil,
        self.uk_prop_height == UIKit_Define.Fit and self.__layoutNaturalHeight == nil
end

function FrameMixin:GetLayoutSize()
    return self.__layoutNaturalWidth or self:GetWidth(), self.__layoutNaturalHeight or self:GetHeight()
end

function FrameMixin:ResetLayoutStretch()
    local width, height = self.__layoutNaturalWidth, self.__layoutNaturalHeight
    if width == nil and height == nil then return false end
    self.__layoutNaturalWidth, self.__layoutNaturalHeight = nil, nil

    if width ~= nil then self:SetWidth(width) end
    if height ~= nil then self:SetHeight(height) end
    return true
end

function FrameMixin:FitContent(shouldFitWidth, shouldFitHeight, childFrames)
    local defaultFitWidth, defaultFitHeight = self:GetFitContent()
    shouldFitWidth = shouldFitWidth == nil and defaultFitWidth or shouldFitWidth
    shouldFitHeight = shouldFitHeight == nil and defaultFitHeight or shouldFitHeight
    if not shouldFitWidth and not shouldFitHeight then return end

    childFrames = childFrames or self:GetFrameChildren()
    if not childFrames then return end

    local boundsMinLeft, boundsMinTop = huge, huge
    local boundsMaxRight, boundsMaxBottom = -huge, -huge
    local foundVisibleChild = false
    local parentLeft, parentTop = self:GetLeft(), self:GetTop()

    for i = 1, #childFrames do
        local child = childFrames[i]
        if child and child:IsShown() and not child.uk_flag_excludeFromCalculations then
            local left, top, right, bottom = GetChildBoundsRelativeToParent(parentLeft, parentTop, child)
            if left < boundsMinLeft then boundsMinLeft = left end
            if top < boundsMinTop then boundsMinTop = top end
            if right > boundsMaxRight then boundsMaxRight = right end
            if bottom > boundsMaxBottom then boundsMaxBottom = bottom end
            foundVisibleChild = true
        end
    end

    if shouldFitWidth then
        local contentWidth = foundVisibleChild and (boundsMaxRight - boundsMinLeft) or 0
        if contentWidth < 0 then contentWidth = 0 end
        local resolvedWidth = self:ResolveFitSize("width", contentWidth, self.uk_prop_width)
        if self:GetWidth() ~= resolvedWidth then self:SetWidth(resolvedWidth) end
    end

    if shouldFitHeight then
        local contentHeight = foundVisibleChild and (boundsMaxBottom - boundsMinTop) or 0
        if contentHeight < 0 then contentHeight = 0 end
        local resolvedHeight = self:ResolveFitSize("height", contentHeight, self.uk_prop_height)
        if self:GetHeight() ~= resolvedHeight then self:SetHeight(resolvedHeight) end
    end
end

function FrameMixin:AddAlias(aliasName, frame)
    if not aliasName or not frame then return end

    local registry = self.uk_aliasRegistry
    if not registry then
        registry = {}
        self.uk_aliasRegistry = registry
    end
    registry[aliasName] = frame
end

function FrameMixin:GetAlias(aliasName)
    if not aliasName then return nil end
    local registry = self.uk_aliasRegistry
    return registry and registry[aliasName]
end

function FrameMixin:HookEvent(event, func)
    if not event or type(func) ~= "function" then return end

    local eventRegistry = self.uk_eventRegistry
    if not eventRegistry then
        eventRegistry = {}
        self.uk_eventRegistry = eventRegistry
    end

    local registry = eventRegistry[event]
    if not registry then
        registry = {}
        eventRegistry[event] = registry
    end

    for i = 1, #registry do
        if registry[i] == func then return end
    end

    tinsert(registry, func)
end

function FrameMixin:UnhookEvent(event, func)
    if not event or not func then return end

    local eventRegistry = self.uk_eventRegistry
    if not eventRegistry then return end

    local registry = eventRegistry[event]
    if not registry then return end

    for i = #registry, 1, -1 do
        if registry[i] == func then
            tremove(registry, i)
        end
    end
end

function FrameMixin:TriggerEvent(event, ...)
    if not event then return end

    local eventRegistry = self.uk_eventRegistry
    if not eventRegistry then return end

    local registry = eventRegistry[event]
    if not registry then return end

    for i = 1, #registry do
        registry[i](self, ...)
    end
end

local function PropagateMouseClicksEnable(frame)
    frame:SetPropagateMouseClicks(true)
end

local function PropagateMouseClicksDisable(frame)
    frame:SetPropagateMouseClicks(false)
end

local function PropagateMouseMotionEnable(frame)
    frame:SetPropagateMouseMotion(true)
end

local function PropagateMouseMotionDisable(frame)
    frame:SetPropagateMouseMotion(false)
end

local function PropagateKeyboardInputEnable(frame)
    frame:SetPropagateKeyboardInput(true)
end

local function PropagateKeyboardInputDisable(frame)
    frame:SetPropagateKeyboardInput(false)
end

function FrameMixin:AwaitSetPropagateMouseClicks(propagate)
    UIKit_Utils:AwaitProtectedEvent(propagate and PropagateMouseClicksEnable or PropagateMouseClicksDisable, self)
end

function FrameMixin:AwaitSetPropagateMouseMotion(propagate)
    UIKit_Utils:AwaitProtectedEvent(propagate and PropagateMouseMotionEnable or PropagateMouseMotionDisable, self)
end

function FrameMixin:AwaitSetPropagateKeyboardInput(propagate)
    UIKit_Utils:AwaitProtectedEvent(propagate and PropagateKeyboardInputEnable or PropagateKeyboardInputDisable, self)
end

function UIKit_Primitives_Frame.New(frameType, name, parent, template)
    name = name or "undefined"

    local frame = CreateFrame(frameType, name, parent, template)
    Mixin(frame, FrameMixin)

    for propName, handler in pairs(FrameProps) do
        if rawget(frame, propName) == nil then
            frame[propName] = handler
        end
    end

    if name then _G[name] = nil end
    return frame
end
