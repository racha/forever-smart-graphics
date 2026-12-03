-- Stubbed checks of the engine (Core, Catalog, Profiles, Location, Apply): lua tests/engine_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")
local function new(opts) return harness(here .. "/..", opts) end
local function near(a, b) return a and b and math.abs(a - b) < 1e-6 end

-- db: fresh install.
local W = new()
W.login()
local ns, db = W.ns, W.ns.db
assert(db.version == 2 and ForeverSmartGraphicsDB == db and not W.said("repaired"))
assert(db.options.switching == true and db.options.debug == false)
for _, key in ipairs({ "announce", "suggest", "smartNotice", "notifyProfile", "chatLog", "chatLogSmart" }) do assert(db.options[key] == false, key .. " off by default") end
assert(W.said("Smart Graphics|r is ready%. Type /fsg to open it%."), "first install greets once")
assert(db.options.minimap.shown == true and db.options.minimap.angle == 200)
assert(db.original.graphicsShadowQuality == "3" and db.original.RenderScale == "0.75" and db.original.useTargetFPS == "1", "original captured")
assert(db.profiles.default.name == "Default" and db.profileOrder[1] == "default" and db.nextId == 1)
assert(next(db.locations) == nil and next(db.overrides) == nil and next(db.unsupported) == nil)
assert(db.smart.enabled == false and db.smart.target == 60 and db.smart.scaleFloor == 0.75 and db.migrations == nil)
assert(#W.writes == 0, "Default with no values writes nothing")

-- db: the original is never rewritten; a damaged db is repaired.
local log = {}
for i = 1, 600 do log[i] = "line " .. i end
W = new({ cvars = { graphicsShadowQuality = "1" }, db = {
	version = 1,
	options = { switching = "yes", announce = false, debug = "on", minimap = { shown = 1, angle = 0 / 0 }, calibratePos = { point = "TOP", x = "a", y = 1 } },
	original = { graphicsShadowQuality = "4", junk = 5 },
	profiles = {
		default = { name = "Mine", values = { RenderScale = 0.77, gxapi = 1, bogus = 3, shadowSoft = "1" } },
		p3 = { name = "  City  ", values = { graphicsSSAO = 99 } },
		p9 = "broken",
		[5] = {},
	},
	profileOrder = { "p3", "gone", "p3" },
	nextId = 2,
	locations = { city = "p3", raid = "gone", dungeon = "default", nowhere = "p3", delve = "p3", scenario = "p3", housing = "p3" },
	overrides = { ["map:84"] = { profile = "p3", name = "Stormwind City" }, ["map:85"] = { profile = "gone" }, bad = { profile = "p3" } },
	smart = { enabled = "x", target = 999, scaleFloor = 0.1, 		areas = { ["map:84"] = { anything = 1 }, broken = 7 }, gains = { RenderScale = { ema = 4, n = 1 }, shadowSoft = "x" } },
	limits = { shadowTextureSize = 2048, gxapi = 1, sunShafts = 0 / 0, lodObjectFadeScale = 90 },
	limitSides = { lodObjectFadeScale = "min" },
	unsupported = { vrsValar = true, gxapi = true, ffxglow = "yes" },
	debugLog = log,
	keep = "other",
} })
W.login()
ns, db = W.ns, W.ns.db
local default, city = db.profiles.default, db.profiles.p3
assert(W.said("repaired %d+ damaged saved settings"))
assert(db.options.switching == true and db.options.announce == false and db.options.debug == false)
assert(db.options.minimap.shown == true and db.options.minimap.angle == 200)
assert(db.original.graphicsShadowQuality == "4" and db.original.RenderScale == "0.75", "kept, gaps filled")
assert(default.name == "Default" and near(default.values.RenderScale, 0.75) and default.values.shadowSoft == 1)
assert(default.values.gxapi == nil and default.values.bogus == nil, "NEVER and unknown cvars dropped")
assert(city.name == "City" and city.values.graphicsSSAO == 4, "trimmed, clamped")
assert(db.profiles.p9 == nil and db.profiles[5] == nil)
assert(W.same(db.profileOrder, { "default", "p3" }) and db.nextId == 4, "order rebuilt, nextId above p3")
assert(W.same(db.locations, { city = "p3" }), "unknown ids, removed keys (delve/scenario/housing) gone, default stored as nil")
assert(db.overrides["map:84"].profile == "p3" and db.overrides["map:85"] == nil and db.overrides.bad == nil)
assert(db.smart.enabled == false and db.smart.target == 60 and db.smart.scaleFloor == 0.75)
assert(db.options.calibratePos == nil and W.same(db.smart.areas, { ["map:84"] = { anything = 1 } }) and W.same(db.smart.gains, { RenderScale = { ema = 4, n = 1 } }))
assert(next(db.limits) == nil and next(db.limitSides) == nil and next(db.unsupported) == nil, "machine limits are found again every session")
assert(W.ns.Catalog.Clamp("shadowTextureSize", 4096) == 4096 and W.ns.Catalog.Clamp("lodObjectFadeScale", 45) == 45)
assert(#db.debugLog == 500 and db.debugLog[1] == "line 101" and db.keep == "other")

W = new({ db = { options = { calibratePos = { point = "CENTER", x = 10, y = -20 } } } })
W.login()
assert(W.same(W.ns.db.options.calibratePos, { point = "CENTER", x = 10, y = -20 }) and next(W.ns.db.limits) == nil and next(W.ns.db.smart.areas) == nil)

-- smart.targetChosen: a first install has none, also after a reload; Smart data saved before the key chose its
-- target already; anything but true is nil.
local function reload(saved)
	W = new({ db = W.copy(saved) })
	W.login()
	return W.ns.db.smart
end
W = new()
W.login()
assert(W.ns.db.smart.targetChosen == nil, "first install: not chosen")
assert(reload(W.ns.db).targetChosen == nil, "first install, reloaded: still not chosen")
assert(reload({ version = 1, smart = { target = 50 } }).targetChosen == true and W.ns.db.smart.target == 50, "saved before the key: chosen")
assert(reload(W.ns.db).targetChosen == true, "chosen survives a reload")
assert(reload({ version = 1, options = {} }).targetChosen == nil, "older data without Smart: not chosen")
assert(reload({ version = 2, smart = { targetChosen = "yes" } }).targetChosen == nil)

-- db: not a table, newer version, odd versions.
W = new({ db = "garbage" })
W.login()
assert(W.ns.db.version == 2 and W.ns.db.profiles.default)
W = new({ db = { version = 9 } })
W.login()
assert(W.ns.db.version == 9 and W.said("newer version of Smart Graphics") and W.ns.db.profiles.default)
for _, version in ipairs({ 0, -3, 1.5, 0 / 0, math.huge }) do
	W = new({ db = { version = version, options = {} } })
	W.login()
	assert(W.ns.db.version == 2, "version " .. tostring(version))
end

-- Catalog.
W = new()
W.login()
ns = W.ns
local C = ns.Catalog
assert(#C.LIST == 40 and C.LIST[1].group == "quality" and C.Get("rENDERsCALE").cvar == "RenderScale")
local quality, rank, last = 0, { quality = 1, render = 2, hidden = 3 }, 1
for _, entry in ipairs(C.LIST) do
	if entry.group == "quality" then quality = quality + 1 end
	assert(rank[entry.group] >= last, "groups in order: " .. entry.cvar)
	last = rank[entry.group]
end
assert(quality == 15)
for _, cvar in ipairs({ "graphicsTextureResolution", "textureFilteringMode", "shadowTextureSize" }) do assert(C.Get(cvar).heavy) end
assert(C.Get("RenderScale").smart and C.Get("sunShafts").smart and not C.Get("graphicsTextureResolution").smart)
assert(C.PRIOR.RenderScale == 6 and C.PRIOR.shadowSoft == 11 and C.PRIOR.graphicsViewDistance == 0.5)
assert(C.NEVER.gxapi and C.NEVER.msaaquality and C.Get("gxApi") == nil and C.Clamp("MSAAQuality", 1) == nil and C.Clamp("nothing", 1) == nil)
assert(C.Clamp("RenderScale", 0.77) == 0.75 and C.Clamp("RenderScale", 0.1) == 0.35 and C.Clamp("RenderScale", 1.5) == 1.5)
assert(C.Clamp("groundEffectDensity", 0) == 16 and C.Clamp("groundEffectDensity", 70) == 64 and C.Clamp("graphicsSSAO", 9) == 4)
assert(C.Clamp("shadowTextureSize", 1900) == 2048 and C.Clamp("graphicsParticleDensity", 0) == 1 and C.Clamp("shadowSoft", 0 / 0) == nil)
assert(C.Step("RenderScale", 0.75, -1) == 0.7 and C.Step("RenderScale", 0.35, -1) == nil)
assert(C.Step("graphicsSSAO", 0, -1) == nil and C.Step("graphicsSSAO", 3, 1) == 4)
assert(C.Step("shadowTextureSize", 2048, 1) == 4096 and C.Step("shadowTextureSize", 512, -1) == nil and C.Step("shadowTextureSize", 2048, -1) == 1536)
assert(C.Format("RenderScale", 0.75) == "75%" and C.Format("shadowSoft", 1) == "On" and C.Format("graphicsShadowQuality", 0) == "Low")
assert(C.Format("graphicsViewDistance", 5) == "5" and C.Format("shadowTextureSize", 2048) == "2048")
assert(select(2, C.Range("RenderScale")) == 2, "render scale up to the game's 2.0")
assert(C.Clamp("RenderScale", 1.33) == 1.35 and C.Clamp("RenderScale", 2.5) == 2 and C.Step("RenderScale", 1, 1) == 1.05 and C.Step("RenderScale", 2, 1) == nil)
assert(C.Format("RenderScale", 1.35) == "135%")
assert(C.Get("MSAAQuality") == nil and C.Get("msaaquality") == nil, "MSAA stays out: it needs a restart")

-- Anti-aliasing: only the modes the card supports.
local aa = C.Get("ffxAntiAliasingMode")
assert(aa.kind == "choice" and aa.group == "render" and not aa.smart and not aa.heavy and aa.desc and aa.impact == "low")
assert(W.same(aa.choices, { 0, 1, 2, 3, 4 }) and W.same({ C.Range("ffxAntiAliasingMode") }, { 0, 4 }))
assert(C.Format("ffxAntiAliasingMode", 0) == "None" and C.Format("ffxAntiAliasingMode", 2) == "FXAA High" and C.Format("ffxAntiAliasingMode", 4) == "CMAA 2")
assert(C.Step("ffxAntiAliasingMode", 2, 1) == 3 and C.Step("ffxAntiAliasingMode", 2, -1) == 1)
assert(C.Step("ffxAntiAliasingMode", 4, 1) == nil and C.Step("ffxAntiAliasingMode", 0, -1) == nil)
for _, build in ipairs({ "low", "ultra", "beyond", "fps" }) do assert(C.BuildPreset(build).ffxAntiAliasingMode == nil, "no preset sets AA: " .. build) end
local noCmaa = new({ aa = { true, false, false } }).ns.Catalog
assert(W.same(noCmaa.Get("ffxAntiAliasingMode").choices, { 0, 1, 2 }) and noCmaa.Clamp("ffxAntiAliasingMode", 3) == 2 and noCmaa.Clamp("ffxAntiAliasingMode", 4) == 2)
assert(noCmaa.Step("ffxAntiAliasingMode", 2, 1) == nil, "CMAA missing: FXAA High is the top")
local cmaaOnly = new({ aa = { false, true, false } }).ns.Catalog
assert(W.same(cmaaOnly.Get("ffxAntiAliasingMode").choices, { 0, 3 }) and cmaaOnly.Step("ffxAntiAliasingMode", 0, 1) == 3)
local noApi = new({ aa = false }).ns.Catalog
assert(W.same(noApi.Get("ffxAntiAliasingMode").choices, { 0, 1, 2 }) and select(2, noApi.Range("ffxAntiAliasingMode")) == 2)
local capped = new({ maxScale = 1.5 }).ns.Catalog
assert(select(2, capped.Range("RenderScale")) == 1.5 and capped.Clamp("RenderScale", 1.8) == 1.5, "the game's lower max caps the range")

-- Presets: the game's quality table, or a straight line without it.
local low = C.BuildPreset("low")
assert(low.RenderScale == 1 and low.graphicsSSAO == C.Clamp("graphicsSSAO", 4 * 1 / 9) and low.graphicsParticleDensity >= 1)
local beyond, fps = C.BuildPreset("beyond"), C.BuildPreset("fps")
local BEYOND = {
	graphicsShadowQuality = 5, graphicsLightMode = 3, graphicsSSAO = 4, graphicsComputeEffects = 4, graphicsLiquidDetail = 3, graphicsPBRLiquidDetail = 2,
	graphicsParticleDensity = 5, graphicsOutlineMode = 2, graphicsSpellDensity = 2, graphicsViewDistance = 9, graphicsEnvironmentDetail = 9,
	graphicsGroundClutter = 9, graphicsTextureResolution = 2, RenderScale = 1, groundEffectDensity = 256, groundEffectDist = 400, groundEffectFade = 300,
	lodObjectCullSize = 8, lodObjectFadeScale = 200, terrainLodDist = 1000, wmoLodDist = 800, horizonStart = 4000, doodadLodScale = 200,
	shadowTextureSize = 2048, shadowNumCascades = 4, assaoBlurPassCount = 3, ResampleAlwaysSharpen = 1, reflectionMode = 3, shadowSoft = 1, sunShafts = 2,
}
for cvar, value in pairs(BEYOND) do assert(beyond[cvar] == value, "beyond " .. cvar) end
assert(C.BuildPreset("fidelity") == nil and C.PRESETS[6].key == "beyond" and C.PRESETS[6].name == "Beyond Ultra" and C.PRESETS[7].key == "fps")
assert(C.Get("doodadLodScale").step == 25 and C.Get("shadowNumCascades").min == 1 and not C.Get("shadowNumCascades").heavy and not C.Get("ResampleAlwaysSharpen").smart)
assert(fps.RenderScale == 0.6 and fps.shadowSoft == 0 and fps.graphicsShadowQuality == low.graphicsShadowQuality)
assert(#C.PRESETS == 7 and C.BuildPreset("nope") == nil)
W = new({ levels = { graphicsSSAO = { [1] = 1, [9] = 4 }, graphicsShadowQuality = { [1] = 9 } } })
W.login()
local preset = W.ns.Catalog.BuildPreset("low")
assert(preset.graphicsSSAO == 1 and preset.graphicsShadowQuality == 5, "game values, clamped")

-- Profiles.
W = new()
W.login()
ns, db = W.ns, W.ns.db
local P = ns.Profiles
local changes = 0
ns.On("FSG_PROFILES_CHANGED", function() changes = changes + 1 end)
local a = P.Create("City", { graphicsSSAO = 1, gxapi = 2, RenderScale = 0.52 })
local b = P.Create("city", {})
local long = P.Create(string.rep("x", 40), {})
assert(a == "p1" and b == "p2" and P.Get(a).values.gxapi == nil and P.Get(a).values.RenderScale == 0.5)
assert(P.Get(b).name == "city 2" and #P.Get(long).name == 32 and changes == 3)
assert(P.List()[1].id == "default" and P.List()[2].name == "City" and #P.List() == 4)
assert(P.Rename(a, "  Town ") == "Town" and P.Rename(b, "town") == "town 2" and P.Rename("default", "X") == nil and P.Rename(a, "   ") == nil)
local copy = P.Copy(a)
assert(P.Get(copy).name == "Town copy" and P.Get(copy).values.graphicsSSAO == 1)
local fromPreset, fromCurrent = P.FromPreset("fps"), P.FromCurrent()
assert(P.Get(fromPreset).name == "Max FPS" and P.Get(fromPreset).values.RenderScale == 0.6)
assert(P.Get(fromCurrent).name == "My settings" and P.Get(fromCurrent).values.graphicsShadowQuality == 3 and P.Get(fromCurrent).values.RenderScale == 0.75)
assert(P.SetValue("default", "graphicsViewDistance", 7) and P.SetValue(a, "shadowSoft", 1) and not P.SetValue(a, "gxapi", 1) and not P.SetValue("nope", "shadowSoft", 1))
local value, source = P.Inherited(a, "graphicsViewDistance")
assert(value == 7 and source == "Default")
value, source = P.Inherited(a, "graphicsLightMode")
assert(value == 1 and source == "your original")
value, source = P.Inherited("default", "graphicsViewDistance")
assert(value == 5 and source == "your original")
local effective = P.Effective(a)
assert(effective.graphicsViewDistance == 7 and effective.graphicsSSAO == 1 and effective.shadowSoft == 1 and effective.graphicsLightMode == 1 and effective.RenderScale == 0.5)
assert(P.Effective("missing").graphicsSSAO == 3, "unknown id = Default")
assert(P.SetValue(a, "shadowSoft", nil) and P.Get(a).values.shadowSoft == nil)
assert(P.Sets(a, "graphicsViewDistance") and P.Sets(a, "graphicsSSAO") and not P.Sets(a, "shadowSoft"))
assert(P.Assign("city", a) and P.Assign("raid", "default") and db.locations.raid == nil and not P.Assign("moon", a) and not P.Assign("city", "nope"))
assert(P.SetOverride("map:84", " Stormwind City ", a) and db.overrides["map:84"].name == "Stormwind City" and not P.SetOverride("zone:1", "x", a))
assert(P.SetOverride("instance:2652", "", copy) and db.overrides["instance:2652"].name == "instance:2652")
assert(P.Delete(a) and db.locations.city == nil and db.overrides["map:84"] == nil and db.overrides["instance:2652"])
assert(not P.Delete("default") and not P.Delete(a) and db.profileOrder[2] == b)
assert(P.AssignAll(copy) and db.locations.outdoor == copy and db.locations.arena == copy and db.locations.housing == nil and db.overrides["instance:2652"].profile == copy)
assert(P.RemoveOverride("instance:2652") and not P.RemoveOverride("instance:2652"))
assert(P.FindByName(" TOWN copy ") == copy)

-- Location: every instance type, resting, override keys, names.
W = new()
local seen = {}
W.ns.On("FSG_LOCATION", function(loc, prev, loading) seen[#seen + 1] = { loc = loc, prev = prev, loading = loading } end)
W.login()
local L = W.ns.Location
assert(#seen == 1 and seen[1].loc.key == "outdoor" and seen[1].loc.overrideKey == "map:1412" and seen[1].loc.name == "Mulgore" and seen[1].loading, "once after login")
local cases = {
	{ { "Halls", "party", 2, "", 5, 0, false, 600 }, "dungeon" },
	{ { "Nerub-ar", "raid", 14, "", 30, 0, false, 2657 }, "raid" },
	{ { "Warsong", "pvp", 0, "", 10, 0, false, 489 }, "battleground" },
	{ { "Nagrand", "arena", 0, "", 6, 0, false, 1505 }, "arena" },
	{ { "Fungal Folly", "scenario", 208, "", 5, 0, false, 2664 }, "dungeon" },
	{ { "Island", "scenario", 38, "", 3, 0, false, 1000 }, "dungeon" },
	{ { "Plot", "neighborhood", 0, "", 40, 0, false, 2735 }, "city" },
	{ { "House", "interior", 0, "", 40, 0, false, 2736 }, "city" },
}
for _, case in ipairs(cases) do
	W.instance = case[1]
	local loc = L.Read()
	assert(loc.key == case[2] and loc.overrideKey == "instance:" .. case[1][8] and loc.name == case[1][1] and loc.difficultyID == case[1][3], case[2])
end
W.instance = { "", "none", 0, "", 0, 0, false, 0 }
-- City is a city map, not resting: an inn in Ashenvale is open world, a capital is city, and so is a small map whose
-- parent is a capital's map; a client without C_Map.IsCityMap falls back to IsResting().
W.resting, W.mapID, W.zone = true, 1440, "Ashenvale"
assert(L.Read().key == "outdoor", "an inn outside a capital: open world")
W.resting = false
W.mapID, W.zone = 84, "Stormwind City"
assert(L.Read().key == "city" and L.Read().overrideKey == "map:84" and L.Read().name == "Stormwind City", "a capital: city")
C_Map.GetMapInfo = function(id) return { mapType = 5, parentMapID = id == 9001 and 84 or 0 } end
W.mapID = 9001
assert(L.Read().key == "city" and L.Read().parentKey == "map:84", "a small map inside a capital: city")
C_Map.GetMapInfo = nil
local isCityMap = C_Map.IsCityMap
C_Map.IsCityMap = nil
W.mapID, W.resting = 1440, true
assert(L.Read().key == "city", "no IsCityMap: resting is city")
W.resting = false
assert(L.Read().key == "outdoor", "no IsCityMap: not resting is open world")
C_Map.IsCityMap = isCityMap
W.mapID = 84
W.zone, W.subzone = "", "Trade District"
assert(L.Read().name == "Trade District")
W.zone, W.subzone = "Stormwind City", ""

-- Debounce: a burst of events gives one message, 0.3 s after the last one; no change gives none. Open world to city
-- without a loading screen (a city gate) counts only after 3 s; stepping back out within them gives nothing.
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.2)
W.fire("ZONE_CHANGED")
W.run(0.2)
assert(#seen == 1, "still waiting")
W.run(2)
assert(#seen == 1, "city: waits 3 s")
W.mapID, W.zone = 1412, "Mulgore"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(4)
assert(seen[#seen].loc.key == "outdoor" and L.Current().key == "outdoor", "a step in and out: never city")
seen = { seen[1] }
W.mapID, W.zone = 84, "Stormwind City"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(3.5)
assert(#seen == 2 and seen[2].loc.key == "city" and seen[2].prev.key == "outdoor" and not seen[2].loading)
-- Out through the gate: city to open world also waits 3 s.
W.mapID, W.zone = 1429, "Elwynn Forest"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(2)
assert(#seen == 2 and L.Current().key == "city", "out of the gate: still city before 3 s")
W.run(1.5)
assert(#seen == 3 and seen[3].loc.key == "outdoor" and seen[3].prev.key == "city" and not seen[3].loading, "out of the gate: open world after 3 s")
W.mapID, W.zone = 84, "Stormwind City"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(3.5)
seen = { seen[1], seen[4] }
assert(seen[2].loc.key == "city")
W.fire("ZONE_CHANGED")
W.run(0.5)
assert(#seen == 2, "same place: nothing")
W.mapID = 85
W.fire("ZONE_CHANGED_INDOORS")
W.run(0.5)
assert(#seen == 3 and seen[3].loc.overrideKey == "map:85" and L.Current().mapID == 85, "same type, new place")

-- ProfileFor: place, then type, then Default; a deleted profile falls through.
local P2 = W.ns.Profiles
local typeId, placeId = P2.Create("Cities", {}), P2.Create("Orgrimmar", {})
assert(select(2, L.ProfileFor()) == "default")
P2.Assign("city", typeId)
assert(L.ProfileFor() == typeId and select(2, L.ProfileFor()) == "type")
P2.SetOverride("map:85", "Orgrimmar", placeId)
assert(L.ProfileFor() == placeId and select(2, L.ProfileFor()) == "place")
W.ns.db.overrides["map:85"].profile = "gone"
assert(L.ProfileFor() == typeId)

-- Apply: order; the player's own edit writes heavy settings at once; any other heavy change counts down (announce on),
-- pauses in combat; a loading screen writes it at once.
W = new()
W.login()
ns, db = W.ns, W.ns.db
db.options.announce = true
P, C = ns.Profiles, ns.Catalog
local pend = {}
ns.On("FSG_PENDING", function(info) pend[#pend + 1] = info and info.seconds or false end)
W.run(4)
W.clearWrites()
local id = P.Create("Busy", { graphicsShadowQuality = 1, shadowSoft = 1, RenderScale = 0.6, graphicsTextureResolution = 0, shadowTextureSize = 1024 })
-- A preset rewrites an engine cvar, like the game: the hidden override written after it must win.
W.cascade.graphicsShadowQuality = function() W.cvars.shadowSoft = "0" end
P.Assign("outdoor", id)
local q, r, h = W.wrote("graphicsShadowQuality"), W.wrote("RenderScale"), W.wrote("shadowSoft")
assert(q and r and h and q < r and r < h, "quality, render, hidden")
assert(W.cvars.shadowSoft == "1" and W.cvars.RenderScale == "0.6")
assert(W.cvars.graphicsTextureResolution == "0" and W.cvars.shadowTextureSize == "1024" and ns.Apply.Pending() == nil and #pend == 0, "the player's own edit: heavy at once")
assert(not W.wrote("groundEffectDensity"), "hidden cvars no profile sets are left to the presets")
-- Walking into a place with its own profile (no loading screen) is not the player's edit: the heavy part waits.
local spot = P.Create("Spot", { graphicsTextureResolution = 2, shadowTextureSize = 2048 })
P.SetOverride("map:1413", "Spot", spot)
W.mapID = 1413
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.4)
local info = ns.Apply.Pending()
assert(info and info.seconds == 10 and info.values.graphicsTextureResolution == 2 and info.values.shadowTextureSize == 2048 and not info.waitingCombat and not info.quiet)
assert(W.cvars.graphicsTextureResolution == "0", "waits")
ns.Apply.Refresh("location")
assert(ns.Apply.Pending().seconds == 10 and #pend == 1, "same heavy change keeps its countdown")
W.run(3.05)
assert(ns.Apply.Pending().seconds == 7 and pend[#pend] == 7)
W.setCombat(true)
assert(ns.Apply.Pending().waitingCombat)
W.run(5)
assert(ns.Apply.Pending().seconds == 7 and W.cvars.graphicsTextureResolution == "0", "paused in combat")
W.setCombat(false)
assert(ns.Apply.Pending().seconds == 10 and not ns.Apply.Pending().waitingCombat, "countdown restarts")
W.run(10.05)
assert(ns.Apply.Pending() == nil and W.cvars.graphicsTextureResolution == "2" and W.cvars.shadowTextureSize == "2048" and pend[#pend] == false)
assert(W.liveTickers() == 0)

-- Apply now, in combat too, ignores any argument; /fsg applynow; a newer change replaces the old.
db.profiles[spot].values.textureFilteringMode = 2
ns.Apply.Refresh("location")
assert(ns.Apply.Pending().values.textureFilteringMode == 2)
db.profiles[spot].values.textureFilteringMode = 3
ns.Apply.Refresh("location")
assert(ns.Apply.Pending().values.textureFilteringMode == 3 and ns.Apply.Pending().seconds == 10)
W.setCombat(true)
local applied
ns.On("FSG_CHANGES", function(batch) applied = batch end)
ns.Apply.ApplyPending("user", { user = true })
W.run(0.1)
assert(W.cvars.textureFilteringMode == "3" and ns.Apply.Pending() == nil and applied.source == "apply" and applied.reason == "Apply now", "the argument is ignored")
W.setCombat(false)
W.slash("applynow")
assert(W.said("nothing is waiting"))

-- Announce off: the change is still kept (quiet, no countdown, no ticks); applynow and status see it; a loading
-- screen writes it at once.
db.options.announce = false
db.profiles[spot].values.graphicsTextureResolution = 1
pend = {}
ns.Apply.Refresh("location")
info = ns.Apply.Pending()
assert(info and info.quiet and info.seconds == 600 and W.cvars.graphicsTextureResolution == "2" and #pend == 1 and W.liveTickers() == 0)
W.run(5)
assert(#pend == 1 and ns.Apply.Pending().seconds <= 596 and ns.Apply.Pending().seconds >= 594, "no per-second messages; seconds left counts down")
W.lines = {}
W.slash("status")
assert(W.said("texture change waiting 59%d s"))
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(1)
assert(W.cvars.graphicsTextureResolution == "1" and ns.Apply.Pending() == nil and pend[#pend] == false, "loading screen")
db.profiles[spot].values.graphicsTextureResolution = 0
ns.Apply.Refresh("location")
W.slash("applynow")
assert(W.cvars.graphicsTextureResolution == "0" and ns.Apply.Pending() == nil, "applynow applies a quiet change")
db.options.announce = true
db.overrides["map:1413"] = nil
W.mapID = 1412
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.5)
ns.Apply.ApplyPending()

-- A heavy change from a location change during a loading screen is written at once.
W.run(4)
local raid = P.Create("Raid", { graphicsTextureResolution = 2 })
P.Assign("raid", raid)
assert(ns.Apply.Pending() == nil and W.cvars.graphicsTextureResolution == "0", "not the current location")
W.instance = { "Nerub-ar", "raid", 14, "", 30, 0, false, 2657 }
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(1)
assert(W.cvars.graphicsTextureResolution == "2" and ns.Apply.Pending() == nil and ns.Apply.Active().profileId == raid and ns.Apply.Active().loc.key == "raid")

-- A loading screen into a place with another profile: every write, heavy ones too, lands in the
-- PLAYER_ENTERING_WORLD frame, with nothing more 0.3 s later. The debug log shows the order with GetTime().
W.instance = { "", "none", 0, "", 0, 0, false, 0 }
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(4)
P.SetValue(raid, "RenderScale", 0.6)
db.options.debug, db.debugLog = true, {}
W.instance = { "Nerub-ar", "raid", 14, "", 30, 0, false, 2657 }
W.clearWrites()
local frame = W.now
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.fire("LOADING_SCREEN_DISABLED")
assert(W.now == frame and W.cvars.graphicsTextureResolution == "2" and W.cvars.RenderScale == "0.6" and ns.Apply.Pending() == nil, "written in the loading frame")
local inFrame = #W.writes
W.run(1)
assert(#W.writes == inFrame, "no second batch")
local order, stamp = {}, string.format("%.3f ", frame)
for _, line in ipairs(db.debugLog) do
	for _, word in ipairs({ "PLAYER_ENTERING_WORLD", "location raid", "write graphicsTextureResolution", "LOADING_SCREEN_DISABLED" }) do
		if line:find(stamp .. word, 1, true) then order[#order + 1] = word end
	end
end
assert(W.same(order, { "PLAYER_ENTERING_WORLD", "location raid", "write graphicsTextureResolution", "LOADING_SCREEN_DISABLED" }), "debug order with ms times")
db.options.debug = false
-- The map id appears only 0.3 s after the screen: no place until then (the last one stays), then the place's
-- profile, heavy ones too, with no countdown.
local late = P.Create("Late", { graphicsTextureResolution = 1 })
P.SetOverride("map:1414", "Late", late)
W.instance, W.mapID = { "", "none", 0, "", 0, 0, false, 0 }, nil
W.fire("PLAYER_ENTERING_WORLD", false, false)
assert(ns.Apply.Active().loc.overrideKey ~= "map:0" and ns.Location.Waiting() and W.cvars.graphicsTextureResolution == "2")
W.mapID = 1414
W.run(0.5)
assert(ns.Apply.Active().profileId == late and W.cvars.graphicsTextureResolution == "1" and ns.Apply.Pending() == nil, "late map: heavy at once")
db.overrides["map:1414"], W.mapID = nil, 1412

-- A hidden override no profile wants any more goes back to the original.
W.instance = { "", "none", 0, "", 0, 0, false, 0 }
P.Assign("outdoor", nil)
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.5)
assert(W.cvars.shadowSoft == "0" and W.cvars.RenderScale == "0.75" and W.cvars.graphicsShadowQuality == "3", "back on Default = original")

-- Readback: a clamped write records this machine's limit and caps later values; it is not "unsupported".
local limited = {}
ns.On("FSG_LIMIT", function(cvar, value) limited[#limited + 1] = cvar .. "=" .. value end)
W.clamp.sunShafts, W.cvars.sunShafts = 1, "0"
local ok, readback = ns.Apply.Write("sunShafts", 2)
assert(not ok and readback == 1 and db.limits.sunShafts == 1 and db.limitSides.sunShafts == "max" and limited[1] == "sunShafts=1")
assert(C.Clamp("sunShafts", 2) == 1 and C.Step("sunShafts", 1, 1) == nil and C.Step("sunShafts", 1, -1) == 0)
ns.Apply.Write("sunShafts", 0)
W.clearWrites()
P.SetValue("default", "sunShafts", 2)
assert(W.cvars.sunShafts == "1" and P.Effective("default").sunShafts == 1, "capped write")
assert(not ns.Apply.Write("sunShafts", 2) and not db.unsupported.sunShafts, "clamped again: still not unsupported")
W.clamp.shadowTextureSize, W.cvars.shadowTextureSize = 2048, "1024"
P.SetValue("default", "shadowTextureSize", 4096)
ns.Apply.ApplyPending()
assert(db.limits.shadowTextureSize == 2048 and db.limitSides.shadowTextureSize == "max" and C.Clamp("shadowTextureSize", 4096) == 2048 and C.Step("shadowTextureSize", 2048, 1) == nil)

-- The client's own float grid is not a limit: 0.75 stored as 0.7533 is a good write and needs no rewrite.
W.cvars.RenderScale, W.ignore.RenderScale = "0.6", "0.7533"
ok, readback = ns.Apply.Write("RenderScale", 0.75)
assert(ok and readback == 0.7533 and not db.limits.RenderScale and C.Clamp("RenderScale", 0.6) == 0.6)
assert(C.Same("RenderScale", 0.7533, 0.75) and not C.Same("RenderScale", 0.7, 0.75) and C.Same("shadowTextureSize", 2000, 2048))
W.clearWrites()
P.SetValue("default", "RenderScale", 0.75)
assert(not W.wrote("RenderScale"), "within half a step: not rewritten")
-- Less than a full step off, or a RenderScale reading below 0.5: no limit either.
W.ignore.RenderScale = "0.72"
assert(not ns.Apply.Write("RenderScale", 0.75) and not db.limits.RenderScale)
W.ignore.RenderScale = "0.4"
assert(not ns.Apply.Write("RenderScale", 0.75) and not db.limits.RenderScale)
W.ignore.RenderScale = "0.6"
assert(not ns.Apply.Write("RenderScale", 0.75) and db.limits.RenderScale == 0.6 and db.limitSides.RenderScale == "max", "a real cap inside 0.5..max")
W.ignore.RenderScale, db.limits.RenderScale, db.limitSides.RenderScale = nil, nil, nil

-- Readback: a refused write that stays at a legal value is a limit on that side, never "unsupported".
W.ignore.vrsValar = "0"
ok, readback = ns.Apply.Write("vrsValar", 2)
assert(not ok and readback == 0 and db.limits.vrsValar == 0 and db.limitSides.vrsValar == "max")
assert(not ns.Apply.Write("vrsValar", 2) and not db.unsupported.vrsValar, "refused twice: still a limit")
W.ignore.vrsValar, db.limits.vrsValar, db.limitSides.vrsValar = nil, nil, nil
W.ignore.lodObjectFadeScale, W.cvars.lodObjectFadeScale = "90", "90"
assert(not ns.Apply.Write("lodObjectFadeScale", 45) and db.limits.lodObjectFadeScale == 90 and db.limitSides.lodObjectFadeScale == "min", "kept at 90: a minimum")
W.ignore.lodObjectFadeScale, db.limits.lodObjectFadeScale, db.limitSides.lodObjectFadeScale = nil, nil, nil
-- A value the game can't read back, twice in a row: unsupported, skipped afterwards. A good write in between resets the count.
local unsupported = {}
ns.On("FSG_UNSUPPORTED", function(cvar) unsupported[#unsupported + 1] = cvar end)
W.ignore.vrsValar = "x"
assert(not ns.Apply.Write("vrsValar", 2) and not db.unsupported.vrsValar)
W.ignore.vrsValar = nil
assert(ns.Apply.Write("vrsValar", 1))
W.ignore.vrsValar = "x"
assert(not ns.Apply.Write("vrsValar", 2) and not db.unsupported.vrsValar, "the good write cleared the miss")
assert(not ns.Apply.Write("vrsValar", 1) and db.unsupported.vrsValar and unsupported[1] == "vrsValar")
P.SetValue("default", "vrsValar", 2)
W.clearWrites()
P.SetValue("default", "graphicsSSAO", 2)
assert(not W.wrote("vrsValar") and W.cvars.graphicsSSAO == "2", "unsupported skipped")
assert(not ns.Apply.Write("gxapi", 1) and not ns.Apply.Write("MSAAQUALITY", 1) and not W.wrote("gxapi"), "NEVER refused")

-- Switching off: nothing is written. Restore puts every original back.
local switches = 0
ns.On("FSG_SWITCHING", function() switches = switches + 1 end)
ns.Apply.SetSwitching(false)
ns.Apply.SetSwitching(false)
assert(switches == 1, "fires only on a change")
W.clearWrites()
P.SetValue("default", "graphicsSSAO", 0)
assert(#W.writes == 0)
ns.Apply.SetSwitching(true)
assert(W.cvars.graphicsSSAO == "0")
local switched
ns.On("FSG_SWITCHING", function(on) switched = on end)
W.slash("use Raid")
assert(W.cvars.graphicsTextureResolution == "2" or ns.Apply.Pending(), "Raid everywhere")
assert(db.locations.city == raid and db.locations.outdoor == raid)
W.slash("restore")
assert(switched == false and db.options.switching == false and db.smart.enabled == false and ns.Apply.Pending() == nil)
for _, entry in ipairs(C.LIST) do
	local cvar = entry.cvar
	assert(cvar == "vrsValar" or tonumber(W.cvars[cvar]) == tonumber(db.original[cvar]), "restored " .. cvar)
end
assert(W.cvars.useTargetFPS == "1")

-- Smart (stub): its Adjust feeds the target; useTargetFPS is 0 while on and back when off.
W = new()
local smart = { on = false }
W.ns.Smart = {
	Enabled = function() return smart.on end,
	SetEnabled = function(on) smart.on = on W.ns.Fire("FSG_SMART", {}) end,
	State = function() return { status = smart.on and "holding" or "off" } end,
	Adjust = function(locKey, values)
		smart.key = locKey
		local out = W.copy(values)
		out.RenderScale = 0.6
		return out
	end,
}
W.login()
W.run(4)
W.ns.Smart.SetEnabled(true)
assert(smart.key == "outdoor" and W.cvars.RenderScale == "0.6" and W.cvars.useTargetFPS == "0")
W.slash("status")
assert(W.said("Mulgore · Open world: Default %(no profile set for this place%) · smart holding · 60 fps"))
W.ns.Smart.SetEnabled(false)
assert(W.cvars.RenderScale == "0.75" and W.cvars.useTargetFPS == "1")

-- Slash: help, unknown words, the window stub, debug ring.
W.slash("")
assert(W.said("window not loaded"))
W.slash("whatever")
assert(W.said("/fsg opens the window"))
W.slash("debug on")
assert(W.ns.db.options.debug)
for i = 1, 600 do W.ns.debug("n %d", i) end
assert(#W.ns.db.debugLog == 500)
W.fire("PLAYER_LOGOUT")
assert(W.ns.db.debugLog[500]:find("n 600") and W.ns.db.debugLog[1]:find("n 101"), "unrolled in order")
W.slash("selftest")
assert(W.said("selftest: 40 of 40 settings readable"))
W.fire("ADDON_ACTION_BLOCKED", "ForeverSmartGraphics", "SetCVar")
W.fire("ADDON_ACTION_BLOCKED", "ForeverSmartGraphics", "SetCVar")
local blocked = 0
for _, line in ipairs(W.lines) do if line:find("Blizzard blocked") then blocked = blocked + 1 end end
assert(blocked == 1)

-- A failing listener is reported once, the others still run.
local after = 0
W.ns.On("FSG_TEST", function() error("boom") end)
W.ns.On("FSG_TEST", function() after = after + 1 end)
W.ns.Fire("FSG_TEST")
W.ns.Fire("FSG_TEST")
local told = 0
for _, line in ipairs(W.lines) do if line:find("an error in FSG_TEST") then told = told + 1 end end
assert(after == 2 and told == 1)

-- FSG_READY registered late runs at once; combat messages fire.
local late, combat = false, {}
W.ns.On("FSG_READY", function() late = true end)
W.ns.On("FSG_COMBAT_START", function() combat[#combat + 1] = "start" end)
W.ns.On("FSG_COMBAT_END", function() combat[#combat + 1] = "end" end)
W.setCombat(true)
assert(W.ns.InCombat())
W.setCombat(false)
assert(late and W.same(combat, { "start", "end" }) and not W.ns.InCombat())

-- Descriptions and FPS impact: every entry, Latin-1 text; measured gains (8+ samples) win over probe and estimate.
W = new()
W.login()
local C = W.ns.Catalog
local IMPACT_LEVELS = { none = true, low = true, medium = true, high = true, ["very high"] = true }
for _, entry in ipairs(C.LIST) do
	local desc = entry.desc
	assert(type(desc) == "string" and desc:find("%a") and not desc:find("[\1-\8\11-\31\127]"), entry.cvar .. " desc")
	for i = 1, #desc do assert(desc:byte(i) < 128 or desc:byte(i) >= 160, entry.cvar .. " desc is Latin-1 text") end
	assert(IMPACT_LEVELS[entry.impact] and (entry.impactSource == "probe" or entry.impactSource == "estimate"), entry.cvar .. " impact")
end
assert(C.Impact("nope") == nil and C.Impact("gxapi") == nil)
local level, percent, source = C.Impact("RenderScale")
assert(level == "very high" and percent == 6 and source == "probe")
level, percent, source = C.Impact("groundEffectDensity")
assert(level == "medium" and percent == nil and source == "estimate")
local smart = W.ns.db.smart
local function gains(cvar, ...)
	local sum, n = 0, 0
	for _, g in ipairs({ ... }) do
		if g[1] >= 0 and g[1] <= 40 or cvar == "RenderScale" and g[1] >= 0 then sum, n = sum + g[1] * g[2], n + g[2] end
	end
	smart.gains = { [cvar] = { ema = n > 0 and sum / n or 0, n = n } }
	return C.Impact(cvar)
end
assert(gains("graphicsComputeEffects", { 15, 3 }) == "medium" and select(3, C.Impact("graphicsComputeEffects")) == "probe", "3 noisy samples keep the probe level")
level, percent, source = gains("graphicsComputeEffects", { 15, 20 })
assert(level == "very high" and near(percent, (20 * 15 + 5 * 2) / 25) and source == "measured", "20 samples, shrunk toward the probe 2%")
level, percent = gains("groundEffectDensity", { 1, 6 }, { 4, 2 }, { 9, 0 })
assert(near(percent, (6 * 1 + 2 * 4 + 5 * 7 / 5) / 13), "weighted by n; the estimate's prior is its level midpoint per step")
level, percent = gains("graphicsSSAO", { 3, 8 }, { -6, 30 }, { 55, 30 })
assert(near(percent, (8 * 3 + 5 * 2.5) / 13), "negative and absurd emas ignored")
level, percent = gains("RenderScale", { 50, 10 })
assert(near(percent, (10 * 50 + 5 * 6) / 15) and level == "very high", "RenderScale may exceed 40% per step")
smart.gains = { sunShafts = { ema = 0.2, n = 9 }, ffxglow = { ema = 1, n = 7 } }
level, percent, source = C.Impact("sunShafts")
assert(level == "low" and near(percent, (9 * 0.2 + 5 * 2.5 / 2) / 14) and source == "measured", "the measured gains")
assert(select(3, C.Impact("ffxglow")) == "estimate", "7 samples is not measured")
assert(C.Impact("shadowSoft") == "high" and select(2, C.Impact("shadowSoft")) == 11)

-- Change log in chat: one line per batch, split when long, nothing when unchanged or turned off.
W = new()
W.login()
ns, db = W.ns, W.ns.db
assert(db.options.chatLog == false and db.options.chatLogSmart == false, "chat log off by default")
W.slash("log on")
assert(db.options.chatLog == true and W.said("change log in chat on"))
local batches = {}
ns.On("FSG_CHANGES", function(batch) batches[#batches + 1] = batch end)
local function changedLines()
	local out = {}
	for _, line in ipairs(W.lines) do if line:find("Changed %(") then out[#out + 1] = line end end
	return out
end
W.lines = {}
local fast = ns.Profiles.Create("Fast", { graphicsShadowQuality = 1, graphicsSSAO = 1, RenderScale = 0.6 })
ns.Profiles.Assign("outdoor", fast)
assert(#changedLines() == 0, "sent on the next frame")
W.run(0.1)
local lines = changedLines()
assert(#batches == 1 and batches[1].source == "profile" and batches[1].reason == "Open world: Fast" and #batches[1].changes == 3)
assert(batches[1].changes[1].cvar == "graphicsShadowQuality" and batches[1].changes[1].from == 3 and batches[1].changes[1].to == 1)
assert(#lines == 1 and lines[1]:find("Changed (Open world: Fast): Shadow quality High to Fair, Ambient occlusion High to Low, Render scale 75% to 60%", 1, true), lines[1])
W.lines, batches = {}, {}
ns.Apply.Write("graphicsSSAO", 1, "test")
ns.Apply.Write("sunShafts", 2)
ns.Apply.Write("graphicsSSAO", 2, "Find my best settings")
W.run(0.1)
assert(#changedLines() == 0, "Smart's steps are silent by default")
assert(#batches == 2 and batches[1].source == "smart" and batches[1].reason == "smart mode" and batches[2].source == "calibrate", "FSG_CHANGES fires anyway; unchanged writes give none")
W.slash("log smart on")
assert(db.options.chatLogSmart == true and W.said("Smart mode changes in chat on"))
W.lines, batches = {}, {}
ns.Apply.Write("sunShafts", 1)
ns.Apply.Write("graphicsSSAO", 1, "Restore original")
W.run(0.1)
lines = changedLines()
assert(#lines == 2 and lines[1]:find("Changed (smart mode): Sun shafts High to Low", 1, true) and lines[2]:find("Changed (Restore original): Ambient occlusion Good to Low", 1, true), "with chatLogSmart both print")
assert(#batches == 2 and batches[2].source == "restore")
W.lines = {}
ns.Apply.Write("sunShafts", 1, "test")
W.run(0.1)
assert(#changedLines() == 0, "no line when nothing changed")
W.slash("log off")
assert(db.options.chatLog == false and W.said("change log in chat off"))
batches = {}
ns.Apply.Write("sunShafts", 0, "test")
ns.Apply.Write("sunShafts", 1)
W.run(0.1)
assert(#changedLines() == 0 and #batches == 2, "no line with the chat log off, Smart's included; FSG_CHANGES still fires")
W.slash("log on")
W.lines = {}
local LONG = { groundEffectDensity = 128, groundEffectDist = 300, groundEffectFade = 200, terrainLodDist = 700, wmoLodDist = 900, horizonStart = 3000,
	lodObjectCullSize = 10, lodObjectFadeScale = 150, weatherDensity = 1, reflectionMode = 3, shadowNumCascades = 4, assaoBlurPassCount = 3, doodadLodScale = 200, ResampleAlwaysSharpen = 1 }
for cvar, value in pairs(LONG) do ns.Apply.Write(cvar, value, "Find my best settings") end
W.run(0.1)
lines = changedLines()
local parts = 0
for _, line in ipairs(lines) do
	local body = line:match("Changed %(Find my best settings%): (.*)$")
	assert(body and #body + #"Changed (Find my best settings): " <= 250, "split, each line within 250")
	for _ in (body .. ", "):gmatch(" to [^,]+, ") do parts = parts + 1 end
end
assert(#lines >= 2 and parts == 14, "long batch split over lines, nothing dropped")
W = new({ db = { version = 1, options = { chatLog = "yes", chatLogSmart = "yes" } } })
W.login()
assert(W.ns.db.options.chatLog == false and W.ns.db.options.chatLogSmart == false, "repaired to the defaults")
W = new({ db = { version = 1, options = { chatLog = false, chatLogSmart = true } } })
W.login()
assert(W.ns.db.options.chatLog == false and W.ns.db.options.chatLogSmart == true, "saved choices are kept")

W = new({ db = { version = 1, smart = { scaleFloor = 0.6 } } })
W.login()
assert(W.ns.db.smart.scaleFloor == 0.6, "a saved floor is not touched")

-- Goal + Pace: repaired; the frame cap captured and restored.
W = new()
W.login()
ns, db = W.ns, W.ns.db
assert(db.smart.goal == "balanced" and db.smart.pace == "balanced" and next(db.smart.goals) == nil and not W.said("repaired"), "fresh: balanced/balanced")
assert(db.original.maxFPS == "73" and db.original.useMaxFPS == "1", "frame cap captured at first load")
assert(not ns.Profiles.SetValue("default", "maxFPS", 60))
for _, preset in ipairs(ns.Catalog.PRESETS) do assert(preset.build().maxFPS == nil, "no frame cap in presets") end
W.cvars.maxFPS, W.cvars.useMaxFPS = "60", "0"
ns.Apply.RestoreOriginal()
assert(W.cvars.maxFPS == "73" and W.cvars.useMaxFPS == "1", "restore puts the frame cap back")
local function migrate(smart, extra)
	local saved = { version = 1, smart = smart, original = { maxFPS = "144", useMaxFPS = "1" } }
	for k, v in pairs(extra or {}) do saved[k] = v end
	W = new({ db = saved, cvars = { maxFPS = "60", useMaxFPS = "1" } })
	W.login()
	return W.ns.db.smart
end
local smart
smart = migrate({ goal = "turbo", pace = 3, goals = { city = "fps", raid = "nope", moon = "fidelity" } })
assert(smart.goal == "balanced" and smart.pace == "balanced" and W.same(smart.goals, { city = "fps" }) and W.said("repaired"), "bad goal, pace and goals dropped")
smart = migrate({ goal = "fidelity", pace = "aggressive", goals = "x" })
assert(smart.goal == "fidelity" and smart.pace == "aggressive" and next(smart.goals) == nil)
assert(W.ns.db.original.maxFPS == "144", "a captured frame cap is never overwritten")

-- Chat log reasons: a value Smart shaped is credited to smart mode (with the goal), the profile's own values to the
-- profile.
W = new()
local shaping = { on = false }
W.ns.Smart = {
	GOALS = { { key = "balanced", name = "Balanced" }, { key = "fidelity", name = "Fidelity" } },
	Goal = function(locKey) return locKey == "outdoor" and "fidelity" or "balanced" end,
	Enabled = function() return shaping.on end,
	SetEnabled = function(on) shaping.on = on W.ns.Fire("FSG_SMART", {}) end,
	State = function() return { status = "holding" } end,
	Adjust = function(_, values)
		local out = W.copy(values)
		out.RenderScale = 0.9
		return out
	end,
}
W.login()
W.run(4)
W.ns.db.options.chatLog = true
shaping.on = true
W.lines = {}
W.ns.Profiles.SetValue("default", "graphicsShadowQuality", 1)
W.run(0.1)
assert(W.said("Changed %(Open world: Default%): Shadow quality High to Fair$") and not W.said("smart mode"), "by default only the profile's line prints")
W.ns.db.options.chatLogSmart, W.lines = true, {}
W.cvars.RenderScale, W.cvars.graphicsShadowQuality = "0.75", "3"
W.ns.Profiles.SetValue("default", "graphicsShadowQuality", 2)
W.run(0.1)
assert(W.said("Changed %(Open world: Default%): Shadow quality High to Good$"), "the profile's value under the profile")
assert(W.said("Changed %(smart mode %(Fidelity%)%): Render scale 75%% to 90%%$"), "Smart's value under smart mode")

-- Nothing changes in combat: automatic writes are held (latest wins) and land as one batch at combat end.
W = new()
W.login()
ns, db = W.ns, W.ns.db
local batches = {}
ns.On("FSG_CHANGES", function(batch) batches[#batches + 1] = batch end)
W.setCombat(true)
W.clearWrites()
local ok, why = ns.Apply.Write("sunShafts", 0)
assert(not ok and why == "combat" and not W.wrote("sunShafts") and W.cvars.sunShafts == "1", "automatic write in combat: held")
for _ = 1, 3 do ns.Apply.Write("sunShafts", 2, "smart mode (Balanced)") end
ns.Apply.Write("maxFPS", 60)
assert(not db.unsupported.sunShafts, "combat never counts as a miss")
assert(ns.Apply.Write("graphicsSSAO", 1, "test", { user = true }) and W.cvars.graphicsSSAO == "1", "a user write lands in combat")
local profile = ns.Profiles.Create("Town", { graphicsShadowQuality = 1 })
assert(W.cvars.graphicsShadowQuality == "3", "the new profile is not used here yet")
ns.Profiles.Assign("city", profile)
W.mapID = 84
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(3.5)
assert(ns.Location.Current().key == "city" and W.cvars.graphicsShadowQuality == "3", "a location change in combat waits")
W.clearWrites()
batches = {}
W.run(0.1)
W.setCombat(false)
assert(W.cvars.sunShafts == "2" and W.cvars.maxFPS == "60" and W.cvars.graphicsShadowQuality == "1", "applied at combat end, latest value")
local count = 0
for _, w in ipairs(W.writes) do if w[1] == "sunShafts" or w[1] == "graphicsShadowQuality" then count = count + 1 end end
assert(count == 2, "each written once")
W.run(0.1)
assert(#batches == 2 and batches[1].reason == "after combat" and #batches[1].changes == 1 and batches[2].reason == "City: Town", "Smart's held value as held, the profile's from a fresh refresh")
W.setCombat(true)
ns.Apply.Write("sunShafts", 0)
ns.Apply.RestoreOriginal()
W.clearWrites()
W.setCombat(false)
assert(W.cvars.sunShafts == "1" and not W.wrote("sunShafts"), "restore works in combat and drops held writes")
W.setCombat(false)
assert(W.cvars.sunShafts == "1")

-- Notifications the player turned on stay on.
local QUIET = { "announce", "suggest", "smartNotice", "notifyProfile", "chatLog", "chatLogSmart" }
local loud = {}
for _, key in ipairs(QUIET) do loud[key] = true end
W = new({ db = { version = 1, options = W.copy(loud) } })
W.login()
for _, key in ipairs(QUIET) do assert(W.ns.db.options[key] == true, key .. " kept on") end

-- Announce off: a heavy change waits for a loading screen, else lands quietly after 10 minutes out of combat.
local function heavyWaiting()
	W = new()
	W.login()
	W.run(4)
	ns, db = W.ns, W.ns.db
	W.clearWrites()
	W.lines = {}
	-- Not the player's own edit (that lands at once): a value the refresh finds different.
	db.profiles.default.values.graphicsTextureResolution = 0
	ns.Apply.Refresh("location")
	assert(not W.wrote("graphicsTextureResolution") and ns.Apply.Pending().quiet and #W.lines == 0, "waits silently")
end
heavyWaiting()
W.fire("PLAYER_ENTERING_WORLD", false, true)
W.run(1)
assert(W.cvars.graphicsTextureResolution == "0", "applied at the next loading screen")
W.run(601, 1)
local count = 0
for _, w in ipairs(W.writes) do if w[1] == "graphicsTextureResolution" then count = count + 1 end end
assert(count == 1, "not written again by the fallback")
heavyWaiting()
W.run(590, 1)
assert(W.cvars.graphicsTextureResolution == "2", "still waiting before 10 minutes")
W.setCombat(true)
W.run(20, 1)
assert(W.cvars.graphicsTextureResolution == "2", "not in combat")
W.setCombat(false)
assert(W.cvars.graphicsTextureResolution == "0" and #W.lines == 0, "lands quietly after combat once 10 minutes passed")
heavyWaiting()
W.run(601, 1)
assert(W.cvars.graphicsTextureResolution == "0", "lands after 10 minutes with no loading screen")

-- fpsPulse on by default; smart.ceiling kept only as { fps > 0, t }.
W = new()
W.login()
assert(W.ns.db.options.fpsPulse == true and W.ns.db.smart.ceiling == nil)
W = new({ db = { version = 1, options = { fpsPulse = false }, smart = { ceiling = { fps = 144, t = 1700000000, extra = 1 } } } })
W.login()
assert(W.ns.db.options.fpsPulse == false and W.same(W.ns.db.smart.ceiling, { fps = 144, t = 1700000000 }), "kept")
W = new({ db = { version = 1, smart = { ceiling = { fps = 55, t = 1700000000, confirmed = true } } } })
W.login()
assert(W.same(W.ns.db.smart.ceiling, { fps = 55, t = 1700000000, confirmed = true }), "confirmed survives a reload")
for _, bad in ipairs({ { fps = 0, t = 1 }, { fps = 60 }, { fps = "60", t = 1 }, { fps = 0 / 0, t = 1 }, 5 }) do
	W = new({ db = { version = 1, options = { fpsPulse = "yes" }, smart = { ceiling = bad } } })
	W.login()
	assert(W.ns.db.smart.ceiling == nil and W.ns.db.options.fpsPulse == true and W.said("repaired"), "bad ceiling dropped")
end

-- Profile hold (macros): one profile everywhere until released, location assignments untouched.
W = new()
W.login()
W.run(4)
ns, db = W.ns, W.ns.db
P, L = ns.Profiles, ns.Location
local town = P.Create("Town", { graphicsShadowQuality = 1 })
local raidSet = P.Create("Raid set", { graphicsShadowQuality = 0 })
local fastSet = P.Create("Fast", { graphicsShadowQuality = 4, graphicsTextureResolution = 0 })
P.Assign("city", town)
P.Assign("raid", raidSet)
P.SetOverride("map:84", "Stormwind City", raidSet)
local locations, overrides = W.copy(db.locations), W.copy(db.overrides)
local changes = 0
ns.On("FSG_PROFILES_CHANGED", function() changes = changes + 1 end)
assert(P.Held() == nil and L.ProfileFor() == "default")
W.lines = {}
W.slash("profile fast")
assert(P.Held() == fastSet and db.held == fastSet and W.said("holding Fast everywhere %(/fsg profile auto goes back%)"))
local places = { { key = "city", overrideKey = "map:1" }, { key = "raid", overrideKey = "instance:409" }, { key = "outdoor", overrideKey = "map:84" } }
for _, loc in ipairs(places) do
	local id, source = L.ProfileFor(loc)
	assert(id == fastSet and source == "held", loc.key .. " resolves to the held profile")
end
assert(L.ProfileFor(places[1], true) == town and L.ProfileFor(places[3], true) == raidSet, "assigned ignores the hold")
assert(W.same(db.locations, locations) and W.same(db.overrides, overrides), "assignments untouched")
assert(ns.Apply.Active().source == "held" and ns.Apply.Active().profileName == "Fast")
assert(W.cvars.graphicsShadowQuality == "4", "applied")
W.slash("profile")
assert(W.said("^.*holding Fast$"))
local before = changes
assert(P.Hold(fastSet) and changes == before, "unchanged hold: no fire")
assert(not P.Hold("nope") and P.Held() == fastSet, "unknown id refused")
W.lines = {}
W.slash("profile toggle FAST")
assert(P.Held() == nil and W.said("back to switching by location") and W.cvars.graphicsShadowQuality == "3", "toggle releases")
assert(L.ProfileFor(places[1]) == town and L.ProfileFor(places[2]) == raidSet and L.ProfileFor(places[3]) == raidSet, "release restores the per-location result")
W.slash("profile toggle Fast")
assert(P.Held() == fastSet, "toggle holds")
W.slash("profile toggle Fast")
assert(P.Held() == nil, "toggle twice = back to automatic")
W.lines = {}
W.slash("profile auto")
assert(W.said("no profile is held"))
W.slash("profile Nowhere")
assert(P.Held() == nil and W.said("no profile named \"Nowhere\""), "unknown name: no change")

-- The chat log credits a hold.
db.options.chatLog = true
W.lines = {}
P.Hold(town)
W.run(0.1)
assert(W.said("Changed %(held: Town%): Shadow quality High to Fair"), "reason held: <name>")
W.lines = {}
P.Hold(nil)
W.run(0.1)
assert(W.said("Changed %(Open world: Default%): Shadow quality Fair to High"), "after a release the usual reason")

-- Persists in the saved table; a missing profile is repaired; Delete releases.
P.Hold(raidSet)
local saved = W.copy(db)
W = new({ db = saved })
W.login()
assert(W.ns.Profiles.Held() == raidSet and select(2, W.ns.Location.ProfileFor()) == "held", "survives a reload")
saved = W.copy(W.ns.db)
saved.held = "p999"
W = new({ db = saved })
W.login()
assert(W.ns.db.held == nil and W.said("repaired"), "a missing held profile becomes nil")
ns, db, P = W.ns, W.ns.db, W.ns.Profiles
P.Hold(raidSet)
assert(P.Delete(raidSet) and db.held == nil and P.Held() == nil, "Delete releases")

-- Switching off refuses; use and restore release.
P.Hold(town)
ns.Apply.SetSwitching(false)
W.lines = {}
W.slash("profile Fast")
assert(db.held == town and W.said("Smart Graphics|r is turned off; turn it on in /fsg"), "refused, nothing stored")
assert(not P.Hold(nil) and db.held == town)
ns.Apply.SetSwitching(true)
W.slash("use Fast")
assert(db.held == nil and db.locations.city == fastSet and ns.Location.ProfileFor() == fastSet, "use releases, then assigns everywhere")
P.Hold(town)
W.slash("restore")
assert(db.held == nil and P.Held() == nil, "restore releases")

-- A hold in combat is the player's action: written at once, heavy settings too (contract 3).
W = new()
W.login()
W.run(4)
ns, db, P = W.ns, W.ns.db, W.ns.Profiles
local combatSet = P.Create("Combat", { graphicsShadowQuality = 1, graphicsTextureResolution = 0 })
W.setCombat(true)
W.slash("profile combat")
assert(P.Held() == combatSet and W.cvars.graphicsShadowQuality == "1", "written in combat")
assert(W.cvars.graphicsTextureResolution == "0" and ns.Apply.Pending() == nil, "heavy at once")
W.setCombat(false)
W.slash("help")
assert(W.said("profile <name>|auto|toggle <name> %(hold a profile, for macros%)"))

-- What's new: version order.
local C = W.ns.News.Compare
local chain = { "1.0.0-beta.1", "1.0.0-beta.2", "1.0.0-rc.0", "1.0.0", "1.0.1", "1.1.0" }
for i = 1, #chain - 1 do assert(C(chain[i], chain[i + 1]) == -1 and C(chain[i + 1], chain[i]) == 1, chain[i] .. " < " .. chain[i + 1]) end
assert(C("1.10.0", "1.9.0") == 1 and C("v1.2.0", "1.2.0") == 0 and C("1.0.0-beta.2", "1.0.0-beta.2") == 0)
W.meta.Version = "v1.0.0-beta.3"
assert(ns.News.Running() == "1.0.0-beta.3", "the packager's leading v is dropped")
assert(C("1.0.0-beta", "1.0.0-beta.1") == -1 and C("1.0.0-1", "1.0.0-beta") == -1 and C("1.0.0-beta.10", "1.0.0-beta.9") == 1)
for _, dev in ipairs({ "@project-version@", "1.4.0-3-gabc1234", "", "1.0", "1.0.0-", "1.0.0-beta..1" }) do
	assert(C(dev, "1.0.0") == nil and C("1.0.0", dev) == nil, "dev build: " .. dev)
end
assert(C(nil, "1.0.0") == nil)

-- What's new: state on load.
local NEWS = {
	{ version = "1.6.0", blocks = {} }, { version = "1.5.0", blocks = {} }, { version = "1.5.0-beta.1", blocks = {} },
	{ version = "1.4.0", blocks = {} }, { version = "1.3.0", blocks = {} }, { version = "1.2.0", blocks = {} },
	{ version = "1.1.0", blocks = {} }, { version = "1.0.0", blocks = {} },
}
local function versions(list)
	local out = {}
	for i, entry in ipairs(list) do out[i] = entry.version end
	return table.concat(out, " ")
end
local function newsAt(version, saved, data)
	W = new({ db = saved, meta = { Version = version, ["X-Website"] = "https://example.invalid/fsg" } })
	W.ns.NEWS = data or NEWS
	W.login()
	return W.ns, W.ns.db, W.ns.News
end
local N
ns, db, N = newsAt("1.5.0")
assert(db.news.seen == "1.5.0" and db.news.never == nil and N.Pending() == nil, "fresh install: nothing")
assert(N.Running() == "1.5.0" and N.Website() == "https://example.invalid/fsg")
local betas = { { version = "1.0.0-beta.3", blocks = {} }, { version = "1.0.0-beta.2", blocks = {} }, { version = "1.0.0-beta.1", blocks = {} } }
ns, db, N = newsAt("1.0.0-beta.3", { version = 1, options = {} }, betas)
assert(db.news.seen == "1.0.0-beta.2", "existing data starts at the baseline")
local pending = N.Pending()
assert(versions(pending.entries) == "1.0.0-beta.3" and pending.older == false and pending.from == "1.0.0-beta.2")
for _, dev in ipairs({ "@project-version@", "1.4.0-3-gabc1234", "" }) do
	ns, db, N = newsAt(dev, { version = 1, options = {} })
	assert(db.news == nil and N.Running() == nil and N.Pending() == nil, "dev build: no news key " .. dev)
	N.Close(true)
	assert(db.news == nil, "dev build: Close writes nothing")
	assert(versions(N.Current().entries) == "1.6.0" and N.Current().dev == true, "dev build: newest notes")
end
ns, db, N = newsAt(nil, { version = 1 })
assert(db.news == nil and N.Running() == nil)
ns, db, N = newsAt("1.5.0", { version = 1, news = "broken" })
assert(W.said("repaired") and db.news.seen == "1.0.0-beta.2" and db.news.never == nil)
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = 3, never = "yes" } })
assert(db.news.seen == "1.0.0-beta.2" and db.news.never == nil)
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = "1.4.0", never = true } })
assert(db.news.seen == "1.4.0" and db.news.never == true and N.Pending() == nil, "never: nothing")

-- What's new: Pending.
ns, db, N = newsAt("1.6.0", { version = 1, news = { seen = "1.0.0" } })
pending = N.Pending()
assert(versions(pending.entries) == "1.6.0 1.5.0 1.5.0-beta.1 1.4.0 1.3.0" and pending.older == true and pending.from == "1.0.0", "newest first, at most 5")
assert(db.news.seen == "1.0.0", "Pending stores nothing")
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = "1.3.0" } })
assert(versions(N.Pending().entries) == "1.5.0 1.5.0-beta.1 1.4.0" and N.Pending().older == false, "nothing newer than running")
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = "1.5.0-beta.1" } })
assert(versions(N.Pending().entries) == "1.5.0", "pre-release to release: the release only")
ns, db, N = newsAt("1.4.0", { version = 1, news = { seen = "1.5.0" } })
assert(N.Pending() == nil and db.news.seen == "1.5.0", "downgrade: nil, seen kept")
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = "1.5.0" } })
assert(N.Pending() == nil and db.news.seen == "1.5.0", "same version")
ns, db, N = newsAt("1.7.1", { version = 1, news = { seen = "1.6.0" } })
assert(N.Pending() == nil and db.news.seen == "1.7.1", "nothing for players: seen moves quietly")
ns, db, N = newsAt("1.6.0", { version = 1, news = { seen = "1.0.0" } })
ns.NEWS = nil
assert(N.Pending() == nil and N.Current() == nil and db.news.seen == "1.0.0", "no data: nothing, seen kept")

-- What's new: Current and Close.
ns, db, N = newsAt("1.5.0", { version = 1, news = { seen = "1.0.0" } })
assert(versions(N.Current().entries) == "1.5.0" and not N.Current().dev)
ns, db, N = newsAt("1.5.1", { version = 1, news = { seen = "1.0.0" } })
assert(#N.Current().entries == 0, "no entry for the running version")
N.Close()
assert(db.news.seen == "1.5.1" and db.news.never == nil and N.Pending() == nil, "Close stores seen")
db.news.seen = "1.0.0"
N.Close(true)
assert(db.news.seen == "1.5.1" and db.news.never == true, "ticked stores never")
local reloaded = W.copy(ForeverSmartGraphicsDB)
ns, db, N = newsAt("1.6.0", reloaded)
assert(db.news.never == true and N.Pending() == nil, "never survives a reload")

-- What's new: /fsg whatsnew.
local shown = 0
ns.ShowWhatsNew = function() shown = shown + 1 end
W.slash("whatsnew")
assert(db.news.never == nil and W.said("What's new is on again: it opens after each update%.") and shown == 1)
W.lines = {}
W.slash("whatsnew")
assert(not W.said("on again") and shown == 2)
ns.NEWS = nil
W.slash("whatsnew")
assert(W.said("Nothing new for players in this version%.") and shown == 2)
ns, db, N = newsAt("1.6.0", { version = 1 })
W.slash("whatsnew")
assert(W.said("window not loaded"), "Core stub until the window replaces it")
W.slash("help")
assert(W.said("| whatsnew %(what changed in this version%) |"))
ns, db, N = newsAt("@project-version@", { version = 1 })
ns.ShowWhatsNew = function() shown = shown + 1 end
W.slash("whatsnew")
assert(db.news == nil and shown == 3, "dev build: opens, writes nothing")

-- Render scale above 100% and anti-aliasing through a profile.
W = new()
W.login()
ns, db = W.ns, W.ns.db
assert(db.original.ffxAntiAliasingMode == "1", "AA captured on a fresh install")
db.profiles.default.values.RenderScale, db.profiles.default.values.ffxAntiAliasingMode = 1.35, 3
ns.Apply.Refresh("test", nil, { user = true })
assert(W.cvars.RenderScale == "1.35" and W.cvars.ffxAntiAliasingMode == "3", "written and read back")
assert(ns.Catalog.BuildPreset("ultra").RenderScale == 1 and ns.Catalog.BuildPreset("fps").RenderScale == 0.6, "presets unchanged")
local saved = W.copy(ForeverSmartGraphicsDB)
saved.original.ffxAntiAliasingMode = nil
W = new({ db = saved, cvars = { ffxAntiAliasingMode = "2" } })
W.login()
assert(W.ns.db.original.ffxAntiAliasingMode == "2" and W.ns.db.original.RenderScale == saved.original.RenderScale, "an older db gains the new cvar, the rest kept")

-- E1: Core keeps every goal and pace Smart.lua knows across a reload (Eco is gone from both lists since 1.1.0).
GetUnitSpeed = GetUnitSpeed or function() return 0 end
local FULL = { "Core.lua", "NewsData.lua", "News.lua", "Catalog.lua", "Profiles.lua", "Location.lua", "Apply.lua", "Smart.lua" }
W = new({ files = FULL })
W.login()
for _, goal in ipairs(W.ns.Smart.GOALS) do
	for _, pace in ipairs(W.ns.Smart.PACES) do
		local saved = W.copy(W.ns.db)
		saved.smart.goal, saved.smart.pace, saved.smart.goals = goal.key, pace.key, { raid = goal.key }
		local R = new({ db = saved, files = FULL })
		R.login()
		local s = R.ns.db.smart
		assert(s.goal == goal.key and s.pace == pace.key and s.goals.raid == goal.key and not R.said("repaired"), goal.key .. "/" .. pace.key .. " survives a reload")
	end
end

-- E4: a change in the game's own Options sticks when nothing in the addon sets that setting.
W = new()
W.login()
W.run(4)
ns, db = W.ns, W.ns.db
C_CVar.SetCVar("graphicsShadowQuality", "5")
C_CVar.SetCVar("RenderScale", "1")
C_CVar.SetCVar("maxFPS", "144")
W.clearWrites()
W.mapID, W.zone = 1413, "The Barrens"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(1)
assert(#W.writes == 0 and W.cvars.graphicsShadowQuality == "5" and W.cvars.RenderScale == "1", "the Options change is kept at the next refresh")
assert(db.original.graphicsShadowQuality == "5" and db.original.maxFPS == "144", "adopted as the player's own value")
ns.Profiles.SetValue("default", "graphicsSSAO", 1)
C_CVar.SetCVar("graphicsSSAO", "4")
assert(db.original.graphicsSSAO == "3", "a setting Default sets is not adopted")
ns.Apply.Refresh("location")
assert(W.cvars.graphicsSSAO == "1", "and the profile's value comes back")
local R = new({ db = W.copy(db), cvars = { graphicsShadowQuality = "5", RenderScale = "1" } })
R.login()
R.run(2)
assert(R.cvars.graphicsShadowQuality == "5" and R.cvars.RenderScale == "1" and not R.wrote("graphicsShadowQuality"), "and next session")
-- First login on a machine whose own value is outside the Catalog range: nothing written.
W = new({ cvars = { graphicsParticleDensity = "0", ResampleQuality = "4" } })
W.login()
W.run(2)
assert(#W.writes == 0 and W.cvars.graphicsParticleDensity == "0" and W.cvars.ResampleQuality == "4", "the player's out-of-range value is not clamped")
-- Smart mode on: an outside change is not adopted (Smart decides those settings).
W = new()
W.ns.Smart = { Enabled = function() return true end, SetEnabled = function() end, State = function() return { status = "holding" } end, Adjust = function(_, v) return v end }
W.login()
C_CVar.SetCVar("graphicsShadowQuality", "5")
assert(W.ns.db.original.graphicsShadowQuality == "3", "not adopted while Smart mode is on")

-- E3: limits and unsupported settings are rediscovered every session.
W = new()
W.login()
W.ignore.vrsValar = "x"
W.ns.Apply.Write("vrsValar", 2)
W.ns.Apply.Write("vrsValar", 1)
W.clamp.sunShafts = 1
W.ns.Apply.Write("sunShafts", 2)
assert(W.ns.db.unsupported.vrsValar and W.ns.db.limits.sunShafts == 1)
local again = new({ db = W.copy(W.ns.db) })
again.login()
assert(next(again.ns.db.unsupported) == nil and next(again.ns.db.limits) == nil and next(again.ns.db.limitSides) == nil and not again.said("repaired"), "a refused value is not unsupported next session")

-- E5a: a profile's hidden settings go back to the original in the next session too.
W = new()
W.login()
W.run(4)
local rich = W.ns.Profiles.Create("Rich", { shadowSoft = 1, groundEffectDensity = 256 })
W.ns.Profiles.Assign("outdoor", rich)
assert(W.cvars.shadowSoft == "1" and W.ns.db.overridden.shadowSoft and W.ns.db.overridden.groundEffectDensity)
local saved = W.copy(W.ns.db)
saved.locations.outdoor = nil
saved.overridden.bogus, saved.overridden.graphicsSSAO = true, true
W = new({ db = saved, cvars = { shadowSoft = "1", groundEffectDensity = "256" } })
W.login()
W.run(2)
assert(W.cvars.shadowSoft == "0" and W.cvars.groundEffectDensity == "64" and next(W.ns.db.overridden) == nil, "back to the original next session")
assert(W.said("repaired 2 "), "only hidden Catalog cvars are kept in the set")

-- E7: saved values are repaired against the static range, not this session's machine range; newer data is kept.
W = new({ maxScale = 2.0 })
W.login()
local sharp = W.ns.Profiles.Create("Sharp", { RenderScale = 1.5, ffxAntiAliasingMode = 4, graphicsParticleDensity = 1 })
W.ns.db.profiles[sharp].values.graphicsParticleDensity = 0
W = new({ db = W.copy(W.ns.db), maxScale = 1.0, aa = { true, false, false } })
W.login()
local values = W.ns.Profiles.Get(sharp).values
assert(values.RenderScale == 1.5 and values.ffxAntiAliasingMode == 4 and values.graphicsParticleDensity == 0 and not W.said("repaired"), "a smaller display does not rewrite the profile")
assert(W.ns.Profiles.Effective(sharp).RenderScale == 1 and W.ns.Profiles.Effective(sharp).ffxAntiAliasingMode == 2, "clamped at use")
W = new({ db = { version = 3, profiles = { default = { name = "Default", values = { futureCvar = 3, RenderScale = 0.77 } } } } })
W.login()
assert(W.ns.db.version == 3 and W.ns.db.profiles.default.values.futureCvar == 3 and W.ns.db.profiles.default.values.RenderScale == 0.77 and W.said("newer version"), "newer data kept as it is")

-- E20: a value held for a place the player already left is never written; only the current place's refresh lands.
W = new()
W.login()
W.run(4)
local town = W.ns.Profiles.Create("Town", { graphicsShadowQuality = 1 })
W.ns.Profiles.Assign("city", town)
W.setCombat(true)
W.mapID = 84
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(4)
W.mapID = 1412
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(4)
W.clearWrites()
W.setCombat(false)
assert(#W.writes == 0 and W.cvars.graphicsShadowQuality == "3", "the stale held value is dropped")

-- E8: switching off drops a counting-down heavy change and everything held for combat end.
W = new()
W.login()
W.run(4)
ns, db = W.ns, W.ns.db
db.options.announce = true
local spot2 = ns.Profiles.Create("Spot", { graphicsTextureResolution = 0 })
ns.Profiles.SetOverride("map:1413", "Spot", spot2)
W.mapID = 1413
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.5)
assert(ns.Apply.Pending())
ns.Apply.SetSwitching(false)
W.clearWrites()
W.run(11)
assert(ns.Apply.Pending() == nil and W.liveTickers() == 0 and #W.writes == 0 and W.cvars.graphicsTextureResolution == "2", "4a: nothing lands after switching off")
ns.Apply.SetSwitching(true)
ns.Apply.ApplyPending()
local cities = ns.Profiles.Create("Cities", { graphicsShadowQuality = 1 })
ns.Profiles.Assign("city", cities)
W.setCombat(true)
W.mapID = 84
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(4)
ns.Apply.Write("sunShafts", 2)
ns.Apply.SetSwitching(false)
W.clearWrites()
W.setCombat(false)
assert(#W.writes == 0 and W.cvars.graphicsShadowQuality ~= "1" and W.cvars.sunShafts == "1", "4b: nothing held lands after switching off")
-- Switching off turns Smart mode off first, while refreshes still run.
W = new()
local order = {}
local on = true
W.ns.Smart = {
	Enabled = function() return on end,
	SetEnabled = function(v) on = v order[#order + 1] = "smart off, switching " .. tostring(W.ns.db.options.switching) W.ns.Fire("FSG_SMART") end,
	State = function() return { status = "holding" } end,
	Adjust = function(_, v) return v end,
}
W.login()
W.ns.Apply.SetSwitching(false)
assert(order[1] == "smart off, switching true" and W.ns.db.options.switching == false, "Smart mode off first")

-- E10: restore stops Find my best settings first and ends with switching off.
W = new()
local stopped
W.ns.Calibrate = {
	State = function() return { running = not stopped } end,
	Stop = function(opts) stopped = opts W.ns.Apply.SetSwitching(true) return true end,
}
W.login()
W.ns.Apply.SetSwitching(false)
W.slash("restore")
assert(stopped and stopped.keepOff and W.ns.db.options.switching == false and W.said("put your original settings back and is turned off; turn it on in /fsg"), "Calibrate stopped, switching stays off")

-- E11, E15, E17: use releases a hold through AssignAll; reserved words only as the whole argument; usage lines.
W = new()
W.login()
W.run(4)
ns, db, P = W.ns, W.ns.db, W.ns.Profiles
local autoLow, toggleTest, raidP = P.Create("Auto low", { graphicsSSAO = 0 }), P.Create("Toggle test", { graphicsSSAO = 1 }), P.Create("Raid", { graphicsSSAO = 2 })
P.Hold(raidP)
assert(P.AssignAll(autoLow) and P.Held() == nil and ns.Apply.Active().profileId == autoLow, "AssignAll releases a held profile")
W.slash("profile Auto low")
assert(P.Held() == autoLow, "a name starting with auto")
W.slash("profile Toggle test")
assert(P.Held() == toggleTest, "a name starting with toggle")
W.slash("profile toggle Toggle test")
assert(P.Held() == nil, "toggle form still works")
W.lines = {}
W.slash("use")
W.slash("profile toggle")
assert(W.said("Usage: /fsg use <profile name>") and W.said("Usage: /fsg profile toggle <profile name>"))
ns.Apply.SetSwitching(false)
W.lines = {}
W.slash("use Raid")
assert(W.said("Raid is now used everywhere %(Smart Graphics is turned off, so nothing changes until you turn it on%)") and db.locations.city == raidP)
W.slash("help")
for _, word in ipairs({ "goal <", "pace <", "findbest", "| finish", "| stop", "applynow" }) do assert(W.said(word:gsub("%p", "%%%0")), "help lists " .. word) end

-- E13: particle density follows the game's menu: 0..4 Low..Ultra with secondary lighting, else 1..5.
C_VideoOptions = { IsSecondaryLightingSupported = function() return true end }
W = new()
local particles = W.ns.Catalog.Get("graphicsParticleDensity")
assert(particles.min == 0 and particles.max == 4 and W.ns.Catalog.Format("graphicsParticleDensity", 0) == "Low" and W.ns.Catalog.Format("graphicsParticleDensity", 4) == "Ultra")
C_VideoOptions = nil
W = new()
particles = W.ns.Catalog.Get("graphicsParticleDensity")
assert(particles.min == 1 and particles.max == 5 and W.ns.Catalog.Format("graphicsParticleDensity", 5) == "Ultra")

-- E21: value names as the game's menu shows them.
local F = W.ns.Catalog.Format
assert(F("graphicsPBRLiquidDetail", 0) == "Low" and F("graphicsPBRLiquidDetail", 1) == "High" and F("graphicsPBRLiquidDetail", 2) == "Ultra")
assert(F("graphicsComputeEffects", 0) == "Low" and F("graphicsComputeEffects", 1) == "Fair" and F("graphicsComputeEffects", 4) == "Ultra")
assert(F("graphicsTextureResolution", 1) == "Fair" and F("graphicsTextureResolution", 2) == "High")
assert(F("graphicsLightMode", 0) == "Fair" and F("graphicsLightMode", 3) == "Ultra")

-- E12: selftest says whether the Raid and Battleground graphics set is in use.
W = new({ cvars = { RAIDsettingsEnabled = "1" } })
function GetCurrentGraphicsSetting() return 1 end
W.login()
W.slash("selftest")
assert(W.said("selftest: Raid and Battleground graphics set turned on, active now: yes"))
GetCurrentGraphicsSetting = nil

-- E18: a name cut at 32 bytes never ends in half a letter.
W = new()
W.login()
local cyr = string.rep("\208\175", 17)
local cut = W.ns.Profiles.Get(W.ns.Profiles.Create("x" .. cyr, {})).name
assert(#cut == 31 and cut:byte(-1) == 175, "a whole letter dropped, not half")
assert(W.ns.Cut("abc", 2) == "ab" and W.ns.Cut("a\226\130\172", 3) == "a" and W.ns.Cut("a\226\130\172", 4) == "a\226\130\172")
local saved = W.copy(W.ns.db)
saved.profiles.p1.name = "y" .. cyr
W = new({ db = saved })
W.login()
assert(#W.ns.Profiles.Get("p1").name == 31)

-- E19: a seen version the order can't read counts as missing; a broken news table does not stop /fsg whatsnew.
W = new({ db = { version = 1, news = { seen = "garbage" } }, meta = { Version = "1.0.0" } })
W.login()
assert(W.ns.db.news.seen == "1.0.0-beta.2" and W.said("repaired"), "unreadable seen is reset to the baseline")
W.ns.db.news = "broken"
W.ns.ShowWhatsNew = function() end
W.slash("whatsnew")

-- E22: a place added on the parent map covers the maps inside it.
W = new()
C_Map.GetMapInfo = function(id) return id == 85 and { parentMapID = 84 } or { parentMapID = 0 } end
W.login()
W.run(4)
local city2 = W.ns.Profiles.Create("Capital", { graphicsSSAO = 1 })
W.ns.Profiles.SetOverride("map:84", "Stormwind City", city2)
W.mapID = 85
W.fire("ZONE_CHANGED")
-- Walking from open world into a city map: counts after the 3 s settle.
W.run(3.5)
assert(W.ns.Location.Current().parentKey == "map:84" and select(2, W.ns.Location.ProfileFor()) == "place" and W.cvars.graphicsSSAO == "1", "parent override")
local own = W.ns.Profiles.Create("Own", { graphicsSSAO = 0 })
W.ns.Profiles.SetOverride("map:85", "Old Town", own)
assert(W.ns.Location.ProfileFor() == own, "the map's own override wins")

-- E24: use the addon, copy the saved table, load again: no "repaired" line.
W = new({ meta = { Version = "1.0.0" } })
W.login()
W.run(4)
P = W.ns.Profiles
local rt = P.Create("Round trip", { RenderScale = 1.35, ffxAntiAliasingMode = 3, shadowSoft = 1, shadowTextureSize = 1024 })
P.Assign("city", rt)
P.SetOverride("map:84", "Stormwind City", rt)
P.Hold(rt)
W.ns.db.smart.ceiling = { fps = 60, t = 1700000000, confirmed = true }
W.ns.db.smart.goal, W.ns.db.smart.goals.raid, W.ns.db.smart.capAtTarget = "balanced", "fidelity", true
W.ns.db.options.calibratePos = { point = "TOP", x = 1, y = 2 }
W.ns.Apply.Write("sunShafts", 2)
W.fire("PLAYER_LOGOUT")
local R = new({ db = W.copy(ForeverSmartGraphicsDB), meta = { Version = "1.0.0" } })
R.login()
assert(not R.said("repaired") and R.ns.Profiles.Held() == rt and R.ns.db.smart.goal == "balanced" and R.ns.db.smart.capAtTarget == true and R.ns.db.smart.ceiling.confirmed, "a used saved table loads clean")

-- N1: the Raid and Battleground graphics set counts only while it is turned on and the game uses it; FSG_RAIDSET on
-- a change, at a location and when the option flips; profiles are still written; /fsg status says so last.
W = new({ cvars = { RAIDsettingsEnabled = "1" } })
local raidFired = {}
W.ns.On("FSG_RAIDSET", function(on) raidFired[#raidFired + 1] = on end)
W.login()
W.run(1)
assert(W.ns.Apply.RaidSet() == false and #raidFired == 0, "turned on but the normal set in use: not the raid set")
W.graphicsSet = 1
W.instance = { "Ragefire Chasm", "party", 1, "", 5, 0, false, 389 }
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(1)
assert(W.ns.Apply.RaidSet() == true and W.same(raidFired, { true }), "fires once at the location")
local raidP = W.ns.Profiles.Create("Raid set", { graphicsSSAO = 0 })
W.ns.Profiles.Assign("dungeon", raidP)
assert(W.cvars.graphicsSSAO == "0", "profiles are still written while the raid set is in use")
W.lines = {}
W.slash("status")
assert(W.lines[#W.lines]:find("the game's Raid and Battleground graphics set is in use here", 1, true), "status ends with the raid set")
W.slash("selftest")
assert(W.said("active now: yes"))
W.cvars.RAIDsettingsEnabled = "0"
W.fire("CVAR_UPDATE", "RAIDsettingsEnabled")
assert(W.ns.Apply.RaidSet() == false and W.same(raidFired, { true, false }), "the option turned off ends it")
W.lines = {}
W.slash("status")
assert(not W.said("Raid and Battleground"))
local savedSet = GetCurrentGraphicsSetting
GetCurrentGraphicsSetting = function() error("no") end
W.cvars.RAIDsettingsEnabled = "1"
assert(W.ns.Apply.RaidSet() == false, "a failing API is not the raid set")
GetCurrentGraphicsSetting = savedSet

-- N2: a value the game says this machine lacks is never written and never counts as a miss; any unclear answer is
-- supported.
W = new()
W.login()
local C, A = W.ns.Catalog, W.ns.Apply
W.vrn.graphicsShadowQuality = { [5] = 2 }
W.vrn.shadowrt = { [1] = 11, [2] = 0, [3] = 99 }
assert(C.Supported("graphicsShadowQuality", 5) == false and C.Supported("graphicsShadowQuality", 4) == true)
assert(C.Supported("shadowrt", 1) == false and C.Supported("shadowrt", 2) and C.Supported("shadowrt", 3), "only a known reason refuses")
W.vrn.RenderScale, W.vrn.groundEffectDensity = { [1] = 1 }, { [64] = 1 }
assert(C.Supported("RenderScale", 1) and C.Supported("groundEffectDensity", 64) and C.Supported("maxFPS", 60), "settings the menu never checks")
W.vrn.vrsValar = { [1] = "VRN_UNSUPPORTED" }
assert(C.Supported("vrsValar", 1) and C.Supported("graphicsShadowQuality", "x") and C.Supported("bogus", 1))
local savedCheck = IsGraphicsSettingValueSupported
IsGraphicsSettingValueSupported = function() error("no") end
assert(C.Supported("graphicsShadowQuality", 5), "a failing check is supported")
IsGraphicsSettingValueSupported = nil
assert(C.Supported("graphicsShadowQuality", 5), "a missing check is supported")
IsGraphicsSettingValueSupported = savedCheck
W.clearWrites()
for _ = 1, 3 do
	local ok, why = A.Write("graphicsShadowQuality", 5)
	assert(ok == false and why == "unsupported")
end
assert(not W.wrote("graphicsShadowQuality") and not W.ns.db.unsupported.graphicsShadowQuality, "not tried, no miss counted")
assert(A.Write("graphicsShadowQuality", 4) and W.cvars.graphicsShadowQuality == "4")

-- N3: the report is plain text, one fact per line, with no player names; /fsg report hands it to ns.ShowReport, which
-- prints it to chat while the window is not loaded.
W = new({ cvars = { RAIDsettingsEnabled = "1", gxApi = "metal", vsync = "0", maxFPSBk = "30", useMaxFPSBk = "0" }, meta = { Version = "1.1.0" } })
W.addons = { { "ForeverSmartGraphics", true }, { "FPSMonitor", true }, { "Details", true }, { "GraphicsPlus", false }, { "ShadowedUnitFrames", true } }
W.vrn.shadowrt = { [1] = 11, [2] = 11, [3] = 11 }
W.login()
W.ns.db.limits.RenderScale, W.ns.db.limitSides.RenderScale = 1.5, "max"
W.ns.db.unsupported.vrsValar = true
local report = W.ns.Report()
for line in report:gmatch("[^\n]+") do assert(line == "Forever Smart Graphics report" or line == "Settings now:" or line == "Health:" or line:find("^[%w%p ][^:]*: "), "label: value " .. line) end
for _, want in ipairs({ "Addon version: 1.1.0", "Client: 1.60.1 build 12345, interface 16001", "Graphics API: metal", "Graphics cards: Apple M2 Pro",
	"Window size: 2560 x 1440", "Render scale: 75% (this machine 33% to 200%)", "Frame cap: 73", "Background frame cap: off", "Vertical sync: off",
	"Place: Mulgore (Open world, map:1412)", "Profile: Default (no profile set for this place)", "Smart mode: not loaded", "Machine limits: Render scale max 150%",
	"Settings this machine refused: Variable rate shading", "Values the game does not offer here: Ray traced shadows", "Raid and Battleground graphics set: not in use (option on)",
	"Other graphics addons: FPSMonitor, ShadowedUnitFrames", "Shadow quality (graphicsShadowQuality): High", "Render scale (RenderScale): 75%" }) do
	assert(report:find(want, 1, true), "report has " .. want)
end
for _, secret in pairs(W.player) do assert(not report:find(secret, 1, true), "no " .. secret) end
assert(not report:find("Interface\\") and not report:find("/Users") and not report:find("|c"), "no paths or colour codes")
local shown
W.ns.ShowReport = function(text) shown = text end
W.slash("report")
assert(shown == report, "/fsg report opens the window with the report")
W = new()
W.login()
W.lines = {}
W.slash("report")
assert(W.said("report %(the window is not loaded%)") and W.said("^Addon version: ") and W.said("^Frame cap: 73"), "the stub prints it")
W.slash("help")
assert(W.said("| measure %(") and W.said("| report %("), "help lists measure and report")
-- With Smart loaded and measured.
W.ns.Smart = { Enabled = function() return true end, State = function() return { status = "holding 58", goalKey = "fidelity", paceKey = "smooth", fps = 58 } end, MeasuredAt = function() return 1700000000 end }
report = W.ns.Report()
assert(report:find("Smart mode: holding 58", 1, true) and report:find("Smart goal and pace: fidelity, smooth", 1, true) and report:find("Smart target: 60 fps, now 58 fps", 1, true))
assert(report:find("Smart render scale: 75% to 100%", 1, true) and report:find("Machine measured: ", 1, true) and not report:find("Machine measured: never", 1, true))
W.ns.Smart.State = function() error("broken") end
W.ns.Smart.MeasuredAt = nil
report = W.ns.Report()
assert(report:find("Smart mode: on", 1, true) and report:find("Machine measured: never", 1, true), "a failing Smart half still gives a report")

-- N4: selftest prints the addon's own cost when the game's profiler gives it.
W = new()
W.login()
W.slash("selftest")
assert(not W.said("addon cost"), "no profiler, no line")
W.profiler = { recent = 0.0123, peak = 2.5 }
W.slash("selftest")
assert(W.said("selftest: addon cost 0%.012 ms per frame recently, peak 2%.50 ms"))

-- B1: a loading screen that still reads the continent map with no zone name is not a place: nothing fires or is
-- written until the zone appears, then one loading FSG_LOCATION writes everything, heavy ones too, in that frame.
W = new()
C_Map.GetMapInfo = function(id) return { mapType = id == 1414 and 2 or 3, parentMapID = id == 1414 and 947 or 1414 } end
W.login()
W.run(4)
local P = W.ns.Profiles
P.Assign("city", P.Create("Cities", { graphicsSSAO = 0 }))
P.SetOverride("map:1456", "Thunder Bluff", P.Create("Bluff", { graphicsSSAO = 1, graphicsTextureResolution = 1 }))
local fired = {}
W.ns.On("FSG_LOCATION", function(loc, _, loading) fired[#fired + 1] = { key = loc.overrideKey, loading = loading, writes = #W.writes } end)
W.resting, W.mapID, W.zone = true, 1414, ""
W.clearWrites()
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(0.3)
assert(#fired == 0 and #W.writes == 0 and W.ns.Location.Waiting(), "a continent read writes nothing")
W.mapID, W.zone = 1456, "Thunder Bluff"
W.run(0.1)
assert(#fired == 1 and fired[1].key == "map:1456" and fired[1].loading and fired[1].writes > 0 and not W.ns.Location.Waiting(), "the zone fires once as loading")
assert(W.cvars.graphicsTextureResolution == "1" and W.cvars.graphicsSSAO == "1" and W.ns.Apply.Pending() == nil, "heavy at once")
W.run(1)
assert(#fired == 1 and #W.writes == fired[1].writes, "every write in that frame")
-- ZONE_CHANGED_NEW_AREA while waiting looks at once.
W.mapID, W.zone = 1414, ""
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.mapID, W.zone = 1638, "Mulgore"
local frame = W.now
W.fire("ZONE_CHANGED_NEW_AREA")
assert(#fired == 2 and fired[2].key == "map:1638" and fired[2].loading and W.now == frame, "zone event fires at once")
-- Still no zone after 5 s: taken as it is, not as a loading screen.
W.mapID, W.zone = 1414, ""
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.run(4.5)
assert(#fired == 2, "still waiting at 4.5 s")
W.run(1)
assert(#fired == 3 and fired[3].key == "map:1414" and not fired[3].loading and not W.ns.Location.Waiting(), "taken after 5 s")
-- An instance fires at PEW, whatever the map says.
W.instance, W.mapID, W.zone = { "Nerub-ar", "raid", 14, "", 30, 0, false, 2657 }, nil, ""
W.fire("PLAYER_ENTERING_WORLD", false, false)
assert(#fired == 4 and fired[4].key == "instance:2657" and fired[4].loading, "instance at PEW")

-- B2: the debug log notes an outside change only for a cvar the addon manages.
W = new()
W.login()
W.ns.db.options.debug, W.ns.db.debugLog = true, {}
W.cvars.Sound_MasterVolume = "0.5"
W.fire("CVAR_UPDATE", "Sound_MasterVolume")
W.cvars.graphicsSSAO, W.cvars.maxFPS = "1", "90"
W.fire("CVAR_UPDATE", "graphicsSSAO")
W.fire("CVAR_UPDATE", "maxFPS")
local logged = table.concat(W.ns.db.debugLog, "\n")
assert(not logged:find("Sound_MasterVolume", 1, true) and logged:find("cvar graphicsSSAO changed outside", 1, true) and logged:find("cvar maxFPS changed outside", 1, true), "only managed cvars")

-- B3: a copy run from source reports a development build; status names the default source in words.
W = new()
W.login()
assert(W.ns.Report():find("Addon version: development build", 1, true), "no digit, development build")
W.lines = {}
W.slash("status")
assert(W.said("Default %(no profile set for this place%)"), "status wording")

-- C1: a saved 1.0.0 Eco goal (global or per kind of place) loads as Battery Saver with no "repaired" line and the box
-- left as it was; a beta.1 table already moved to Performance with the box on is untouched; both survive a reload.
W = new()
W.login()
W.fire("PLAYER_LOGOUT")
local clean = W.copy(ForeverSmartGraphicsDB)
local saved = W.copy(clean)
saved.smart.goal, saved.smart.goals = "eco", { raid = "eco", city = "fidelity" }
W = new({ db = saved })
W.login()
local s = W.ns.db.smart
assert(s.goal == "battery" and s.capAtTarget == nil and s.goals.raid == "battery" and s.goals.city == "fidelity" and not W.said("repaired"), "global and per-place Eco")
W.fire("PLAYER_LOGOUT")
local R = new({ db = W.copy(ForeverSmartGraphicsDB) })
R.login()
assert(R.ns.db.smart.goal == "battery" and R.ns.db.smart.goals.raid == "battery" and not R.said("repaired"), "Battery Saver survives a reload")
saved = W.copy(clean)
saved.smart.goal, saved.smart.goals, saved.smart.capAtTarget = "fps", { raid = "fps" }, true
R = new({ db = saved })
R.login()
s = R.ns.db.smart
assert(s.goal == "fps" and s.goals.raid == "fps" and s.capAtTarget == true and not R.said("repaired"), "a beta.1 table is untouched")
R.fire("PLAYER_LOGOUT")
R = new({ db = R.copy(ForeverSmartGraphicsDB) })
R.login()
assert(R.ns.db.smart.goal == "fps" and R.ns.db.smart.capAtTarget == true, "and survives a reload")
saved = W.copy(clean)
saved.smart.goal, saved.smart.goals, saved.smart.capAtTarget = "balanced", { raid = "eco" }, "yes"
R = new({ db = saved })
R.login()
assert(R.ns.db.smart.goal == "balanced" and R.ns.db.smart.goals.raid == "battery" and R.ns.db.smart.capAtTarget == nil and not R.said("repaired"), "a per-place Eco alone; a bad box becomes nil")
R.slash("help")
assert(R.said("goal <performance|balanced|fidelity|battery> | cap on|off %(cap FPS at your target%)") and not R.said("eco"), "help line")
-- Status and report name the goal and say whether FPS is capped at the target.
local GOALS = { { key = "fps", name = "Performance" }, { key = "balanced", name = "Balanced" }, { key = "fidelity", name = "Fidelity" }, { key = "battery", name = "Battery Saver" } }
local cap = true
R.ns.Smart = { GOALS = GOALS, Enabled = function() return true end, Goal = function() return "fps" end, Cap = function() return cap end,
	State = function() return { status = "holding 60", goalKey = "fps", paceKey = "smooth", fps = 60 } end }
R.lines = {}
R.slash("status")
assert(R.said("smart goal Performance · FPS capped at target: yes"), "status line")
local report = R.ns.Report()
assert(report:find("Smart goal and pace: Performance, smooth", 1, true) and report:find("FPS capped at target: yes", 1, true), "report lines")
cap = false
assert(R.ns.Report():find("FPS capped at target: no", 1, true), "box off")
R.ns.Smart.Cap = nil
R.ns.db.smart.capAtTarget = true
assert(R.ns.Report():find("FPS capped at target: yes", 1, true), "no Smart.Cap yet: the saved box")
-- Battery Saver: State().capped says yes with the box off; it wins over Smart.Cap.
R.ns.Smart.Cap, R.ns.db.smart.capAtTarget = function() return false end, nil
R.ns.Smart.Goal = function() return "battery" end
R.ns.Smart.State = function() return { status = "holding 60", goalKey = "battery", paceKey = "smooth", fps = 60, capped = true } end
R.lines = {}
R.slash("status")
assert(R.said("smart goal Battery Saver · FPS capped at target: yes"), "status: Battery Saver capped")
report = R.ns.Report()
assert(report:find("Smart goal and pace: Battery Saver, smooth", 1, true) and report:find("FPS capped at target: yes", 1, true), "report: Battery Saver capped")
R.ns.Smart.State = function() return { status = "holding 60", goalKey = "balanced", paceKey = "smooth", capped = false } end
assert(R.ns.Report():find("FPS capped at target: no", 1, true), "State().capped false")

-- E5: ResampleSharpness is a hidden 0..2 setting, not a Smart knob; an older saved table gains its original once.
W = new()
W.login()
local sharp = W.ns.Catalog.Get("ResampleSharpness")
assert(sharp and sharp.group == "hidden" and sharp.min == 0 and sharp.max == 2 and not sharp.smart and W.ns.Catalog.Repair("ResampleSharpness", 0.73) == 0.7, "catalog entry")
W.fire("PLAYER_LOGOUT")
local older = W.copy(ForeverSmartGraphicsDB)
older.original.ResampleSharpness = nil
W = new({ db = older, cvars = { ResampleSharpness = "0.4" } })
W.login()
assert(W.ns.db.original.ResampleSharpness == "0.4" and not W.said("repaired"), "captured for an older table")
W.fire("PLAYER_LOGOUT")
W = new({ db = W.copy(ForeverSmartGraphicsDB), cvars = { ResampleSharpness = "1.5" } })
W.login()
assert(W.ns.db.original.ResampleSharpness == "0.4", "captured once")

-- E2: the raid set handed over to Smart mode comes back exactly once on every way out.
local function raidWrites(H)
	local n = 0
	for _, w in ipairs(H.writes) do if w[1] == "RAIDsettingsEnabled" then n = n + 1 end end
	return n
end
W = new({ cvars = { RAIDsettingsEnabled = "1" } })
W.login()
local smartOnNow, raidFired = true, {}
W.ns.Smart = { Enabled = function() return smartOnNow end }
W.ns.On("FSG_RAIDSET", function(on) raidFired[#raidFired + 1] = on end)
assert(W.ns.Apply.HandOverRaidSet() and W.cvars.RAIDsettingsEnabled == "0" and W.ns.db.smart.raidSetWas and W.ns.Apply.RaidSetHandedOver() and #raidFired == 1, "handed over")
assert(not W.ns.Apply.HandOverRaidSet() and raidWrites(W) == 1 and not W.ns.Catalog.Get("RAIDsettingsEnabled"), "once, never a profile setting")
W.ns.Fire("FSG_SMART")
assert(W.cvars.RAIDsettingsEnabled == "0", "kept while Smart mode is on")
smartOnNow = false
W.ns.Fire("FSG_SMART")
W.ns.Fire("FSG_SMART")
assert(W.cvars.RAIDsettingsEnabled == "1" and W.ns.db.smart.raidSetWas == nil and raidWrites(W) == 2 and #raidFired == 2, "Smart mode off gives it back once")
assert(not W.ns.Apply.GiveBackRaidSet() and raidWrites(W) == 2)
smartOnNow = true
W.ns.Apply.HandOverRaidSet()
W.ns.Smart.SetEnabled = function() smartOnNow = false; W.ns.Fire("FSG_SMART") end
W.slash("restore")
assert(W.cvars.RAIDsettingsEnabled == "1" and W.ns.db.smart.raidSetWas == nil and raidWrites(W) == 4, "/fsg restore gives it back once")
W.ns.Smart = nil
W.ns.db.options.switching = true
W.ns.Apply.HandOverRaidSet()
W.ns.Apply.RestoreOriginal()
assert(W.cvars.RAIDsettingsEnabled == "1" and raidWrites(W) == 6, "RestoreOriginal without Smart loaded")
W.ns.Apply.HandOverRaidSet()
W.ns.db.smart.enabled = true
W.fire("PLAYER_LOGOUT")
local handed = W.copy(ForeverSmartGraphicsDB)
local R = new({ db = W.copy(handed), cvars = { RAIDsettingsEnabled = "0" } })
R.login()
assert(R.cvars.RAIDsettingsEnabled == "0" and R.ns.db.smart.raidSetWas == true, "Smart mode on at login: still handed over")
handed.smart.enabled = false
R = new({ db = handed, cvars = { RAIDsettingsEnabled = "0" } })
R.login()
assert(R.cvars.RAIDsettingsEnabled == "1" and R.ns.db.smart.raidSetWas == nil and raidWrites(R) == 1, "login with Smart mode off gives it back")
local odd = R.copy(ForeverSmartGraphicsDB)
odd.smart.raidSetWas, odd.smart.measureOffered = "yes", 1
R = new({ db = odd })
R.login()
assert(R.ns.db.smart.raidSetWas == nil and R.ns.db.smart.measureOffered == nil, "repair keeps true or nil")

-- E3: the busiest addons from the game's profiler, as its addon list counts a share; under 1% left out.
W = new()
W.login()
assert(#W.ns.TopAddons(3) == 0, "no profiler")
W.profiler = { recent = 0.01, peak = 1, app = 10, all = 4, top = { { "BigAddon", 3 }, { "Tiny", 0.05 }, { "Mid", 1 } } }
W.titles.BigAddon = "|cffff0000Big|r Addon"
local top = W.ns.TopAddons(3)
assert(#top == 2 and top[1].name == "Big Addon" and math.abs(top[1].share - 100 / 3) < 0.01 and top[2].name == "Mid" and math.abs(top[2].share - 100 / 7) < 0.01, "busiest first, titles plain")
assert(#W.ns.TopAddons(1) == 1, "at most n")
C_AddOnProfiler.IsEnabled = function() return false end
assert(#W.ns.TopAddons(3) == 0, "profiler off")
C_AddOnProfiler.IsEnabled = function() error("gone") end
assert(#W.ns.TopAddons(3) == 0, "profiler failing")
C_AddOnProfiler.IsEnabled = function() return true end
-- E3/E4: the report names the limit and the busiest addons; status and report use Smart's plain words.
local limit
W.ns.Smart = { Enabled = function() return true end, State = function() return { status = "holding", goalKey = "balanced", paceKey = "balanced" } end,
	StatusText = function() return "Steady" end, Bottleneck = function() return limit end }
report = W.ns.Report()
assert(report:find("Smart mode: Steady (holding)", 1, true) and not report:find("Limit here", 1, true) and not report:find("Busiest addons", 1, true), "nothing known: no limit line")
limit = { cpu = true }
report = W.ns.Report()
assert(report:find("Limit here: processor\nBusiest addons: Big Addon 33%, Mid 14%", 1, true), "processor and busiest addons")
limit = { ceiling = 48.6 }
W.profiler.top = {}
report = W.ns.Report()
assert(report:find("Limit here: 49 fps", 1, true) and not report:find("Busiest addons", 1, true), "ceiling, no addons")
W.lines = {}
W.slash("status")
assert(W.said("smart Steady ·") and not W.said("smart holding"), "status shows the plain word")
W.ns.Smart.StatusText, W.ns.Smart.Bottleneck = nil, nil
W.lines = {}
W.slash("status")
assert(W.said("smart holding ·") and W.ns.Report():find("Smart mode: holding\n"), "an older Smart: the raw word")

-- E1: loading means the screen is up. A hearth into a known place writes everything behind the screen; a wrong
-- guess, or a zone that arrives after the screen lifted, puts heavy writes on the countdown.
local function hearthWorld()
	local H = new()
	C_Map.GetMapInfo = function(id) return { mapType = id == 1414 and 2 or 3, parentMapID = 1414 } end
	H.login()
	H.run(4)
	local P = H.ns.Profiles
	P.SetOverride("map:1456", "Thunder Bluff", P.Create("Bluff", { graphicsTextureResolution = 1, graphicsSSAO = 1 }))
	P.SetOverride("map:1638", "Mulgore", P.Create("Plains", { graphicsTextureResolution = 2, graphicsSSAO = 0 }))
	H.mapID, H.zone = 1412, "The Barrens"
	H.fire("ZONE_CHANGED_NEW_AREA")
	H.run(1)
	H.fired = {}
	H.ns.On("FSG_LOCATION", function(loc, _, loading) H.fired[#H.fired + 1] = { key = loc.overrideKey, loading = loading, at = H.now } end)
	H.clearWrites()
	return H
end
local function travel(H, castAgo)
	if castAgo then
		H.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 8690)
		H.run(castAgo)
	end
	H.fire("PLAYER_LEAVING_WORLD")
	H.resting, H.mapID, H.zone = true, 1414, ""
	local frame = H.now
	H.fire("PLAYER_ENTERING_WORLD", false, false)
	return frame
end
W = hearthWorld()
local frame = travel(W, 10)
local inFrame = #W.writes
assert(#W.fired == 1 and W.fired[1].key == "map:1456" and W.fired[1].loading and W.fired[1].at == frame, "hearth guess fires at PEW")
assert(W.ns.Location.Current().key == "city", "a guess on a city map is city")
assert(W.cvars.graphicsTextureResolution == "1" and W.cvars.graphicsSSAO == "1" and W.ns.Apply.Pending() == nil and inFrame > 0, "everything in the PEW frame")
W.run(1.3)
W.fire("LOADING_SCREEN_DISABLED")
W.run(1.9)
W.mapID, W.zone = 1456, "Thunder Bluff"
W.run(1)
assert(#W.fired == 1 and #W.writes == inFrame and not W.ns.Location.Waiting(), "the right guess: nothing more")
-- A wrong guess: the real place after the screen lifted takes the countdown for its heavy part.
W = hearthWorld()
travel(W, 10)
W.run(1.3)
W.fire("LOADING_SCREEN_DISABLED")
W.run(1.9)
W.mapID, W.zone = 1638, "Mulgore"
W.run(0.3)
assert(#W.fired == 2 and W.fired[2].key == "map:1638" and not W.fired[2].loading, "corrected, not as loading")
assert(W.cvars.graphicsSSAO == "0" and W.cvars.graphicsTextureResolution == "1" and W.ns.Apply.Pending().values.graphicsTextureResolution == 2, "heavy on the countdown")
-- No hearth: a zone that arrives after the screen lifted takes the countdown too.
W = hearthWorld()
travel(W)
assert(#W.fired == 0 and #W.writes == 0, "no guess without a hearth")
W.run(1.3)
W.fire("LOADING_SCREEN_DISABLED")
W.run(1.9)
W.mapID, W.zone = 1456, "Thunder Bluff"
W.run(0.3)
assert(#W.fired == 1 and not W.fired[1].loading and W.cvars.graphicsSSAO == "1" and W.cvars.graphicsTextureResolution == "2" and W.ns.Apply.Pending().values.graphicsTextureResolution == 1, "late zone: countdown")
-- A cast more than 20 s before the screen is not a hearth; another unit's cast is not ours.
W = hearthWorld()
travel(W, 25)
assert(#W.fired == 0, "old cast")
W = hearthWorld()
W.fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-2", 8690)
travel(W)
assert(#W.fired == 0, "someone else's hearth")
-- A zone Smart mode remembers matches too; an unknown bind location is today's wait.
W = hearthWorld()
W.ns.db.smart.areas["map:1637"] = { name = "Orgrimmar", locKey = "city" }
W.bind = "orgrimmar "
travel(W, 10)
assert(#W.fired == 1 and W.fired[1].key == "map:1637" and W.fired[1].loading, "remembered zone")
W = hearthWorld()
W.bind = "Dalaran"
travel(W, 10)
assert(#W.fired == 0 and W.ns.Location.Waiting(), "unknown bind location")
-- A bind location with its own place on a map that is not a city (an inn in the open world) guesses open world; a
-- client without C_Map.IsCityMap guesses city, as before.
W = hearthWorld()
W.ns.Profiles.SetOverride("map:1440", "Astranaar", W.ns.Profiles.Create("Inn", { graphicsSSAO = 2 }))
W.bind = "Astranaar"
travel(W, 10)
assert(#W.fired == 1 and W.fired[1].key == "map:1440" and W.ns.Location.Current().key == "outdoor", "an inn's place: open world")
W = hearthWorld()
W.ns.Profiles.SetOverride("map:1440", "Astranaar", W.ns.Profiles.Create("Inn", { graphicsSSAO = 2 }))
W.bind = "Astranaar"
C_Map.IsCityMap = nil
travel(W, 10)
assert(#W.fired == 1 and W.ns.Location.Current().key == "city", "no IsCityMap: city")

-- E1: a hidden cvar a profile set goes back even when the restore is held for combat or a heavy restore is
-- replaced before it lands; the flag clears only once the cvar is back.
local function cityWorld(values)
	local C = new()
	C.login()
	C.run(4)
	local P = C.ns.Profiles
	P.Assign("city", P.Create("Town", values))
	C.mapID, C.zone = 84, "Stormwind City"
	C.fire("ZONE_CHANGED_NEW_AREA")
	C.run(3.5)
	C.ns.Apply.ApplyPending()
	return C
end
W = cityWorld({ shadowSoft = 1 })
assert(W.cvars.shadowSoft == "1" and W.ns.db.overridden.shadowSoft, "e1: the city's soft shadows")
W.setCombat(true)
W.mapID, W.zone = 1412, "Mulgore"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(3.5)
assert(W.ns.Location.Current().key == "outdoor" and W.cvars.shadowSoft == "1", "e1: held in combat")
W.setCombat(false)
W.run(0.5)
assert(W.cvars.shadowSoft == "0", "e1: back after combat")
W.ns.Apply.Refresh("zone")
assert(not W.ns.db.overridden.shadowSoft and W.cvars.shadowSoft == "0", "e1: the flag clears once it is back")
W = cityWorld({ shadowTextureSize = 4096 })
assert(W.cvars.shadowTextureSize == "4096", "e1: the city's shadow map")
W.mapID, W.zone = 1412, "Mulgore"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(3.5)
assert(W.ns.Apply.Pending() and W.cvars.shadowTextureSize == "4096", "e1: the heavy restore waits")
W.mapID, W.zone = 1413, "The Barrens"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.5)
assert(W.ns.Apply.Pending() and W.ns.Apply.Pending().values.shadowTextureSize == 2048, "e1: a new zone keeps the restore")
W.ns.Apply.ApplyPending()
assert(W.cvars.shadowTextureSize == "2048", "e1: back after a replaced heavy write")
W.ns.Apply.Refresh("zone")
assert(not W.ns.db.overridden.shadowTextureSize, "e1: then the flag clears")

-- E2: outside writes never become the original in combat or behind a loading screen. They are counted as
-- bursts for 600 s with the last cvar: one game-menu Apply is one, the game's follow-on writes after the addon's own
-- write are none.
W = new()
W.login()
W.run(4)
local A = W.ns.Apply
assert(A.OutsideWrites() == nil, "e2: none at login")
W.setCombat(true)
C_CVar.SetCVar("sunShafts", "0")
W.setCombat(false)
assert(W.ns.db.original.sunShafts == "1", "e2: a rival write in combat leaves the original")
W.run(30)
W.fire("PLAYER_LEAVING_WORLD")
C_CVar.SetCVar("weatherDensity", "0")
assert(W.ns.db.original.weatherDensity == "2", "e2: a rival write on a loading screen leaves the original")
W.fire("PLAYER_ENTERING_WORLD", false, false)
W.fire("LOADING_SCREEN_DISABLED")
W.run(30)
C_CVar.SetCVar("ffxglow", "0")
assert(W.ns.db.original.ffxglow == "0", "e2: out of combat and loading it is still the player's")
local writes = A.OutsideWrites()
assert(writes and writes.count == 3 and writes.cvar == "ffxglow" and writes.at == time(), "e2: three writes 30 s apart count 3")
C_CVar.SetCVar("SomeSoundVolume", "1")
assert(A.OutsideWrites().count == 3, "e2: only managed cvars count")
W.now = W.now + 598
assert(A.OutsideWrites().count == 1 and A.OutsideWrites().cvar == "ffxglow", "e2: older bursts age out first")
W.now = W.now + 3
assert(A.OutsideWrites() == nil, "e2: nil after 600 s")
-- A game-menu Apply: six cvars in one frame and a few more within 2 s of each other are one burst.
for _, cvar in ipairs({ "graphicsShadowQuality", "graphicsSSAO", "sunShafts", "ffxglow", "weatherDensity", "shadowSoft" }) do C_CVar.SetCVar(cvar, "1") end
W.run(1.5)
C_CVar.SetCVar("graphicsSSAO", "2")
writes = A.OutsideWrites()
assert(writes and writes.count == 1 and writes.cvar == "graphicsSSAO", "e2: a menu burst counts 1")
W.run(2.5)
C_CVar.SetCVar("graphicsSSAO", "3")
assert(A.OutsideWrites().count == 2, "e2: a write over 2 s later is a new burst")
-- The game moving another managed cvar 0.5 s after the addon's own write is not outside.
W = new()
W.login()
W.run(4)
A = W.ns.Apply
A.Write("graphicsShadowQuality", 1)
W.run(0.5)
C_CVar.SetCVar("shadowTextureSize", "1024")
assert(A.OutsideWrites() == nil, "e2: a follow-on write 0.5 s after the addon's counts 0")
W.run(3)
C_CVar.SetCVar("shadowTextureSize", "2048")
assert(A.OutsideWrites() and A.OutsideWrites().count == 1, "e2: one over 2 s later counts")

-- E3: LOADING_SCREEN_ENABLED alone marks the screen as up; a place read behind it fires as loading.
W = new()
W.login()
W.run(4)
local loads = {}
W.ns.On("FSG_LOCATION", function(_, _, loading) loads[#loads + 1] = loading end)
assert(not W.ns.Location.ScreenUp(), "e3: no screen")
W.fire("LOADING_SCREEN_ENABLED")
assert(W.ns.Location.ScreenUp(), "e3: ENABLED is a screen")
W.mapID, W.zone = 1413, "The Barrens"
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(0.5)
assert(#loads == 1 and loads[1] == true, "e3: the place behind it fires as loading")
W.fire("LOADING_SCREEN_DISABLED")
assert(not W.ns.Location.ScreenUp(), "e3: DISABLED ends it")

-- E4: another unit's hearth is ignored (covered above by "someone else's hearth").

-- E5: resting where the bind location is the subzone remembers that map; a hearth there from elsewhere guesses
-- it with its own kind, before any place or remembered zone. Core keeps good entries and drops broken ones quietly.
W = hearthWorld()
W.bind = "Astranaar"
W.resting, W.mapID, W.zone, W.subzone = true, 1440, "Ashenvale", "Astranaar"
W.fire("PLAYER_UPDATE_RESTING")
W.run(4)
local bp = W.ns.db.bindPlaces.Astranaar
assert(bp and bp.key == "map:1440" and bp.kind == "outdoor", "e5: the inn's map remembered")
W.resting, W.mapID, W.zone, W.subzone = false, 1412, "The Barrens", ""
W.fire("ZONE_CHANGED_NEW_AREA")
W.run(4)
W.fired = {}
travel(W, 10)
assert(#W.fired == 1 and W.fired[1].key == "map:1440" and W.fired[1].loading and W.ns.Location.Current().key == "outdoor", "e5: village inn guessed after a hearth")
W.resting = false
W.bind = "Thunder Bluff"
W.subzone = "Somewhere"
W.fire("PLAYER_UPDATE_RESTING")
W.run(4)
assert(W.ns.db.bindPlaces["Thunder Bluff"] == nil, "e5: nothing kept when not resting")
W.fire("PLAYER_LOGOUT")
saved = W.copy(ForeverSmartGraphicsDB)
saved.bindPlaces.Bad, saved.bindPlaces.Worse = { key = "instance:3", kind = "city" }, "x"
W = new({ db = saved })
W.login()
assert(W.ns.db.bindPlaces.Astranaar.key == "map:1440" and not W.ns.db.bindPlaces.Bad and not W.ns.db.bindPlaces.Worse and not W.said("repaired"), "e5: kept, broken dropped")
saved.bindPlaces = "broken"
W = new({ db = saved })
W.login()
assert(type(W.ns.db.bindPlaces) == "table" and next(W.ns.db.bindPlaces) == nil and not W.said("repaired"), "e5: a broken table is empty")

-- E6: which city test the client allows.
W = new()
W.login()
assert(W.ns.Location.CityTest() == "map", "e6: map")
C_Map.IsCityMap = nil
assert(W.ns.Location.CityTest() == "resting", "e6: resting")

-- E7: the report's Health block: outside changes, Smart's error, the city test; every call guarded.
W = new()
W.login()
W.run(4)
local function health(R) return R:match("Health:\n(.-)\nSettings now:") end
assert(health(W.ns.Report()) == "Outside changes: none\nSmart error: none\nCity test: map", "e7: healthy, no Smart")
W.ns.Smart = { Enabled = function() return false end, LastError = function() return "Smart.lua:12: boom\nstack" end }
for _, value in ipairs({ "0", "1", "0" }) do
	C_CVar.SetCVar("sunShafts", value)
	W.run(30)
end
W.now = W.now + 100
C_Map.IsCityMap = nil
local h = health(W.ns.Report())
assert(h == "Outside changes: 3 in 10 min (last: sunShafts, 2 min ago)\nSmart error: Smart.lua:12: boom stack\nCity test: resting", "e7: " .. tostring(h))
W.ns.Smart.LastError = function() error("broken") end
assert(health(W.ns.Report()):find("Smart error: none", 1, true), "e7: a failing LastError")
for _, who in pairs(W.player) do assert(not W.ns.Report():find(who, 1, true), "e7: no player names") end

-- Profile locks: own and Default locks, copies, reload and repair, the report line.
W = new()
W.login()
local P, fired = W.ns.Profiles, 0
W.ns.On("FSG_PROFILES_CHANGED", function() fired = fired + 1 end)
local city = P.Create("City")
fired = 0
assert(W.same(P.Locks(city), {}) and P.Locked(city, "graphicsShadowQuality") == nil, "locks: none at first")
assert(P.SetLock(city, "graphicsshadowquality", true) and fired == 1, "locks: set fires the change")
assert(P.Locked(city, "graphicsShadowQuality") == "own" and W.same(P.Locks(city), { graphicsShadowQuality = true }), "locks: own lock")
assert(P.SetLock(city, "graphicsShadowQuality", false) and P.Locked(city, "graphicsShadowQuality") == nil and W.same(P.Locks(city), {}), "locks: cleared")
assert(P.SetLock("p999", "graphicsShadowQuality", true) == false and P.SetLock(city, "noSuchCvar", true) == false, "locks: unknown profile or cvar")
assert(P.SetLock("default", "RenderScale", true) and P.Locked("default", "RenderScale") == "own" and P.Locked(city, "RenderScale") == "default", "locks: Default covers every profile")
P.SetLock(city, "RenderScale", true)
assert(P.Locked(city, "RenderScale") == "default", "locks: Default wins over an own lock")
P.SetLock(city, "graphicsViewDistance", true)
assert(W.same(P.Locks(city), { RenderScale = true, graphicsViewDistance = true }) and W.same(P.Locks("p999"), { RenderScale = true }), "locks: Default plus own, unknown id is Default")
P.SetValue(city, "graphicsViewDistance", 3)
P.SetValue(city, "graphicsViewDistance", nil)
assert(P.Locked(city, "graphicsViewDistance") == "own", "locks: clearing the value keeps the lock")
local copy = P.Copy(city)
assert(W.same(P.Get(copy).locks, P.Get(city).locks) and P.Get(copy).locks ~= P.Get(city).locks, "locks: a copy keeps them")
local fresh = P.FromCurrent("Mine")
assert(P.Get(fresh).locks == nil and W.same(P.Locks(fresh), { RenderScale = true }) and P.Get(P.FromPreset("low") or fresh).locks == nil, "locks: a new profile has none")
P.Assign("outdoor", city)
W.run(0.1)
local lockedLine = W.ns.Report():match("Locked: [^\n]*")
assert(lockedLine == "Locked: Render scale, View distance", "locks: the report line " .. tostring(lockedLine))
local saved = W.copy(W.ns.db)
W = new({ db = saved })
W.login()
assert(W.ns.Profiles.Locked(city, "graphicsViewDistance") == "own" and W.ns.Profiles.Locked(city, "RenderScale") == "default" and not W.said("repaired"), "locks: survive a reload")
saved = W.copy(W.ns.db)
saved.profiles[city].locks = { graphicsViewDistance = true, noSuchCvar = true, graphicsShadowQuality = "yes", [1] = true }
saved.profiles[copy].locks = "broken"
W = new({ db = saved })
W.login()
assert(W.same(W.ns.db.profiles[city].locks, { graphicsViewDistance = true }) and W.ns.db.profiles[copy].locks == nil and not W.said("repaired"), "locks: a broken table loads clean")
W.ns.db.profiles.default.locks = nil
W.ns.Profiles.Assign("outdoor", nil)
W.run(0.1)
assert(W.ns.Report():find("Locked: none", 1, true), "locks: none in the report")

io.write("engine_spec: all passed\n")
