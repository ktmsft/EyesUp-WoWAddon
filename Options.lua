-- Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
-- No redistribution or reuse of this code or assets without permission. See LICENSE.
local addonName, NS = ...

-- =============================================================================
-- Options.lua
-- The knobs. Escape → Options → AddOns → Eyes Up.
--
-- We register a *canvas* category, which is Blizzard's way of saying "here's an
-- empty rectangle, you're on your own." Everything you see in it -- every
-- checkbox, slider, swatch and scrollbar -- is hand-built below. That's more code
-- than using the Settings widget API, but it means the page looks like the addon
-- and not like a form.
--
-- Three columns: what to show, what it looks like, and the list of every specific
-- thing you've ever found (so you can tell it to stop mentioning that one weed).
--
-- The panel has no backdrop, no close button, no drag handling and no frame
-- strata, and that is not an oversight -- the Settings container supplies all of
-- that and sizes us to its canvas. Add any of it back and you'll get a window
-- inside a window.
-- =============================================================================

local Options = {}
NS.Options = Options

local panel

-- ---- small parts, made by hand ----------------------------------------------

-- OUR OWN TOOLTIP, AND WHY IT'S WORTH A FRAME.
--
-- This used to drive GameTooltip, like nearly every addon does. Everything an addon
-- does to GameTooltip happens under that addon's taint, and the taint sticks to the
-- fields it writes -- including the widget-set bookkeeping GameTooltip's own OnHide
-- clears when we hide it. Blizzard's code then reads those fields back from a world
-- map quest pin an hour later, inherits our taint, and dies on the first value it
-- isn't allowed to compare while tainted:
--
--     LayoutFrame.lua:491: attempt to compare a secret number value
--     (execution tainted by 'EyesUp')
--
-- One hover over a settings button was enough to arm it, and the error surfaced
-- somewhere with no connection to us. A private tooltip costs one frame and takes
-- EyesUp out of that chain completely: we never touch the shared one.
local tooltip
local function getTooltip()
    if not tooltip then
        tooltip = CreateFrame("GameTooltip", "EyesUpTooltip", UIParent, "GameTooltipTemplate")
        tooltip:SetFrameStrata("TOOLTIP")
    end
    return tooltip
end
NS.GetTooltip = getTooltip      -- the button bar's eye uses it too

local function setDimmed(control, enabled)
    if control.SetEnabled then control:SetEnabled(enabled) end
    if control.label then
        if enabled then control.label:SetTextColor(1, 1, 1)
        else control.label:SetTextColor(0.5, 0.5, 0.5) end
    end
end

local function makeCheck(parent, label, getter, setter)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    fs:SetText(label)
    cb.label = fs
    cb:SetScript("OnClick", function(self)
        setter(self:GetChecked() and true or false)
        Options.SyncLayout()
    end)
    cb.Refresh = function() cb:SetChecked(getter()) end
    return cb
end

-- A radio button. Blizzard's radio template has no idea it's part of a group --
-- it's just a checkbox that looks round. So "pick exactly one" is simply: write
-- the value, then let Refresh repaint every button in the group from the single
-- source of truth in the DB. No bookkeeping, nothing to get out of sync.
local function makeRadio(parent, label, value, getter, setter)
    local rb = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
    rb:SetSize(20, 20)
    local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", rb, "RIGHT", 4, 0)
    fs:SetText(label)
    rb.label = fs
    rb:SetScript("OnClick", function()
        setter(value)
        Options.SyncLayout()
        Options.Refresh()       -- repaint the siblings, re-grey by mode
    end)
    rb.Refresh = function() rb:SetChecked(getter() == value) end
    return rb
end

-- A color swatch that opens the game's color picker.
--
-- The picker changed shape in 10.2: SetupColorPickerAndShow(info) replaced
-- reaching in and poking ColorPickerFrame.func / .cancelFunc / .previousValues
-- by hand. We support both, because someone is always on an older client.
--
-- The swatchFunc writes through on every movement of the wheel, which is what
-- makes the cue recolor LIVE while you're still dragging. Little thing. Feels
-- like magic.
-- GETTER AND SETTER RATHER THAN A NODE TYPE. This used to reach straight into
-- NS.db.typeColor, which was fine while node colours were the only colours in the
-- addon. The bar's panel is a colour too, kept somewhere else entirely, and a
-- second near-copy of the picker plumbing is how the two of them drift apart.
--
-- getter returns { r, g, b }; setter takes three numbers and is called on EVERY
-- movement of the wheel.
local function makeColorSwatch(parent, getter, setter, onChanged)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0, 0, 0, 1)      -- a dark hairline, so pale colors still read
    bg:SetAllPoints(b)

    local swatch = b:CreateTexture(nil, "ARTWORK")
    swatch:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    swatch:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)

    local function paint()
        local c = getter()
        swatch:SetColorTexture(c[1], c[2], c[3], 1)
    end

    b:SetScript("OnClick", function()
        local c = getter()
        local pr, pg, pb = c[1], c[2], c[3]      -- remembered, in case they change their mind

        local function commit(r, g, bl)
            setter(r, g, bl)
            paint()
            if onChanged then onChanged() end
            Options.SyncLayout()                 -- repaint the cue and the radar
        end
        local function onChange() commit(ColorPickerFrame:GetColorRGB()) end
        local function onCancel() commit(pr, pg, pb) end

        if ColorPickerFrame.SetupColorPickerAndShow then      -- 10.2+
            ColorPickerFrame:SetupColorPickerAndShow({
                r = pr, g = pg, b = pb,
                hasOpacity = false,
                swatchFunc = onChange,
                cancelFunc = onCancel,
            })
        else                                                   -- the old way
            ColorPickerFrame.func       = onChange
            ColorPickerFrame.cancelFunc = onCancel
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.previousValues = { r = pr, g = pg, b = pb }
            ColorPickerFrame:SetColorRGB(pr, pg, pb)
            ColorPickerFrame:Hide()      -- so OnShow fires even if it's already up
            ColorPickerFrame:Show()
        end
    end)

    b.Refresh = paint
    return b
end

-- Sliders are TALLER THAN THEY LOOK: the title sits above the frame's top edge
-- and the value below its bottom, both outside the frame's own rect. That's what
-- the isSlider flag is for: the column layouts add SLIDER_LEAD of headroom above
-- every slider. Without it the title lands on top of the control above it, which
-- is exactly what the page used to look like.
-- Priority, as a button you click through rather than a dropdown you open.
--
-- Three values, one click each, and the answer is readable without opening
-- anything -- which is the entire argument against a dropdown here. The label is
-- also the state, so there's nothing to keep in sync.
local PRIORITY_TEXT = {
    [1] = "|cff888888Low|r",
    [2] = "Normal",
    [3] = "|cffffd100High|r",
}

local function makePriority(parent, nodeType)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(52, 18)

    local function current()
        local p = NS.db.typePriority and NS.db.typePriority[nodeType]
        return NS.PriorityWeight[p] and p or NS.Priority.NORMAL
    end

    b.Refresh = function() b:SetText(PRIORITY_TEXT[current()]) end

    b:SetScript("OnClick", function()
        NS.db.typePriority[nodeType] = (current() % 3) + 1     -- Low → Normal → High → Low
        b.Refresh()
        Options.SyncLayout()
    end)

    b:SetScript("OnEnter", function(self)
        local tip = getTooltip()
        tip:SetOwner(self, "ANCHOR_RIGHT")
        tip:AddLine(NS.NodeTypeLabel[nodeType] or nodeType)
        tip:AddLine("When two things are in range at once, this decides which one gets the icon.",
            1, 1, 1, true)
        tip:AddLine("|cffffd100High|r counts as half its real distance, |cff888888Low|r as double. It's a preference, not a filter -- to stop seeing a type entirely, untick it.",
            0.8, 0.8, 0.8, true)
        tip:Show()
    end)
    b:SetScript("OnLeave", function() getTooltip():Hide() end)

    return b
