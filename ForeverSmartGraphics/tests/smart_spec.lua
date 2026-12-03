-- Smart.lua spec (smart-v3) over its own minimal ns stub: trace replays with a frame ceiling, transients, sustained load
-- and zone walks. Run: lua ForeverSmartGraphics/tests/smart_spec.lua
local script = arg and arg[0] or ""
local dir = script:match("^(.*)[/\\]tests[/\\]") or (script:match("^tests[/\\]") and ".") or "ForeverSmartGraphics"
local SMART = dir .. "/Smart.lua"

local passed, failures = 0, {}
local function check(name, cond, detail)
	if cond then passed = passed + 1 else failures[#failures + 1] = name .. (detail ~= nil and (": " .. tostring(detail)) or "") end
end
local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6) end

local T, store, speed, frame
GetTime = function() return T end
time = function() return math.floor(T) end
CreateFrame = function()
	local f = { scripts = {} }
	function f:SetScript(name, fn) self.scripts[name] = fn end
	frame = f
	return f
end
C_CVar = {
	GetCVar = function(name) return store[name] ~= nil and tostring(store[name]) or nil end,
	SetCVar = function(name, value) store[name] = tonumber(value) or value end,
}
GetUnitSpeed = function() return speed, 7, 7, 4.7 end
local subzone, zone, timers = "", "Stormwind City", {}
local locKey, mapKey = "city", "map:1"
GetSubZoneText = function() return subzone end
GetRealZoneText = function() return zone end
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { T + delay, fn } end }

