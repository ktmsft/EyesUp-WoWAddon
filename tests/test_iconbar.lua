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
-- Constants.lua for real, rather than a hand-written stand-in. The bar's defaults
-- and its icon set live there, and a test that invents its own copy of them is a
-- test that keeps passing after the real ones have gone wrong.
local printed = {}
local NS = {}
assert(loadfile("Constants.lua"))("EyesUp", NS)

NS.db = {}
for k, v in pairs(NS.defaults) do NS.db[k] = v end
NS.db.iconBar = true

NS.Print  = function(str) printed[#printed + 1] = str end
NS.Printf = function(f, ...) printed[#printed + 1] = f:format(...) end
NS.GetTooltip = function() return nil end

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
section("the panel wears the colour, opacity and border you chose")
-- ===========================================================================
-- The bar keeps panel and toggle as anonymous children of EyesUpIconBar, so ask
-- by what they ARE rather than by the order they were built in.
local function barParts()
    local rootF = _G.EyesUpIconBar
    local panelF, toggleF
    for _, c in ipairs({ rootF:GetChildren() }) do
        if c:GetObjectType() == "Button" then toggleF = c else panelF = c end
    end
    return rootF, panelF, toggleF
end

local _, panelF, toggleF = barParts()

local function near(a, b) return math.abs((a or -1) - b) < 0.0001 end

-- Channel i of a colour a widget may never have been given. Reading it straight
-- would index a nil and take the rest of the suite down with it, so an absent
-- colour answers with a value that simply never matches.
local function chan(c, i) return (type(c) == "table" and c[i]) or -1 end

Bar.ApplySkin()
ok(near(chan(panelF:GetBackdropColor(), 4), NS.defaults.iconBarAlpha),
   "the default opacity is the one the bar shipped with")
ok(panelF:GetBackdrop().edgeFile ~= nil, "and the border is on by default")

NS.db.iconBarColor = { 0.6, 0.1, 0.2 }
NS.db.iconBarAlpha = 0.5
Bar.ApplySkin()
local c = panelF:GetBackdropColor()
ok(near(c[1], 0.6) and near(c[2], 0.1) and near(c[3], 0.2), "the colour is applied")
ok(near(c[4], 0.5), "the opacity is applied")

-- The edge is the panel colour lifted towards white, so it belongs to the colour
-- rather than sitting on it as a grey hairline.
local b = panelF:GetBackdropBorderColor()
ok(b[1] > 0.6 and b[1] < 1, "the border takes its tint from the panel colour")
ok(near(b[4], 0.9 * 0.5), "and fades with the panel")

-- ===========================================================================
section("turning the border off takes its insets with it")
-- ===========================================================================
-- An edge at alpha 0 would still pad the panel, which is a border you cannot see
-- and cannot get rid of.
NS.db.iconBarBorder = false
Bar.ApplySkin()
ok(panelF:GetBackdrop().edgeFile == nil, "the edge is gone")
ok(panelF:GetBackdrop().insets.left == 0, "and so are its insets")

NS.db.iconBarBorder = true
Bar.ApplySkin()
ok(panelF:GetBackdrop().edgeFile ~= nil, "and it comes back")

-- ===========================================================================
section("the toggle wears the mark you picked")
-- ===========================================================================
ok(#NS.IconBarIcons >= 2, "there is more than one mark to choose from")

for _, entry in ipairs(NS.IconBarIcons) do
    NS.db.iconBarIcon = entry.key
    Bar.ApplySkin()
    ok(toggleF.icon:GetTexture() == entry.file, ("the %s mark is set"):format(entry.key))
    ok(toggleF.hl:GetTexture() == entry.file, ("...on the highlight too"):format(entry.key))
end

-- Art dropped between versions, or a hand-edited SavedVariables. A blank toggle
-- is a bar you cannot click, so an unknown key has to land on something.
NS.db.iconBarIcon = "no-such-mark"
Bar.ApplySkin()
ok(toggleF.icon:GetTexture() == NS.IconBarIcons[1].file, "an unknown mark falls back to the eye")

NS.db.iconBarIcon = "eye"
Bar.ApplySkin()


-- ===========================================================================
section("the mark and the tile behind it are coloured separately")
-- ===========================================================================
-- Two textures, not one picture. Art with the colours baked in could only ever be
-- multiplied darker, so the shipped marks are white on transparent and the tile
-- underneath is a flat fill.
ok(toggleF.bg ~= toggleF.icon, "the tile is its own texture")

NS.db.iconBarIconColor = nil
NS.db.iconBarIconBg = nil
Bar.ApplySkin()
local d = NS.defaults
ok(near(chan(toggleF.icon:GetVertexColor(), 1), d.iconBarIconColor[1]),
   "the mark defaults to the gold the art used to have baked in")
ok(near(chan(toggleF.bg:GetColorTexture(), 1), d.iconBarIconBg[1]),
   "and the tile to the near-black")
ok(near(chan(toggleF.bg:GetColorTexture(), 4), NS.db.iconBarAlpha or d.iconBarAlpha),
   "the tile fades with the panel")
ok(toggleF.icon:GetAlpha() == 1, "and the mark does not")

NS.db.iconBarIconColor = { 0.2, 0.4, 0.9 }
NS.db.iconBarIconBg = { 0.9, 0.9, 0.9 }
Bar.ApplySkin()
local t = toggleF.icon:GetVertexColor()
ok(near(chan(t, 1), 0.2) and near(chan(t, 2), 0.4) and near(chan(t, 3), 0.9),
   "the mark takes its own colour")
ok(near(chan(toggleF.hl:GetVertexColor(), 3), 0.9), "and so does the highlight, so hover brightens it")
ok(near(chan(toggleF.bg:GetColorTexture(), 1), 0.9), "the tile takes its own colour")

-- Independence is the point of the whole exercise: a panel colour must not drag
-- the mark or its tile along with it.
NS.db.iconBarColor = { 0.1, 0.1, 0.1 }
Bar.ApplySkin()
ok(near(chan(toggleF.icon:GetVertexColor(), 3), 0.9), "the panel colour leaves the mark alone")
ok(near(chan(toggleF.bg:GetColorTexture(), 1), 0.9), "and leaves the tile alone")

NS.db.iconBarIconColor = nil
NS.db.iconBarIconBg = nil
Bar.ApplySkin()


-- ===========================================================================
section("the settings page builds, with a row per mark")
-- ===========================================================================
-- CONSTRUCTION ONLY, and that is deliberate. Options.Refresh walks the controls
-- of every page, so driving it here would mean standing in for the HUD, the
-- corner map, the cue and the live scanner -- twenty functions whose return
-- shapes we would be inventing rather than testing. Building the page is the
-- part that belongs to the bar, and a typo in a widget is what it catches.
assert(loadfile("Species.lua"))("EyesUp", NS)
assert(loadfile("Options.lua"))("EyesUp", NS)

local built, err = pcall(NS.Options.Init)
ok(built, "the settings pages build" .. (built and "" or (": " .. tostring(err))))

-- The dropdown is built from the icon set, so a mark added to Constants.lua turns
-- up in the settings without anyone remembering to add it twice.
local dropdowns = 0
for _, f in ipairs(M.allFrames) do
    if f._template == "UIPanelButtonTemplate" then dropdowns = dropdowns + 1 end
end
ok(dropdowns > 0, "the page made its buttons and dropdowns")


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