end

-- A dropdown: a button showing the current choice, opening a radio menu on click.
--
-- Built on MenuUtil (the modern menu system, stable since 11.0) rather than the
-- old UIDropDownMenu -- one call, a proper popup, and the button's text always
-- mirrors the selection. `options` is { {value=, label=}, ... }.
local function makeDropdown(parent, width, options, getter, setter)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 190, 22)

    local function labelFor()
        local cur = getter()
        for _, o in ipairs(options) do if o.value == cur then return o.label end end
        return options[1] and options[1].label or "?"
    end

    b:SetText(labelFor())
    b.Refresh = function() b:SetText(labelFor()) end

    b:SetScript("OnClick", function()
        if not MenuUtil then return end
        MenuUtil.CreateContextMenu(b, function(_, root)
            for _, o in ipairs(options) do
                root:CreateRadio(o.label,
                    function() return getter() == o.value end,
                    function() setter(o.value); b:SetText(labelFor()) end)
            end
        end)
    end)

    return b
end

local function makeSlider(parent, label, minV, maxV, step, getter, setter, fmt)
    local s = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    s.isSlider = true
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:SetWidth(180)
    -- Hide the template's built-in labels and use our own: theirs move around
    -- between patches, ours don't.
    if s.Low then s.Low:SetText("") end
    if s.High then s.High:SetText("") end
    local title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("BOTTOM", s, "TOP", 0, 2)
    local val = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:SetPoint("TOP", s, "BOTTOM", 0, 0)
    s.label = title
    local function paint(v) title:SetText(label); val:SetText((fmt or "%.2f"):format(v)) end
    -- SetValue fires OnValueChanged, so a plain repaint used to run the full setter
    -- path -- writing the db and re-applying every layout -- as if you'd dragged the
    -- slider yourself. Painting is not input. Mute the handler while we do it.
    local painting = false
    s:SetScript("OnValueChanged", function(self, v)
        if painting then return end
        setter(v); paint(v); Options.SyncLayout()
    end)
    s.Refresh = function()
        local v = getter()
        painting = true
        s:SetValue(v)
        painting = false
        paint(v)
    end
    return s
end

-- Every widget writes straight through to NS.db the moment you touch it, so all
-- any of them needs afterwards is for the frames to notice. There are TWO
-- renderers now: fan out to both, or "Lock position" quietly stops applying to
-- the cue and you spend an evening wondering why.
function Options.SyncLayout()
    if NS.ApplyLayouts then NS.ApplyLayouts() end
end
Options.SyncOverlay = Options.SyncLayout   -- the old name, kept for old callers

-- ---- the list of everything you can filter ----------------------------------
--
-- Grouped into TYPES -- Herbs, Mining, Lumber, Fishing, Treasure -- because that's
-- the axis you actually filter along ("stop telling me about fish"), and because a
-- node's type is the one thing about it that is always known and can never be
-- wrong. Fold the types you don't care about and the wall of names goes away.
--
-- Every species comes from NS.Species (Species.lua) -- the whole game, written
-- down -- so the list can never come up empty the way a "only what you've seen"
-- list can. Within a type, newest expansion first (s.expac), then alphabetical.

local headerPool, rowPool = {}, {}

-- Expansion index -> display name, for the second level of the filter tree.
local expacName = NS.ExpansionName

local function getHeader(content, i)
    local h = headerPool[i]
    if not h then
        h = CreateFrame("Button", nil, content)
        h:SetSize(150, 18)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetPoint("LEFT", 2, 0)
        h:SetHighlightFontObject("GameFontHighlightSmall")
        headerPool[i] = h
    end
    return h
end

local function getRow(content, i)
    local r = rowPool[i]
    if not r then
        r = CreateFrame("Frame", nil, content)
        r:SetSize(150, 20)
        r.cb = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
        r.cb:SetSize(20, 20)
        r.cb:SetPoint("LEFT", 10, 0)
        -- A little colored square, so you can tell a herb from an ore at a glance
        -- without reading a word.
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(6, 6)
        r.dot:SetPoint("LEFT", r.cb, "RIGHT", 2, 0)
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", r.dot, "RIGHT", 4, 0)
        rowPool[i] = r
    end
    return r
end

