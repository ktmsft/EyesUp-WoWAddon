-- Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
-- No redistribution or reuse of this code or assets without permission. See LICENSE.
local addonName, NS = ...

-- =============================================================================
-- IconBar.lua
-- Your addons' minimap buttons, gathered into one bar you can fold away.
--
-- Off by default. Turned on, every addon button that would sit around the
-- minimap ring moves onto a small bar instead: the Eyes Up eye, then a row of
-- buttons. Click the eye to fold the row away or bring it back. Drag the eye to
-- move the bar. Right-click it for the settings.
--
-- WHAT IT TAKES, AND WHAT IT LEAVES.
--
--   * LibDBIcon buttons, which is nearly every addon's minimap button. The library
--     keeps a register of them (lib.objects) and fires a callback when a new one
--     is made, so nothing is guessed.
--   * Any other NAMED button sitting straight on the minimap, if it's button
--     sized and isn't Blizzard's or a world pin. Unnamed ones are skipped: an
--     addon button nearly always has a name, and the things that don't (Blizzard's
--     zoom buttons among them) are exactly the ones to leave alone.
--   * Never Blizzard's own furniture (the expansion gem, mail, the queue eye, the
--     clock). Those have homes the game manages and Edit Mode positions.
--   * Never a button another addon already moved off the minimap. If a button's
--     parent isn't the minimap (or our tray while the HUD is up), somebody else is
--     holding it, and taking it from them is a fight neither addon can win.
--
-- NOTHING IS RESKINNED. A button keeps its own round art. We change its parent,
-- its anchor and its scale, and remember all three so turning the bar off puts
-- every button back exactly where it was.
--
-- PROTECTED IS NOT THE SAME AS BLIZZARD'S. Protection is INHERITED, and Blizzard's
-- minimap hangs inside MinimapCluster, which Edit Mode manages -- so an ordinary
-- addon button sitting on the ring answers "yes" to IsProtected purely because of
-- who its parent is. Refusing on that answer meant the bar turned down every loose
-- button while it was on the minimap and accepted the same button the moment the
-- HUD had parked it on our own tray, which is the whole of "the bar only works
-- while the HUD is up". Only EXPLICIT protection means Blizzard's, so that is what
-- we refuse. The price is that moving these buttons is forbidden in combat: see
-- frozen() below.
--
-- WORKING WITH THE HUD. The HUD also moves these buttons: while it's up it parks
-- them on a tray in the corner so they don't follow the map to the middle of the
-- screen (see "Herding the addon buttons" in Hud.lua). The two never share a
-- button. If the HUD is holding one when the bar wants it, Hud.Surrender hands it
-- over along with where it originally lived, and the HUD skips anything the bar
-- owns. Turn the bar off with the HUD up and the HUD picks the buttons up again
-- on its next patrol.
-- =============================================================================

local Bar = {}
NS.IconBar = Bar

local GAP     = 4         -- between buttons
local PAD     = 6         -- between the buttons and the panel's edge
local LDB_W   = 31        -- LibDBIcon's button size, for a button that reports 0

-- The same panel PreyTell uses: the game's tooltip art. The colour and opacity
-- are the player's now (iconBarColor / iconBarAlpha); these two tables are only
-- the shape.
--
-- TWO TABLES RATHER THAN AN EDGE AT ALPHA 0. Turning the border off by making it
-- transparent leaves its INSETS behind, so the panel stays padded for a frame
-- that is no longer drawn and the buttons sit oddly deep inside it. Dropping the
-- edgeFile and the insets together is what actually removes a border.
local BACKDROP = {
    bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local BACKDROP_BARE = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    tile = true, tileSize = 16,
    insets = { left = 0, right = 0, top = 0, bottom = 0 },
}

-- Which way the row runs from the eye. The second pair is filled in at layout
-- time: a row that wraps goes towards the middle of the screen, so a bar near any
-- edge wraps inwards rather than off it.
local GROW = {
    LEFT  = { -1,  0 },
    RIGHT = {  1,  0 },
    DOWN  = {  0, -1 },
    UP    = {  0,  1 },
}

