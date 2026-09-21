-- Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
-- No redistribution or reuse of this code or assets without permission. See LICENSE.
--
-- A plain-Lua stand-in for the slice of the WoW API the minimap button bar
-- touches, so IconBar.lua can be driven under luajit without the game.
--
-- THE POINT OF THIS FILE is the frame TREE, and protection in particular. The bar
-- is entirely a question of who owns which button: whose child it is, whether the
-- client would let us move it, and whether it goes back where it came from. None
-- of that can be tested against a mock that treats every widget as an island, so
-- here a frame really has a parent, really has children, and really inherits
-- protection from the frame it hangs off -- which is the whole reason an addon's
-- button sitting on Blizzard's minimap answers "yes" to IsProtected.
--
-- It cannot check that Blizzard's widget methods BEHAVE as documented; only a live
-- client does that. It catches nil calls, typos, bad flow, and the ownership
-- mistakes that make a button vanish.

local M = {
    failures = {},
    timers   = {},          -- C_Timer.After queue
    tickers  = {},
    libs     = {},          -- LibStub's register
    allFrames = {},         -- every frame ever made, so events can be delivered
    inCombat = false,
    now      = 1000,
}

function M.fail(s) M.failures[#M.failures + 1] = s end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------
local Widget = {}
M.Widget = Widget

local scriptsOf = setmetatable({}, { __mode = "k" })

-- An unknown UpperCamelCase key is API we have not bothered to model: hand back a
-- no-op so chaining never explodes. Anything else -- showOnMouseover, fadeOut,
-- __eyesupBarHooked -- is a FIELD, and a field that has not been set must read
-- back nil. Getting this backwards is not a small matter: a fadeOut that answers
-- with a function turns btn.fadeOut:Stop() into an index of a function, and a
-- showOnMouseover that is never nil makes the fade test meaningless.
Widget.__index = function(t, k)
    local v = rawget(Widget, k)
    if v then return v end
    if type(k) == "string" and k:match("^%u") then
        return function() return t end
    end
    return nil
end

local function new(objType, name, parent)
    local f = setmetatable({}, Widget)
    f._type, f._name, f._children = objType or "Frame", name, {}
    f._w, f._h = 32, 32
    f:SetParent(parent)
    if name then _G[name] = f end
    M.allFrames[#M.allFrames + 1] = f
    return f
end

function Widget:GetObjectType() return self._type end
function Widget:GetName() return self._name end

-- Parentage, for real. Detaching from the old parent's child list matters as much
-- as attaching to the new one: the bar decides what to scan from GetChildren, and
-- a button that is on the bar but still listed as the minimap's would be picked
-- up twice.
function Widget:SetParent(p)
    local old = self._parent
    if old and old._children then
        for i, c in ipairs(old._children) do
            if c == self then table.remove(old._children, i) break end
        end
    end
    self._parent = p
    if p and p._children then p._children[#p._children + 1] = self end
end
function Widget:GetParent() return self._parent end
function Widget:GetChildren() return unpack(self._children) end
function Widget:GetNumChildren() return #self._children end

-- Protection is INHERITED. Explicit protection is Blizzard's own flag on the
-- frame; the first return value is true if this frame or anything above it has it.
function Widget:SetProtected(v) self._protected = v and true or false end
function Widget:IsProtected()
    local f, inherited = self, false
    while f do
        if f._protected then inherited = true break end
        f = f._parent
    end
    return inherited, self._protected and true or false
end

function Widget:SetPoint(point, relativeTo, relativePoint, x, y)
    if type(point) ~= "string" then
        M.fail("SetPoint got a non-string anchor: " .. tostring(point))
        return
    end
    if type(relativeTo) == "number" then
        x, y = relativeTo, relativePoint
        relativeTo, relativePoint = nil, nil
    end
    self._points = self._points or {}
    self._points[#self._points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
end
function Widget:ClearAllPoints() self._points = nil end
function Widget:GetNumPoints() return self._points and #self._points or 0 end
function Widget:GetPoint(i)
    local p = self._points and self._points[i or #self._points]
    if not p then return nil end
    return p[1], p[2], p[3], p[4], p[5]
end
function Widget:SetAllPoints(other) self:SetPoint("CENTER", other, "CENTER", 0, 0) end

function Widget:GetWidth() return self._w end
function Widget:GetHeight() return self._h end
function Widget:SetWidth(w) self._w = w end
function Widget:SetHeight(h) self._h = h end
function Widget:SetSize(w, h) self._w, self._h = w, h end
function Widget:GetCenter() return (self._cx or 0), (self._cy or 0) end
function Widget:SetCenter(x, y) self._cx, self._cy = x, y end

function Widget:GetScale() return self._scale or 1 end
function Widget:SetScale(s) self._scale = s end
function Widget:GetAlpha() return self._alpha or 1 end
function Widget:SetAlpha(a) self._alpha = a end
function Widget:GetFrameLevel() return self._level or 1 end
function Widget:SetFrameLevel(l) self._level = l end
function Widget:GetFrameStrata() return self._strata or "MEDIUM" end
function Widget:SetFrameStrata(s) self._strata = s end

function Widget:Show() self:SetShown(true) end
function Widget:Hide() self:SetShown(false) end
function Widget:IsShown() return self._shown ~= false end
function Widget:SetShown(v)
    local was = self._shown ~= false
    self._shown = v and true or false
    local s = scriptsOf[self]
    if s and was ~= (v and true or false) then
        local fn = v and s.OnShow or s.OnHide
        if fn then fn(self) end
    end
end

function Widget:SetScript(k, fn) scriptsOf[self] = scriptsOf[self] or {}; scriptsOf[self][k] = fn end
function Widget:GetScript(k) return scriptsOf[self] and scriptsOf[self][k] end
function Widget:HookScript(k, fn)
    local existing = self:GetScript(k)
    if existing then
        self:SetScript(k, function(...) existing(...) return fn(...) end)
    else
        self:SetScript(k, fn)
    end
end

function Widget:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true end
function Widget:IsEventRegistered(e) return (self._events and self._events[e]) and true or false end

-- Art and backdrops are RECORDED rather than swallowed. The bar's whole
-- appearance is these four calls, and a mock that no-ops them would let the
-- settings page write anything at all and still pass.
function Widget:SetTexture(t) self._texture = t end
function Widget:GetTexture() return self._texture end
function Widget:SetAtlas(a) self._atlas = a end
function Widget:GetAtlas() return self._atlas end
function Widget:SetVertexColor(r, g, b, a) self._tint = { r, g, b, a } end
function Widget:GetVertexColor() return self._tint end
function Widget:SetColorTexture(r, g, b, a) self._fill = { r, g, b, a } end
function Widget:GetColorTexture() return self._fill end

function Widget:SetBackdrop(bd) self._backdrop = bd end
function Widget:GetBackdrop() return self._backdrop end
function Widget:SetBackdropColor(r, g, b, a) self._bdColor = { r, g, b, a } end
function Widget:GetBackdropColor() return self._bdColor end
function Widget:SetBackdropBorderColor(r, g, b, a) self._bdBorder = { r, g, b, a } end
function Widget:GetBackdropBorderColor() return self._bdBorder end

function Widget:CreateTexture(name) return new("Texture", name, self) end
function Widget:CreateFontString(name) return new("FontString", name, self) end

-- RegisterForDrag with no arguments is how the bar takes drag AWAY from a
-- LibDBIcon button, so the argument has to be recorded rather than swallowed.
function Widget:RegisterForDrag(...) self._drag = ... end
function Widget:GetRegisteredDrag() return self._drag end

-- ---------------------------------------------------------------------------
-- The world
-- ---------------------------------------------------------------------------
-- A template brings REGIONS with it, and code reads them by name. The catch-all
-- __index would hand back a function for frame.Low, so `frame.Low:SetText("")`
-- fails on a function rather than doing nothing -- which is right: a widget the
-- template was supposed to provide and didn't is a bug, not a no-op.
local TEMPLATE_REGIONS = {
    OptionsSliderTemplate = { "Low", "High", "Text" },
    UICheckButtonTemplate = { "Text" },
    UIPanelButtonTemplate = { "Text" },
}

function M.Install()
    _G.CreateFrame = function(objType, name, parent, template)
        local f = new(objType, name, parent)
        f._template = template
        for _, r in ipairs(TEMPLATE_REGIONS[template] or {}) do
            f[r] = new("FontString", nil, f)
        end
        return f
    end

    _G.UIParent = new("Frame", "UIParent", nil)
    _G.UIParent:SetSize(1920, 1080)
    _G.UIParent:SetCenter(0, 0)

    -- The minimap hangs inside the cluster, and the cluster is Edit Mode's, which
    -- is where the inherited protection comes from. This is the arrangement the
    -- live client ships and the one the bar has to cope with.
    _G.MinimapCluster = new("Frame", "MinimapCluster", _G.UIParent)
    _G.MinimapCluster:SetProtected(true)
    _G.Minimap = new("Frame", "Minimap", _G.MinimapCluster)
    _G.Minimap:SetSize(140, 140)
    _G.Minimap:SetCenter(800, 400)

    _G.InCombatLockdown = function() return M.inCombat end
    _G.GetTime = function() return M.now end
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

    _G.C_Timer = {
        After = function(_, fn) M.timers[#M.timers + 1] = fn end,
        NewTicker = function(_, fn)
            local t = { fn = fn, Cancel = function(self) self.cancelled = true end }
            M.tickers[#M.tickers + 1] = t
            return t
        end,
    }

    _G.hooksecurefunc = function(a, b, c)
        local tbl, name, fn
        if type(a) == "table" then tbl, name, fn = a, b, c else tbl, name, fn = _G, a, b end
        local orig = tbl[name]
        tbl[name] = function(...) orig(...) return fn(...) end
    end

    _G.LibStub = setmetatable({}, { __call = function(_, major) return M.libs[major] end })

    return M
end

-- Drain the C_Timer.After queue, including anything queued while draining.
function M.RunTimers(rounds)
    for _ = 1, rounds or 4 do
        local q = M.timers
        M.timers = {}
        for _, fn in ipairs(q) do fn() end
    end
end

function M.RunTickers()
    for _, t in ipairs(M.tickers) do if not t.cancelled then t.fn() end end
end

-- Fire an event at every frame listening for it, the way the client would.
function M.FireEvent(event, ...)
    for _, f in ipairs(M.allFrames) do
        if f:IsEventRegistered(event) then
            local fn = f:GetScript("OnEvent")
            if fn then fn(f, event, ...) end
        end
    end
end

M.new = new
return M