-- Draws into `list`, the third column's frame, and grows it to fit. The column
-- has no scrollbar of its own any more -- the whole page scrolls, so the list is
-- just a tall thing on a tall page. That's one scrollbar instead of two nested
-- ones fighting over the mouse wheel.
local function rebuildNodeList(list)
    if not list then return end
    local db = NS.db
    if not db then return end

    for _, h in ipairs(headerPool) do h:Hide() end
    for _, r in ipairs(rowPool) do r:Hide() end

    -- A TWO-LEVEL tree: TYPE (Herbs, Mining, ...) and inside each, EXPANSION.
    -- Both fold, so you can drill "Herbs > Midnight" and see just those, and
    -- filter along either axis. Everything comes from NS.Species (the whole game,
    -- written down), so the list can never come up empty.
    local hIdx, rIdx, y = 0, 0, -4

    -- A collapsible header at indent x with the fold caret already prepended.
    local function header(text, x, collapsed, onToggle)
        hIdx = hIdx + 1
        local h = getHeader(list, hIdx)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", list, "TOPLEFT", x, y)
        h.text:SetText((collapsed and "|cffffd100+|r " or "|cffffd100-|r ") .. text)
        h:SetScript("OnClick", onToggle)
        h:Show()
        y = y - 18
    end

    for _, nType in ipairs(NS.NodeTypeOrder) do
        local species = NS.Species[nType]
        if species and next(species) then
            -- Bucket this type's species by expansion.
            local byExpac, expacs, total = {}, {}, 0
            for id, s in pairs(species) do
                local e = s.expac or -1
                local b = byExpac[e]
                if not b then b = {}; byExpac[e] = b; expacs[#expacs + 1] = e end
                b[#b + 1] = { id = id, name = s.name }
                total = total + 1
            end
            table.sort(expacs, function(a, b) return a > b end)   -- newest first

            local tKey = nType
            local tCollapsed = db.filterCollapsed[tKey]
            if tCollapsed == nil then tCollapsed = true end

            local c = NS.TypeColor(nType)
            header(("|cff%02x%02x%02x%s|r |cff888888(%d)|r"):format(
                math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255),
                NS.NodeTypeLabel[nType] or nType, total),
                0, tCollapsed,
                function() db.filterCollapsed[tKey] = not tCollapsed; rebuildNodeList(list) end)

            if not tCollapsed then
                for _, e in ipairs(expacs) do
                    local entries = byExpac[e]
                    table.sort(entries, function(a, b) return (a.name or "") < (b.name or "") end)

                    local eKey = nType .. ":" .. e
                    local eCollapsed = db.filterCollapsed[eKey]
                    if eCollapsed == nil then eCollapsed = true end

                    header(("%s |cff888888(%d)|r"):format(expacName(e), #entries),
                        14, eCollapsed,
                        function() db.filterCollapsed[eKey] = not eCollapsed; rebuildNodeList(list) end)

                    if not eCollapsed then
                        for _, sp in ipairs(entries) do
                            rIdx = rIdx + 1
                            local row = getRow(list, rIdx)
                            row:ClearAllPoints()
                            row:SetPoint("TOPLEFT", list, "TOPLEFT", 26, y)
                            row.text:SetText(sp.name or ("id " .. tostring(sp.id)))
                            row.dot:SetColorTexture(c[1], c[2], c[3], 1)

                            -- Checked = "tell me". Unchecked = "I know, don't care."
                            row.cb:SetChecked(db.nodeFilter[nType][sp.id] ~= false)
                            row.cb:SetScript("OnClick", function(self)
                                db.nodeFilter[nType][sp.id] = self:GetChecked() and nil or false
                            end)
                            row:Show()
                            y = y - 20
                        end
                    end
                end
            end
        end
    end

    -- The list is the tallest thing on the page as often as not, so the page's
    -- scroll range has to grow with it -- including when you fold an expansion
    -- and it suddenly shrinks under the scroll offset you were sitting at.
    list:SetHeight(math.max(1, -y + 8))
    if Options.UpdateHeight then Options.UpdateHeight() end
end

-- ---- the HUD's "what to track" list -----------------------------------------
--
-- Every minimap tracking type the client offers, live (NS.Hud.ListTracking), as a
-- grid of checkboxes. Gathering up front; everything else -- mailbox, auctioneer,
-- quest markers, the lot -- folded behind an expander, because that list is long
-- and you rarely want any of it on a gathering HUD. Rebuilt on demand so the
-- expander can reflow, exactly like the node filter list.
local trackCBPool = {}

local function getTrackCB(parent, i)
    local cb = trackCBPool[i]
    if not cb then
        cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        trackCBPool[i] = cb
    end
    return cb
end

-- ---- by expansion: the same gathering types, zone by zone -------------------
--
-- A grid: a row per gathering type, a column per expansion, ticked = shown in that
-- expansion's zones. It's how "mining in Midnight but not in Battle for Azeroth"
-- gets said. Writes db.zoneOff; the HUD's tracking and the cue both read it. Built
-- into the track list's container, from pools, because rebuildTrackList reflows.
local zoneGrid = { cells = {}, heads = {}, rows = {} }

local function zoneFont(pool, i, parent, template)
    local fs = pool[i]
    if not fs then
        fs = parent:CreateFontString(nil, "OVERLAY", template)
        pool[i] = fs
    end
    return fs
end

-- Lays the grid out from y downward and returns the y below it.
local function buildZoneGrid(container, y)
    local LABELW, COLW, ROWH = 90, 44, 22
    local db = NS.db

    for i, e in ipairs(NS.ExpansionOrder) do
        local head = zoneGrid.heads[i]
        if not head then
            head = CreateFrame("Frame", nil, container)
            head:SetSize(COLW, 16)
            head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            head.text:SetAllPoints()
            head:EnableMouse(true)
            head:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(expacName(self.expac))
                GameTooltip:Show()
            end)
            head:SetScript("OnLeave", GameTooltip_Hide)
            zoneGrid.heads[i] = head
        end
        head.expac = e
        head.text:SetText(NS.ExpansionShort[e])
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", container, "TOPLEFT", LABELW + (i - 1) * COLW, y)
        head:Show()
    end
    y = y - 18

    local n = 0
    for r, nType in ipairs(NS.NodeTypeOrder) do
        local label = zoneFont(zoneGrid.rows, r, container, "GameFontHighlightSmall")
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", container, "TOPLEFT", 4, y - 5)
        label:SetText(NS.NodeTypeLabel[nType] or nType)
        label:Show()

        for i, e in ipairs(NS.ExpansionOrder) do
            n = n + 1
            local cb = zoneGrid.cells[n]
            if not cb then
                cb = CreateFrame("CheckButton", nil, container, "UICheckButtonTemplate")
                cb:SetSize(20, 20)
                zoneGrid.cells[n] = cb
            end
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", container, "TOPLEFT", LABELW + (i - 1) * COLW + 12, y)
            local off = db.zoneOff[nType]
            cb:SetChecked(not (off and off[e]))
            cb:SetScript("OnClick", function(self)
                NS.Data.SetZoneOff(nType, e, not self:GetChecked())
            end)
            cb:Show()
        end
        y = y - ROWH
    end
    return y - 4
end

local function hideZoneGrid()
    for _, f in ipairs(zoneGrid.cells) do f:Hide() end
    for _, f in ipairs(zoneGrid.heads) do f:Hide() end
    for _, f in ipairs(zoneGrid.rows) do f:Hide() end
end

-- A fold header: "+ text" / "- text", reused across rebuilds.
local function foldButton(key, container, y, expanded, text, onClick)
    local ex = Options[key]
    if not ex then
        ex = CreateFrame("Button", nil, container)
        ex:SetSize(300, 18)
        ex.text = ex:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        ex.text:SetPoint("LEFT", 2, 0)
        ex:SetHighlightFontObject("GameFontHighlightSmall")
        Options[key] = ex
    end
    ex:SetParent(container)
    ex:ClearAllPoints()
    ex:SetPoint("TOPLEFT", container, "TOPLEFT", 0, y)
    ex.text:SetText((expanded and "|cffffd100-|r " or "|cffffd100+|r ")
        .. "|cff888888" .. text .. "|r")
    ex:SetScript("OnClick", onClick)
    ex:Show()
    return y - 22
end

function Options.rebuildTrackList()
    local container = Options.hudTrackList
    if not (container and NS.db and NS.Hud) then return end

    for _, cb in ipairs(trackCBPool) do cb:Hide() end

    local db = NS.db
    local gather, other = {}, {}
    for _, t in ipairs(NS.Hud.ListTracking()) do
        if t.cat then gather[#gather + 1] = t else other[#other + 1] = t end
    end

    local COLW, ROWH = 300, 24
    local idx, y, col = 0, 0, 0
    local function checkbox(t)
        idx = idx + 1
        local cb = getTrackCB(container, idx)
        cb:ClearAllPoints()
        cb:SetPoint("TOPLEFT", container, "TOPLEFT", col * COLW, y)
        cb.label:SetText(t.name)
        cb:SetChecked(NS.Hud.TrackWanted(t.key, t.cat) and true or false)
        cb:SetScript("OnClick", function(self)
            NS.Hud.SetTrackWanted(t.key, self:GetChecked())
        end)
        cb:Show()
        col = col + 1
        if col > 1 then col = 0; y = y - ROWH end
    end

    for _, t in ipairs(gather) do checkbox(t) end
    if col ~= 0 then col = 0; y = y - ROWH end        -- finish the row

    y = foldButton("zoneExpander", container, y, db.zoneExpanded, "By expansion",
        function()
            db.zoneExpanded = not db.zoneExpanded
            Options.rebuildTrackList()
        end)
    hideZoneGrid()
    if db.zoneExpanded then y = buildZoneGrid(container, y) end

    if #other > 0 then
        local expanded = db.hudTrackExpanded
        y = foldButton("hudExpander", container, y, expanded,
            "Everything else (" .. #other .. ")",
            function()
                db.hudTrackExpanded = not db.hudTrackExpanded
                Options.rebuildTrackList()
            end)

        if expanded then
            for _, t in ipairs(other) do checkbox(t) end
            if col ~= 0 then col = 0; y = y - ROWH end
        end
    elseif Options.hudExpander then
        Options.hudExpander:Hide()
    end

    container:SetHeight(math.max(1, -y))
    if Options.hudContent then
        Options.hudContent:SetHeight((Options.hudTrackTop or 300) + math.max(1, -y) + 30)
        if Options.hudUpdateScroll then Options.hudUpdateScroll() end
    end
end

-- ---- the page ---------------------------------------------------------------

local CONTENT_W  = 660    -- the width the three columns were drawn for
local SLIDER_LEAD = 14    -- headroom for a slider's title, which sits above its frame

-- Every control across BOTH pages lives here, so Refresh can repaint them all in
-- one pass no matter which page they're on.
local controls = {}

-- ---------------------------------------------------------------------------
-- One scrollable page, built by hand.
--
-- Settings hands us a canvas of ITS choosing, and our columns are often taller
-- than it -- so each page is a scroll child of a height we compute, and the canvas
-- is a window onto it. The scrollbar is a plain Slider with a colored thumb: a
-- dozen lines that no patch can break by rearranging a template.
--
-- Returns the panel and its content frame. Each panel carries its own UpdateScroll.
-- ---------------------------------------------------------------------------
local function makeScrollPage(frameName, subtitleText)
    local p = CreateFrame("Frame", frameName, UIParent)
    p:SetSize(CONTENT_W, 460)   -- placeholder; Settings stretches us to its canvas
    p:Hide()
    p.name = frameName

    local scroll = CreateFrame("ScrollFrame", nil, p)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -16, 0)

    local bar = CreateFrame("Slider", nil, p)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(8)
    bar:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -8)
    bar:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -4, 8)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetValue(0)

    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(bar)
    track:SetColorTexture(1, 1, 1, 0.05)

    bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = bar:GetThumbTexture()
    thumb:SetSize(8, 40)
    thumb:SetColorTexture(0.6, 0.6, 0.6, 0.7)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 460)
    scroll:SetScrollChild(content)

    bar:SetScript("OnValueChanged", function(_, v) scroll:SetVerticalScroll(v) end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        bar:SetValue(bar:GetValue() - delta * 40)
    end)

    function p.UpdateScroll()
        local range = math.max(0, content:GetHeight() - scroll:GetHeight())
        bar:SetMinMaxValues(0, range)
        bar:SetShown(range > 0)
        bar:SetValue(math.min(bar:GetValue(), range))
        scroll:SetVerticalScroll(bar:GetValue())
    end
    scroll:SetScript("OnSizeChanged", function() p.UpdateScroll() end)

    local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Eyes Up")

    local subtitle = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetText(subtitleText or "Watch the world, not the minimap.")

    p.content = content
    return p, content