-- Names that mean "Blizzard's" or "a pin", not "an addon's button".
local SKIP_NAMES = {
    "^Minimap", "^MiniMap", "^GameTime", "^TimeManager", "^Garrison",
    "^ExpansionLanding", "^QueueStatus", "^EyesUp", "Pin",
}

local root, toggle, panel
local active = false
local owned  = {}         -- btn -> where it came from; see take()
local order  = {}         -- owned buttons, sorted by name
local laying = false      -- true while WE move buttons, so our own hooks stay quiet
local pending = false
local ticker, lastCount
local ldb, ldbHooked
local draggedAt = 0
local deferred = false    -- a fight stopped us mid-job; finish when it ends

-- ---------------------------------------------------------------------------
-- Small parts
-- ---------------------------------------------------------------------------
local function libDBIcon()
    if ldb then return ldb end
    local LibStub = _G.LibStub
    if not LibStub then return nil end
    local ok, lib = pcall(LibStub, "LibDBIcon-1.0", true)     -- true = don't error
    if ok and lib then ldb = lib end
    return ldb
end

-- A button still lives at home if it's on the minimap, or on the HUD's tray
-- standing in for it. Anywhere else, another addon has it.
local function atHome(btn)
    local p = btn:GetParent()
    return p == Minimap or (p ~= nil and p == _G.EyesUpMinimapTray)
end

-- Can't touch this one right now. Reparenting or re-anchoring a PROTECTED frame is
-- forbidden in combat, and every button sitting in Blizzard's minimap counts as
-- protected (see the header).
--
-- WHERE IT IS GOING COUNTS AS MUCH AS WHERE IT IS, and that isn't symmetry for its
-- own sake. Protection is inherited, so the moment a button is on our bar it stops
-- being protected -- which would make handing it BACK to the minimap look allowed
-- when it is the same forbidden move in the other direction. Ask about both ends.
--
-- Out of combat this is never true and costs us nothing.
local function frozen(btn, dest)
    if not (InCombatLockdown and InCombatLockdown()) then return false end
    if btn.IsProtected and btn:IsProtected() then return true end
    return (dest and dest.IsProtected and dest:IsProtected()) and true or false
end

local function capturePoints(btn)
    local pts = {}
    for i = 1, (btn.GetNumPoints and btn:GetNumPoints() or 0) do
        local p, rel, rp, x, y = btn:GetPoint(i)
        pts[#pts + 1] = { p, rel, rp, x or 0, y or 0 }
    end
    return pts
end

local function looseEligible(c)
    if owned[c] then return false end
    if not (c.GetObjectType and c:GetObjectType() == "Button") then return false end
    local name = c.GetName and c:GetName()
    if not name then return false end
    for i = 1, #SKIP_NAMES do
        if name:find(SKIP_NAMES[i]) then return false end
    end
    -- EXPLICITLY protected only -- the second return value. The first one says
    -- "yes" for anything parented into Blizzard's minimap, addon buttons included.
    -- See the header.
    if c.IsProtected then
        local _, explicit = c:IsProtected()
        if explicit then return false end
    end
    if NS.Hud and NS.Hud.IsWorldPin and NS.Hud.IsWorldPin(c) then return false end
    local w, h = c:GetWidth() or 0, c:GetHeight() or 0
    return w >= 14 and w <= 48 and h >= 14 and h <= 48
end

-- Coalesced: a burst of shows, hides and re-anchors lays the bar out once.
local function requestLayout()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        Bar.Layout()
    end)
end

