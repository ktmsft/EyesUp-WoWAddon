-- Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
-- No redistribution or reuse of this code or assets without permission. See LICENSE.
local addonName, NS = ...

-- =============================================================================
-- Vignettes.lua
-- The only things we can actually see.
--
-- Everywhere else in this addon we're working from memory. Not here. Treasures
-- and rares get surfaced by Blizzard as *vignettes* -- those little icons that
-- appear at the edge of your minimap -- and unlike herbs and ore, the client
-- will happily tell us about them: what they are, where they are, right now.
--
-- No database. No guessing. We ask every update and the world answers. These are
-- the only nodes the addon is ever genuinely CERTAIN about, which is why they're
-- the ones that draw at full opacity while everything else fades a little.
-- =============================================================================

local Vignettes = {}
NS.Vignettes = Vignettes

local Data = NS.Data
local issecretvalue = _G.issecretvalue   -- 12.0: instanced guids come back "secret"

-- Secret-safe test for every field we read. A secret errors the moment it's
-- compared, used as a key, or has a method called on it -- and in a delve any of
-- these can be one, not just the guid and the name. Check BEFORE touching; even
-- `v ~= nil` is a comparison.
local function secret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

-- Enum.VignetteType.* -> NodeType, resolved by NAME at load. The numeric values
-- shuffle between builds; the names don't.
local typeMap = {}   -- [enumValue] = NodeType
do
    if Enum and Enum.VignetteType then
        for enumName, nodeType in pairs(NS.VignetteTypeToNode) do
            local val = Enum.VignetteType[enumName]
            if val ~= nil then typeMap[val] = nodeType end
        end
    end
end

-- What is this thing -- or nil for "none of our business."
--
-- That nil is the most important thing in this file. We used to fall back to
-- TREASURE for anything we didn't recognize, which sounds harmless until you
-- learn that Enum.VignetteType.Normal is retail's junk drawer: rares, world
-- events, quest objectives, bonus objectives, someone's dropped profession bag.
-- All Normal. All, therefore, "treasure." The cue never shut up and the filter
-- list filled with rare mobs.
--
-- Now: the atlas name decides (VignetteLoot* is a chest, VignetteKill* is a rare
-- you must fight, VignetteEvent* is an event), the enum only gets a say when it
-- explicitly says Treasure, and anything else is politely ignored. Not drawn,
-- not remembered, not counted.
local function classify(info)
    local atlas = info.atlasName
    if not secret(atlas) and atlas then
        atlas = atlas:lower()
        for _, rule in ipairs(NS.VignetteAtlasToNode) do
            if atlas:find(rule.match, 1, true) then return rule.node end
        end
    end
    local vtype = info.type
    if secret(vtype) then return nil end
    return typeMap[vtype]
end

-- ---------------------------------------------------------------------------
-- The node cache, keyed by GUID
--
-- We used to build a brand-new node table for every vignette on every update.
-- Twenty a second, forever. Wasteful, yes -- but the real cost was that a node
-- was never the same table twice, and the cue needs to ask "is this a DIFFERENT
-- node than last tick?" to decide whether to tick the sound and re-resolve the
-- icon. With fresh tables every frame, that question has no cheap answer.
--
-- The GUID is the stable identity of a *particular* vignette while it's visible.
-- (vignetteID is not -- that identifies the KIND, so two chests of the same sort
-- share one.) So we cache by GUID and update the node in place. Now every node
-- in the addon, from either source, is the same Lua table from tick to tick, and
-- "is it different?" is a pointer comparison.
--
-- Pleasant side effect: rares that patrol now move, instead of teleporting.
-- ---------------------------------------------------------------------------
local nodeCache = {}   -- [guid] = node
local seen = {}        -- scratch set, reused every rebuild

local function getNode(guid)
    local node = nodeCache[guid]
    if not node then
        node = { vignette = true }
        nodeCache[guid] = node
    end
    return node
end

-- ---------------------------------------------------------------------------
-- WHAT they are is asked when the list changes. WHERE they are, every tick.
--
-- Classifying a vignette -- fetch its info, lower-case its atlas, match it against
-- the rules, note its name -- used to happen for every vignette in sight twenty
-- times a second. None of that changes while the vignette is up; only its
-- position does (a patrolling rare). So the client's own "the list changed"
-- events mark it stale, the next tick rebuilds it, and the ticks in between only
-- ask for positions.
--
-- The rebuild also runs once a second regardless. It's cheap at that rate, and it
-- means a missed event costs a second of staleness rather than a vignette that
-- never shows.
--
-- The type filter is NOT baked in here: it's checked per tick, so ticking a type
-- off in the options takes effect at once instead of at the next rebuild.
-- ---------------------------------------------------------------------------
local tracked, trackedN = {}, 0    -- { guid, node } per vignette worth knowing about
local dirty = true
local lastRebuild = 0
local REBUILD_EVERY = 1.0