end

-- ===========================================================================
-- PAGE 1: the heads-up display. The flagship, so it's the page you land on.
-- ===========================================================================
local function buildHudPage()
    local p, content = makeScrollPage("EyesUpOptionsHUD",
        "Your minimap's own tracking blips, moved to the middle of the screen.")

    -- Two columns: what the HUD DOES (left), and what it TRACKS plus its dials
    -- (right). Every knob lives here now -- nothing hides behind a slash command.

    -- ---- left column: the switches ----
    --
    -- SHORT LABELS, ALMOST NO PROSE. This page used to explain itself: every tickbox
    -- carried two or three lines on why the setting exists and how it works
    -- underneath. All of it was true and none of it was wanted -- a settings page is
    -- read while somebody is looking for one switch, not studied. The reasoning lives
    -- in the source and in the README, where it belongs.
    --
    -- A note survives only where the CONSEQUENCE would surprise you and the label
    -- can't carry it. Two of them do. Not one is about how anything works.
    local L = CreateFrame("Frame", nil, content)
    L:SetPoint("TOPLEFT", 16, -60)
    L:SetWidth(300)

    local ly = 0
    local function placeL(c, h)
        if c.isSlider then ly = ly - SLIDER_LEAD end
        c:SetPoint("TOPLEFT", L, "TOPLEFT", 0, ly)
        ly = ly - (h or 26)
        controls[#controls + 1] = c
    end
    local function noteL(text, gap, indent)
        local fs = L:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", L, "TOPLEFT", indent or 6, ly)
        fs:SetWidth(290 - (indent or 6))
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        ly = ly - (gap or 30)
    end

    local function headerL(text)
        local fs = L:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", L, "TOPLEFT", 0, ly)
        fs:SetText(text)
        ly = ly - 18
    end

    headerL("The HUD")
    placeL(makeCheck(L, "Show the heads-up display",
        function() return NS.db.hudEnabled end,
        function(v) NS.Hud.SetEnabled(v) end))
    placeL(makeCheck(L, "Rotate to my facing", function() return NS.db.hudRotate end,
        function(v) NS.db.hudRotate = v; NS.Hud.ApplyLook() end))
    placeL(makeCheck(L, "Blip tooltips on hover",
        function() return NS.db.hudTooltips end,
        function(v) NS.db.hudTooltips = v; NS.Hud.ApplyLook() end))
    noteL("The HUD catches your mouse while this is on.", 26)

    ly = ly - 6
    headerL("Step aside")
    -- These two headers are the only labels on the page that name a THING rather
    -- than describe one, so each gets a line saying what it is. One line, and about
    -- what you'd see -- not a third go at explaining the addon.
    noteL("When the HUD should drop out of the way and give your minimap back.", 22)
    placeL(makeCheck(L, "In cities and inns", function() return NS.db.hudHideInCity end,
        function(v) NS.db.hudHideInCity = v; NS.Hud.Refresh() end))
    placeL(makeCheck(L, "In dungeons and raids",
        function() return NS.db.hudHideInDungeons end,
        function(v) NS.db.hudHideInDungeons = v; NS.Hud.Refresh() end))
    placeL(makeCheck(L, "While I'm fighting",
        function() return NS.db.hudHideInCombat end,
        function(v)
            NS.db.hudHideInCombat = v
            -- Ticking it mid-fight should mean now, not next fight.
            if NS.Hud.SetCombatHidden then
                NS.Hud.SetCombatHidden(v and InCombatLockdown and InCombatLockdown() and true or false)
            end
        end))

    ly = ly - 6
    headerL("The corner")
    noteL("The spot your minimap used to sit in, now the blips have it.", 22)
    placeL(makeCheck(L, "Show a map in the corner", function() return NS.db.cornerMap end,
        function(v)
            NS.db.cornerMap = v
            if NS.Hud.IsActive() then
                if v then NS.Corner.Enable() else NS.Corner.Disable() end
            end
        end))
    placeL(makeCheck(L, "Round it off",
        function() return (NS.db.cornerShape or "circle") ~= "square" end,
        function(v)
            NS.db.cornerShape = v and "circle" or "square"
            if NS.Corner then NS.Corner.ApplyShape() end
        end))
    -- "Frame it like the minimap" lives in the right column instead, next to the
    -- slider that sizes it. A tickbox and the dial it governs, three inches apart in
    -- different columns, is how you get someone turning the frame off because they
    -- couldn't find how to shrink it.

    ly = ly - 6
    headerL("Settings")
    placeL(makeCheck(L, "Share settings across all my characters",
        function() return NS.SettingsAreShared and NS.SettingsAreShared() end,
        function(v) if NS.SetSettingsShared then NS.SetSettingsShared(v) end end))
    noteL("Reloads your interface. Nothing is lost.", 26)
    placeL(makeCheck(L, "Leave the minimap alone if another addon runs it",
        function() return NS.db.hudRespectOtherAddons end,
        function(v)
            NS.db.hudRespectOtherAddons = v
            -- Ticking it back on re-arms the question, same as /eu compat on.
            if v then NS.db.hudCompatAsked = nil end
        end))

    -- ---- right column: what to track, and the dials ----
    local R = CreateFrame("Frame", nil, content)
    R:SetPoint("TOPLEFT", 336, -60)
    R:SetWidth(300)

    local ry = 0
    local function placeR(c, h, indent)
        if c.isSlider then ry = ry - SLIDER_LEAD end
        c:SetPoint("TOPLEFT", R, "TOPLEFT", indent or 0, ry)
        ry = ry - (h or 26)
        controls[#controls + 1] = c
    end
    local function noteR(text, gap)
        local fs = R:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", R, "TOPLEFT", 6, ry)
        fs:SetWidth(284)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        ry = ry - (gap or 30)
    end
    local function headerR(text)
        local fs = R:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", R, "TOPLEFT", 0, ry)
        fs:SetText(text)
        ry = ry - 18
    end

    headerR("Size & place")
    placeR(makeSlider(R, "HUD size", 150, 600, 10,
        function() return NS.db.hudSize end,
        function(v) NS.db.hudSize = v; NS.Hud.ApplyLook() end, "%.0f px"), 44)
    -- Zoom IS range on a minimap; 0 is the widest view and the furthest sight, which
    -- is why the label leads with the yards rather than the zoom level.
    placeR(makeSlider(R, "Zoom in (0 sees furthest)", 0, 5, 1,
        function() return NS.db.hudZoom end,
        function(v) NS.db.hudZoom = v; NS.Hud.ApplyLook() end, "%.0f"), 44)

    local moveBtn = CreateFrame("Button", nil, R, "UIPanelButtonTemplate")
    moveBtn:SetSize(130, 22)
    moveBtn:SetScript("OnClick", function()
        NS.Hud.ToggleLocked()
        Options.Refresh()
    end)
    placeR(moveBtn, 26)

    -- Always live, HUD up or down. It writes the stored position and nothing else;
    -- placeMinimap only ever runs while the HUD is up, so with the HUD down this
    -- tidies where it'll come back to and never touches the corner minimap.
    local centreBtn = CreateFrame("Button", nil, R, "UIPanelButtonTemplate")
    centreBtn:SetSize(140, 22)
    centreBtn:SetPoint("LEFT", moveBtn, "RIGHT", 8, 0)
    centreBtn:SetText("Snap back to centre")
    centreBtn:SetScript("OnClick", function()
        NS.Hud.ResetPosition()
        Options.Refresh()
    end)

    local posText = R:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    posText:SetPoint("TOPLEFT", R, "TOPLEFT", 6, ry)
    posText:SetWidth(284)
    posText:SetJustifyH("LEFT")
    ry = ry - 26

    -- The button is also the state, so there's nothing to keep in sync -- same
    -- argument as makePriority above.
    moveBtn.Refresh = function()
        local locked = NS.Hud.IsLocked()
        moveBtn:SetText(locked and "Unlock & drag" or "Lock it here")
        posText:SetFormattedText(locked and "%d, %d from the middle"
            or "|cffffcc00Drag the circle, then lock it.|r  (%d, %d)",
            NS.db.hudX or 0, NS.db.hudY or 0)
    end
    controls[#controls + 1] = moveBtn

    -- ---- the blips ----------------------------------------------------------
    ry = ry - 10
    headerR("The blips")

    -- ONE DIAL, because one of them works.
    --
    -- The disc-behind, its colour, the tint and its colour were all here and are all
    -- gone. So are Map opacity and Range ring, which work fine and are simply not
    -- things anyone needs: the map wants to be invisible (that's the addon) and the
    -- ring is off. Every one of them is still reachable from a slash command for
    -- diagnosis -- the same place the masks and the texture sweep live -- because
    -- "useful when something is broken" is not the same as "belongs on this page".
    placeR(makeSlider(R, "Blip size", 0.5, 3, 0.1,
        function() return NS.db.hudBlipScale or 1 end,
        function(v) NS.Hud.SetBlipScale(v) end, "%.1fx"), 44)

    ry = ry - 10
    headerR("The corner map")
    placeR(makeSlider(R, "Zoom", 0.2, 1, 0.05,
        function() return NS.db.cornerZoom end,
        function(v) NS.db.cornerZoom = v; if NS.Corner then NS.Corner.ApplyLook() end end), 44)
    -- Floored at 0.1, not 0 -- an invisible map reads as a broken addon, and there's
    -- already a tickbox for "no corner map at all".
    placeR(makeSlider(R, "Opacity", 0.1, 1, 0.05,
        function() return NS.db.cornerAlpha or 1 end,
        function(v) NS.db.cornerAlpha = v; if NS.Corner then NS.Corner.ApplyLook() end end), 44)
    placeR(makeSlider(R, "Map size inside the frame", 0.6, 1, 0.01,
        function() return NS.db.cornerMapScale or 1 end,
        function(v) NS.db.cornerMapScale = v; if NS.Corner then NS.Corner.ApplyShape(); NS.Corner.ApplyLook() end end,
        "%.2f"), 44)

    placeR(makeCheck(R, "Frame it like the minimap",
        function() return NS.db.cornerBorder ~= false end,
        function(v)
            NS.db.cornerBorder = v
            if NS.Corner then NS.Corner.ApplyShape() end
        end))
    -- This tickbox governs somebody else's artwork now, not just ours: with a
    -- minimap addon installed, unticking takes ITS border away too. Unsaid, that
    -- reads as Eyes Up having broken the skin.
    noteR("Wears your minimap addon's border if you have one, a gold ring if not. "
        .. "Unticking leaves the corner bare either way.", 34)

    -- Starts wherever the art itself says, so the slider's handle is where the frame
    -- actually is rather than at some number we picked. See Corner.BorderScale.
    placeR(makeSlider(R, "Frame size", 0.6, 1.6, 0.01,
        function()
            return NS.db.cornerBorderScale
                or (NS.Corner and NS.Corner.BorderScale and NS.Corner.BorderScale()) or 1.09
        end,
        function(v) NS.db.cornerBorderScale = v; if NS.Corner then NS.Corner.ApplyShape() end end,
        "%.2f"), 44)

    -- GONE: "Soft edge (fade at the rim)", which flipped hudMask between "vignette"
    -- and "clear". Neither position works any more. The mask is a GATE on 12.1 --
    -- wherever it's transparent there are no blips either -- so a rim that fades to
    -- nothing can only ever be a hard cut at whatever alpha crosses the threshold,
    -- and "clear" blanks the HUD completely. A checkbox with one broken setting and
    -- one catastrophic one is worse than no checkbox.
    --
    -- The masks are still reachable from /eu hud mask for diagnosis. They just
    -- aren't something to hand somebody from an options page.

    L:SetHeight(math.max(1, -ly))
    R:SetHeight(math.max(1, -ry))
    local colBottom = 60 + math.max(-ly, -ry)   -- 60 = the columns' top offset

    -- ---- full width, below the columns: WHAT TO TRACK -----------------------
    -- The whole minimap tracking list, live. Master toggle, then a grid of every
    -- type; gathering shown, the rest folded. It's here at the bottom (not in a
    -- column) so the expander can grow the page without shoving anything sideways.
    local tTop = colBottom + 22

    local tHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tHeader:SetPoint("TOPLEFT", 16, -tTop)
    tHeader:SetText("What to track")

    local master = makeCheck(content, "Let Eyes Up choose what my minimap tracks",
        function() return NS.db.hudManageTracking end,
        function(v)
            NS.db.hudManageTracking = v
            if NS.Hud.IsActive() then NS.Hud.Disable(); NS.Hud.Enable() end
        end)
    master:SetPoint("TOPLEFT", 16, -(tTop + 20))
    controls[#controls + 1] = master

    local mnote = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    mnote:SetPoint("TOPLEFT", 22, -(tTop + 44))
    mnote:SetWidth(600)
    mnote:SetJustifyH("LEFT")
    mnote:SetText("Ticked shows, unticked hides, while the HUD is up.")

    local trackList = CreateFrame("Frame", nil, content)
    trackList:SetPoint("TOPLEFT", 16, -(tTop + 68))
    trackList:SetSize(620, 1)      -- rebuildTrackList grows it

    Options.hudTrackList    = trackList
    Options.hudTrackTop     = tTop + 68
    Options.hudContent      = content
    Options.hudUpdateScroll = p.UpdateScroll

    Options.rebuildTrackList()

    -- Repaint this page's controls to current state whenever Settings shows it.
    p:SetScript("OnShow", function() Options.Refresh() end)
    p.OnRefresh = function() Options.Refresh() end
    p.OnCommit  = function() end
    p.OnDefault = function() end

    return p
end

-- ===========================================================================
-- PAGE 2: the cue, node types, and filters. A subcategory under the HUD page.
-- ===========================================================================
local function buildCuePage()
    local p, content = makeScrollPage("EyesUpOptionsCue",
        "The center-screen icon, node types, and the filter list.")

    -- What IS the cue? One line, for someone arriving from the HUD page. The
    -- rest -- how far it reaches, why guesses are faint -- is in the README and
    -- in the note under "Show guesses", where it's needed.
    local intro = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 16, -54)
    intro:SetWidth(624)
    intro:SetJustifyH("LEFT")
    intro:SetText("A small icon near the middle of your screen that points at the "
        .. "nearest node you want. Runs with or without the HUD.")

    -- ---- column 1: the cue and its sound ------------------------------------
    local L = CreateFrame("Frame", nil, content)
    L:SetPoint("TOPLEFT", 16, -88)
    L:SetWidth(220)

    local y = 0
    local function place(c, h)
        if c.isSlider then y = y - SLIDER_LEAD end
        c:SetPoint("TOPLEFT", L, "TOPLEFT", 0, y)
        y = y - (h or 26)
        controls[#controls + 1] = c
    end

    local displayLabel = L:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    displayLabel:SetPoint("TOPLEFT", L, "TOPLEFT", 0, y)
    displayLabel:SetText("The cue")
    y = y - 20

    -- The one setting that decides what the CUE is: may it point at things it
    -- isn't sure are there? Off, every cue is real (but reaches ~15-25yd). On, you
    -- get more warning, most of it wrong (drawn faint, never a sound). No third
    -- answer -- that's the shape of the API, not a choice. See Live.lua.
    place(makeCheck(L, "Show guesses",
        function() return NS.db.showGuesses end,
        function(v) NS.db.showGuesses = v end))

    local gnote = L:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    gnote:SetPoint("TOPLEFT", L, "TOPLEFT", 6, y)
    gnote:SetWidth(210)
    gnote:SetJustifyH("LEFT")
    -- The one setting on either page where the short version would mislead: "show
    -- guesses" sounds like more of a good thing, and it is mostly wrong on purpose.
    -- Two lines, both about what you'll SEE rather than how any of it works.
    gnote:SetText("Off: only nodes that are really there, within ~15-25 yd.\n"
                .. "On: also places a node has been before. Most won't be there.")
    y = y - 62

    y = y - 4
    place(makeCheck(L, "Enabled",
        function() return NS.db.enabled end,
        function(v) NS.db.enabled = v end))
    place(makeCheck(L, "Lock position (uncheck to drag)",
        function() return NS.db.locked end,
        function(v) NS.db.locked = v end))
    place(makeCheck(L, "Remember nodes as I gather",
        function() return NS.db.recordGathers end,
        function(v) NS.db.recordGathers = v end))

    y = y - 6
    place(makeCheck(L, "Direction arrow",
        function() return NS.db.cueShowArrow end,
        function(v) NS.db.cueShowArrow = v end), 26)
    place(makeCheck(L, "Show the node's name above the icon",
        function() return NS.db.cueShowName end,
        function(v) NS.db.cueShowName = v end), 26)
    place(makeCheck(L, "Square icon",
        function() return NS.db.cueSquareIcon end,
        function(v) NS.db.cueSquareIcon = v end), 26)
    place(makeCheck(L, "Color border and arrow by type",
        function() return NS.db.cueBorderTypeColor end,
        function(v) NS.db.cueBorderTypeColor = v end), 26)
    -- Icon source: the dropped item, the profession symbol, or your own art. See
    -- Cue.applyIcon. ("My own art" reads from textures/ -- and WoW gives Lua no way
    -- to check a texture loaded, so a blank square there is always the file itself:
    -- missing, misnamed, wrong case, or not a power of two.)
    local iconLbl = L:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconLbl:SetPoint("TOPLEFT", L, "TOPLEFT", 0, y)
    iconLbl:SetText("Cue icon shows:")
    y = y - 18
    place(makeDropdown(L, 200, {
        { value = "item",       label = "The item it gives (ore, herb...)" },
        { value = "profession", label = "Profession symbol (pickaxe...)" },
        { value = "custom",     label = "My own art (textures/)" },
    },
        function() return NS.db.iconStyle or "item" end,
        function(v) NS.db.iconStyle = v; Options.SyncLayout() end), 30)

    y = y - 6
    local soundLabel = L:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    soundLabel:SetPoint("TOPLEFT", L, "TOPLEFT", 0, y)
    soundLabel:SetText("Sound")
    y = y - 20

    place(makeCheck(L, "Tick when something new turns up",
        function() return NS.db.soundEnabled end,
        function(v) NS.db.soundEnabled = v end))
    place(makeSlider(L, "Tick cooldown (sec)", 1, 30, 1,
        function() return NS.db.soundCooldown end,
        function(v) NS.db.soundCooldown = v end, "%.0f"), 44)

    -- ---- column 2: what it looks like ---------------------------------------
    local M = CreateFrame("Frame", nil, content)
    M:SetPoint("TOPLEFT", 250, -88)
    M:SetWidth(200)

    local my = 0
    local function placeM(c, h, group)
        if c.isSlider then my = my - SLIDER_LEAD end
        c:SetPoint("TOPLEFT", M, "TOPLEFT", 0, my)
        my = my - (h or 26)
        controls[#controls + 1] = c
        if group then group[#group + 1] = c end
    end

    local typesLabel = M:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    typesLabel:SetPoint("TOPLEFT", M, "TOPLEFT", 0, my)
    typesLabel:SetText("Node types")
    my = my - 16

    local typesHint = M:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    typesHint:SetPoint("TOPLEFT", M, "TOPLEFT", 0, my)
    typesHint:SetText("show / color / priority")
    my = my - 18

    -- On/off, a color, and how much you care.
    --
    -- The color isn't decoration: it's the radar's blip, the cue's fallback glyph,
    -- and the cue's border, all at once. The priority isn't a filter: it's the
    -- thumb on the scale when two things are in range and only one can have the
    -- icon (see NS.Priority).
    for _, nType in ipairs(NS.NodeTypeOrder) do
        local rowY = my
        placeM(makeCheck(M, NS.NodeTypeLabel[nType],
            function() return NS.db.typeEnabled[nType] end,
            function(v) NS.db.typeEnabled[nType] = v end))

        local sw = makeColorSwatch(M,
            function() return NS.TypeColor(nType) end,
            function(r, g, bl) NS.db.typeColor[nType] = { r, g, bl } end)
        sw:SetPoint("TOPLEFT", M, "TOPLEFT", 122, rowY - 4)
        controls[#controls + 1] = sw

        local pr = makePriority(M, nType)
        pr:SetPoint("TOPLEFT", M, "TOPLEFT", 144, rowY - 4)
        controls[#controls + 1] = pr
    end

    my = my - 6
    local resetColors = CreateFrame("Button", nil, M, "UIPanelButtonTemplate")
    resetColors:SetSize(120, 20)
    resetColors:SetPoint("TOPLEFT", M, "TOPLEFT", 0, my)
    resetColors:SetText("Reset colors")
    resetColors:SetScript("OnClick", function()
        for t, c in pairs(NS.NodeTypeColor) do
            NS.db.typeColor[t] = { c[1], c[2], c[3] }
        end
        Options.SyncLayout()
        Options.Refresh()
    end)
    my = my - 34

    -- One is the default and the point of the addon. Two or three is for farming
    -- loops, when a bit of peripheral awareness earns its keep. Note the focus
    -- lock overrides this: get close to something and it's the only thing shown,
    -- whatever number you picked.
    placeM(makeSlider(M, "Icons at once", 1, 3, 1,
        function() return NS.db.cueCount end,
        function(v) NS.db.cueCount = v end, "%.0f"), 44)
    placeM(makeSlider(M, "Cue size (px)", 20, 80, 2,
        function() return NS.db.cueSize end,
        function(v) NS.db.cueSize = v end, "%.0f"), 44)
    placeM(makeSlider(M, "Arrow size", 0.3, 1.2, 0.05,
        function() return NS.db.cueArrowScale end,
        function(v) NS.db.cueArrowScale = v end), 44)
    placeM(makeSlider(M, "Border thickness", 0, 6, 1,
        function() return NS.db.cueBorderSize end,
        function(v) NS.db.cueBorderSize = v end, "%.0fpx"), 44)
    placeM(makeSlider(M, "Active opacity", 0, 1, 0.01,
        function() return NS.db.activeAlpha end,
        function(v) NS.db.activeAlpha = v end), 44)
    -- One pair of sliders, in yards, always. There used to be two pairs and a fork
    -- on NS.HasHBD -- a "zone %" slider for players without HereBeDragons, because
    -- the addon didn't know how big a zone was. It does now (Data.MapSize), so a
    -- yard is a yard for everyone and the fork is gone.
    placeM(makeSlider(M, "Detection (yards)", 20, 200, 5,
        function() return NS.db.detectionYards end,
        function(v) NS.db.detectionYards = v end, "%.0f"), 44)
    placeM(makeSlider(M, "Focus lock (yards)", 0, 60, 5,
        function() return NS.db.focusYards end,
        function(v) NS.db.focusYards = v end, "%.0f"), 44)

    -- How long a node you picked stays quiet, and how faint the nodes we're only
    -- guessing about are drawn. NS.defaults explains why both of these exist.
    placeM(makeSlider(M, "Hush gathered for (min)", 0, 30, 1,
        function() return NS.db.respawnMinutes end,
        function(v) NS.db.respawnMinutes = v end, "%.0f"), 44)
    placeM(makeSlider(M, "Unconfirmed opacity", 0.2, 1, 0.05,
        function() return NS.db.unconfirmedAlpha end,
        function(v) NS.db.unconfirmedAlpha = v end), 44)

    -- The columns are the only things that know how tall they ended up, so they
    -- say so here rather than us guessing a page height and getting it wrong the
    -- next time a slider is added.
    L:SetHeight(math.max(1, -y))
    M:SetHeight(math.max(1, -my))

    local hint = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", L, "BOTTOMLEFT", 0, -12)
    hint:SetText("Distances are true yards. For scale, your minimap shows about 100.")

    -- ---- column 3: the things you've found ----------------------------------
    local Rlabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Rlabel:SetPoint("TOPLEFT", 470, -90)
    Rlabel:SetText("Node filters")

    local list = CreateFrame("Frame", nil, content)
    list:SetPoint("TOPLEFT", 470, -108)
    list:SetSize(170, 1)      -- rebuildNodeList grows it
    Options.list = list

    -- The filter list lives on THIS page, so its scroll bookkeeping points here.
    -- The page is as tall as its tallest column; the list moves, so recompute on
    -- every rebuild rather than measuring once. (88 = where the columns start,
    -- below the title, subtitle and the intro paragraph.)
    local COL_TOP = 88
    local staticH = math.max(COL_TOP + (-y) + 34, COL_TOP + (-my))
    function Options.UpdateHeight()
        local h = math.max(staticH, COL_TOP + 20 + list:GetHeight())
        content:SetHeight(h + 20)
        p.UpdateScroll()
    end

    -- Repaint whenever Settings shows us. We write every setting through the
    -- moment it's touched, so commit and default have nothing left to do.
    p:SetScript("OnShow", function() Options.Refresh() end)
    p.OnRefresh = function() Options.Refresh() end
    p.OnCommit  = function() end
    p.OnDefault = function() end

    return p
end

-- ===========================================================================
-- PAGE 3: the minimap button bar. See IconBar.lua.
--
-- One column. Everything under the first tickbox only means something while the
-- bar is on, so it's hidden while it's off rather than greyed out.
-- ===========================================================================
local function buildBarPage()
    local p, content = makeScrollPage("EyesUpOptionsBar",
        "Your addons' minimap buttons, on one bar you can fold away.")

    local C = CreateFrame("Frame", nil, content)
    C:SetPoint("TOPLEFT", 16, -60)
    C:SetWidth(320)

    local y = 0
    local onlyWhenOn = {}
    local function place(c, h, hideable)
        if c.isSlider then y = y - SLIDER_LEAD end
        c:SetPoint("TOPLEFT", C, "TOPLEFT", 0, y)
        y = y - (h or 26)
        controls[#controls + 1] = c
        if hideable ~= false then onlyWhenOn[#onlyWhenOn + 1] = c end
    end
    -- Label on the left, control on the right, both on one line.
    --
    -- The control starts at a FIXED COLUMN rather than just after its own label,
    -- so the rows line up down the page instead of stepping in and out with the
    -- length of each word. The row is what gets placed and what gets hidden; the
    -- control rides inside it and hands its Refresh up, because the page's
    -- refresh walks the things it placed.
    local LABEL_COL = 96
    local function placeInline(text, control, h)
        local row = CreateFrame("Frame", nil, C)
        row:SetSize(300, 22)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", 0, 0)
        fs:SetText(text)
        control:SetParent(row)
        control:ClearAllPoints()
        control:SetPoint("LEFT", row, "LEFT", LABEL_COL, 0)
        row.Refresh = control.Refresh
        place(row, h or 26)
        return row
    end

    -- A group heading, for the two blocks of appearance settings below.
    local function heading(text)
        y = y - 6
        local fs = C:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", C, "TOPLEFT", 0, y)
        fs:SetText(text)
        y = y - 20
        onlyWhenOn[#onlyWhenOn + 1] = fs
        return fs
    end

    local function note(text, gap)
        local fs = C:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", C, "TOPLEFT", 6, y)
        fs:SetWidth(300)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        y = y - (gap or 30)
        return fs
    end

    place(makeCheck(C, "Gather minimap buttons into a bar",
        function() return NS.db.iconBar end,
        function(v)
            NS.IconBar.SetEnabled(v)
            -- The count is only right once the bar has looked.
            C_Timer.After(0.1, Options.Refresh)
        end), 26, false)

    -- What's on the bar right now, or why there's nothing on it.
    local status = note("", 30)
    local statusHolder = { Refresh = function()
        if not NS.db.iconBar then
            status:SetText("Off. Your buttons stay around the minimap.")
            return
        end
        local n = NS.IconBar.Count()
        if n > 0 then
            status:SetText(("%d button%s on the bar. Click the eye to fold it away, "
                .. "right-click it for these settings."):format(n, n == 1 and "" or "s"))
        elseif NS.IconBar.OthersHolding() then
            status:SetText("|cffffcc00Another addon is holding your minimap buttons.|r "
                .. "Turn it off and /reload.")
        else
            status:SetText("No addon buttons found yet.")
        end
    end }
    controls[#controls + 1] = statusHolder

    y = y - 4
    place(makeCheck(C, "Lock the bar",
        function() return NS.db.iconBarLocked end,
        function(v) NS.db.iconBarLocked = v end))
    place(makeSlider(C, "Button size", 20, 40, 1,
        function() return NS.db.iconBarSize or 28 end,
        function(v) NS.db.iconBarSize = v; NS.IconBar.Layout() end, "%.0f px"), 44)
    place(makeSlider(C, "Buttons per row", 1, 12, 1,
        function() return NS.db.iconBarPerRow or 6 end,
        function(v) NS.db.iconBarPerRow = v; NS.IconBar.Layout() end, "%.0f"), 44)

    placeInline("Grows", makeDropdown(C, 140, {
        { value = "LEFT",  label = "Left" },
        { value = "RIGHT", label = "Right" },
        { value = "DOWN",  label = "Down" },
        { value = "UP",    label = "Up" },
    },
        function() return NS.db.iconBarGrow or "LEFT" end,
        function(v) NS.db.iconBarGrow = v; NS.IconBar.Layout() end), 28)

    -- ---- how it looks ---------------------------------------------------
    -- All of this writes through and repaints on the spot. ApplySkin is a colour,
    -- an alpha and a texture path on frames we own, so it is safe in combat and
    -- safe to call on every movement of the colour wheel.
    --
    -- A swatch carries no label of its own, so every one of them rides in a row
    -- with one -- which is also what lines them up with the two dropdowns.
    local function swatchRow(label, key)
        return placeInline(label, makeColorSwatch(C,
            function() return NS.db[key] or NS.defaults[key] end,
            function(r, g, b) NS.db[key] = { r, g, b } end,
            function() NS.IconBar.ApplySkin() end), 24)
    end

    heading("Panel")
    swatchRow("Color", "iconBarColor")
    place(makeSlider(C, "Opacity", 0, 100, 5,
        function() return math.floor((NS.db.iconBarAlpha or 0.94) * 100 + 0.5) end,
        function(v) NS.db.iconBarAlpha = v / 100; NS.IconBar.ApplySkin() end, "%.0f%%"), 44)

    local borderCheck = makeCheck(C, "Show a border",
        function() return NS.db.iconBarBorder ~= false end,
        function(v) NS.db.iconBarBorder = v; NS.IconBar.ApplySkin() end)
    place(borderCheck)

    heading("Icon")
    local iconOpts = {}
    for _, e in ipairs(NS.IconBarIcons) do
        iconOpts[#iconOpts + 1] = { value = e.key, label = e.label }
    end
    placeInline("Shape", makeDropdown(C, 140, iconOpts,
        function() return NS.db.iconBarIcon or "eye" end,
        function(v) NS.db.iconBarIcon = v; NS.IconBar.ApplySkin() end), 28)
    swatchRow("Color", "iconBarIconColor")
    swatchRow("Background", "iconBarIconBg")

    local resetBtn = CreateFrame("Button", nil, C, "UIPanelButtonTemplate")
    resetBtn:SetSize(170, 22)
    resetBtn:SetText("Put it under the minimap")
    resetBtn:SetScript("OnClick", function() NS.IconBar.ResetPosition() end)
    place(resetBtn, 26)

    -- Hidden, not greyed, while the bar is off: none of it can do anything then.
    controls[#controls + 1] = { Refresh = function()
        local on = NS.db.iconBar and true or false
        for _, c in ipairs(onlyWhenOn) do c:SetShown(on) end
        -- And hidden on a client with no BackdropTemplate, which has no edge to
        -- draw at all. A tickbox for something that cannot happen here is worse
        -- than no tickbox: it reads as a setting that doesn't work.
        if on and NS.IconBar.CanBorder and not NS.IconBar.CanBorder() then
            borderCheck:Hide()
        end
    end }

    C:SetHeight(math.max(1, -y))
    content:SetHeight(60 + (-y) + 20)

    p:SetScript("OnShow", function() Options.Refresh(); p.UpdateScroll() end)
    p.OnRefresh = function() Options.Refresh() end
    p.OnCommit  = function() end
    p.OnDefault = function() end

    return p
end

-- ---- getting listed in the Settings menu ------------------------------------

-- Called once from Core at PLAYER_LOGIN -- not lazily -- so the page is in the
-- list before anyone goes looking for it.
function Options.Init()
    if NS.settingsCategory then return end

    -- Two pages. Build the cue page FIRST -- it owns Options.list and
    -- Options.UpdateHeight, which Refresh needs whichever page is showing.
    local cuePage = buildCuePage()
    local hudPage = buildHudPage()
    local barPage = buildBarPage()

    if not (Settings and Settings.RegisterCanvasLayoutCategory
            and Settings.RegisterAddOnCategory) then
        -- No Settings API? Then we simply have no options page. We do not
        -- explode at load. Every Settings.* call in this file is guarded for
        -- exactly this reason.
        Options.unavailable = true
        return
    end

    -- The HUD is the flagship, so it's the page you land on. The cue and its
    -- filters hang off it as a subcategory -- one click away, clearly labelled,
    -- and no longer jumbled together with the HUD settings on one confusing page.
    local category = Settings.RegisterCanvasLayoutCategory(hudPage, "Eyes Up")
    Settings.RegisterAddOnCategory(category)

    if Settings.RegisterCanvasLayoutSubcategory then
        Settings.RegisterCanvasLayoutSubcategory(category, cuePage, "Cue & filters")
        local barCat = Settings.RegisterCanvasLayoutSubcategory(category, barPage, "Minimap buttons")
        NS.barCategoryID = barCat and ((barCat.GetID and barCat:GetID()) or barCat.ID)
    end

    NS.settingsCategory   = category
    -- 12.0 stopped letting us set category.ID ourselves, so read it back.
    NS.settingsCategoryID = (category.GetID and category:GetID()) or category.ID
end

-- Open Escape → Options → AddOns → Eyes Up, or one of its pages by ID.
function Options.Open(id)
    -- Only a number is a page. The slash handler calls this bare, and anything
    -- else that hands us arguments isn't asking for a page.
    if type(id) ~= "number" then id = NS.settingsCategoryID end
    if Options.unavailable or not id then
        NS.Print("this client has no Settings API, so there's no options page. Sorry.")
        return
    end
    if InCombatLockdown() then
        NS.Print("not in combat. Options can wait; that thing hitting you can't.")
        return
    end
    if C_SettingsUtil and C_SettingsUtil.OpenSettingsPanel then
        C_SettingsUtil.OpenSettingsPanel(id)                      -- 12.0+
    elseif Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(id)                               -- 10.0–11.x
    end
end

-- Right-click on the button bar's eye lands here.
function Options.OpenIconBar()
    Options.Open(NS.barCategoryID)
end

-- Settings owns show/hide, so there's no window of ours to toggle. Kept as an
-- alias so old habits keep working.
Options.Toggle = Options.Open

function Options.Refresh()
    if not NS.db then return end
    -- One shared list holds every control across both pages, so this repaints them
    -- all -- whichever page happens to be open.
    for _, c in ipairs(controls) do
        if c.Refresh then c.Refresh() end
    end
    rebuildNodeList(Options.list)
    if Options.rebuildTrackList then Options.rebuildTrackList() end
end