-- ---------------------------------------------------------------------------
-- Taking a button, and giving it back
-- ---------------------------------------------------------------------------
local function take(btn, isLDB)
    if not btn or owned[btn] or not btn.SetParent then return end
    if not atHome(btn) then return end
    if frozen(btn, panel) then deferred = true; return end

    -- If the HUD has it parked, its record says where it REALLY lives. The
    -- button's current parent and anchors are the tray's, and handing those back
    -- later would strand it in the corner after the HUD had gone.
    local held = NS.Hud and NS.Hud.Surrender and NS.Hud.Surrender(btn)

    local rec = {
        parent = held and held.parent or btn:GetParent(),
        strata = held and held.strata or btn:GetFrameStrata(),
        points = held and held.points or capturePoints(btn),
        level  = btn:GetFrameLevel(),
        scale  = btn:GetScale(),
        w      = (btn:GetWidth() or 0) > 0 and btn:GetWidth() or LDB_W,
        ldb    = isLDB,
        fades  = btn.showOnMouseover,
    }
    owned[btn] = rec
    order[#order + 1] = btn

    laying = true
    btn:SetParent(panel)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(panel:GetFrameLevel() + 2)
    -- LibDBIcon's drag walks the button round the minimap ring. On a bar that's
    -- a button escaping every frame, so drag is off while we hold it.
    if isLDB then btn:RegisterForDrag() end
    -- LibDBIcon can fade a button out until you hover the minimap -- and it means
    -- the MINIMAP, literally, wherever the button has been moved to. Stopping the
    -- animation once is not enough: the library replays it from Minimap's OnLeave,
    -- so on a bar the button goes invisible the moment you look away, and looks
    -- visible again only while a HUD-sized map happens to be under your cursor.
    -- Every fade path in the library is gated on this one flag, so we clear it
    -- while we hold the button and hand it back on the way out.
    btn.showOnMouseover = nil
    if btn.fadeOut and btn.fadeOut.Stop then btn.fadeOut:Stop() end
    btn:SetAlpha(1)
    laying = false

    if not btn.__eyesupBarHooked then
        btn.__eyesupBarHooked = true
        -- LibDBIcon re-anchors to the minimap on hover, click and refresh. Put it
        -- straight back rather than let it leap to the ring for a frame.
        hooksecurefunc(btn, "SetPoint", function(self)
            if owned[self] and not laying then Bar.Layout() end
        end)
        -- The owning addon hides its button to mean "not wanted"; close the gap.
        btn:HookScript("OnShow", function(self) if owned[self] then requestLayout() end end)
        btn:HookScript("OnHide", function(self) if owned[self] then requestLayout() end end)
    end
end

-- Give a button back. Returns false when a fight is in the way, and the button
-- stays ours until releaseAll() gets another go.
local function release(btn)
    local rec = owned[btn]
    if not rec then return true end
    if frozen(btn, rec.parent) then deferred = true; return false end
    owned[btn] = nil

    laying = true
    btn:SetScale(rec.scale or 1)
    btn:SetParent(rec.parent or Minimap)
    if rec.strata then btn:SetFrameStrata(rec.strata) end
    if rec.level then btn:SetFrameLevel(rec.level) end
    btn:ClearAllPoints()
    if #rec.points > 0 then
        for _, pt in ipairs(rec.points) do
            btn:SetPoint(pt[1], pt[2] or rec.parent or Minimap, pt[3], pt[4], pt[5])
        end
    else
        btn:SetPoint("CENTER", rec.parent or Minimap, "CENTER", 0, 0)
    end
    if rec.ldb then btn:RegisterForDrag("LeftButton") end
    btn.showOnMouseover = rec.fades
    laying = false
    return true
end

-- Let go of everything we can. Anything combat won't let us move stays ours, and
-- the bar stays on screen holding it -- a button parented to a hidden frame is an
-- addon's icon that has simply vanished, which is worse than a bar that lingers
-- until the fight ends.
local function releaseAll()
    for i = #order, 1, -1 do
        if release(order[i]) then table.remove(order, i) end
    end
    if #order == 0 then
        wipe(owned)
        if root then root:Hide() end
        return true
    end
    return false
end

function Bar.Owns(btn)
    return owned[btn] ~= nil
end

-- ---------------------------------------------------------------------------
-- Finding the buttons
-- ---------------------------------------------------------------------------
local function childCount()
    local n = Minimap and Minimap:GetNumChildren() or 0
    local tray = _G.EyesUpMinimapTray
    if tray then n = n + tray:GetNumChildren() end
    return n
end

local function byName(a, b)
    return (a:GetName() or "") < (b:GetName() or "")
end

function Bar.Scan()
    if not active then return end
    deferred = false        -- take() and release() set it again if they have to

    local lib = libDBIcon()
    if lib then
        if not ldbHooked and lib.RegisterCallback then
            ldbHooked = true
            lib.RegisterCallback(Bar, "LibDBIcon_IconCreated", function(_, btn)
                if active then
                    take(btn, true)
                    table.sort(order, byName)
                    requestLayout()
                end
            end)
        end
        if lib.objects then
            for _, btn in pairs(lib.objects) do take(btn, true) end
        end
    end

    for _, host in ipairs({ Minimap, _G.EyesUpMinimapTray }) do
        if host then
            for _, c in ipairs({ host:GetChildren() }) do
                if looseEligible(c) then take(c, false) end
            end
        end
    end

    -- Gone for good (an addon disabled mid-session, a frame re-homed by someone
    -- else): stop laying it out.
    for i = #order, 1, -1 do
        local btn = order[i]
        if not owned[btn] or btn:GetParent() ~= panel then
            owned[btn] = nil
            table.remove(order, i)
        end
    end

    table.sort(order, byName)
    lastCount = childCount()
    requestLayout()
end

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------
function Bar.Layout()
    if not (active and root) then return end
    local db = NS.db
    local size = db.iconBarSize or 28
    local per  = math.max(1, math.floor(db.iconBarPerRow or 6))
    local g    = GROW[db.iconBarGrow] or GROW.LEFT

    root:SetSize(size, size)

    -- Wrap towards the middle of the screen.
    local cx, cy = root:GetCenter()
    local ux, uy = UIParent:GetCenter()
    local wx, wy
    if g[1] ~= 0 then
        wx, wy = 0, ((cy or 0) > (uy or 0)) and -1 or 1
    else
        wx, wy = ((cx or 0) > (ux or 0)) and -1 or 1, 0
    end

    local step = size + GAP
    local slot = 0                         -- the eye is slot 0
    local minX, maxX, minY, maxY = 0, 0, 0, 0

    laying = true
    for _, btn in ipairs(order) do
        local rec = owned[btn]
        if rec and btn:IsShown() then
            slot = slot + 1
            local col, row = slot % per, math.floor(slot / per)
            local x = (col * g[1] + row * wx) * step
            local y = (col * g[2] + row * wy) * step
            -- Offsets are in the button's own units, and we've just scaled it.
            local s = size / rec.w
            btn:SetScale(s)
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", root, "CENTER", x / s, y / s)
            if x < minX then minX = x end
            if x > maxX then maxX = x end
            if y < minY then minY = y end
            if y > maxY then maxY = y end
        end
    end
    laying = false

    local half = size / 2
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", root, "CENTER", minX - half - PAD, maxY + half + PAD)
    panel:SetPoint("BOTTOMRIGHT", root, "CENTER", maxX + half + PAD, minY - half - PAD)
    panel:SetShown(db.iconBarOpen ~= false and slot > 0)
    -- Folded away, the toggle sits back a little. THE WHOLE BUTTON, not just the
    -- mark: the mark and the tile under it are separate textures now, and dimming
    -- one of them leaves a full-strength tile with a faded mark on it.
    toggle:SetAlpha(panel:IsShown() and 1 or 0.75)
end

-- How many buttons the bar is carrying, for the settings page.
function Bar.Count()
    local n = 0
    for _, btn in ipairs(order) do
        if owned[btn] and btn:IsShown() then n = n + 1 end
    end
    return n
end

-- Are there buttons out there that someone else is already holding? Said on the
-- settings page, so an empty bar doesn't look broken.
function Bar.OthersHolding()
    local lib = libDBIcon()
    if not (lib and lib.objects) then return false end
    for _, btn in pairs(lib.objects) do
        if not owned[btn] and not atHome(btn) then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Position
-- ---------------------------------------------------------------------------
local function place()
    local db = NS.db
    root:ClearAllPoints()
    if db.iconBarX and db.iconBarY then
        root:SetPoint("CENTER", UIParent, "CENTER", db.iconBarX, db.iconBarY)
    elseif MinimapCluster then
        -- Under the minimap, right-aligned, until it's been dragged somewhere.
        root:SetPoint("TOPRIGHT", MinimapCluster, "BOTTOMRIGHT", -8, -4)
    else
        root:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- Stored as the eye's offset from the middle of the screen. The bar is parented
-- to UIParent at scale 1, so the two are in the same units.
local function savePosition()
    local cx, cy = root:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (cx and ux) then return end
    NS.db.iconBarX = math.floor(cx - ux + 0.5)
    NS.db.iconBarY = math.floor(cy - uy + 0.5)
    place()
end

function Bar.ResetPosition()
    NS.db.iconBarX, NS.db.iconBarY = nil, nil
    if root then place(); Bar.Layout() end
end

-- ---------------------------------------------------------------------------
-- The frames
-- ---------------------------------------------------------------------------
local function showTip(self)
    local tip = NS.GetTooltip and NS.GetTooltip()
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_LEFT")
    tip:AddLine("Minimap buttons")
    tip:AddLine(panel:IsShown() and "Click to fold away." or "Click to open.", 1, 1, 1)
    if not NS.db.iconBarLocked then tip:AddLine("Drag to move.", 1, 1, 1) end
    tip:AddLine("Right-click for settings.", 0.8, 0.8, 0.8)
    tip:Show()
end

local function build()
    if root then return end

    root = CreateFrame("Frame", "EyesUpIconBar", UIParent)
    root:SetFrameStrata("MEDIUM")
    root:SetClampedToScreen(true)
    root:SetMovable(true)
    root:SetSize(28, 28)
    root:Hide()

    local ok, f = pcall(CreateFrame, "Frame", nil, root, "BackdropTemplate")
    panel = (ok and f) or CreateFrame("Frame", nil, root)
    panel:SetFrameLevel(root:GetFrameLevel() + 1)
    if not (panel.SetBackdrop and pcall(panel.SetBackdrop, panel, BACKDROP)) then
        -- No BackdropTemplate on this client. A flat fill still takes a colour and
        -- an opacity; it just has no edge to offer, and the border tickbox says so.
        panel.bg = panel:CreateTexture(nil, "BACKGROUND")
        panel.bg:SetAllPoints(panel)
    end

    -- The eye. Above the panel and every button on it.
    toggle = CreateFrame("Button", nil, root)
    toggle:SetAllPoints(root)
    toggle:SetFrameLevel(root:GetFrameLevel() + 10)
    -- TWO LAYERS, not one picture. The art is white on transparent, so the tile
    -- behind it is a flat colour of its own and the mark is tinted over it. That
    -- is the whole reason the settings page can offer a colour for each.
    local bg = toggle:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(toggle)
    toggle.bg = bg

    local icon = toggle:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(toggle)
    toggle.icon = icon
    local hl = toggle:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(toggle)
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.35)
    toggle.hl = hl                     -- the same art, lit; ApplySkin sets both

    toggle:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toggle:RegisterForDrag("LeftButton")

    toggle:SetScript("OnDragStart", function()
        if NS.db.iconBarLocked then return end
        root:StartMoving()
    end)
    toggle:SetScript("OnDragStop", function()
        root:StopMovingOrSizing()
        savePosition()
        Bar.Layout()                       -- the wrap direction may have flipped
        draggedAt = GetTime()
    end)
    toggle:SetScript("OnClick", function(self, button)
        -- Letting go after a drag can land as a click too. That's a move, not a
        -- request to fold the bar.
        if GetTime() - draggedAt < 0.2 then return end
        if button == "RightButton" then
            if NS.Options and NS.Options.OpenIconBar then NS.Options.OpenIconBar() end
            return
        end
        NS.db.iconBarOpen = not (NS.db.iconBarOpen ~= false)
        Bar.Layout()
        showTip(self)
    end)
    toggle:SetScript("OnEnter", showTip)
    toggle:SetScript("OnLeave", function()
        local tip = NS.GetTooltip and NS.GetTooltip()
        if tip then tip:Hide() end
    end)

    Bar.ApplySkin()