local function rebuild()
    dirty = false
    lastRebuild = GetTime()
    trackedN = 0
    wipe(seen)

    local guids = C_VignetteInfo.GetVignettes()
    for _, guid in ipairs(guids or {}) do
        -- In instanced content (delves, dungeons) 12.0 can hand back a SECRET guid,
        -- and using one as a table key (seen[guid], the node cache) errors. Skip it
        -- -- there's nothing to gather in an instance anyway.
        if not secret(guid) then
            local info = C_VignetteInfo.GetVignetteInfo(guid)
            -- onMinimap == false means the player can't see it either. We're here
            -- to notice things for you, not to conjure them. A secret one we can't
            -- judge, and don't guess at.
            if info and not secret(info.onMinimap) and info.onMinimap ~= false
               and not secret(info.vignetteID) then
                local nodeType = classify(info)      -- nil = not our business
                if nodeType then
                    local id = info.vignetteID
                    -- The name can be secret even when the guid isn't, and it flows
                    -- into node.name -> the cue's item lookup and its text label.
                    -- Drop it to nil: the vignette still shows, just nameless.
                    local name = info.name
                    if secret(name) then name = nil end
                    if id ~= nil then Data.NoteKnown(nodeType, id, name) end

                    seen[guid] = true
                    local node = getNode(guid)
                    node.type, node.id, node.name = nodeType, id, name

                    trackedN = trackedN + 1
                    local t = tracked[trackedN]
                    if not t then t = {}; tracked[trackedN] = t end
                    t.guid, t.node = guid, node
                end
            end
        end
    end

    -- Forget the ones that have wandered off (or been looted).
    for guid in pairs(nodeCache) do
        if not seen[guid] then nodeCache[guid] = nil end
    end
end

-- Walk every visible vignette on this map, handing each to
--   fn(node, distanceYards, bearingRadians)
-- -- the exact same shape Data.ForEachNearby uses, which is what lets Scan treat
-- memory and sight as interchangeable. Filters are applied here, at the source,
-- same as there.
function Vignettes.ForEachOnMap(mapID, px, py, fn)
    if not C_VignetteInfo then return end
    if dirty or (GetTime() - lastRebuild) >= REBUILD_EVERY then rebuild() end

    for i = 1, trackedN do
        local t = tracked[i]
        local node = t.node
        if Data.IsVisible(node.type, node.id) then
            -- nil for one that's gone since the rebuild; it's pruned at the next.
            local pos = C_VignetteInfo.GetVignettePosition(t.guid, mapID)
            if pos then
                local x, y = pos:GetXY()
                if not (secret(x) or secret(y)) and x and y then
                    node.x, node.y = x, y
                    local dist = Data.DistanceYards(mapID, px, py, x, y)
                    local bearing = Data.Bearing(mapID, px, py, x, y)
                    fn(node, dist, bearing)
                end
            end
        end
    end
end

-- `/eu vignettes` -- show your work.
--
-- Prints everything the game is currently showing you, its atlas name, and what
-- we decided it was. If something you want is being ignored, this is where you
-- find the atlas string to add to NS.VignetteAtlasToNode. If something you DON'T
-- want keeps showing up, this is where you find out why.
function Vignettes.Dump()
    if not C_VignetteInfo then
        NS.Print("this client has no vignette API. Odd.")
        return
    end
    local guids = C_VignetteInfo.GetVignettes() or {}
    NS.Printf("%d vignette(s) in sight:", #guids)
    for _, guid in ipairs(guids) do
        local info = C_VignetteInfo.GetVignetteInfo(guid)
        if info then
            local nodeType = classify(info)
            print(("  %s  |cff888888atlas=%s type=%s|r  -> %s"):format(
                tostring(info.name),
                tostring(info.atlasName),
                tostring(info.type),
                nodeType and (NS.NodeTypeLabel[nodeType] or nodeType)
                         or "|cffff5555ignored|r"))
        end
    end
end

-- The list changed, or you zoned: re-ask what's out there on the next tick. See
-- rebuild. Also says something in the debug log when the world changes its mind.
local ef = CreateFrame("Frame")
ef:RegisterEvent("VIGNETTES_UPDATED")
ef:RegisterEvent("VIGNETTE_MINIMAP_UPDATED")
ef:RegisterEvent("PLAYER_ENTERING_WORLD")
ef:SetScript("OnEvent", function(_, event, ...)
    dirty = true
    if not (NS.db and NS.db.debug) then return end
    if event == "VIGNETTES_UPDATED" and C_VignetteInfo then
        local guids = C_VignetteInfo.GetVignettes() or {}
        NS.Printf("vignettes in sight: %d", #guids)
    end
end)
