-- Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
-- No redistribution or reuse of this code or assets without permission. See LICENSE.
--
-- The minimap button bar, driven headlessly. Run from the addon folder:
--
--     luajit tests/test_iconbar.lua
--
-- WHAT THIS IS FOR. The bar is one long argument about who owns a button, and
-- every wrong answer looks the same from inside the game: an icon that did not
-- move, or one that moved and never came back. The cases below are the ones that
-- have actually bitten -- a button refused because Blizzard's minimap made it
-- look protected, a button faded to nothing by the library that owns it, a
-- button we were not allowed to touch until the fight ended.

package.path = "tests/?.lua;" .. package.path
local M = require("wowmock").Install()

-- ---------------------------------------------------------------------------
-- Harness
-- ---------------------------------------------------------------------------
local passed, failed = 0, 0

local function ok(cond, what)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print("  FAIL  " .. what)
    end
end

local function section(name) print(name) end

-- ---------------------------------------------------------------------------
-- The addon, as far as the bar is concerned
-- ---------------------------------------------------------------------------
local printed = {}
local NS = {
    CustomGlyphDir = "Interface\\AddOns\\EyesUp\\textures\\",
    Print  = function(s) printed[#printed + 1] = s end,
    Printf = function(f, ...) printed[#printed + 1] = f:format(...) end,
    GetTooltip = function() return nil end,
    db = {
        iconBar       = true,
        iconBarOpen   = true,
        iconBarLocked = false,
        iconBarSize   = 28,
        iconBarPerRow = 6,
        iconBarGrow   = "LEFT",
    },
}

local Bar = assert(loadfile("IconBar.lua"))("EyesUp", NS)
Bar = NS.IconBar

-- A LibDBIcon-style button: named, on the minimap, and registered with the lib.
local ldbLib = { objects = {}, RegisterCallback = function() end }
M.libs["LibDBIcon-1.0"] = ldbLib

local function ldbButton(name, fades)
    local b = M.new("Button", name, _G.Minimap)
    b:SetSize(31, 31)
    b:RegisterForDrag("LeftButton")
    b.showOnMouseover = fades or nil
    b.fadeOut = { Stop = function() end, Play = function() end }
    ldbLib.objects[name] = b
    return b
end

-- Somebody's own button, sitting straight on the minimap with no library behind it.
local function looseButton(name)
    local b = M.new("Button", name, _G.Minimap)
    b:SetSize(32, 32)
    return b
end

local function settle() M.RunTimers() end

-- ===========================================================================
section("the bar picks buttons up off Blizzard's minimap")
-- ===========================================================================
-- THE REGRESSION THIS FILE EXISTS FOR. Minimap hangs inside MinimapCluster, which
-- Edit Mode manages, so every button parked on the ring reports IsProtected. The
-- bar used to refuse on that, which meant it took nothing at all unless the HUD
-- had first moved the buttons onto a tray of ours -- "the bar only works while
-- the HUD is up". Nothing here creates a HUD or a tray, deliberately.
local lib1 = ldbButton("LibDBIcon10_Alpha")
local loose1 = looseButton("SomeAddonButton")

ok(select(1, loose1:IsProtected()), "a button on the minimap inherits protection")
ok(not select(2, loose1:IsProtected()), "...but is not explicitly protected")

Bar.Init()
settle()

ok(Bar.Owns(lib1), "the LibDBIcon button is on the bar")
ok(Bar.Owns(loose1), "the loose minimap button is on the bar")
ok(lib1:GetParent() ~= _G.Minimap, "...and no longer the minimap's child")
ok(Bar.Count() == 2, "both buttons counted")

-- ===========================================================================
section("Blizzard's own furniture is left alone")
-- ===========================================================================
local gem = looseButton("ExpansionLandingPageMinimapButton")
local secure = looseButton("SomeSecureButton")
secure:SetProtected(true)          -- explicitly Blizzard's, not merely inherited
Bar.Scan()
settle()

ok(not Bar.Owns(gem), "the expansion gem stays on the minimap")
ok(not Bar.Owns(secure), "an explicitly protected button stays on the minimap")

-- ===========================================================================
section("a button another addon is holding is left alone")
-- ===========================================================================
local elsewhere = M.new("Button", "SomeoneElsesButton", _G.UIParent)
elsewhere:SetSize(32, 32)
Bar.Scan()
settle()
ok(not Bar.Owns(elsewhere), "a button parented away from the minimap is not taken")

-- ===========================================================================
section("LibDBIcon's mouseover fade is muted while we hold the button")
-- ===========================================================================
-- The library fades these out from the MINIMAP's OnLeave, wherever the button has
-- been moved to. Stopping the animation once is not enough; the flag has to go.
local fader = ldbButton("LibDBIcon10_Fader", true)
Bar.Scan()
settle()

ok(Bar.Owns(fader), "the fading button is on the bar")
ok(fader.showOnMouseover == nil, "its mouseover fade is off while we hold it")
ok(fader:GetAlpha() == 1, "and it is fully visible")
ok(fader:GetRegisteredDrag() == nil, "its drag is off, so it cannot orbit away")

-- ===========================================================================
section("turning the bar off puts everything back")
-- ===========================================================================
local homeParent = lib1:GetParent()
Bar.SetEnabled(false)
settle()

ok(not Bar.Owns(lib1), "the LibDBIcon button was let go")
ok(lib1:GetParent() == _G.Minimap, "and is the minimap's child again")
ok(homeParent ~= _G.Minimap, "(it really had been moved)")
ok(fader.showOnMouseover == true, "the fading button got its fade back")
ok(fader:GetRegisteredDrag() == "LeftButton", "and its drag")
ok(loose1:GetParent() == _G.Minimap, "the loose button is back on the minimap")
ok(Bar.Count() == 0, "the bar is carrying nothing")

-- ===========================================================================
section("a fight defers the work rather than erroring")
-- ===========================================================================
-- Moving a protected frame in combat is forbidden, and these buttons are
-- protected for as long as they sit on the minimap. So the rule is: take nothing
-- mid-fight, and pick it all up the moment the fight ends.
M.inCombat = true
Bar.SetEnabled(true)
settle()

ok(not Bar.Owns(lib1), "nothing is taken during a fight")
ok(lib1:GetParent() == _G.Minimap, "the button has not moved")

M.inCombat = false
M.FireEvent("PLAYER_REGEN_ENABLED")
settle()

ok(Bar.Owns(lib1), "the fight ends and the bar picks it up")
ok(Bar.Count() > 0, "the bar is carrying buttons again")

-- ===========================================================================
section("...and a fight defers giving them back, too")
-- ===========================================================================
M.inCombat = true
Bar.SetEnabled(false)
settle()

ok(Bar.Owns(lib1), "we keep hold of what we cannot put back")

M.inCombat = false
M.FireEvent("PLAYER_REGEN_ENABLED")
settle()

ok(not Bar.Owns(lib1), "the fight ends and the button goes home")
ok(lib1:GetParent() == _G.Minimap, "back on the minimap")

-- ===========================================================================
section("the report runs and says something about every button")
-- ===========================================================================
Bar.SetEnabled(true)
settle()
printed = {}
Bar.Report()
ok(#printed > 1, "the report printed lines")
local sawAlpha = false
for _, line in ipairs(printed) do
    if line:find("LibDBIcon10_Alpha", 1, true) then sawAlpha = true end
end
ok(sawAlpha, "a known button is named in the report")

-- ===========================================================================
-- Result
-- ===========================================================================
for _, f in ipairs(M.failures) do
    failed = failed + 1
    print("  FAIL  mock: " .. f)
end

print()
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