-- Knobs as in the real Catalog (the ladder's and the zero-gain ones); texture filtering is heavy, weather not smart.
local LIST = {
	{ cvar = "RenderScale", min = 0.33, max = 2.0, step = 0.05, visual = 4, smart = true },
	{ cvar = "ResampleQuality", min = 0, max = 3, step = 1, visual = 2, smart = true },
	{ cvar = "shadowSoft", min = 0, max = 1, step = 1, visual = 2, smart = true },
	{ cvar = "graphicsSSAO", min = 0, max = 4, step = 1, visual = 2, smart = true },
	{ cvar = "graphicsComputeEffects", min = 0, max = 4, step = 1, visual = 2, smart = true },
	{ cvar = "graphicsLightMode", min = 0, max = 3, step = 1, visual = 3, smart = true },
	{ cvar = "graphicsSpellDensity", min = 0, max = 2, step = 1, visual = 1, smart = true },
	{ cvar = "graphicsParticleDensity", min = 1, max = 5, step = 1, visual = 2, smart = true },
	{ cvar = "groundEffectDensity", min = 16, max = 256, step = 16, visual = 2, smart = true },
	{ cvar = "graphicsShadowQuality", min = 0, max = 5, step = 1, visual = 3, smart = true },
	{ cvar = "graphicsViewDistance", min = 0, max = 9, step = 1, visual = 4, smart = true },
	{ cvar = "graphicsEnvironmentDetail", min = 0, max = 9, step = 1, visual = 3, smart = true },
	{ cvar = "graphicsDepthEffects", min = 0, max = 3, step = 1, visual = 2, smart = true },
	{ cvar = "graphicsGroundClutter", min = 0, max = 9, step = 1, visual = 2, smart = true },
	{ cvar = "graphicsLiquidDetail", min = 0, max = 3, step = 1, visual = 1, smart = true },
	{ cvar = "sunShafts", min = 0, max = 2, step = 1, visual = 1, smart = true },
	{ cvar = "textureFilteringMode", min = 0, max = 5, step = 1, visual = 1, smart = true, heavy = true },
	{ cvar = "weatherDensity", min = 0, max = 3, step = 1, visual = 1 },
}
local byCvar = {}
for _, e in ipairs(LIST) do byCvar[e.cvar] = e end
local PROBED = { RenderScale = 6, shadowSoft = 11, ResampleQuality = 3, graphicsSSAO = 2.5, graphicsLightMode = 2.5, graphicsComputeEffects = 2 }
local ZERO = { graphicsShadowQuality = true, graphicsViewDistance = true, graphicsEnvironmentDetail = true, graphicsDepthEffects = true, graphicsGroundClutter = true, graphicsLiquidDetail = true, sunShafts = true }

-- A player's profile (graphicsQuality 5-ish) and an all-max one.
local PROFILE = {
	RenderScale = 1.0, ResampleQuality = 3, shadowSoft = 1, graphicsSSAO = 3, graphicsComputeEffects = 2, graphicsLightMode = 2,
	graphicsSpellDensity = 2, graphicsParticleDensity = 4, groundEffectDensity = 32, graphicsShadowQuality = 3, graphicsViewDistance = 5,
	graphicsEnvironmentDetail = 5, graphicsDepthEffects = 2, graphicsGroundClutter = 5, graphicsLiquidDetail = 2, sunShafts = 1,
	textureFilteringMode = 5, weatherDensity = 3,
}
local MAX = {}
for _, e in ipairs(LIST) do MAX[e.cvar] = e.max end
MAX.weatherDensity, MAX.RenderScale = 3, 1.0

local ns, profile
local function copy(t) local out = {} for k, v in pairs(t) do out[k] = v end return out end

local function newNs(opts)
	local handlers = {}
	local n = { commands = {}, logs = {}, fired = {}, writes = {}, held = {}, refreshes = 0, created = {}, overrides = {} }
	function n.On(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end
	function n.Fire(msg, ...) n.fired[#n.fired + 1] = msg; for _, fn in ipairs(handlers[msg] or {}) do fn(...) end end
	function n.log(msg) n.logs[#n.logs + 1] = msg end
	function n.debug() end
	function n.plain(v) return v end
	function n.InCombat() return false end
	n.db = { options = {}, smart = { enabled = false, target = 60, scaleFloor = 0.75, learned = {} }, unsupported = {} }
	if opts and opts.coreOnly then return n end
	n.Catalog = {
		LIST = LIST,
		PRIOR = { RenderScale = 6, shadowSoft = 11, ResampleQuality = 3, graphicsSSAO = 2.5, graphicsLightMode = 2.5, graphicsComputeEffects = 2 },
		Impact = function(cvar)
			local probe = PROBED[cvar]
			return nil, probe, probe and "probe" or "estimate"
		end,
		Get = function(cvar) return byCvar[cvar] end,
		Step = function(cvar, value, d)
			local e = byCvar[cvar]
			local v = value + d * e.step
			if v < e.min - 1e-9 or v > e.max + 1e-9 then return nil end
			return v
		end,
	}
	n.Profiles = {
		Effective = function() return copy(profile) end,
		Create = function(name, values) n.created[#n.created + 1] = { name = name, values = values }; return "p1" end,
		SetOverride = function(key, name, id) n.overrides[#n.overrides + 1] = { key, name, id }; return true end,
	}
	n.Location = {
		LABELS = { city = "City", outdoor = "Open world", raid = "Raid" },
		Current = function() return { key = locKey, overrideKey = mapKey, name = zone } end,
		ProfileFor = function() return "default" end,
	}
	n.Apply = {
		-- Like the engine: in combat an automatic write is held ("combat"); only the player's own goes through.
		Write = function(cvar, value, reason, wopts)
			if n.InCombat() and not (wopts and wopts.user) then
				n.held[#n.held + 1] = { cvar, value, reason }
				return false, "combat"
			end
			n.writes[#n.writes + 1] = { cvar, value, reason, T, store[cvar], wopts }
			store[cvar] = value
			return true, value
		end,
		Target = function()
			local values = n.Profiles.Effective()
			if n.Smart and n.Smart.Enabled() then return n.Smart.Adjust(locKey, values) end
			return values
		end,
		SetSwitching = function(on) n.db.options.switching = on end,
		-- The location refresh: the profile through Smart.Adjust, written where it differs (one batch).
		Refresh = function()
			if n.db.options.switching == false then return end
			n.refreshes = n.refreshes + 1
			if not (n.Smart and n.Smart.Enabled()) then return end
			local values = n.Smart.Adjust(locKey, n.Profiles.Effective())
			for _, e in ipairs(LIST) do
				local v = values[e.cvar]
				if v ~= nil and not near(tonumber(store[e.cvar]), v) then n.Apply.Write(e.cvar, v, "location") end
			end
		end,
	}
	-- Apply listens before Smart (load order), as in the addon.
	n.On("FSG_LOCATION", function() n.Apply.Refresh() end)
	return n
end

local function fresh(values, opts)
	T, speed, subzone, zone, timers, locKey, mapKey = 1000, 0, "", "Stormwind City", {}, "city", "map:1"
	profile = copy(values or PROFILE)
	store = copy(profile)
	store.useMaxFPS, store.maxFPS = "0", 0
	ns = newNs(opts)
	assert(loadfile(SMART))("ForeverSmartGraphics", ns)
	ns.Fire("FSG_READY")
	return ns.Smart
end

-- Drives the sampler for seconds at fps (a number, or a function of the cvar store and the time).
local function run(seconds, fps)
	local stop = T + seconds
	while T < stop do
		local f = type(fps) == "function" and fps(store, T) or fps
		local dt = 1 / f
		T = T + dt
		for i = #timers, 1, -1 do
			local t = timers[i]
			if t[1] <= T then table.remove(timers, i); t[2]() end
		end
		local onUpdate = frame.scripts.OnUpdate
		if onUpdate then onUpdate(frame, dt) end
	end
end

local function go(map, key, name)
	mapKey, locKey, zone, subzone = map, key or "city", name or map, ""
	ns.Fire("FSG_LOCATION", { key = locKey, overrideKey = mapKey, name = zone }, nil, false)
end

local function start(S, target)
	if target then S.SetTarget(target) end
	S.SetEnabled(true)
	go("map:1", "city", "Stormwind City")
end

local function writesOf(cvar)
	local out = {}
	for _, w in ipairs(ns.writes) do if w[1] == cvar then out[#out + 1] = w[2] end end
	return out
end
local function decisions(from)
	local out = {}
	for i = (from or 0) + 1, #ns.writes do
		local w = ns.writes[i]
		if w[3] ~= "location" then out[#out + 1] = w end
	end
	return out
end
local function fired(msg)
	local n = 0
	for _, m in ipairs(ns.fired) do if m == msg then n = n + 1 end end
	return n
end
local function uniqueTimes(list)
	local seen, n = {}, 0
	for _, w in ipairs(list) do if not seen[w[4]] then seen[w[4]], n = true, n + 1 end end
	return n
end
local function seeCeiling(fps) ns.db.smart.ceiling = { fps = fps, t = time(), confirmed = true } end
-- A GPU-bound scene: render scale moves fps (5 per 0.05 step), the rest a little.
local function gpu(base) return function(st) return base + (1 - st.RenderScale) * 100 + (1 - st.shadowSoft) * 1 end end
-- The rungs taken in values form a prefix of the ladder (cuts never skip ahead).
local function prefix(rungs, values)
	local k = 0
	for i, r in ipairs(rungs) do
		if values[r.cvar] <= r.to + 1e-6 then
			if k ~= i - 1 then return false end
			k = i
		end
	end
	return true, k
end
-- Replays writes over a copy of values; after each batch (one timestamp) the ladder prefix must hold.
local function prefixHeld(rungs, values, list)
	local v, ok = copy(values), true
	for i, w in ipairs(list) do
		v[w[1]] = w[2]
		if (not list[i + 1] or list[i + 1][4] ~= w[4]) and not prefix(rungs, v) then ok = false end
	end
	return ok
end
-- The replay's model: fps follows the probed knobs, everything else costs nothing; the display tops out at 74.5.
local function owner(load)
	return function(st)
		local f = load * 1.07 ^ ((0.75 - st.RenderScale) / 0.05)
		if st.shadowSoft >= 1 then f = f * 0.89 end
		f = f * 1.025 ^ (3 - st.graphicsSSAO) * 1.02 ^ (2 - st.graphicsComputeEffects) * 1.025 ^ (1 - st.graphicsLightMode)
		if st.ResampleQuality <= 2 and st.RenderScale < 1 then f = f * 1.03 end
		return math.min(74.5, f)
	end
end
local MACHINE = copy(PROFILE)
MACHINE.RenderScale, MACHINE.shadowSoft, MACHINE.graphicsLightMode, MACHINE.graphicsSpellDensity, MACHINE.graphicsParticleDensity = 0.75, 0, 1, 1, 3
MACHINE.graphicsDepthEffects, MACHINE.sunShafts = 3, 2

-- Loads with only Core present.
do
	local S = fresh(nil, { coreOnly = true })
	check("core only: State off", S.State().status == "off")
	S.SetEnabled(true)
	local ok, err = pcall(run, 20, 30)
	check("core only: sampler runs without engine", ok, err)
	check("core only: Adjust copies", S.Adjust("city", { a = 1 }).a == 1)
	check("core only: SaveAsProfile nil", S.SaveAsProfile("city", "x") == nil)
end

-- Sampler: the lag watcher samples while smart mode is off unless suggestions are off.
do
	local S = fresh()
	check("off: lag watcher samples by default", frame.scripts.OnUpdate ~= nil and ns.db.options.suggest == true)
	S.SetSuggest(false)
	check("off, no suggestions: no OnUpdate", frame.scripts.OnUpdate == nil)
	S.SetEnabled(true)
	check("on: OnUpdate set, Apply refreshed", frame.scripts.OnUpdate ~= nil and ns.refreshes == 1)
	S.SetEnabled(false)
	check("off again: no OnUpdate, status off", frame.scripts.OnUpdate == nil and S.State().status == "off")
	check("floor clamps", S.SetFloor(0.1) == 0.33 and S.SetFloor(2) == 1)
	check("target clamps", S.SetTarget(5) == 20 and S.SetTarget(500) == 240 and S.SetTarget(72.4) == 72)
end

-- Smart off leaves no trace (even with switching already off); on turns switching on; refused while Find my best
-- settings runs.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(300, gpu(40))
	local cut = store.shadowSoft == 0 and store.RenderScale < 1
	ns.db.options.switching = false
	S.SetEnabled(false)
	local back = true
	for cvar, v in pairs(PROFILE) do if not near(tonumber(store[cvar]), v) then back = false end end
	check("off: every knob back at the profile, written by Smart", cut and back and ns.writes[#ns.writes][3] == "smart mode off")
	check("on: turns switching on first", S.SetEnabled(true) == true and ns.db.options.switching == true and S.Enabled())
	S.SetEnabled(false)
	ns.Calibrate = { State = function() return { running = true } end }
	local n = ns.refreshes
	check("on: refused while Find my best settings runs", S.SetEnabled(true) == false and not S.Enabled() and ns.refreshes == n)
	ns.commands.smart({ "on" })
	check("slash: smart on says why it stays off", not S.Enabled() and ns.logs[#ns.logs]:find("Find my best settings") ~= nil, ns.logs[#ns.logs])
	ns.Calibrate = nil
	ns.commands.smart({ "toggle" })
	check("slash: smart with another word prints usage", ns.logs[#ns.logs] == "Usage: /fsg smart [on|off]", ns.logs[#ns.logs])
end

-- The first target follows the player's frame cap (db.smart.targetChosen unset: a first install). With no cap it stays
-- 60; a second enable changes nothing; a target the player set first stays; our own cap is not the player's.
do
	local S = fresh()
	ns.db.smart.target = nil
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetEnabled(true)
	check("first target: a 73 fps cap gives target 73", S.State().target == 73 and ns.db.smart.targetChosen == true, S.State().target)
	S.SetEnabled(false)
	store.maxFPS = 100
	S.SetEnabled(true)
	check("first target: a second enable changes nothing", S.State().target == 73, S.State().target)
	S = fresh()
	ns.db.smart.target = nil
	S.SetEnabled(true)
	check("first target: no cap keeps 60", S.State().target == 60 and ns.db.smart.targetChosen == true, S.State().target)
	S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetTarget(50)
	S.SetEnabled(true)
	check("first target: a target set first stays", S.State().target == 50, S.State().target)
	S = fresh()
	ns.db.smart.target = nil
	ns.db.smart.ecoCap = { useMaxFPS = 0, maxFPS = 0 }
	store.useMaxFPS, store.maxFPS = "1", 45
	S.SetEnabled(true)
	check("first target: our own cap is not the player's", S.State().target == 60, S.State().target)
end

-- Render scale off Smart's 0.05 grid (the client's own snap): no tiny rungs, and the same value is not rewritten.
do
	local grid = copy(PROFILE)
	grid.RenderScale = 0.7533
	local S = fresh(grid)
	local tiny = false
	for _, r in ipairs(S.Ladder()) do if r.cvar == "RenderScale" and math.abs(r.from - r.to) < 0.025 then tiny = true end end
	check("grid: no render scale rung under half a step", not tiny)
	store.RenderScale = 0.7533
	start(S, 60)
	run(600, gpu(30))
	local tinyWrite = false
	for _, w in ipairs(ns.writes) do if w[1] == "RenderScale" and math.abs(w[2] - tonumber(w[5])) < 0.025 then tinyWrite = true end end
	check("grid: no render scale write under half a step", not tinyWrite)
end

-- The ladder, from the profile: best FPS per visible loss first; zero-gain knobs never on it.
do
	local S = fresh()
	local rungs = S.Ladder()
	local names = {}
	for i, r in ipairs(rungs) do names[i] = r.cvar:gsub("graphics", "") .. " " .. ("%g>%g"):format(r.from, r.to) end
	local want = { "shadowSoft 1>0", "RenderScale 1>0.95", "RenderScale 0.95>0.9", "ResampleQuality 3>2", "SSAO 3>2", "ComputeEffects 2>1", "RenderScale 0.9>0.85", "LightMode 2>1", "RenderScale 0.85>0.8", "RenderScale 0.8>0.75", "SSAO 2>1", "ComputeEffects 1>0", "SpellDensity 2>1", "ParticleDensity 4>3", "groundEffectDensity 32>16" }
	check("ladder: balanced order from the profile", table.concat(names, ", ") == table.concat(want, ", "), table.concat(names, ", "))
	local zeroOnLadder = false
	for _, r in ipairs(rungs) do if ZERO[r.cvar] then zeroOnLadder = true end end
	check("ladder: zero-gain knobs never on it", not zeroOnLadder)
	S.SetGoal("fps")
	local first = S.Ladder()[1]
	local light = 3
	for _, r in ipairs(S.Ladder()) do if r.cvar == "graphicsLightMode" then light = math.min(light, r.to) end end
	check("ladder: FPS goal starts with the CPU rungs and may take lighting to 0", first.cvar == "graphicsSpellDensity" and light == 0, first.cvar)
	S.SetGoal("fidelity")
	local lowest = 1
	for _, r in ipairs(S.Ladder()) do if r.cvar == "RenderScale" then lowest = math.min(lowest, r.to) end end
	check("ladder: Fidelity keeps render scale at 0.90", near(lowest, 0.9), lowest)
	S.SetGoal("balanced")
	S.SetFloor(0.6)
	lowest = 1
	for _, r in ipairs(S.Ladder()) do if r.cvar == "RenderScale" then lowest = math.min(lowest, r.to) end end
	check("ladder: down to the user's floor", near(lowest, 0.6), lowest)
end

-- This machine measured: lighting gains 12% a step, SSAO nothing. Lighting is cut before SSAO, and SSAO stays on the
-- ladder, last, so it is still cut once everything above it is down; the first render scale steps keep their place at the front; a free knob that costs here moves to the cost track; ResetLearning
-- restores the order.
do
	local function ladderText(S)
		local names = {}
		for i, r in ipairs(S.Ladder()) do names[i] = r.cvar:gsub("graphics", "") .. " " .. ("%g>%g"):format(r.from, r.to) end
		return table.concat(names, ", ")
	end
	local S = fresh()
	local before = ladderText(S)
	check("measure: a lever is stored, negative as 0", S.Measure("graphicsLightMode", 12) and S.Measure("graphicsSSAO", -3) and ns.db.smart.gains.graphicsSSAO.ema == 0 and ns.db.smart.gains.graphicsLightMode.n == 8)
	check("measure: a heavy or unknown setting is refused", S.Measure("textureFilteringMode", 5) == false and S.Measure("weatherDensity", 5) == false and S.Measure("nope", 5) == false)
	local m = S.Measured()
	check("measure: Measured and MeasuredAt", m.graphicsLightMode and m.graphicsLightMode.gain == 12 and m.graphicsLightMode.t == time() and m.graphicsSSAO and m.RenderScale == nil and S.MeasuredAt() == time())
	local rungs, light, ssao = S.Ladder(), nil, nil
	for i, r in ipairs(rungs) do
		if r.cvar == "graphicsLightMode" then light = light or i end
		if r.cvar == "graphicsSSAO" then ssao = i end
	end
	check("measure: lighting on the ladder, SSAO last", light and ssao == #rungs and rungs[ssao - 1].cvar == "graphicsSSAO" and light < ssao - 1, ladderText(S))
	check("measure: the first render scale steps stay in front", rungs[1].cvar == "RenderScale" and near(rungs[2].to, 0.9) and rungs[3].cvar ~= "RenderScale", ladderText(S))
	seeCeiling(74.5)
	start(S, 60)
	run(3600, function(st) return 34 * 1.12 ^ (2 - st.graphicsLightMode) * 1.07 ^ ((1 - st.RenderScale) / 0.05) * (st.shadowSoft >= 1 and 1 or 1.12) end)
	local lightAt, ssaoCut
	for i, w in ipairs(decisions()) do
		if w[1] == "graphicsLightMode" and w[2] < w[5] then lightAt = lightAt or i end
		if w[1] == "graphicsSSAO" and w[2] < 3 then ssaoCut = true end
	end
	check("measure: under load lighting is cut and SSAO not yet", lightAt and not ssaoCut, lightAt)
	local H = fresh()
	H.Measure("graphicsLightMode", 12)
	H.Measure("graphicsSSAO", 0)
	local all, lightAt0, ssaoAt = H.Ladder(), nil, nil
	start(H, 60)
	run(7200, function(st)
		local down, others = 0, 0
		for _, r in ipairs(all) do if st[r.cvar] <= r.to + 1e-6 then down, others = down + 1, others + (r.cvar == "graphicsSSAO" and 0 or 1) end end
		if st.graphicsLightMode < 2 then lightAt0 = lightAt0 or T end
		if st.graphicsSSAO < 3 then ssaoAt = ssaoAt or { T, others } end
		return 20 * 1.05 ^ down
	end)
	check("measure: at 0% SSAO is still cut, after every rung above it", lightAt0 and ssaoAt and lightAt0 < ssaoAt[1] and ssaoAt[2] == #all - 2, ssaoAt and ssaoAt[2])
	S.Measure("graphicsViewDistance", 5)
	local moved = false
	for _, r in ipairs(S.Ladder()) do if r.cvar == "graphicsViewDistance" then moved = true end end
	check("measure: a free knob that costs 3% or more here is on the cost track", moved)
	S.ResetLearning()
	check("measure: ResetLearning restores the order", ladderText(S) == before and next(S.Measured()) == nil and S.MeasuredAt() == nil, ladderText(S))
end

-- 1. Ceiling 74.5, target 75: goal about 72; 30 min flat -> at most one batch at the start, then nothing.
do
	local S = fresh(MAX)
	start(S, 75)
	run(1800, 74.5)
	local s = S.State()
	check("ceiling: learned from a flat top", near(s.ceiling, 74.5, 0.3), s.ceiling)
	check("ceiling: goal = 97% of it", near(s.goal, 74.5 * 0.97, 0.3), s.goal)
	check("ceiling: 30 min flat, no changes", #decisions() == 0, #decisions())
	ns.commands.smart()
	check("ceiling: status line says where the display tops out", ns.logs[#ns.logs]:find("target 75, holding 72 %(display tops out at 7[45]%)") ~= nil, ns.logs[#ns.logs])
end

-- A busy scene is not a display limit: 10 min at 55-66 fps (not flat at the top) sets no ceiling, so it cuts toward
-- the target.
do
	local S = fresh()
	start(S, 75)
	run(600, function(st, t) return 55 + 11 * (math.floor(t) % 10) / 9 + (1 - st.RenderScale) * 100 end)
	check("ceiling: a busy scene sets none", S.State().ceiling == nil and ns.db.smart.ceiling == nil)
	check("ceiling: so the target stands and it cuts", near(S.State().goal, 75) and #decisions() >= 1, #decisions())
end

-- 2. Same, with 3 s dips to 55 every 40 s: no cuts.
do
	local S = fresh(MAX)
	start(S, 75)
	run(1800, function(_, t) return (t % 40) < 3 and 55 or 74.5 end)
	check("transients: 3 s dips every 40 s cut nothing", #decisions() == 0, #decisions())
end

-- A hitch second (one 500 ms frame, the rest fine) never counts.
do
	local S = fresh(MAX)
	seeCeiling(74.5)
	start(S, 75)
	local count = 0
	run(600, function()
		count = count + 1
		return count % 74 == 0 and 2 or 74.5
	end)
	check("hitches: never count toward short", #decisions() == 0, #decisions())
end

-- Alt-tabbed at the background cap (30) or minimised (one frame every 2 s): not samples, nothing cut.
do
	local S = fresh(MAX)
	store.useMaxFPSBk, store.maxFPSBk = "1", 30
	seeCeiling(60)
	start(S, 60)
	run(120, 60)
	local n = #ns.writes
	run(300, 30)
	run(120, 0.5)
	check("background: alt-tab and minimised seconds cut nothing", #decisions(n) == 0, #decisions(n))
end

-- A machine with no frame cap: fps follows the costly knobs (relative to PROFILE), with a little noise.
local seed = 11
local function noise(amp)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return (seed / 2147483648 - 0.5) * 2 * amp
end
local function uncapped(load)
	return function(st)
		local f = load * 1.07 ^ ((1.0 - st.RenderScale) / 0.05) * (st.shadowSoft >= 1 and 1 or 1 / 0.89)
		f = f * 1.025 ^ (3 - st.graphicsSSAO) * 1.02 ^ (2 - st.graphicsComputeEffects) * 1.025 ^ (2 - st.graphicsLightMode)
		if st.ResampleQuality <= 2 and st.RenderScale < 1 then f = f * 1.03 end
		return f + noise(1)
	end
end

-- A taxi flight or a cinematic: not samples, and no zone memory written on a taxi.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(60, 74.5)
	local n = #ns.writes
	local taxi = true
	UnitOnTaxi = function() return taxi end
	go("map:3", "outdoor", "Fields")
	run(300, 30)
	check("taxi: nothing cut, no zone remembered", #decisions(n) == 0 and ns.db.smart.areas["map:3"] == nil, #decisions(n))
	UnitOnTaxi = nil
	S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(60, 74.5)
	n = #ns.writes
	ns.Fire("CINEMATIC_START")
	run(300, 30)
	ns.Fire("CINEMATIC_STOP")
	check("cinematic: nothing cut", #decisions(n) == 0, #decisions(n))
end

-- No frame cap: 5 min heavy (42 at the profile), then light (95): the steady level is not a limit, the cuts come back.
do
	local S = fresh()
	start(S, 60)
	run(300, uncapped(42))
	local cut = store.shadowSoft == 0
	run(3600, uncapped(95))
	check("no cap: a steady scene is not a limit, cuts undone", cut and near(store.RenderScale, 1.0) and store.shadowSoft == 1 and S.Limit() == nil, store.RenderScale)
	ns.commands.smart()
	check("no cap: the status line names no display limit", not ns.logs[#ns.logs]:find("tops out"), ns.logs[#ns.logs])
end

-- 3. Sustained GPU load under a known 74.5 ceiling: cuts are ladder prefixes (batches when far short); lighting stays
-- at 1 or more; the zero-gain knobs are never lowered; stutters at least 20 s apart; the budget never holds a cut back.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	local rungs = S.Ladder()
	run(3600, gpu(40))
	local cuts = decisions()
	check("sustained: cuts are ladder prefixes", #cuts >= 6 and prefixHeld(rungs, PROFILE, cuts), #cuts)
	local light, zero = 3, false
	for _, w in ipairs(cuts) do
		if w[1] == "graphicsLightMode" then light = math.min(light, w[2]) end
		if ZERO[w[1]] then zero = true end
	end
	check("sustained: lighting never below 1", light >= 1, light)
	check("sustained: shadow quality, view distance, depth effects and friends never lowered while cuts are left", not zero)
	local hitchGap, last = math.huge, nil
	for _, w in ipairs(cuts) do
		if w[1] == "RenderScale" then
			if last and w[4] ~= last then hitchGap = math.min(hitchGap, w[4] - last) end
			last = w[4]
		end
	end
	check("stutter: render scale writes at least 20 s apart", hitchGap >= 20, hitchGap)
	check("sustained: at the floor", S.State().status == "at floor" or S.State().status == "holding", S.State().status)
end

-- 4. Recovery: raises undo the cuts in reverse order; a probe that costs 3% is reverted and the zone stops probing.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	local rungs = S.Ladder()
	local phase = "load"
	local load = gpu(55)
	run(1500, function(st)
		if phase == "load" then return load(st) end
		return st.shadowSoft == 1 and 72 or 74.5
	end)
	local cuts = decisions()
	local n = #ns.writes
	local v = copy(store)
	phase = "free"
	run(3600, function(st) return st.shadowSoft == 1 and 72 or 74.5 end)
	local ups, reverse = decisions(n), true
	for _, w in ipairs(ups) do
		local want
		for i = #rungs, 1, -1 do
			local r = rungs[i]
			if v[r.cvar] <= r.to + 1e-6 then want = r break end
		end
		if want and not (want.cvar == w[1] and near(want.from, w[2])) and not ZERO[w[1]] then reverse = false end
		v[w[1]] = w[2]
	end
	check("recovery: raises undo the cuts in reverse order, one rung each", #cuts >= 1 and #ups >= 3 and reverse, #ups .. "/" .. #cuts)
	check("recovery: soft shadows (3% here) tried, reverted", store.shadowSoft == 0 and #writesOf("shadowSoft") >= 3)
	local a = ns.db.smart.areas["map:1"]
	check("recovery: the zone keeps its best and stops probing", a and a.best == 1 and S.State().best == 1 and S.State().status == "best look at target", a and a.best)
	local m = #ns.writes
	run(1800, function(st) return st.shadowSoft == 1 and 72 or 74.5 end)
	check("recovery: no more probes in that zone", #ns.writes == m, #ns.writes - m)
	local sg = ns.db.smart.gains.shadowSoft
	check("learn: the reverted probe fed its cost (fps came back)", sg and sg.n >= 1 and sg.ema > 0.5, sg and (sg.n .. "/" .. sg.ema))
end

-- 5. Walk A -> B -> A: the first entries write a batch each. A return within 10 minutes writes only its cuts (B, the
-- heavy one, the same values each time); the light A gets its detail back through the normal raises during the stay.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	local function model()
		if mapKey == "map:2" then return math.min(74.5, 56 + 3 * S.State().pos) end
		return 74.5
	end
	go("map:1", "city", "A")
	run(1800, model)
	go("map:2", "city", "B")
	run(1800, model)
	local function snapshot()
		local out = {}
		for _, e in ipairs(LIST) do out[#out + 1] = tostring(store[e.cvar]) end
		return table.concat(out, ",")
	end
	local seen, stays, batches, sameB = {}, {}, {}, true
	for i = 1, 4 do
		local map = i % 2 == 1 and "map:1" or "map:2"
		local from = #ns.writes
		go(map, "city", map == "map:1" and "A" or "B")
		local entered = #ns.writes
		run(300, model)
		batches[i], stays[i] = entered - from, #ns.writes - entered
		local snap = snapshot()
		if map == "map:2" and seen[map] and seen[map] ~= snap then sameB = false end
		seen[map] = snap
	end
	check("walk: the first entries write a batch; a return to A within 10 minutes writes no raise", batches[1] > 0 and batches[2] > 0 and batches[3] == 0 and batches[4] > 0, table.concat(batches, ","))
	check("walk: A raises through the normal path, B holds, the same values on each return", stays[3] > 0 and stays[2] == 0 and stays[4] == 0 and sameB, table.concat(stays, ","))
	local a, b = ns.db.smart.areas["map:1"], ns.db.smart.areas["map:2"]
	check("walk: each zone keeps its own position", a and b and b.pos > a.pos, a and b and (tostring(a.pos) .. "/" .. tostring(b.pos)))

	-- 6. Subzone crossings inside a zone: no writes.
	local n = #ns.writes
	for _, sub in ipairs({ "Bank", "Trade District", "Old Town", "" }) do
		subzone = sub
		ns.Fire("ZONE_CHANGED")
		run(30, model)
	end
	check("subzones: crossing them writes nothing", #ns.writes == n, #ns.writes - n)
	check("subzones: same zone", S.State().area.key == "map:2")
end

-- Fights here run under the lowering line: no raises between pulls. A probe not yet judged is suspended by a pull:
-- nothing written or held in the fight, then judged after it (a raise kept or reverted once, a drop judged too).
do
	local S = fresh()
	seeCeiling(74.5)
	S.SetTarget(70)
	ns.db.smart.areas["map:1"] = { locKey = "city", combatFps = 40, combatAt = time() }
	start(S)
	run(600, 74.5)
	check("fights: no raises where fights are slow", #decisions() == 0, #decisions())
	S = fresh()
	seeCeiling(74.5)
	start(S, 70)
	local stop = T + 600
	while S.State().status ~= "raising (testing)" and T < stop do run(1, 74.5) end
	local testing = S.State().status == "raising (testing)"
	local function fightFor(seconds, fps)
		ns.InCombat = function() return true end
		ns.Fire("FSG_COMBAT_START")
		run(seconds, fps)
		ns.InCombat = function() return false end
		ns.Fire("FSG_COMBAT_END")
	end
	local n = #ns.writes
	fightFor(40, 74.5)
	local quiet = #ns.writes == n and #ns.held == 0
	local stop = T + 60
	repeat run(1, 74.5) until (S.State().status ~= "warming" and S.State().status ~= "raising (testing)") or T >= stop
	check("fights: a raise being tested writes nothing at the pull or in the fight", testing and quiet, #ns.held)
	check("fights: then it is judged once after the fight", S.State().status ~= "raising (testing)" and uniqueTimes(decisions(n)) <= 1, uniqueTimes(decisions(n)))
	S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	run(600, owner(100))
	ns.db.smart.areas["map:3"] = { locKey = "city", cpu = time() }
	go("map:3", "city", "C")
	stop = T + 60
	repeat run(1, 50) until store.graphicsViewDistance < 9 or T >= stop
	local dropped = store.graphicsViewDistance < 9
	n = #ns.writes
	fightFor(40, 50)
	quiet = #ns.writes == n and #ns.held == 0
	run(60, 50)
	local a = ns.db.smart.areas["map:3"]
	check("fights: a drop being tested is judged after the fight, not left down", dropped and quiet and a.freeFree and store.graphicsViewDistance == 9, store.graphicsViewDistance)
end

-- Fight memory: two runs of the same instance through a loading screen, fights at 70% of the calm fps on a GPU-bound
-- model. The first slow fight sets the zone's fight position; one batch after it; run 2's fights hold the line; nothing
-- is written or held during a fight. A light instance (fights at the target) never gets a fight position.
local function enterThroughLoading(map, key, name)
	ns.Fire("PLAYER_LEAVING_WORLD")
	mapKey, locKey, zone, subzone = map, key, name, ""
	ns.Fire("FSG_LOCATION", { key = locKey, overrideKey = mapKey, name = zone }, nil, true)
	ns.Fire("PLAYER_ENTERING_WORLD")
end
local function fightRun(seconds, fps)
	local n, held, from = #ns.writes, #ns.held, T
	ns.InCombat = function() return true end
	ns.Fire("FSG_COMBAT_START")
	local sum, k = 0, 0
	run(seconds, function(st)
		local f = fps(st)
		if T - from > 5 then sum, k = sum + f, k + 1 end
		return f
	end)
	ns.InCombat = function() return false end
	ns.Fire("FSG_COMBAT_END")
	return sum / k, #ns.writes == n and #ns.held == held
end
do
	local function calmFps(st) return 70 * 1.07 ^ ((1 - st.RenderScale) / 0.05) * (st.shadowSoft >= 1 and 1 or 1.12) end
	local function fightFps(st) return calmFps(st) * 0.7 end
	local S = fresh(MAX)
	start(S, 60)
	run(60, calmFps)
	local quiet, runs = true, {}
	for r = 1, 2 do
		enterThroughLoading("instance:7", "party", "Deep Hold")
		local worst = math.huge
		for _ = 1, 3 do
			run(60, calmFps)
			local f, still = fightRun(40, fightFps)
			worst, quiet = math.min(worst, f), quiet and still
		end
		run(60, calmFps)
		runs[r] = worst
		go("map:1", "city", "Stormwind City")
		run(120, calmFps)
	end
	local a = ns.db.smart.areas["instance:7"]
	check("fight memory: run 1 fights were slow, the zone keeps a fight position", runs[1] < 60 * 0.93 and a and tonumber(a.fightPos) and a.fightPos > 0, runs[1])
	check("fight memory: run 2 fights hold the target line", runs[2] >= 60 * 0.93, runs[2])
	check("fight memory: nothing written or held during a fight", quiet)
	local list = S.Areas()
	local entry
	for _, e in ipairs(list) do if e.key == "instance:7" then entry = e end end
	check("fight memory: Areas gives the fights' median fps", entry and entry.fightFps and entry.fightFps > 30 and entry.fightFps < 70, entry and entry.fightFps)
	S.ResetLearning("party")
	check("fight memory: ResetLearning clears it", a.fightPos == nil)
	S = fresh()
	start(S, 60)
	enterThroughLoading("instance:8", "party", "Light Hold")
	for _ = 1, 3 do
		run(60, 75)
		fightRun(40, function() return 66 end)
	end
	check("fight memory: a light instance never gets a fight position", ns.db.smart.areas["instance:8"].fightPos == nil)
	-- A fight that holds even without the last rung's gain gives that rung back; one that would not keeps it.
	local h = ns.db.smart.areas["instance:8"]
	h.fightPos, h.fightAt = 1, time()
	fightRun(40, function() return 66 end)
	local kept = h.fightPos == 1
	fightRun(40, function() return 75 end)
	check("fight memory: an easy fight gives one rung back, a close one does not", kept and h.fightPos == 0, h.fightPos)
	-- A fight position older than a day is forgotten.
	ns.db.smart.areas["instance:8"].fightPos, ns.db.smart.areas["instance:8"].fightAt = 3, time() - 2 * 86400
	local n = #ns.writes
	run(30, 75)
	check("fight memory: a day-old fight position is forgotten", #decisions(n) == 0, #decisions(n))
end

-- Fight memory checks its cut: a slow fight deepens at most 2 rungs. In a raid whose fights do not answer to graphics
-- (the processor), the next 2 fights are no faster: the cut goes back after the 3rd fight and only CPU rungs deepen
-- there for a day. A GPU-bound instance keeps deepening.
do
	local S = fresh(MAX)
	start(S, 60)
	enterThroughLoading("instance:9", "raid", "Iron Hall")
	run(60, 75)
	local after = {}
	for i = 1, 3 do
		fightRun(30, function() return 40 end)
		run(60, 75)
		after[i] = store.RenderScale
	end
	local a = ns.db.smart.areas["instance:9"]
	check("fight check: a CPU-bound raid's first fight deepens 2 rungs at most", after[1] < 1 and after[1] >= 0.9 - 1e-6, after[1])
	check("fight check: after 3 fights the picture between pulls is back, no render scale cut held", near(after[3], 1) and type(a.fightCpu) == "number" and not (tonumber(a.fightPos) and a.fightPos > 0), ("%s %s"):format(after[3], tostring(a.fightPos)))
	local function calmFps(st) return 70 * 1.07 ^ ((1 - st.RenderScale) / 0.05) * (st.shadowSoft >= 1 and 1 or 1.12) end
	S = fresh(MAX)
	start(S, 60)
	enterThroughLoading("instance:10", "party", "Deep Hold")
	run(60, calmFps)
	local steps = {}
	for i = 1, 3 do
		fightRun(30, function(st) return calmFps(st) * 0.7 end)
		steps[i] = ns.db.smart.areas["instance:10"].fightPos
		run(60, calmFps)
	end
	a = ns.db.smart.areas["instance:10"]
	check("fight check: a GPU-bound instance deepens 2 rungs and keeps them", steps[1] == 2 and steps[3] == 2 and a.fightCpu == nil and store.RenderScale < 1, table.concat(steps, ","))
	-- Cheap rungs (render scale at its floor, soft shadows off) that each truly gain 2%: two of them help by 4%, over
	-- half their estimated gain, so the fight position stays. The calm seconds have no headroom for raises above it.
	local cheap = copy(MAX)
	cheap.RenderScale, cheap.shadowSoft = 0.75, 0
	S = fresh(cheap)
	start(S, 70)
	enterThroughLoading("instance:12", "party", "Low Hold")
	local all = S.Ladder()
	local function down(st)
		local k = 0
		for _, r in ipairs(all) do if st[r.cvar] <= r.to + 1e-6 then k = k + 1 end end
		return k
	end
	run(60, 75)
	for _ = 1, 3 do
		fightRun(30, function(st) return 44 * 1.02 ^ down(st) end)
		run(60, 75)
	end
	a = ns.db.smart.areas["instance:12"]
	check("fight check: cheap rungs that help by half their estimate keep the fight position", a.fightCpu == nil and tonumber(a.fightPos) and a.fightPos >= 2, tostring(a.fightPos))
end

-- Boss fights apart from trash: a heavy boss does not deepen the trash fights; after a wipe the boss position is in
-- place before the next pull; a kill gives those rungs back after the fight.
do
	local function calmFps(st) return 70 * 1.07 ^ ((1 - st.RenderScale) / 0.05) end
	local function bossFight(success)
		ns.InCombat = function() return true end
		ns.Fire("FSG_COMBAT_START")
		ns.Fire("ENCOUNTER_START", 101, "Warden", 14, 5)
		run(40, function(st) return calmFps(st) * 0.6 end)
		ns.Fire("ENCOUNTER_END", 101, "Warden", 14, 5, success)
		ns.InCombat = function() return false end
		ns.Fire("FSG_COMBAT_END")
	end
	local S = fresh(MAX)
	start(S, 60)
	enterThroughLoading("instance:11", "party", "Iron Hall")
	run(60, calmFps)
	fightRun(30, function(st) return calmFps(st) * 0.95 end)
	run(60, calmFps)
	bossFight(0)
	local a = ns.db.smart.areas["instance:11"]
	check("boss: a heavy boss does not deepen the trash fights", tonumber(a.bossPos) and a.bossPos > 0 and a.fightPos == nil and #a.bossFights == 1, tostring(a.bossPos))
	run(60, calmFps)
	local wiped = store.RenderScale
	check("boss: after a wipe the boss position is in place before the next pull", wiped < 1, wiped)
	bossFight(1)
	run(60, calmFps)
	check("boss: a kill gives the boss rungs back", near(store.RenderScale, 1) and a.fightPos == nil, store.RenderScale)
	fightRun(30, function(st) return calmFps(st) * 0.95 end)
	run(60, calmFps)
	check("boss: trash after the kill stays at the trash position", near(store.RenderScale, 1), store.RenderScale)
end

-- Frame times: nothing under 60 s; a trace at 50 fps with one 80 ms frame in every 48 gives a 1% low of 12 and about 59
-- frames over 50 ms a minute; a steady 60 fps none. A kept free batch that doubles the slow frames is taken back.
do
	local S = fresh(MAX)
	seeCeiling(74.5)
	start(S, 75)
	local count = 0
	local function hitchy()
		count = count + 1
		return count % 48 == 0 and 12.5 or 50
	end
	run(40, hitchy)
	local early = S.State()
	check("frame times: nothing with under 60 s", early.low1 == nil and early.hitches == nil)
	run(300, hitchy)
	local st = S.State()
	check("frame times: 1% low of the trace", st.low1 == 12, st.low1)
	check("frame times: frames over 50 ms per minute", st.hitches and st.hitches > 55 and st.hitches < 62, st.hitches)
	local area
	for _, e in ipairs(S.Areas()) do if e.key == "map:1" then area = e end end
	check("frame times: the zone's slow frames per minute", area and area.hitches and area.hitches > 55 and area.hitches < 62, area and area.hitches)
	S = fresh(MAX)
	seeCeiling(74.5)
	start(S, 75)
	run(400, 60)
	st = S.State()
	check("frame times: a steady 60 fps", st.low1 and st.low1 >= 59 and st.low1 <= 60 and st.hitches == 0, st.low1)
	-- A free batch kept on fps, but slow frames go from 2 to 6 a minute: taken back, and the zone marks it as costly.
	S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 70)
	count = 0
	local raised = false
	run(600, function(st)
		count = count + 1
		if st.graphicsViewDistance == 9 then raised = true end
		local every = st.graphicsViewDistance == 9 and 745 or 2235
		return count % every == 0 and 15 or 74.5
	end)
	local a = ns.db.smart.areas["map:1"]
	check("stutter veto: a free batch that triples the slow frames is taken back", raised and store.graphicsViewDistance == 5 and type(a.freeCost) == "number", store.graphicsViewDistance)
	-- The same stutter before and after: kept.
	S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 70)
	count = 0
	run(600, function()
		count = count + 1
		return count % 745 == 0 and 15 or 74.5
	end)
	check("stutter veto: the same stutter as before keeps it", store.graphicsViewDistance == 9 and ns.db.smart.areas["map:1"].freeCost == nil)
end

-- Raises wait for a calm moment: with headroom while moving, no raise for 3 minutes, then one; standing still as
-- before. A zone entry without a loading screen writes its cuts at once and its raises once the player stands still;
-- behind a loading screen nothing waits. Cuts never wait.
do
	local function ups(from)
		local out = {}
		for _, w in ipairs(decisions(from)) do if w[2] > w[5] then out[#out + 1] = w end end
		return out
	end
	local S = fresh()
	seeCeiling(74.5)
	start(S, 70)
	speed = 7
	run(170, 74.5)
	local waited = #ups() == 0 and S.State().calm == true
	run(40, 74.5)
	check("calm: moving with headroom, no raise for 3 minutes, then one", waited and #ups() >= 1, #ups())
	check("calm: no longer waiting once it went", S.State().calm == false)
	S = fresh()
	seeCeiling(74.5)
	start(S, 70)
	run(40, 74.5)
	check("calm: standing still it raises as before", #ups() >= 1 and S.State().calm == false)
	-- Cuts never wait.
	S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	speed = 7
	run(30, gpu(40))
	check("calm: a cut goes while moving", #decisions() >= 1 and decisions()[1][2] < decisions()[1][5])
	-- Walking from a zone at position 3 into one at the profile: cuts none, raises wait until standing still.
	S = fresh()
	speed = 0
	ns.db.smart.areas["map:1"] = { locKey = "city", pos = 3, posAt = time() }
	ns.db.smart.areas["map:2"] = { locKey = "city", pos = 0, posAt = time() }
	start(S, 60)
	run(20, 60)
	local low = store.shadowSoft == 0 and near(store.RenderScale, 0.9)
	speed = 7
	local n = #ns.writes
	go("map:2", "city", "B")
	run(20, 60)
	local quiet = #ns.writes == n and S.State().calm == true
	S.SaveAsProfile("city", "Walk")
	local saved = ns.created[#ns.created].values
	check("calm: a profile saved meanwhile holds the zone's values", saved.shadowSoft == 1 and near(saved.RenderScale, 1.0), saved.RenderScale)
	speed = 0
	run(10, 60)
	check("calm: a zone entry's raises wait while moving, then land standing still", low and quiet and store.shadowSoft == 1 and near(store.RenderScale, 1.0), store.RenderScale)
	-- Behind a loading screen nothing waits.
	speed = 7
	go("map:1", "city", "A")
	run(10, 60)
	n = #ns.writes
	enterThroughLoading("map:2", "city", "B")
	check("calm: behind a loading screen the raises go at once", #ns.writes > n and store.shadowSoft == 1 and near(store.RenderScale, 1.0), store.RenderScale)
	speed = 0
end

-- The game's Raid and Battleground graphics set in use (Engine's Apply.RaidSet, stubbed here): the ladder is render
-- scale and resample only, nothing else is written under load, no zone limit is learned; State says so.
do
	local S = fresh()
	local on = true
	ns.Apply.RaidSet = function() return on end
	ns.Fire("FSG_RAIDSET", true)
	local only = #S.Ladder() > 0
	for _, r in ipairs(S.Ladder()) do if r.cvar ~= "RenderScale" and r.cvar ~= "ResampleQuality" then only = false end end
	check("raid set: the ladder is render scale and resample only", only)
	seeCeiling(74.5)
	start(S, 75)
	check("raid set: State says so", S.State().raidSet == true)
	run(1800, gpu(40))
	local other = false
	for _, w in ipairs(decisions()) do if w[1] ~= "RenderScale" and w[1] ~= "ResampleQuality" then other = true end end
	check("raid set: under load only render scale and resample are written", #decisions() >= 1 and not other, #decisions())
	S = fresh()
	ns.Apply.RaidSet = function() return true end
	ns.db.smart.ceiling = { fps = 60, t = time() }
	start(S, 60)
	run(1800, 45)
	check("raid set: no zone limit learned", ns.db.smart.areas["map:1"].ceiling == nil)
	on = false
	S = fresh()
	ns.Apply.RaidSet = function() return on end
	check("raid set: off, the full ladder and State false", #S.Ladder() == 15 and S.State().raidSet == false, #S.Ladder())
end

-- A value the game says this machine does not support (Engine's Catalog.Supported, stubbed here) is skipped both ways:
-- SSAO 2 and 4 refused gives one rung 3 to 1 and no raise to 4; a free knob's unsupported top stays off the free track.
do
	local S = fresh()
	ns.Catalog.Supported = function(cvar, value) return not ((cvar == "graphicsSSAO" and (value == 2 or value == 4)) or (cvar == "graphicsViewDistance" and value == 9)) end
	ns.Fire("FSG_PROFILES_CHANGED")
	local ssao = {}
	for _, r in ipairs(S.Ladder()) do if r.cvar == "graphicsSSAO" then ssao[#ssao + 1] = ("%g>%g"):format(r.from, r.to) end end
	check("unsupported: skipped on the way down", table.concat(ssao, ",") == "3>1", table.concat(ssao, ","))
	seeCeiling(74.5)
	start(S, 60)
	run(1800, gpu(15))
	run(3600, 74.5)
	local bad = false
	for _, v in ipairs(writesOf("graphicsSSAO")) do if v == 2 or v == 4 then bad = true end end
	for _, v in ipairs(writesOf("graphicsViewDistance")) do if v == 9 then bad = true end end
	check("unsupported: never written either way", #writesOf("graphicsSSAO") >= 2 and not bad, table.concat(writesOf("graphicsSSAO"), " "))
	ns.Catalog.Supported = nil
end

-- Saved data at logout: subzones under 60 samples that never split go; a zone keeps at most 16, split ones first.
do
	local S = fresh()
	local subs = { short = { n = 10, fps = 50 }, splitShort = { n = 5, fps = 30, split = true }, [""] = { n = 400, fps = 60 } }
	for i = 1, 20 do subs["seen" .. i] = { n = 60 + i, fps = 60 } end
	ns.db.smart.areas["map:1"] = { locKey = "city", subs = subs }
	ns.Fire("PLAYER_LOGOUT")
	local count = 0
	for _ in pairs(subs) do count = count + 1 end
	check("saved data: short subzones go, split ones stay, at most 16", count == 16 and subs.short == nil and subs.splitShort and subs[""] and subs.seen20 and subs.seen6 == nil, count)
end

-- Large headroom undoes up to 4 rungs in one probe.
do
	local S = fresh()
	ns.db.smart.areas["map:1"] = { locKey = "city", pos = 8, posAt = time() }
	start(S, 60)
	local entry = #ns.writes
	run(120, uncapped(95))
	local ups = {}
	for _, w in ipairs(decisions(entry)) do if w[2] > w[5] and w[2] <= PROFILE[w[1]] + 1e-6 then ups[#ups + 1] = w end end
	check("headroom: 8 cuts back in at most 3 probes", S.State().pos <= 0 and uniqueTimes(ups) <= 3, uniqueTimes(ups))
end

-- A raise that costs over 10%: undone; when fps comes back it was the raise, so the zone keeps its best.
do
	local S = fresh()
	seeCeiling(74.5)
	ns.db.smart.areas["map:1"] = { locKey = "city", pos = 1, posAt = time() }
	start(S, 75)
	run(1800, function(st) return st.shadowSoft == 1 and 60 or 74.5 end)
	local a = ns.db.smart.areas["map:1"]
	local soft = 0
	for _, w in ipairs(decisions()) do if w[1] == "shadowSoft" then soft = soft + 1 end end
	check("big cost: the zone keeps its best, no repeat", a.best == 1 and soft == 2, soft)
end

-- Settings changes reopen every zone; a higher minimum lifts render scale now.
do
	local S = fresh()
	ns.db.smart.areas["map:5"] = { locKey = "city", best = 2, settledFps = 60, waitUntil = time() + 900 }
	S.SetTarget(70)
	local a = ns.db.smart.areas["map:5"]
	check("settings: a target change reopens zones", a.best == nil and a.settledFps == nil and a.waitUntil == nil)
	S.SetFloor(0.6)
	start(S, 60)
	store.RenderScale = 0.65
	S.SetFloor(0.9)
	check("settings: a higher minimum lifts render scale now", near(store.RenderScale, 0.9), store.RenderScale)
	S.SetFloor(0.6)
	store.RenderScale = 0.65
	S.SetGoal("fidelity")
	check("settings: Fidelity's own minimum lifts it too", near(store.RenderScale, 0.9), store.RenderScale)
end

-- Zone flags carry a date and expire after a day; a cleanly kept raise resets the lock and back-off; ResetLearning
-- clears all of them.
do
	local S = fresh()
	seeCeiling(74.5)
	ns.db.smart.areas["map:1"] = { locKey = "city", lockLen = 3600, backoff = 900, freeCost = time() - 2 * 86400 }
	start(S, 70)
	local a
	local stop = T + 1200
	repeat
		run(1, 74.5)
		a = ns.db.smart.areas["map:1"]
	until a.lastRaise or T >= stop
	check("flags: a day-old freeCost no longer holds the free track", store.graphicsViewDistance == 9)
	check("flags: a kept raise resets lock and back-off", a.lastRaise and a.lockLen == nil and a.backoff == nil)
	a.cpu, a.freeFree, a.freeCost, a.ceiling, a.noGain = time(), time(), time(), { fps = 50, t = time() }, 1
	S.ResetLearning("city")
	check("flags: ResetLearning clears them", a.cpu == nil and a.freeFree == nil and a.freeCost == nil and a.ceiling == nil and a.noGain == nil)
end

-- A subzone much slower than its zone becomes a zone of its own.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(120, 74.5)
	subzone = "Arena"
	ns.Fire("ZONE_CHANGED")
	run(120, 50)
	subzone = ""
	ns.Fire("ZONE_CHANGED")
	run(5, 74.5)
	subzone = "Arena"
	ns.Fire("ZONE_CHANGED")
	run(2, 50)
	check("subzones: one 15% slower splits off", S.State().area.key == "map:1/Arena", S.State().area.key)
end

-- 7. Target 70 under a 74.5 ceiling (the old dead zone): raises are probed: the free track first, in one batch.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 70)
	run(1200, 74.5)
	local ups = decisions()
	local first, together = ups[1], true
	for _, w in ipairs(ups) do if ZERO[w[1]] and w[4] ~= first[4] then together = false end end
	check("dead zone: at the ceiling it probes upward, the free track first", first and ZERO[first[1]] and first[2] > first[5], first and first[1])
	check("dead zone: the free track goes up in one batch", together and store.graphicsViewDistance == 9 and store.graphicsShadowQuality == 5)
end

-- 8. Learning: clamp and shrink; the old data goes once.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(1200, function(st) return st.graphicsSSAO == 4 and 68.5 or 74.5 end)
	local g = ns.db.smart.gains.graphicsSSAO
	check("learn: a probe sample is clamped to 2.5x the prior", g and near(g.ema, 2.5 * 2.5, 0.01), g and g.ema)
	S = fresh()
	ns.db.smart.learnVersion = 2
	ns.db.smart.gains = { graphicsLightMode = { ema = 77.9, n = 2 } }
	ns.db.smart.learned = { city = { values = { graphicsLightMode = 0 }, gains = {}, t = 1 } }
	ns.db.smart.areas = { ["map:1"] = { name = "A", fps = 74, seconds = 900, below = 10, settled = { graphicsLightMode = 0 }, cpu = true, values = {} } }
	ns.Fire("FSG_READY")
	local a = ns.db.smart.areas["map:1"]
	check("learn: version 3 drops the old gains and sets", next(ns.db.smart.gains) == nil and next(ns.db.smart.learned) == nil and a.settled == nil and a.cpu == nil and a.values == nil and ns.db.smart.learnVersion == 3)
	check("learn: lag history kept", a.fps == 74 and a.seconds == 900 and a.below == 10)
	ns.db.smart.gains.graphicsLightMode = { ema = 9, n = 1 }
	ns.Fire("FSG_READY")
	check("learn: only once", ns.db.smart.gains.graphicsLightMode ~= nil)
	-- Shrink: 3 samples of 30% on lighting barely move it, so the ladder keeps its order.
	S = fresh()
	ns.db.smart.gains.graphicsLightMode = { ema = 30, n = 3 }
	ns.db.smart.gains.RenderScale = { ema = 6, n = 3 }
	S.SetFloor(0.75)
	local before = S.Ladder()[8].cvar
	check("learn: a few samples don't reorder rungs", before == "graphicsLightMode", before)
	ns.db.smart.gains.graphicsLightMode = { ema = 30, n = 8 }
	ns.db.smart.gains.RenderScale = { ema = 6, n = 8 }
	S.SetFloor(0.75)
	local order = {}
	for i, r in ipairs(S.Ladder()) do order[i] = r.cvar end
	check("learn: 8 samples and a big difference swap neighbours", order[7] == "graphicsLightMode" and order[8] == "RenderScale", order[7] .. "," .. order[8])
end

-- One sustained-load cut feeds half a sample.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	local stop = T + 120
	local soft = function(st) return 66 + (1 - st.shadowSoft) * 5 end
	while #decisions() == 0 and T < stop do run(1, soft) end
	run(12, soft)
	local g = ns.db.smart.gains[decisions()[1][1]]
	check("learn: a sustained-load cut is half a sample", g and g.n == 0.5, g and g.n)
end

-- Passive learning only: a stable zone below the ceiling with no headroom changes nothing; a probe whose revert doesn't
-- bring fps back feeds nothing; two render scale cuts under sustained load that gain under 2% make the zone CPU-bound,
-- are undone, and its fps becomes the zone's limit.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(1800, 68)
	check("learn: a stable zone below the ceiling makes no changes", #decisions() == 0, #decisions())
	S = fresh()
	seeCeiling(74.5)
	ns.db.smart.areas["map:1"] = { locKey = "city", pos = 1 }
	start(S, 75)
	local probed, reverted
	local stop = T + 900
	while not reverted and T < stop do
		run(1, function(st)
			if st.shadowSoft == 1 then probed = true end
			return probed and 60 or 74.5
		end)
		reverted = probed and store.shadowSoft == 0
	end
	run(13, 60)
	check("learn: a probe whose revert didn't bring fps back feeds nothing", reverted and ns.db.smart.gains.shadowSoft == nil and S.State().status ~= "raising (testing)")
	S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(1800, function(st) return 60 + (1 - st.shadowSoft) * 6 end)
	local a = ns.db.smart.areas["map:1"]
	check("learn: two render scale cuts without gain -> CPU-bound", type(a.cpu) == "number" and S.Ladder()[1].cvar == "graphicsSpellDensity", tostring(a.cpu))
	check("learn: and undone, the zone's fps its limit", near(store.RenderScale, 0.9) and #writesOf("RenderScale") == 5 and a.ceiling and near(a.ceiling.fps, 66, 0.5), store.RenderScale)
end


-- CPU-bound (45 whatever the settings), under a known 60 limit and under a 144 frame cap: cuts that gain nothing are
-- undone, the zone's 45 becomes its limit, the profile stays.
for _, capped in ipairs({ false, true }) do
	local S = fresh()
	if capped then store.useMaxFPS, store.maxFPS = "1", 144 else ns.db.smart.ceiling = { fps = 60, t = time() } end
	start(S, 60)
	run(1800, 45)
	local a, intact = ns.db.smart.areas["map:1"], true
	for _, cvar in ipairs({ "RenderScale", "shadowSoft", "graphicsSSAO", "graphicsComputeEffects", "graphicsLightMode", "graphicsSpellDensity", "graphicsParticleDensity" }) do
		if not near(tonumber(store[cvar]), PROFILE[cvar]) then intact = false end
	end
	local label = capped and "under a 144 cap" or "under a 60 limit"
	check("cpu-bound " .. label .. ": nothing cut for nothing", intact and a.ceiling and near(a.ceiling.fps, 45, 0.5) and near(S.State().goal, 45 * 0.97, 0.5), S.State().goal)
end

-- The ceiling must be proven below the target. Three cases from a first session.
do
	-- Flat at 60 under GPU load: the first cut helps, so it was load, not a limit.
	local S = fresh(MACHINE)
	start(S, 75)
	run(1800, owner(60))
	local c = S.State().ceiling
	check("ceiling proof: flat 60 under GPU load is no ceiling", (c == nil or c >= 75) and near(S.State().goal, 75) and not ns.db.smart.areas["map:1"].ceiling, c)
	check("ceiling proof: and its cuts stay", store.ResampleQuality == 2 and store.graphicsSSAO < 3)
	-- A real cap at 60 (target 75): two cuts gain nothing, each is undone, the zone's ceiling is 60.
	S = fresh(MAX)
	start(S, 75)
	run(1800, 60)
	local a = ns.db.smart.areas["map:1"]
	local cuts, backs = 0, 0
	for _, w in ipairs(decisions()) do if w[2] < w[5] then cuts = cuts + 1 else backs = backs + 1 end end
	check("ceiling proof: a real cap at 60 is confirmed for the zone", a.ceiling and near(a.ceiling.fps, 60, 0.5) and near(S.State().ceiling, 60, 0.5) and near(S.State().goal, 60 * 0.97, 0.5), a.ceiling and a.ceiling.fps)
	local cutAt, backAt = {}, {}
	for _, w in ipairs(decisions()) do if w[2] < w[5] then cutAt[#cutAt + 1] = w[4] else backAt[#backAt + 1] = w[4] end end
	check("ceiling proof: two cuts, each undone", uniqueTimes(decisions()) == 4 and cuts == backs and store.shadowSoft == 1 and near(store.RenderScale, 1.0) and store.graphicsSpellDensity == 2, cuts .. "/" .. backs)
	local n = #ns.writes
	run(1800, 60)
	check("ceiling proof: then quiet", #ns.writes == n, #ns.writes - n)
	-- 74.5 with the target at 75 (the user's case): within 3%, so a probe raise proves it; no cuts.
	S = fresh()
	start(S, 75)
	run(600, 74.5)
	local cutsMade = 0
	for _, w in ipairs(decisions()) do if w[2] < w[5] then cutsMade = cutsMade + 1 end end
	check("ceiling proof: 74.5 vs 75 confirmed by a kept probe", ns.db.smart.ceiling and ns.db.smart.ceiling.confirmed and near(S.State().goal, 74.5 * 0.97, 0.3))
	check("ceiling proof: no cuts for it", cutsMade == 0, cutsMade)
end

-- A kept free batch proves nothing about a ceiling (free knobs cost nothing): flat at 67 under a 72 target, the free
-- track goes up, render scale costs and is reverted, and 67 stays unconfirmed (goal = target).
do
	local S = fresh(MACHINE)
	start(S, 72)
	run(1200, function(st) return st.RenderScale > 0.75 + 1e-6 and 63 or 67 end)
	check("ceiling proof: a kept free batch confirms nothing", store.graphicsViewDistance == 9 and not (ns.db.smart.ceiling and ns.db.smart.ceiling.confirmed) and near(S.State().goal, 72), S.State().goal)
end

-- The replay's scenarios on the same model (round 2 defects).
do
	-- 1. A light scene (raw 100 at render scale 0.75): the free track goes up, then render scale climbs while fps holds
	-- at the ceiling; 1.0 costs too much (raw 71), so it ends at 0.95.
	local S = fresh(MACHINE)
	start(S, 75)
	run(1800, owner(100))
	check("costly raises: render scale climbs above the profile to 0.95", near(store.RenderScale, 0.95), store.RenderScale)
	check("costly raises: the free knobs at their top, liquid detail at the profile", store.graphicsViewDistance == 9 and store.graphicsShadowQuality == 5 and store.graphicsEnvironmentDetail == 9 and store.graphicsGroundClutter == 9 and store.graphicsLiquidDetail == 2 and #writesOf("graphicsLiquidDetail") == 0)
	check("costly raises: the ceiling confirmed by a kept render scale probe", ns.db.smart.ceiling and ns.db.smart.ceiling.confirmed and near(S.State().goal, 74.5 * 0.97, 0.3))
	local raises = {}
	for _, w in ipairs(decisions()) do if w[2] > w[5] then raises[#raises + 1] = w end end
	local budget = #raises >= 6
	for i, w in ipairs(raises) do
		local used, seen = 0, {}
		for j = i, #raises do
			local x = raises[j]
			if x[4] - w[4] < 600 and not seen[x[4]] then
				seen[x[4]] = true
				local hitchy = false
				for _, y in ipairs(raises) do if y[4] == x[4] and (y[1] == "RenderScale" or y[1] == "graphicsLiquidDetail") then hitchy = true end end
				used = used + (hitchy and 2 or 1)
			end
		end
		if used > 6 then budget = false end
	end
	check("budget: raises and probes at most 6 per 10 min (a batch with a stutter counts 2)", budget)
end
do
	-- Render scale climbs two rungs per write once a raise held with no loss: 75% to 100% with headroom all the way
	-- in at most 4 writes, never past the maximum. A failed double goes back to the last kept value in one write and
	-- the rung between is tried alone (owner(100): 1.0 costs, 0.95 holds).
	local S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	run(3600, 74.5)
	local rs = writesOf("RenderScale")
	local over = false
	for _, v in ipairs(rs) do if v > 1 + 1e-6 then over = true end end
	check("scale steps: 75% to 100% with headroom in at most 4 render scale writes", near(store.RenderScale, 1) and #rs <= 4 and not over, table.concat(rs, " "))
	S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	run(1800, owner(100))
	rs = writesOf("RenderScale")
	local path = table.concat(rs, " ")
	check("scale steps: a failed double back in one write, then the rung between alone", near(store.RenderScale, 0.95) and #rs == 5 and near(rs[3], 1) and near(rs[4], 0.9) and near(rs[5], 0.95), path)
end
do
	-- 4. The budget never holds a cut back: 10 min into the climb (budget spent), a heavy load cuts at once; a cut
	-- right after a kept raise is one flap: one 15 min lock, not one per cut.
	local S = fresh(MACHINE)
	start(S, 75)
	run(600, owner(100))
	local n = #ns.writes
	local t0 = T
	local start = copy(store)
	run(60, owner(58))
	local first = decisions(n)[1]
	check("budget: never blocks a cut while short", first and first[4] - t0 < 30 and first[2] < first[5], first and (first[4] - t0))
end
do
	local S = fresh(MACHINE)
	start(S, 75)
	local a
	local stop = T + 1800
	repeat
		run(1, owner(100))
		a = ns.db.smart.areas["map:1"]
	until (a and a.lastRaise) or T >= stop
	run(120, owner(58))
	check("flap: one lock of 15 min for one flap", a.lastRaise == nil and a.lockUntil and a.lockUntil - time() <= 900 and a.lockUntil - time() > 700, a.lockUntil and a.lockUntil - time())

end
do
	local S = fresh(MACHINE)
	start(S, 75)
	run(600, owner(100))
	local n = #ns.writes
	local start = copy(store)
	run(60, owner(58))
	-- 2. Sustained heavy load (raw 58) on a GPU-bound scene: the free track stays up until the cost track is at its
	-- floor, then drops (one batch), gains nothing, and goes back up.
	run(900, owner(58))
	local cuts = decisions(n)
	local rungs = S.Ladder()
	local v, firstFree, atFloor = start, nil, nil
	for i, w in ipairs(cuts) do
		if ZERO[w[1]] and not firstFree then
			firstFree = i
			local _, k = prefix(rungs, v)
			atFloor = k == #rungs
		end
		v[w[1]] = w[2]
	end
	check("free track: on a GPU-bound scene Smart's own free batch comes down only at the floor", firstFree and atFloor, firstFree)
	local freeTimes = {}
	for _, w in ipairs(cuts) do if ZERO[w[1]] then freeTimes[w[4]] = (freeTimes[w[4]] or 0) + 1 end end
	local batches = 0
	for _ in pairs(freeTimes) do batches = batches + 1 end
	check("free track: dropped in one batch, judged, and back up (it gained nothing)", batches == 2 and store.graphicsViewDistance == 9 and type(ns.db.smart.areas["map:1"].freeFree) == "number", batches)
end
do
	-- A GPU-bound heavy zone (fps follows render scale, not the free knobs) with the free track up: no free-track write,
	-- the first cut within 15 s of the warm-up. A CPU-bound zone: the free batch still comes down first.
	local S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	run(600, owner(100))
	local up = store.graphicsViewDistance == 9
	local n, t0 = #ns.writes, T
	go("map:2", "city", "B")
	run(300, owner(62))
	local zero, first = false, nil
	for _, w in ipairs(decisions(n)) do
		if ZERO[w[1]] then zero = true end
		first = first or w
	end
	check("free track: a GPU-bound heavy zone writes no free-track knob", up and not zero and store.graphicsViewDistance == 9)
	check("free track: and cuts within 15 s of the warm-up", first and first[4] - t0 <= 5 + 15 and first[2] < first[5], first and (first[4] - t0))
	ns.db.smart.areas["map:3"] = { locKey = "city", cpu = time() }
	n = #ns.writes
	go("map:3", "city", "C")
	run(60, 50)
	first = decisions(n)[1]
	check("free track: a CPU-bound zone drops the free batch first", first and ZERO[first[1]] and first[2] < first[5], first and first[1])
end
do
	-- Liquid detail left raised by an older version, the zone saved with the free track up: one write back to the
	-- profile with the location batch, no error, no liquid write after it.
	local S = fresh(MACHINE)
	seeCeiling(74.5)
	store.graphicsLiquidDetail = 3
	ns.db.smart.areas["map:1"] = { locKey = "city", pos = 0, free = true, posAt = time() }
	local ok, err = pcall(start, S, 75)
	local n = #writesOf("graphicsLiquidDetail")
	ok = ok and pcall(run, 600, owner(100))
	check("liquid: a zone saved with it raised goes back to the profile once, no error", ok and n <= 1 and #writesOf("graphicsLiquidDetail") == n and store.graphicsLiquidDetail == 2, err or #writesOf("graphicsLiquidDetail"))
end
do
	-- An unknown heavy instance far short of the target: after the first batch the next ones follow once the last cut
	-- is judged on its 8 seconds (about 11 s, not the full 10-second window's 13); the first decision no earlier.
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(60, 74.5)
	local n, t0 = #ns.writes, T
	go("instance:9", "party", "Deep Hold")
	run(120, function(st) return 30 + (1 - st.shadowSoft) * 2 + (1 - st.RenderScale) * 20 end)
	local times, seen = {}, {}
	for _, w in ipairs(decisions(n)) do if not seen[w[4]] then seen[w[4]], times[#times + 1] = true, w[4] end end
	local widest = 0
	for i = 2, math.min(#times, 4) do widest = math.max(widest, times[i] - times[i - 1]) end
	check("far short: the first decision no earlier than a full window after entry", times[1] and times[1] - t0 >= 12, times[1] and times[1] - t0)
	check("far short: the next batches follow once the last cut is judged (about 11 s)", #times >= 4 and widest <= 11.5, widest)
end
do
	-- 3. Far short in a new zone (raw 62): one batch covers the gap; settled within 2 decisions.
	local S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	go("map:2", "city", "B")
	run(600, owner(62))
	local d = decisions()
	check("far short: settles within 2 decisions", #d >= 1 and uniqueTimes(d) <= 2 and S.State().status == "holding", uniqueTimes(d))
end
do
	-- 5. The load changes while a judgment is pending: dropped, not judged.
	-- A probe raise and then a heavy load: undone for safety, but no best and no learning.
	local S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	local heavy, resolved = false, false
	local stop = T + 900
	while not resolved and T < stop do
		run(1, function(st)
			if st.RenderScale > 0.75 + 1e-6 and not heavy then heavy = true end
			return heavy and 50 or 74.5
		end)
		resolved = heavy and S.State().status ~= "raising (testing)"
	end
	local a = ns.db.smart.areas["map:1"]
	check("regime: a probe judged across a load change sets no best and learns nothing", resolved and a.best == nil and ns.db.smart.gains.RenderScale == nil and near(store.RenderScale, 0.75), store.RenderScale)
	-- A cut and then the load gone: its sample is dropped.
	S = fresh(MACHINE)
	seeCeiling(74.5)
	start(S, 75)
	local cut = false
	run(300, function(st)
		if st.ResampleQuality == 2 then cut = true end
		return cut and 74.5 or 66
	end)
	check("regime: a cut judged across a load change feeds nothing", cut and ns.db.smart.gains.ResampleQuality == nil)
end

-- Render scale maximum: Smart's own raises stop at min(scaleMax, Catalog max). Above 100% comes last on the way up
-- (after SSAO, compute, lighting, soft shadows) and first on the way down; a profile's own value is never cut to it.
local function upsAbove(list)
	local out = {}
	for _, w in ipairs(list) do if w[1] == "RenderScale" and w[2] > 1 + 1e-6 and w[2] > w[5] then out[#out + 1] = w end end
	return out
end
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(3600, 74.5)
	check("scale max: the default stops at 100%", near(store.RenderScale, 1.0) and #upsAbove(decisions()) == 0, store.RenderScale)
end
do
	local S = fresh()
	seeCeiling(74.5)
	check("scale max: set", S.SetScaleMax(1.5) == 1.5 and ns.db.smart.scaleMax == 1.5)
	start(S, 75)
	run(7200, 74.5)
	local list = decisions()
	local firstAbove, lastOther = math.huge, 0
	for i, w in ipairs(list) do
		if w[1] == "RenderScale" and w[2] > 1 + 1e-6 then firstAbove = math.min(firstAbove, i) end
		if w[2] > w[5] and (w[1] == "graphicsSSAO" or w[1] == "graphicsComputeEffects" or w[1] == "graphicsLightMode") then lastOther = i end
	end
	check("scale max: past 100% only after SSAO, compute and lighting", lastOther > 0 and firstAbove > lastOther, firstAbove .. "/" .. lastOther)
	check("scale max: stops at 150%", near(store.RenderScale, 1.5) and store.graphicsSSAO == 4 and store.graphicsLightMode == 3, store.RenderScale)
	local n = #ns.writes
	run(30, 40)
	local first = decisions(n)[1]
	check("scale max: under load the supersampled part goes first", first and first[1] == "RenderScale" and first[2] >= 1 - 1e-6 and first[5] > 1 + 1e-6 and store.graphicsSSAO == 4, first and first[1])
	S = fresh()
	seeCeiling(74.5)
	S.SetScaleMax(1.5)
	start(S, 75)
	run(7200, 74.5)
	check("scale max: reached 150% again", near(store.RenderScale, 1.5))
	check("scale max: lowering it takes back Smart's extra now", S.SetScaleMax(1.0) == 1.0 and near(store.RenderScale, 1.0))
	check("scale max: and in what is remembered", near(S.Adjust("city", copy(PROFILE)).RenderScale, 1.0) and ns.db.smart.areas["map:1"].pos > -20)
end
do
	local S = fresh()
	byCvar.RenderScale.max = 1.25
	seeCeiling(74.5)
	check("scale max: clamped to the Catalog", S.SetScaleMax(1.5) == 1.25)
	-- A saved maximum over what this client's Catalog allows still stops at the Catalog's top.
	ns.db.smart.scaleMax = 1.5
	start(S, 75)
	run(7200, 74.5)
	check("scale max: stops at the Catalog's 125%", near(store.RenderScale, 1.25), store.RenderScale)
	byCvar.RenderScale.max = 2.0
end
do
	-- A 135% profile with the default maximum: not cut while there is room, lowered first under load, back to 135%.
	local profile135 = copy(PROFILE)
	profile135.RenderScale = 1.35
	local S = fresh(profile135)
	seeCeiling(74.5)
	start(S, 75)
	run(300, 74.5)
	check("scale max: a 135% profile is not cut to the maximum", near(store.RenderScale, 1.35) and #writesOf("RenderScale") == 0)
	check("scale max: a lower maximum leaves the profile's own value", S.SetScaleMax(1.0) == 1.0 and near(store.RenderScale, 1.35))
	local n = #ns.writes
	run(60, function(st) return 40 + (1.35 - st.RenderScale) * 100 end)
	local first
	for _, w in ipairs(decisions(n)) do
		if not first and profile135[w[1]] and w[2] < profile135[w[1]] - 1e-6 then first = w end
	end
	check("scale max: the profile's part above 100% is the first cut below the profile", first and first[1] == "RenderScale" and first[2] >= 1 - 1e-6, first and first[1])
	run(3600, 74.5)
	check("scale max: back to the profile's 135% with room", near(store.RenderScale, 1.35), store.RenderScale)
end
do
	local S = fresh()
	check("scale max: clamps", S.SetScaleMax(0.5) == 1.0 and S.SetScaleMax(3) == 2.0 and S.SetScaleMax("x") == nil and S.SetScaleMax(1.234) == 1.23)
	ns.commands.maxscale({ "150" })
	check("slash: maxscale", ns.db.smart.scaleMax == 1.5 and ns.logs[#ns.logs] == "Render scale maximum 150%", ns.logs[#ns.logs])
	ns.commands.maxscale({ "x" })
	check("slash: maxscale usage", ns.logs[#ns.logs] == "Usage: /fsg maxscale <percent 100-200>")
	for _, case in ipairs({ { "floor", "0.8", 0.8 }, { "floor", "80%", 0.8 }, { "maxscale", "1.5", 1.5 } }) do
		ns.commands[case[1]]({ case[2] })
		local key = case[1] == "floor" and "scaleFloor" or "scaleMax"
		check("slash: " .. case[1] .. " " .. case[2], near(ns.db.smart[key], case[3]), ns.db.smart[key])
	end
	for _, case in ipairs({ { "floor", "-50" }, { "floor", "20" }, { "maxscale", "300" }, { "target", "-30" }, { "target", "0" }, { "target", "abc" } }) do
		local before = ns.db.smart.target
		ns.commands[case[1]]({ case[2] })
		check("slash: " .. case[1] .. " " .. case[2] .. " is refused", ns.logs[#ns.logs]:find("^Usage") ~= nil and ns.db.smart.target == before, ns.logs[#ns.logs])
	end
	ns.commands.target({ "60.9" })
	check("slash: target 60.9", ns.db.smart.target == 61, ns.db.smart.target)
	ns.commands.floor({ "75" })
	check("slash: floor says minimum", ns.logs[#ns.logs] == "Render scale minimum 75%", ns.logs[#ns.logs])
end

-- A zone's remembered position counts rungs into the ladder it was taken in: once the order changes (a measurement, the
-- zone's CPU flag), the zone starts again from the profile instead of reading the old count as other settings.
do
	local function heavyThenAway(S)
		local all = S.Ladder()
		start(S, 60)
		run(900, function(st)
			local down = 0
			for _, r in ipairs(all) do if st[r.cvar] <= r.to + 1e-6 then down = down + 1 end end
			return 40 * 1.06 ^ down
		end)
		local pos = ns.db.smart.areas["map:1"].pos
		go("map:2", "city", "Old Town")
		run(300, 90)
		return pos
	end
	local S = fresh()
	local pos = heavyThenAway(S)
	S.Measure("graphicsSSAO", 30)
	S.Measure("graphicsLightMode", 0)
	go("map:1", "city", "Stormwind City")
	check("order: a measurement that reorders the ladder clears the zone's position", pos >= 4 and store.graphicsSSAO == 3 and store.graphicsLightMode == PROFILE.graphicsLightMode and (ns.db.smart.areas["map:1"].pos or 0) <= 0, ("%s ssao %s light %s"):format(pos, store.graphicsSSAO, store.graphicsLightMode))
	S = fresh()
	pos = heavyThenAway(S)
	ns.db.smart.areas["map:1"].cpu = time()
	go("map:1", "city", "Stormwind City")
	check("order: the zone's CPU flag flipping clears its position", pos >= 4 and store.graphicsSpellDensity == PROFILE.graphicsSpellDensity and store.graphicsParticleDensity == PROFILE.graphicsParticleDensity and (ns.db.smart.areas["map:1"].pos or 0) <= 0, ("%s spell %s"):format(pos, store.graphicsSpellDensity))
	S = fresh()
	pos = heavyThenAway(S)
	go("map:1", "city", "Stormwind City")
	check("order: the same ladder applies the remembered position", ns.db.smart.areas["map:1"].pos == pos and store.RenderScale < 1, pos)
end

-- Fights are judged against the goal in force: a zone whose own limit (50) is under the target (60), with fights that
-- hold that limit, still raises between pulls.
do
	local S = fresh()
	start(S, 60)
	ns.db.smart.areas["map:1"].ceiling = { fps = 50, t = time() }
	run(600, function(st) return math.min(50, 30 + (1 - st.RenderScale) * 100) end)
	local cut = store.RenderScale
	ns.db.smart.areas["map:1"].combatFps = 50
	run(900, 50)
	check("fights: judged against the goal, the zone raises again", cut < 1 and store.RenderScale > cut, ("%s -> %s"):format(cut, store.RenderScale))
end

-- Judging above the noise: windows that swing 7% (a level that moves every 10 s) and settings that cost nothing give no
-- zone limit and no CPU flag in ten minutes; a real 10% gain per render scale rung is still found and kept.
do
	local seed = 11
	local level, at = 1, -1
	local function swing()
		local tick = math.floor(T / 10)
		if tick ~= at then
			seed = seed * 16807 % 2147483647
			level, at = 1 + (seed / 2147483647 - 0.5) * 0.14, tick
		end
		return level
	end
	local S = fresh()
	start(S, 60)
	run(600, function() return 55 * swing() end)
	local a = ns.db.smart.areas["map:1"]
	check("noise: costless settings under 7% swings learn no zone limit and no CPU flag", a.ceiling == nil and a.cpu == nil and (a.cpuLow or 0) == 0 and (a.spread or 0) > 0, ("%s %s %s"):format(tostring(a.ceiling and a.ceiling.fps), tostring(a.cpu), tostring(a.spread)))
	S = fresh()
	start(S, 60)
	run(600, function(st) return 48 * 1.10 ^ ((1 - st.RenderScale) / 0.05) * swing() end)
	a = ns.db.smart.areas["map:1"]
	check("noise: a real 10% gain per rung is still found", store.RenderScale <= 0.85 + 1e-6 and a.ceiling == nil and a.cpu == nil, store.RenderScale)
end

-- Bottleneck: the current zone's own limit, with smart mode on or off; nil when nothing is known.
do
	local S = fresh()
	go("map:1", "city", "Stormwind City")
	check("bottleneck: nil when nothing is known", S.Bottleneck() == nil)
	ns.db.smart.areas["map:1"] = { locKey = "city", cpu = time() }
	local b = S.Bottleneck()
	check("bottleneck: a CPU-bound zone, smart mode off", not S.Enabled() and b and b.cpu == true and b.ceiling == nil)
	ns.db.smart.areas["map:1"] = { locKey = "city", fightCpu = time(), ceiling = { fps = 47.6, t = time() } }
	b = S.Bottleneck()
	check("bottleneck: fights that did not answer, and the zone's own limit", b and b.cpu == true and b.ceiling == 48)
	ns.db.smart.areas["map:1"] = { locKey = "city", cpu = time() - 2 * 86400 }
	check("bottleneck: a day-old flag is gone", S.Bottleneck() == nil)
end

-- Plain status: the player's words for each raw status; the chat line uses them.
do
	local S = fresh()
	check("status text: off", S.StatusText() == "Off")
	start(S, 60)
	check("status text: settling in", S.State().status == "warming" and S.StatusText() == "Settling in")
	run(60, 60)
	check("status text: steady", S.State().status == "holding" and S.StatusText() == "Steady", S.State().status)
	ns.InCombat = function() return true end
	run(2, 60)
	check("status text: in combat", S.StatusText() == "Paused for the fight")
	ns.InCombat = function() return false end
	ns.commands.smart({})
	check("status text: the chat line uses it", ns.logs[#ns.logs]:find("Smart %(Balanced · Balanced%): Paused for the fight") ~= nil, ns.logs[#ns.logs])
end

-- Sharper as render scale falls (the Engine unit adds ResampleSharpness to the catalog; stubbed here): each render
-- scale write brings the sharpness one 0.1 step lower per 10% under the profile's scale, and back at the profile's
-- scale its own value; never a sharpness write on its own. Smart.Adjust hands Apply the same.
do
	byCvar.ResampleSharpness = { cvar = "ResampleSharpness", group = "hidden", kind = "number", min = 0, max = 2, step = 0.1 }
	local values = copy(PROFILE)
	values.ResampleSharpness = 1
	local S = fresh(values)
	start(S, 60)
	run(300, function(st) return 40 + (1 - st.RenderScale) * 100 end)
	local low, sharpAtLow = store.RenderScale, store.ResampleSharpness
	run(900, 90)
	local alone, both = 0, 0
	for i, w in ipairs(ns.writes) do
		if w[1] == "ResampleSharpness" then
			if ns.writes[i - 1] and ns.writes[i - 1][1] == "RenderScale" then both = both + 1 else alone = alone + 1 end
		end
	end
	check("sharpness: follows render scale down", low <= 0.85 + 1e-6 and near(sharpAtLow, 1 - math.floor((1 - low) * 10 + 1e-6) * 0.1, 1e-6), ("%s %s"):format(low, sharpAtLow))
	check("sharpness: back to the profile's value with render scale, never on its own", near(store.RenderScale, 1) and near(store.ResampleSharpness, 1) and both >= 2 and alone == 0, ("%d/%d %s"):format(both, alone, store.ResampleSharpness))
	local out = S.Adjust("city", { RenderScale = 0.8, ResampleQuality = 3, ResampleSharpness = 1 })
	check("sharpness: a profile's own scale keeps its own sharpness", near(out.ResampleSharpness, 1))
	byCvar.ResampleSharpness = nil
end

-- Zone hopping: two known zones side by side (A 2 rungs down, B at the profile), both holding their fps; the player
-- crosses every 30 to 90 s, moving. Each crossing writes one batch at most, and nothing after the second round trip.
-- A raise still waiting when the player leaves is dropped; a confirmed best is not probed for 10 minutes; settings
-- one render scale rung off the zone's, nothing else differing, are left alone.
do
	local S = fresh()
	start(S, 60)
	run(30, 62)
	ns.db.smart.areas["map:1"].pos, ns.db.smart.areas["map:1"].posAt = 2, time()
	ns.db.smart.areas["map:2"] = { locKey = "city", pos = 0, posAt = time() }
	speed = 7
	local stays, perCrossing, at = { 47, 37, 61, 31, 55, 70, 57, 71, 47, 40, 66, 34, 79, 81, 54, 86 }, {}, 1
	for i, stay in ipairs(stays) do
		at = 3 - at
		local n = #ns.writes
		go("map:" .. at, "city", at == 1 and "Stormwind City" or "Old Town")
		run(stay, 62)
		local batches = {}
		for j = n + 1, #ns.writes do batches[ns.writes[j][4]] = true end
		local k = 0
		for _ in pairs(batches) do k = k + 1 end
		perCrossing[i] = k
	end
	speed = 0
	local function tally(list)
		local most, after = 0, 0
		for i, k in ipairs(list) do
			most = math.max(most, k)
			if i > 4 then after = after + k end
		end
		return most, after
	end
	local most, after = tally(perCrossing)
	check("zone hop: one batch per crossing at most, none after the second round trip", most <= 1 and after == 0, table.concat(perCrossing, ","))
	-- The player stands still for the second half of each stay: a return within 10 minutes writes no raise half.
	S = fresh()
	start(S, 60)
	run(30, 62)
	ns.db.smart.areas["map:1"].pos, ns.db.smart.areas["map:1"].posAt = 2, time()
	ns.db.smart.areas["map:2"] = { locKey = "city", pos = 0, posAt = time() }
	at = 1
	for i, stay in ipairs(stays) do
		at = 3 - at
		local n = #ns.writes
		speed = 7
		go("map:" .. at, "city", at == 1 and "Stormwind City" or "Old Town")
		run(math.floor(stay / 2), 62)
		speed = 0
		run(stay - math.floor(stay / 2), 62)
		local batches = {}
		for j = n + 1, #ns.writes do batches[ns.writes[j][4]] = true end
		local k = 0
		for _ in pairs(batches) do k = k + 1 end
		perCrossing[i] = k
	end
	most, after = tally(perCrossing)
	check("zone hop: standing still, one batch per crossing at most, none after the second round trip", most <= 1 and after == 0, table.concat(perCrossing, ","))
	-- A raise waiting in B is dropped when the player leaves in combat (that entry writes nothing until it ends).
	S = fresh()
	start(S, 60)
	run(30, 62)
	ns.db.smart.areas["map:1"].pos, ns.db.smart.areas["map:1"].posAt = 2, time()
	ns.db.smart.areas["map:2"] = { locKey = "city", pos = 0, posAt = time() }
	go("map:2", "city", "Old Town")
	go("map:1", "city", "Stormwind City")
	local inA = store.RenderScale
	speed = 7
	go("map:2", "city", "Old Town")
	run(5, 62)
	ns.InCombat = function() return true end
	ns.Fire("FSG_COMBAT_START")
	go("map:1", "city", "Stormwind City")
	run(5, 62)
	ns.InCombat = function() return false end
	ns.Fire("FSG_COMBAT_END")
	speed = 0
	run(60, 62)
	check("zone hop: a raise still waiting when the player leaves is dropped", inA < 1 and near(store.RenderScale, inA), ("%s %s"):format(inA, store.RenderScale))
	-- Settings one render scale rung off the entered zone's, nothing else differing: nothing written.
	S = fresh()
	start(S, 60)
	run(30, 62)
	ns.db.smart.areas["map:2"] = { locKey = "city", pos = 0, posAt = time() }
	store.RenderScale = 0.95
	local n = #ns.writes
	go("map:2", "city", "Old Town")
	check("zone hop: one render scale rung off and nothing else: no write", #ns.writes == n, #ns.writes - n)
	-- A confirmed best is not probed again for 10 minutes.
	S = fresh()
	seeCeiling(74.5)
	start(S, 60)
	run(30, 74.5)
	local a = ns.db.smart.areas["map:1"]
	store.RenderScale = 0.9
	a.pos, a.best, a.bestAt = 2, 2, time()
	n = #ns.writes
	run(600, 74.5)
	check("zone hop: a confirmed best is not probed for 10 minutes", #decisions(n) == 0, #decisions(n))
end

-- Cap FPS at my target: the frame cap at the target with any goal (the player's own cap saved once, written back once).
local function capWrites(from)
	local n = 0
	for i = (from or 0) + 1, #ns.writes do
		local c = ns.writes[i][1]
		if c == "maxFPS" or c == "useMaxFPS" then n = n + 1 end
	end
	return n
end
-- A reload: the same saved data and game settings, Smart.lua loaded again.
local function reload()
	local db = ns.db
	ns = newNs()
	ns.db = db
	assert(loadfile(SMART))("ForeverSmartGraphics", ns)
	ns.Fire("FSG_READY")
	return ns.Smart
end
do
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	check("cap: off by default", S.Cap() == false and ns.db.smart.capAtTarget == nil)
	local fired = 0
	ns.On("FSG_SMART", function() fired = fired + 1 end)
	check("cap: SetCap returns the new state and fires FSG_SMART", S.SetCap(true) == true and S.Cap() and ns.db.smart.capAtTarget == true and fired >= 1)
	check("cap: nothing written while smart mode is off", store.maxFPS == 73 and ns.db.smart.ecoCap == nil and not S.State().capped)
	start(S, 60)
	local saved = ns.db.smart.ecoCap
	check("cap: caps at the target", tonumber(store.useMaxFPS) == 1 and store.maxFPS == 60 and S.State().style == "Balanced · Balanced" and S.State().capped == true)
	check("cap: the player's cap saved (on at 73)", saved and saved.useMaxFPS == 1 and saved.maxFPS == 73)
	check("cap: the cap is the ceiling, goal = target", S.State().ceiling == 60 and S.State().goal == 60)
	S.SetTarget(50)
	check("cap: a target change moves the cap", store.maxFPS == 50 and ns.db.smart.ecoCap.maxFPS == 73)
	local n = #ns.writes
	S.SetGoal("fidelity")
	check("cap: a goal change keeps the cap", store.maxFPS == 50 and capWrites(n) == 0)
	check("cap: unticked writes the player's cap back", S.SetCap(false) == false and store.maxFPS == 73 and tonumber(store.useMaxFPS) == 1 and ns.db.smart.ecoCap == nil and capWrites(n) == 2 and S.State().capped == false, capWrites(n))
	S.SetCap(false)
	S.SetGoal("balanced")
	check("cap: back once only", capWrites(n) == 2)
	-- On and off with each goal.
	local each = true
	for _, g in ipairs({ "fps", "balanced", "fidelity" }) do
		S.SetGoal(g)
		S.SetCap(true)
		if not (store.maxFPS == 50 and ns.db.smart.ecoCap and ns.db.smart.ecoCap.maxFPS == 73) then each = false end
		n = #ns.writes
		S.SetCap(false)
		if not (store.maxFPS == 73 and ns.db.smart.ecoCap == nil and capWrites(n) == 2) then each = false end
	end
	check("cap: on and off with each goal", each)
	S = fresh()
	store.useMaxFPS, store.maxFPS = "0", 0
	S.SetCap(true)
	start(S, 60)
	check("cap: the player's cap saved (off)", ns.db.smart.ecoCap.useMaxFPS == 0 and ns.db.smart.ecoCap.maxFPS == 0 and store.useMaxFPS == 1)
	n = #ns.writes
	S.SetEnabled(false)
	check("cap: smart off (and restore, which turns it off) writes it back", store.useMaxFPS == 0 and store.maxFPS == 0 and capWrites(n) == 2 and S.Cap())
	S.SetEnabled(false)
	check("cap: once", capWrites(n) == 2)
	S.SetEnabled(true)
	check("cap: smart on again caps again", store.maxFPS == 60 and tonumber(store.useMaxFPS) == 1)
	-- The box applies everywhere: a place with another goal keeps the cap.
	S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetCap(true)
	S.SetLocationGoal("outdoor", "fidelity")
	start(S, 60)
	n = #ns.writes
	go("map:9", "outdoor", "Fields")
	check("cap: a place with another goal keeps the cap", store.maxFPS == 60 and capWrites(n) == 0 and S.Goal() == "fidelity")
	-- A reload while the cap holds keeps the player's saved cap, not ours; a login with the box off restores.
	S = reload()
	check("cap: a reload keeps the player's cap", ns.db.smart.ecoCap and ns.db.smart.ecoCap.maxFPS == 73 and store.maxFPS == 60)
	ns.db.smart.capAtTarget = nil
	n = 0
	S = reload()
	check("cap: a login with the box off writes it back", store.maxFPS == 73 and ns.db.smart.ecoCap == nil and capWrites() == 2, capWrites())
end
do
	-- Balanced with the cap: fps holds at the cap, and spare time under it still goes into looks; the cap is not taken
	-- for a display limit.
	local S = fresh()
	S.SetScaleMax(1.5)
	S.SetCap(true)
	start(S, 60)
	run(3600, 60)
	local up = 0
	for _, w in ipairs(decisions()) do if w[1] ~= "maxFPS" and w[1] ~= "useMaxFPS" and w[2] > w[5] then up = up + 1 end end
	check("cap: Balanced raises quality while fps holds at the cap", up >= 1 and store.maxFPS == 60, up)
	check("cap: our cap is not learned as the display's limit", ns.db.smart.ceiling == nil)
	S.SetCap(false)
	run(20, 50)
	check("cap: unticked, the 5 min under our cap are forgotten", S.State().ceiling == nil and near(S.State().goal, 60), S.State().ceiling)
end
do
	-- Performance with the cap trims early: 57 under a cap of 60 is under its line (97%), not Balanced's (93%).
	local function cutsAt57(goal)
		local S = fresh()
		S.SetGoal(goal)
		S.SetCap(true)
		start(S, 60)
		run(300, 57)
		local cuts = 0
		for _, w in ipairs(decisions()) do if w[1] ~= "maxFPS" and w[1] ~= "useMaxFPS" and w[2] < w[5] then cuts = cuts + 1 end end
		return cuts
	end
	local perf, bal = cutsAt57("fps"), cutsAt57("balanced")
	check("cap: Performance with the cap trims early", perf >= 1 and bal == 0, perf .. "/" .. bal)
end
do
	-- In combat the cap write waits for the fight to end (held by the engine).
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	start(S, 60)
	ns.InCombat = function() return true end
	S.SetCap(true)
	check("cap: in combat the cap write is held", store.maxFPS == 73 and #ns.held >= 1 and ns.held[#ns.held][3] == "smart mode (Cap FPS at my target)")
	ns.InCombat = function() return false end
end
do
	-- A saved table with the box ticked, through a reload, keeps the player's own saved cap.
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 60
	ns.db.smart.ecoCap = { useMaxFPS = 1, maxFPS = 73 }
	ns.db.smart.enabled, ns.db.smart.goal, ns.db.smart.capAtTarget = true, "fps", true
	S = reload()
	check("cap: a reload keeps the player's own saved cap", ns.db.smart.ecoCap.maxFPS == 73 and ns.db.smart.ecoCap.useMaxFPS == 1 and store.maxFPS == 60 and tonumber(store.useMaxFPS) == 1 and S.State().capped)
	local n = #ns.writes
	S = reload()
	check("cap: nothing more on the next login", capWrites(n) == 0, capWrites(n))
	ns.db.smart.capAtTarget = nil
	local said = #ns.logs
	ns.commands.goal({ "eco" })
	check("slash: goal eco is Battery Saver, no extra line", ns.db.smart.goal == "battery" and not S.Cap() and #ns.logs == said + 1 and ns.logs[#ns.logs] == "Smart goal: Battery Saver", ns.logs[#ns.logs])
	ns.commands.goal({ "batterysaver" })
	check("slash: goal batterysaver", ns.db.smart.goal == "battery" and #ns.logs == said + 2)
	ns.commands.goal({ "battery" })
	check("slash: goal battery", ns.db.smart.goal == "battery" and ns.logs[#ns.logs] == "Smart goal: Battery Saver")
	S.SetGoal("balanced")
	ns.commands.goal({ "performance" })
	check("slash: goal performance", ns.db.smart.goal == "fps" and ns.logs[#ns.logs] == "Smart goal: Performance")
	ns.commands.goal({ "raid", "eco" })
	check("slash: goal per location eco", S.Goal("raid") == "battery" and not S.Cap())
	ns.commands.goal({ "nope" })
	check("slash: goal usage", ns.logs[#ns.logs]:find("/fsg goal <performance|balanced|fidelity|battery>", 1, true) ~= nil, ns.logs[#ns.logs])
	ns.commands.cap({ "off" })
	check("slash: cap off", not S.Cap() and ns.logs[#ns.logs] == "Cap FPS at my target: off" and store.maxFPS == 73)
	ns.commands.cap({ "on" })
	check("slash: cap on", S.Cap() and ns.logs[#ns.logs] == "Cap FPS at my target: on" and store.maxFPS == 60)
	ns.commands.cap({ "maybe" })
	check("slash: cap usage", ns.logs[#ns.logs] == "Usage: /fsg cap on|off (cap FPS at your target)")
	local names = {}
	for i, g in ipairs(S.GOALS) do names[i] = g.key .. "=" .. g.name end
	check("goals: Performance, Balanced, Fidelity, Battery Saver", table.concat(names, ",") == "fps=Performance,balanced=Balanced,fidelity=Fidelity,battery=Battery Saver", table.concat(names, ","))
end

-- Battery Saver: the cap whatever the box says, nothing above the profile.
local function aboveProfile(from)
	local n = 0
	for i = (from or 0) + 1, #ns.writes do
		local c, v = ns.writes[i][1], ns.writes[i][2]
		if profile[c] ~= nil and tonumber(v) > profile[c] + 1e-6 then n = n + 1 end
	end
	return n
end
do
	local S = fresh()
	S.SetScaleMax(1.5)
	S.SetGoal("battery")
	start(S, 60)
	run(600, 120)
	check("battery: 10 minutes at twice the target write nothing above the profile", aboveProfile() == 0 and store.maxFPS == 60, aboveProfile())
	local n = #ns.writes
	run(300, 50)
	local cut = #decisions(n) > 0 and store.RenderScale < 1
	n = #ns.writes
	run(1800, 90)
	local back = true
	for c, v in pairs(PROFILE) do if not near(tonumber(store[c]), v) then back = false end end
	check("battery: cuts below the profile and raises back to it, no further", cut and back and aboveProfile(n) == 0, store.RenderScale)
	-- Balanced with the box: the same headroom raises above the profile.
	S = fresh()
	S.SetScaleMax(1.5)
	S.SetCap(true)
	start(S, 60)
	run(600, 120)
	check("battery: Balanced with the box still raises above the profile", aboveProfile() > 0, aboveProfile())
end
do
	-- The cap with the box off; given back once on each way out.
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetGoal("battery")
	start(S, 60)
	check("battery: caps with the box off", not S.Cap() and store.maxFPS == 60 and tonumber(store.useMaxFPS) == 1 and S.State().capped == true and ns.db.smart.ecoCap.maxFPS == 73)
	local n = #ns.writes
	S.SetGoal("balanced")
	S.SetGoal("fidelity")
	check("battery: a goal change gives the cap back once", store.maxFPS == 73 and ns.db.smart.ecoCap == nil and capWrites(n) == 2 and S.State().capped == false, capWrites(n))
	S.SetGoal("battery")
	check("battery: back to Battery Saver caps again", store.maxFPS == 60)
	n = #ns.writes
	S.SetLocationGoal("outdoor", "fps")
	go("map:9", "outdoor", "Fields")
	go("map:10", "outdoor", "Hills")
	check("battery: a place with another goal gives it back once", store.maxFPS == 73 and capWrites(n) == 2 and S.Goal() == "fps", capWrites(n))
	go("map:1", "city", "Stormwind City")
	check("battery: back in a Battery Saver place caps again", store.maxFPS == 60)
	n = #ns.writes
	S.SetEnabled(false)
	S.SetEnabled(false)
	check("battery: smart off (and restore) gives it back once", store.maxFPS == 73 and capWrites(n) == 2, capWrites(n))
	S.SetEnabled(true)
	n = #ns.writes
	S.SetCap(true)
	S.SetGoal("balanced")
	check("battery: the box keeps the cap past a goal change", store.maxFPS == 60 and capWrites(n) == 0 and S.State().capped == true, capWrites(n))
	-- A kind of place with Battery Saver as its own goal: the cap only there.
	S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetLocationGoal("raid", "battery")
	start(S, 60)
	local before = store.maxFPS
	go("map:20", "raid", "Raid")
	local inRaid = store.maxFPS
	go("map:1", "city", "Stormwind City")
	check("battery: a place kind's own Battery Saver caps only there", before == 73 and inRaid == 60 and store.maxFPS == 73, before .. "/" .. inRaid .. "/" .. store.maxFPS)
end
do
	-- Into Battery Saver, what Smart raised above the profile comes back, even one render scale rung.
	local S = fresh()
	start(S, 60)
	run(30, 62)
	store.RenderScale = 1.05
	S.SetGoal("battery")
	check("battery: into it, the profile comes back from above", near(store.RenderScale, 1.0), store.RenderScale)
end

do
	-- The cap stays at the player's own lower cap; a cap changed from outside becomes the player's; the saved cap goes
	-- only once the write-back took (in combat it waits for the fight to end).
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 50
	S.SetCap(true)
	start(S, 60)
	check("cap: the player's own lower cap stands", store.maxFPS == 50 and ns.db.smart.ecoCap.maxFPS == 50)
	S.SetTarget(40)
	check("cap: a lower target caps under it", store.maxFPS == 40)
	store.maxFPS = 100
	ns.Fire("CVAR_UPDATE", "maxFPS")
	check("cap: an outside change is the player's cap, ours back on top", ns.db.smart.ecoCap.maxFPS == 100 and store.maxFPS == 40)
	ns.Fire("CVAR_UPDATE", "maxFPS")
	check("cap: our own cap write is not taken for the player's", ns.db.smart.ecoCap.maxFPS == 100)
	ns.InCombat = function() return true end
	S.SetCap(false)
	check("cap: in combat the saved cap waits", ns.db.smart.ecoCap and ns.db.smart.ecoCap.maxFPS == 100)
	ns.InCombat = function() return false end
	ns.Fire("FSG_COMBAT_END")
	check("cap: and is written back after the fight", ns.db.smart.ecoCap == nil and store.maxFPS == 100 and tonumber(store.useMaxFPS) == 1, store.maxFPS)
end

do
	-- The engine fires CVAR_UPDATE inside the write: our own cap writes are not taken for the player's (no loop).
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 73
	S.SetCap(true)
	start(S, 60)
	local write = ns.Apply.Write
	ns.Apply.Write = function(cvar, value, ...)
		local ok, v = write(cvar, value, ...)
		ns.Fire("CVAR_UPDATE", cvar)
		return ok, v
	end
	local n = #ns.writes
	local ok = pcall(S.SetCap, false)
	check("cap: a cap event inside its own write-back is not answered", ok and capWrites(n) == 2 and store.maxFPS == 73 and ns.db.smart.ecoCap == nil, capWrites(n))
end

-- 10. Nothing in combat: a long slow fight writes nothing until it ends; there is no fight notice.
do
	local S = fresh()
	seeCeiling(74.5)
	start(S, 75)
	run(30, 70)
	ns.writes, ns.held = {}, {}
	local fighting = true
	ns.InCombat = function() return fighting end
	ns.Fire("FSG_COMBAT_START")
	run(300, 30)
	check("combat: a long slow fight writes and holds nothing", #ns.writes == 0 and #ns.held == 0 and S.State().status == "in combat", #ns.writes)
	check("combat: no fight notice", S.CombatLow == nil and S.ApplyCombatCuts == nil and S.DeferCombatCuts == nil and fired("FSG_COMBAT_LOW") == 0)
	fighting = false
	ns.Fire("FSG_COMBAT_END")
	run(4.5, 74.5)
	check("combat end: warm-up first", S.State().status == "warming")
end

-- Goal x pace: every pair cuts under sustained load with its own reason; Aggressive takes up to 3 when far short;
-- Smooth only right after a zone's warm-up.
do
	for _, goal in ipairs({ "fps", "balanced", "fidelity" }) do
		for _, pace in ipairs({ "aggressive", "balanced", "smooth" }) do
			local S = fresh()
			seeCeiling(74.5)
			S.SetGoal(goal)
			S.SetPace(pace)
			start(S, 75)
			run(60, 40)
			local cuts = decisions()
			check("goal x pace: " .. goal .. " / " .. pace .. " cuts", #cuts >= 1 and cuts[1][3] == "smart mode (" .. S.State().style .. ")", #cuts)
			if goal == "fps" then check("goal fps: CPU rungs first", cuts[1] and cuts[1][1] == "graphicsSpellDensity", cuts[1] and cuts[1][1]) end
		end
	end
	local S = fresh()
	seeCeiling(74.5)
	S.SetPace("aggressive")
	start(S, 75)
	run(14, 40)
	local cuts = decisions()
	check("far short: one batch of up to 4 rungs, each knob written once", #cuts == 3 and cuts[3][4] == cuts[1][4] and cuts[1][1] == "shadowSoft" and cuts[2][1] == "RenderScale" and near(cuts[2][2], 0.9) and cuts[3][1] == "ResampleQuality", #cuts)
	S = fresh()
	seeCeiling(74.5)
	S.SetPace("smooth")
	start(S, 75)
	local entered = T
	run(600, 40)
	local late = false
	for _, w in ipairs(decisions()) do if w[4] > entered + 25 + 1e-6 then late = true end end
	check("pace smooth: changes only in the 20 s after a zone's warm-up", #decisions() >= 1 and not late)
	check("pace smooth: then one notice instead", fired("FSG_SUGGEST") == 1)
	S = fresh()
	seeCeiling(74.5)
	S.SetGoal("fidelity")
	start(S, 75)
	run(3600, 40)
	local lowest = 1
	for _, v in ipairs(writesOf("RenderScale")) do lowest = math.min(lowest, v) end
	check("goal fidelity: render scale never under 0.90", lowest >= 0.9 - 1e-6, lowest)
end

-- Goal and pace API, overrides, slash.
do
	local S = fresh()
	check("goal/pace: defaults", S.Goal() == "balanced" and S.Pace() == "balanced" and S.State().style == "Balanced · Balanced")
	check("goal/pace: unknown refused", S.SetGoal("turbo") == nil and S.SetPace("quality") == nil)
	check("goal/pace: lists", #S.GOALS == 4 and S.GOALS[1].name == "Performance" and S.SetGoal("eco") == nil and S.GOALS[4].desc == "Saves battery: caps your FPS at the target and never raises quality above your profile." and S.GOALS[3].desc == "Your target is a minimum; spends spare FPS on looks." and #S.PACES == 3 and S.PACES[3].desc == "Changes only when you enter a new area.")
	S.SetGoal("fps")
	check("location goal: override wins", S.SetLocationGoal("city", "fidelity") and S.Goal("city") == "fidelity" and S.Goal("outdoor") == "fps")
	S.SetLocationGoal("city", nil)
	check("location goal: default follows", S.Goal("city") == "fps")
	ns.commands.goal({ "fidelity" })
	check("slash: goal", ns.db.smart.goal == "fidelity" and ns.logs[#ns.logs] == "Smart goal: Fidelity")
	ns.commands.goal({ "outdoor", "fps" })
	check("slash: goal per location", S.Goal("outdoor") == "fps" and ns.logs[#ns.logs] == "Open world: Performance")
	ns.commands.pace({ "smooth" })
	check("slash: pace", S.Pace() == "smooth" and ns.logs[#ns.logs] == "Smart pace: Smooth")
	ns.commands.target({ "90" })
	ns.commands.floor({ "65" })
	check("slash: Core word tables", ns.db.smart.target == 90 and near(ns.db.smart.scaleFloor, 0.65))
	ns.commands.smart({ "on" })
	check("slash: smart on", S.Enabled() and ns.logs[#ns.logs]:find("^Smart %(") ~= nil)
end

-- A maxFPS cap is the ceiling.
do
	local S = fresh(MAX)
	store.useMaxFPS, store.maxFPS = "1", 73
	start(S, 144)
	check("cap: maxFPS is the ceiling", S.State().ceiling == 73 and near(S.State().goal, 73 * 0.97) and S.State().cap == 73)	S = fresh(MAX)
	store.useMaxFPS, store.maxFPS = "1", 73
	start(S, 75)
	run(600, 73)
	check("cap: fps at the cap confirms no display ceiling", not (ns.db.smart.ceiling and ns.db.smart.ceiling.confirmed) and S.Limit() == 73)
end

-- Adjust: a zone never visited starts at the profile; a cut position older than 6 hours is stale; SaveAsProfile
-- builds on the zone's values.
do
	local S = fresh()
	ns.db.smart.areas = { ["map:5"] = { locKey = "city", pos = 1 }, ["map:6"] = { locKey = "city", pos = 2 }, ["map:7"] = { locKey = "city", pos = 6 }, ["map:8"] = { locKey = "outdoor", pos = 9 } }
	mapKey = "map:99"
	local out = S.Adjust("city", copy(PROFILE))
	check("adjust: a zone never visited starts at the profile", out.shadowSoft == 1 and near(out.RenderScale, 1.0) and out.ResampleQuality == 3)
	ns.db.smart.areas["map:7"].posAt = time()
	mapKey = "map:7"
	out = S.Adjust("city", copy(PROFILE))
	check("adjust: a known zone at its own", out.ResampleQuality == 2 and out.graphicsComputeEffects == 1 and out.graphicsSSAO == 2)
	check("adjust: input untouched, heavy and non-knobs kept", PROFILE.shadowSoft == 1 and out.textureFilteringMode == 5 and out.weatherDensity == 3)
	ns.db.smart.areas["map:7"].posAt = time() - 7 * 3600
	check("adjust: a cut position older than 6 hours starts at the profile", S.Adjust("city", copy(PROFILE)).shadowSoft == 1)
	ns.db.smart.areas["map:7"].posAt = time()
	local id = S.SaveAsProfile("city", "My city")
	check("save: Profiles.Create with the zone's values", id == "p1" and ns.created[1].name == "My city" and ns.created[1].values.graphicsSSAO == 2)
end

-- Areas() ordering, ForgetArea, ResetLearning.
do
	local S = fresh()
	ns.db.smart.areas = {
		a = { name = "A", locKey = "city", fps = 50, minFps = 20, seconds = 10, below = 5, t = 1 },
		b = { name = "B", locKey = "outdoor", fps = 70, minFps = 50, seconds = 10, below = 1, t = 1 },
		c = { name = "C", locKey = "city", fps = 30, minFps = 10, seconds = 10, below = 9, t = 1, combatFps = 30, calmFps = 60, pos = 3, best = 3 },
	}
	local list = S.Areas()
	check("Areas: lag share order", list[1].key == "c" and list[2].key == "a" and list[3].key == "b")
	check("Areas: fields", near(list[1].lagShare, 0.9) and near(list[1].combatDrop, 0.5) and list[1].name == "C")
	S.ResetLearning("city")
	check("ResetLearning(locKey): that type's zones forget their positions", ns.db.smart.areas.c.pos == nil and ns.db.smart.areas.c.best == nil and ns.db.smart.areas.c.fps == 30)
	S.ForgetArea("a")
	check("ForgetArea", ns.db.smart.areas.a == nil and #S.Areas() == 2)
	ns.db.smart.gains.shadowSoft = { ema = 1, n = 1 }
	S.ResetLearning()
	check("ResetLearning(nil) clears zones and gains", next(ns.db.smart.areas) == nil and next(ns.db.smart.gains) == nil)
end

-- A write that fails is skipped until the next location; one held by combat is not a failure.
do
	local S = fresh()
	seeCeiling(74.5)
	local refuse = true
	local write = ns.Apply.Write
	ns.Apply.Write = function(cvar, value, reason, o)
		if cvar == "shadowSoft" and refuse and reason ~= "location" then return false, 1 end
		return write(cvar, value, reason, o)
	end
	start(S, 75)
	run(60, gpu(40))
	local first = decisions()[1]
	check("failed: soft shadows skipped after a refused write", first and first[1] == "RenderScale" and store.shadowSoft == 1, first and first[1])
	refuse = false
	go("map:2", "city", "Other")
	run(60, gpu(40))
	check("failed: retried after a location change", store.shadowSoft == 0)
end

-- Lag suggestions while smart mode is off (zones are maps now).
local combat = false
local function lagging()
	combat = false
	local S = fresh()
	ns.InCombat = function() return combat end
	go("map:84", "city", "Stormwind City")
	run(4, 60)
	return S
end
local function share(percent) return function(_, t) return math.floor(t) % 10 < percent / 10 and 40 or 70 end end
do
	local S = lagging()
	run(50, share(80))
	check("suggest: not before 60 s", fired("FSG_SUGGEST") == 0)
	run(15, share(80))
	local s = S.Suggestion()
	check("suggest: after 60 s at 70% below", fired("FSG_SUGGEST") == 1 and s and s.key == "map:84" and s.overrideKey == "map:84" and s.locKey == "city" and s.goal == 60, s and s.key)
	run(120, 30)
	check("suggest: once per zone per session", fired("FSG_SUGGEST") == 1)
	S.DismissSuggestion("map:84")
	check("dismiss: snoozed 7 days", ns.db.smart.snoozed["map:84"] == time() + 7 * 86400 and S.Suggestion() == nil)
end
do
	lagging()
	run(130, share(60))
	check("suggest: not at 60% below", fired("FSG_SUGGEST") == 0)
	local S = lagging()
	combat = true
	run(70, 30)
	check("suggest: none in combat", fired("FSG_SUGGEST") == 0)
	combat = false
	ns.Fire("FSG_COMBAT_END")
	check("suggest: fires after combat", fired("FSG_SUGGEST") == 1 and S.Suggestion().key == "map:84")
	S = lagging()
	ns.UI = { Current = function() return true end }
	run(70, 30)
	check("suggest: none while the window is open", fired("FSG_SUGGEST") == 0)
	ns.UI = nil
end

-- AdjustPlace: a one-place walk down the ladder, saved as an override; cancel restores; combat pauses it.
do
	local S = lagging()
	local ok = S.AdjustPlace("map:84")
	check("adjust place: starts", ok and S.AdjustState().running and S.AdjustState().key == "map:84")
	run(90, function(st) return st.shadowSoft == 1 and 40 or 70 end)
	local st = S.AdjustState()
	check("adjust place: first rung is soft shadows, then done", st.done and st.changes[1].cvar == "shadowSoft" and #st.changes == 1, #st.changes)
	check("adjust place: saved as this place's override", ns.overrides[1] and ns.overrides[1][1] == "map:84" and ns.created[1].values.shadowSoft == 0)
	S = lagging()
	S.AdjustPlace()
	run(20, 30)
	check("adjust place: lowered", store.shadowSoft == 0)
	check("adjust place: cancel writes back", S.CancelAdjust() and store.shadowSoft == 1 and near(store.RenderScale, 1.0))
	S = lagging()
	S.AdjustPlace()
	combat = true
	run(30, 30)
	check("adjust place: paused in combat, nothing written", S.AdjustState().paused and #ns.held == 0 and store.shadowSoft == 1)
	combat = false
end

-- KB allocated by seconds at 2000 fps with the GC stopped. The difference of two runs cancels one-off growth (Lua
-- regrows its stack after a collect); LuaJIT counts compiled traces as GC memory, so the interpreter is measured.
local b4seed = 5
local function b4rand() b4seed = b4seed * 16807 % 2147483647 return b4seed / 2147483647 end
local function capture()
	local lines = {}
	ns.debug = function(fmt, ...) lines[#lines + 1] = fmt:format(...) end
	return lines
end
local function linesWith(lines, text)
	local n = 0
	for _, l in ipairs(lines) do if l:find(text, 1, true) then n = n + 1 end end
	return n
end

-- S1: a zone's fight fps holds for a day; a target or goal change and ResetLearning clear it.
do
	local S = fresh()
	seeCeiling(74.5)
	S.SetTarget(70)
	start(S)
	local a = ns.db.smart.areas["map:1"]
	a.combatFps, a.combatAt = 40, time()
	run(600, 74.5)
	local blocked = #decisions()
	a.combatAt = time() - 86401
	run(600, 74.5)
	check("S1 fight fps: a slow fight blocks raises, after the forget time it no longer does", blocked == 0 and #decisions() > 0, blocked .. "/" .. #decisions())
	S = fresh()
	seeCeiling(74.5)
	S.SetTarget(70)
	start(S)
	ns.db.smart.areas["map:1"].combatFps = 40
	run(600, 74.5)
	check("S1 fight fps: a saved one with no time stamp blocks nothing", #decisions() > 0, #decisions())
	a = ns.db.smart.areas["map:1"]
	a.combatFps, a.combatAt = 40, time()
	S.SetTarget(65)
	local target = a.combatFps == nil and a.combatAt == nil
	a.combatFps, a.combatAt = 40, time()
	S.SetGoal("fidelity")
	local goal = a.combatFps == nil
	a.combatFps, a.combatAt = 40, time()
	S.ResetLearning("city")
	check("S1 fight fps: a target or goal change and ResetLearning clear it", target and goal and a.combatFps == nil and a.combatAt == nil)
end

-- S2: a zone's no-gain limit at the machine's candidate is the display's: the next zone takes no cut and undo.
do
	local S = fresh(MAX)
	start(S, 120)
	run(1800, 60)
	local first = #decisions()
	local c = ns.db.smart.ceiling
	go("map:2", "city", "Old Town")
	run(5, 60)
	local n = #ns.writes
	run(600, 60)
	check("S2 display limit: confirmed machine-wide from a zone's limit at the candidate", c and c.confirmed and first > 0, first)
	check("S2 display limit: the second zone takes no cut or undo batch", #decisions(n) == 0, #decisions(n))
end

-- S3: an uncapped strong machine (noisy 150 to 200 fps, target 60) raises above the profile on headroom.
do
	-- The level moves each second (one frame's noise averages out within a second).
	local sec, level
	local function noisy()
		local now = math.floor(T)
		if now ~= sec then sec, level = now, 150 + b4rand() * 50 end
		return level
	end
	local function strong(goal, seconds)
		local S = fresh()
		S.SetScaleMax(1.5)
		S.SetGoal(goal)
		start(S, 60)
		run(seconds or 900, noisy)
		return S
	end
	local S = strong("fidelity")
	local up, settled = aboveProfile(), true
	for _, w in ipairs(decisions()) do if w[4] > T - 120 then settled = false end end
	check("S3 headroom: Fidelity uncapped at 150-200 fps raises above the profile", up > 0 and S.State().ceiling == nil, up)
	check("S3 headroom: and settles with the median above the goal", settled and S.State().fps >= S.State().goal, S.State().fps)
	strong("battery")
	check("S3 headroom: Battery Saver never goes above the profile", aboveProfile() == 0, aboveProfile())
	-- A change of scene mixes two flat tops for a while: 5 minutes of reads with no flat top come first.
	strong("fidelity", 240)
	check("S3 headroom: nothing above the profile before 5 minutes of reads", aboveProfile() == 0, aboveProfile())
end

-- S4: a batch with a graphics* write reads every ladder knob back; one a preset moved is logged (rewritten with the fix).
do
	local function cascade(fix)
		local S = fresh()
		local lines = capture()
		S._SetCascadeFix(fix)
		local write = ns.Apply.Write
		ns.Apply.Write = function(cvar, value, reason, o)
			local ok, v = write(cvar, value, reason, o)
			if ok and cvar ~= "groundEffectDensity" and cvar:find("^graphics") then store.groundEffectDensity = 8 end
			return ok, v
		end
		start(S, 60)
		local all = S.Ladder()
		run(120, function(st)
			local k = 0
			for _, r in ipairs(all) do if st[r.cvar] <= r.to + 1e-6 then k = k + 1 end end
			return 40 * 1.04 ^ k
		end)
		return lines
	end
	local lines = cascade(false)
	check("S4 cascade: the moved rung is logged, not rewritten", linesWith(lines, "cascade moved groundEffectDensity") > 0 and store.groundEffectDensity == 8, store.groundEffectDensity)
	cascade(true)
	check("S4 cascade: with the fix on it is rewritten", store.groundEffectDensity ~= 8 and #writesOf("groundEffectDensity") > 0, store.groundEffectDensity)
end

-- S5: the once-a-second loop's first error is kept and stops Smart, with one log line; off and on clears it.
do
	local S = fresh()
	start(S, 60)
	run(30, 60)
	local lines = capture()
	ns.db.smart.areas["map:1"].subs = { [""] = { n = "x", fps = 60 } }
	local ok = pcall(run, 20, 60)
	check("S5 loop error: a status and one log line, not an error every second", ok and S.StatusText() == "Paused after an error" and S.LastError() ~= nil and linesWith(lines, "stopped after an error") == 1, S.LastError())
	ns.db.smart.areas["map:1"].subs = nil
	S.SetEnabled(false)
	S.SetEnabled(true)
	run(20, 60)
	check("S5 loop error: off and on clears it", S.LastError() == nil and S.StatusText() ~= "Paused after an error")
end

-- S6: /fsg smart names a frame cap as a cap; a real display limit stays "display tops out".
do
	local S = fresh()
	store.useMaxFPS, store.maxFPS = "1", 144
	start(S, 60)
	ns.commands.smart({})
	local line = ns.logs[#ns.logs]
	check("S6 cap words: frame cap 144", line:find("(frame cap 144)", 1, true) ~= nil and not line:find("display", 1, true), line)
	store.useMaxFPS = "0"
	seeCeiling(100)
	ns.commands.smart({})
	line = ns.logs[#ns.logs]
	check("S6 cap words: a display limit is still the display's", line:find("(display tops out at 100)", 1, true) ~= nil, line)
end

-- S7: a ready check or a pull countdown puts the fight position on before the pull.
do
	local function dungeon(fightPos, bossPos)
		local S = fresh()
		start(S, 60)
		enterThroughLoading("instance:5", "party", "Deep Hold")
		run(30, 60)
		local a = ns.db.smart.areas["instance:5"]
		a.order = nil
		if fightPos then a.fightPos, a.fightAt = fightPos, time() end
		if bossPos then a.bossPos, a.bossAt = bossPos, time() end
		return S, a
	end
	local S = dungeon(nil, 3)
	local n = #ns.writes
	ns.Fire("READY_CHECK")
	local readied = #decisions(n)
	check("S7 pre-pull: a ready check with a boss position cuts before the pull", readied > 0 and S.State().pos >= 1 and S.StatusText() == "Getting ready for the pull", readied)
	run(20, 60)
	check("S7 pre-pull: raises wait after it", #decisions(n) == readied and S.StatusText() == "Getting ready for the pull")
	S = dungeon(2)
	n = #ns.writes
	ns.Fire("START_PLAYER_COUNTDOWN", 10)
	check("S7 pre-pull: a countdown does the same", #decisions(n) > 0 and S.State().pos >= 1, #decisions(n))
	S = dungeon(2)
	n = #ns.writes
	ns.InCombat = function() return true end
	ns.Fire("START_TIMER")
	ns.InCombat = function() return false end
	check("S7 pre-pull: nothing in combat", #ns.writes == n and #ns.held == 0, #ns.writes - n)
	S = dungeon()
	n = #ns.writes
	ns.Fire("READY_CHECK")
	check("S7 pre-pull: no fight memory, no writes", #ns.writes == n, #ns.writes - n)
	-- Render scale (a stutter) is never written before a pull.
	S = dungeon()
	local all, k = S.Ladder(), nil
	for i, r in ipairs(all) do if r.cvar == "RenderScale" then k = i; break end end
	ns.db.smart.areas["instance:5"].fightPos, ns.db.smart.areas["instance:5"].fightAt = k, time()
	n = #ns.writes
	ns.Fire("READY_CHECK")
	run(20, 60)
	local scale = false
	for _, w in ipairs(decisions(n)) do if w[1] == "RenderScale" then scale = true end end
	check("S7 pre-pull: stutter rungs are skipped", k and not scale and #decisions(n) > 0, k)
end

-- S8: another addon writing graphics settings pauses cuts and raises, with one chat line a session.
do
	local S = fresh()
	local outside = { count = 3, cvar = "graphicsSSAO", at = time() }
	ns.Apply.OutsideWrites = function() return outside end
	start(S, 60)
	run(120, 40)
	local said = 0
	for _, l in ipairs(ns.logs) do if l == "Forever Smart Graphics: another addon keeps changing graphics settings, so Smart mode is paused. It goes on 10 minutes after the changes stop." then said = said + 1 end end
	check("S8 rival: paused with one chat line", #decisions() == 0 and said == 1 and S.StatusText() == "Another addon is changing graphics", #decisions() .. "/" .. said)
	outside = nil
	run(60, 40)
	check("S8 rival: it goes on once the writes age out", #decisions() > 0)
	ns.Apply.OutsideWrites = function() error("broken") end
	check("S8 rival: a broken OutsideWrites does not stop Smart", pcall(run, 30, 40) and S.LastError() == nil, S.LastError())
end

-- Profile locks (Engine's Profiles.Locks, stubbed): a locked setting is never a rung on any track, and Adjust hands
-- Apply its profile value.
do
	local asked
	local function locks(set)
		ns.Profiles.Locks = function(id) asked = id; return copy(set) end
		ns.Fire("FSG_PROFILES_CHANGED")
	end
	-- About half the target, each cut a little faster (a flat rate would read as the display's limit).
	local function half(st)
		local k = 0
		for cvar, v in pairs(PROFILE) do if tonumber(st[cvar]) and st[cvar] < v - 1e-6 then k = k + 1 end end
		return 30 * 1.02 ^ k
	end
	-- View distance is a cut only where it measured a real gain.
	local S = fresh()
	S.Measure("graphicsViewDistance", 10)
	locks({ graphicsViewDistance = true })
	start(S, 60)
	run(600, half)
	check("locks: view distance locked, 10 minutes at half the target never write it", #writesOf("graphicsViewDistance") == 0 and #decisions() > 0 and S.State().locked == 1, #decisions())
	S = fresh()
	S.Measure("graphicsViewDistance", 10)
	ns.Location.ProfileFor = function() return "city1" end
	local own = { default = { graphicsViewDistance = true }, city1 = { graphicsSSAO = true } }
	ns.Profiles.Locks = function(id)
		asked = id
		local out = copy(own.default)
		for k in pairs(own[id] or {}) do out[k] = true end
		return out
	end
	ns.Fire("FSG_PROFILES_CHANGED")
	start(S, 60)
	run(600, half)
	check("locks: a Default lock applies under a City profile", asked == "city1" and #writesOf("graphicsViewDistance") == 0 and #writesOf("graphicsSSAO") == 0 and #decisions() > 0 and S.State().locked == 2, asked)

	-- Pre-pull: the boss position counts rungs of a ladder without the locked setting.
	S = fresh()
	start(S, 60)
	enterThroughLoading("instance:5", "party", "Deep Hold")
	run(30, 60)
	local first
	for _, r in ipairs(S.Ladder()) do if r.cvar ~= "RenderScale" then first = r.cvar; break end end
	locks({ [first] = true })
	local a = ns.db.smart.areas["instance:5"]
	a.order, a.bossPos, a.bossAt = nil, 3, time()
	local n = #ns.writes
	ns.Fire("READY_CHECK")
	check("locks: pre-pull skips a locked setting", #decisions(n) > 0 and #writesOf(first) == 0, first)

	-- The Fidelity headroom raise above the profile.
	local sec, level, values
	S = fresh()
	locks({ graphicsSSAO = true, RenderScale = true, graphicsViewDistance = true })
	S.SetScaleMax(1.5)
	S.SetGoal("fidelity")
	start(S, 60)
	run(900, function()
		local now = math.floor(T)
		if now ~= sec then sec, level = now, 150 + b4rand() * 50 end
		return level
	end)
	check("locks: the Fidelity headroom raise skips a locked setting", aboveProfile() > 0 and #writesOf("graphicsSSAO") + #writesOf("RenderScale") + #writesOf("graphicsViewDistance") == 0, aboveProfile())
	values = copy(PROFILE)
	values.RenderScale = 1.2
	S = fresh(values)
	locks({ RenderScale = true })
	local scale = 0
	for _, r in ipairs(S.Ladder()) do if r.cvar == "RenderScale" then scale = scale + 1 end end
	check("locks: a locked render scale above native has no rungs", scale == 0, scale)

	-- Render scale and its sharpening.
	byCvar.ResampleSharpness = { cvar = "ResampleSharpness", group = "hidden", kind = "number", min = 0, max = 2, step = 0.1 }
	values = copy(PROFILE)
	values.ResampleSharpness = 1
	S = fresh(values)
	locks({ RenderScale = true })
	start(S, 60)
	run(300, 40)
	local out = S.Adjust("city", values)
	check("locks: a locked render scale keeps its sharpening", #writesOf("RenderScale") == 0 and #writesOf("ResampleSharpness") == 0 and #decisions() > 0 and near(out.RenderScale, 1) and near(out.ResampleSharpness, 1))
	S = fresh(values)
	locks({ ResampleSharpness = true })
	start(S, 60)
	run(300, function(st) return 40 + (1 - st.RenderScale) * 100 end)
	out = S.Adjust("city", values)
	check("locks: a locked sharpening stays while render scale falls", #writesOf("RenderScale") > 0 and #writesOf("ResampleSharpness") == 0 and out.RenderScale < 1 and near(out.ResampleSharpness, 1), out.RenderScale)
	byCvar.ResampleSharpness = nil

	-- A lock added where the zone has a saved position: the old positions go and the setting is back at once.
	S = fresh()
	S.Measure("graphicsViewDistance", 10)
	start(S, 60)
	run(600, half)
	a = ns.db.smart.areas["map:1"]
	local cut, order = store.graphicsViewDistance < PROFILE.graphicsViewDistance and (a.pos or 0) > 0, a.order
	locks({ graphicsViewDistance = true })
	-- On the move, so the refresh would otherwise keep the lower value until the player stands still.
	speed = 7
	ns.Apply.Refresh()
	speed = 0
	local back = store.graphicsViewDistance == PROFILE.graphicsViewDistance
	run(120, half)
	check("locks: a lock added in a zone with a saved position takes effect at once", cut and back and a.order ~= order and store.graphicsViewDistance == PROFILE.graphicsViewDistance, store.graphicsViewDistance)
	-- The free track drops and comes back up as one batch, without a locked knob.
	S = fresh(MACHINE)
	locks({ graphicsViewDistance = true })
	start(S, 75)
	run(600, owner(100))
	run(960, owner(58))
	check("locks: the free track leaves a locked setting alone", #writesOf("graphicsViewDistance") == 0 and #writesOf("graphicsShadowQuality") > 0, #writesOf("graphicsViewDistance"))
	check("locks: no lock, none counted", fresh().State().locked == 0)
end

local function growth(seconds)
	if jit then jit.off(); jit.flush() end
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local before = collectgarbage("count")
	run(seconds, 2000)
	local grew = collectgarbage("count") - before
	collectgarbage("restart")
	if jit then jit.on() end
	return grew
end
do
	local S = fresh(MAX)
	seeCeiling(2000)
	start(S, 75)
	run(20, 2000)
	local grew = growth(10) - growth(5)
	check("alloc: holding 10000 frames allocates < 2 KB", grew < 2, grew)
end
do
	lagging()
	run(10, 2000)
	local grew = growth(10) - growth(5)
	check("alloc: watching 10000 frames allocates < 2 KB", grew < 2, grew)
end

for _, f in ipairs(failures) do print("FAIL " .. f) end
print(("smart_spec: %d passed, %d failed"):format(passed, #failures))
if #failures > 0 then os.exit(1) end