end

-- ---------------------------------------------------------------------------
-- How it looks: the panel's colour and opacity, its border, and the mark on the
-- toggle.
--
-- ALL OF THIS IS SAFE IN COMBAT. Nothing here reparents, resizes or re-anchors
-- anything, and none of it touches a button we are carrying -- it is a colour, an
-- alpha and a texture path, on frames we own. That is what lets the settings page
-- call it on every movement of the colour wheel without a combat guard.
-- ---------------------------------------------------------------------------
function Bar.ApplySkin()
    if not (root and panel and toggle) then return end
    local db = NS.db
    local c = db.iconBarColor or { 0.04, 0.04, 0.06 }
    local a = db.iconBarAlpha or 0.94
    local border = db.iconBarBorder ~= false

    if panel.SetBackdrop then
        pcall(panel.SetBackdrop, panel, border and BACKDROP or BACKDROP_BARE)
        panel:SetBackdropColor(c[1], c[2], c[3], a)
        if border then
            -- The edge is the panel's own colour lifted towards white, rather than
            -- a fixed grey. A grey hairline looks like a mistake around a colour
            -- somebody chose; this way the border always belongs to it.
            local function lift(v) return v + (1 - v) * 0.45 end
            panel:SetBackdropBorderColor(lift(c[1]), lift(c[2]), lift(c[3]), 0.9 * a)
        end
    end
    if panel.bg then panel.bg:SetColorTexture(c[1], c[2], c[3], a) end

    local art = NS.IconBarArt(db.iconBarIcon)
    local ic = db.iconBarIconColor or NS.defaults.iconBarIconColor
    local ib = db.iconBarIconBg or NS.defaults.iconBarIconBg

    -- The tile fades with the panel, so a see-through bar doesn't keep one solid
    -- square on it. The mark itself stays at full strength: it's the handle.
    toggle.bg:SetColorTexture(ib[1], ib[2], ib[3], a)
    toggle.icon:SetTexture(art)
    toggle.icon:SetVertexColor(ic[1], ic[2], ic[3])
    -- The highlight is the same mark again, added over the top on hover. Tinting
    -- it to match means hovering brightens the mark you chose rather than washing
    -- it towards white.
    toggle.hl:SetTexture(art)
    toggle.hl:SetVertexColor(ic[1], ic[2], ic[3])
end

-- Does this client have a border to offer at all? The settings page asks, so the
-- tickbox isn't a promise we can't keep on a client with no BackdropTemplate.
function Bar.CanBorder()
    return (panel and panel.SetBackdrop) and true or false
end

-- ---------------------------------------------------------------------------
-- On and off
-- ---------------------------------------------------------------------------
function Bar.Enable()
    if active then return end
    build()
    active = true
    Bar.ApplySkin()        -- settings may have moved while the bar was off
    place()
    root:Show()
    Bar.Scan()

    -- Buttons turn up late: an addon loaded on demand, or one that makes its
    -- button a while after login. LibDBIcon tells us; anything else is caught
    -- here. An idle tick is one child count, compared.
    if not ticker then
        ticker = C_Timer.NewTicker(2, function()
            if active and childCount() ~= lastCount then Bar.Scan() end
        end)
    end
end

function Bar.Disable()
    if not active then return end
    active = false
    if ticker then ticker:Cancel(); ticker = nil end
    deferred = false
    releaseAll()
    -- With the HUD up, the buttons we just put back on the minimap would follow
    -- it to the middle of the screen. The HUD's patrol would catch them within
    -- half a second; asking now means you never see it.
    if NS.Hud and NS.Hud.IsActive and NS.Hud.IsActive() and NS.Hud.ParkButtons then
        NS.Hud.ParkButtons()
    end
end

function Bar.SetEnabled(on)
    NS.db.iconBar = on and true or false
    if on then Bar.Enable() else Bar.Disable() end
end

function Bar.IsActive()
    return active
end

-- ---------------------------------------------------------------------------
-- Why isn't my button on the bar?
--
-- There are half a dozen answers and every one of them is invisible from the
-- outside: somebody else is holding it, it has no name, it is Blizzard's, it is
-- the wrong size, a fight is in the way. So ask the code rather than guess --
-- /eu bar why -- and get one line per button saying which.
-- ---------------------------------------------------------------------------
function Bar.Report()
    NS.Printf("|cff66ff66button bar.|r %s, holding %d button(s).",
        active and "on" or "off", Bar.Count())
    if InCombatLockdown and InCombatLockdown() then
        NS.Print("  |cffffcc00in combat -- buttons on the minimap can't be moved "
            .. "until it ends.|r")
    end

    local seen, n = {}, 0
    local function line(btn, kind)
        if not btn or seen[btn] then return end
        seen[btn] = true
        n = n + 1

        local name   = (btn.GetName and btn:GetName()) or "(unnamed)"
        local parent = btn.GetParent and btn:GetParent()
        local pname  = (parent and parent.GetName and parent:GetName())
                       or (parent == panel and "the bar") or "?"

        local why
        if owned[btn] then
            why = "|cff66ff66on the bar|r"
        elseif not atHome(btn) then
            why = "|cffffcc00another addon is holding it|r"
        elseif frozen(btn, panel) then
            why = "|cffffcc00waiting for the fight to end|r"
        elseif kind ~= "libdbicon" and not looseEligible(btn) then
            why = "|cff888888skipped: Blizzard's, a pin, or the wrong size|r"
        elseif not active then
            why = "|cff888888bar is off|r"
        else
            why = "|cffffcc00eligible but not taken|r"
        end

        NS.Printf("  %-26s %-9s %-18s %s", name:sub(1, 26), kind, pname:sub(1, 18), why)
    end

    local lib = libDBIcon()
    if lib and lib.objects then
        for _, btn in pairs(lib.objects) do line(btn, "libdbicon") end
    else
        NS.Print("  |cff888888LibDBIcon isn't loaded -- no addon here uses it.|r")
    end
    for _, btn in ipairs(order) do line(btn, "held") end
    for _, host in ipairs({ Minimap, _G.EyesUpMinimapTray }) do
        if host then
            for _, c in ipairs({ host:GetChildren() }) do
                if c.GetObjectType and c:GetObjectType() == "Button" then line(c, "loose") end
            end
        end
    end

    if n == 0 then NS.Print("  |cffffcc00no buttons around the minimap at all.|r") end
end

-- A fight stopped us part way: finish the job now it's over. Both directions --
-- buttons we couldn't pick up, and buttons we couldn't put back.
local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatch:SetScript("OnEvent", function()
    if not deferred then return end
    deferred = false
    if active then Bar.Scan() else releaseAll() end
end)

-- Called at login. Other addons make their buttons during their own login, so
-- look once now and once a moment later.
function Bar.Init()
    if not (NS.db and NS.db.iconBar) then return end
    Bar.Enable()
    C_Timer.After(1, Bar.Scan)
end
