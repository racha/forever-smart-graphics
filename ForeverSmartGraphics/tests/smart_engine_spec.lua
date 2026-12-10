-- Smart mode over the real engine (Core, Catalog, Profiles, Location, Apply) and the shared WoW stubs:
-- lua tests/smart_engine_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")
local FILES = { "Core.lua", "NewsData.lua", "News.lua", "Catalog.lua", "Profiles.lua", "Location.lua", "Apply.lua", "Smart.lua" }

local passed, failures, waiting = 0, {}, {}
local function check(name, cond, detail)
	if cond then passed = passed + 1 else failures[#failures + 1] = name .. (detail ~= nil and (": " .. tostring(detail)) or "") end
end
-- A check that needs the other half of a contract (Engine item `unit`): reported, not failed, until that half merges.
local function waits(unit, name, cond, detail)
	if cond then passed = passed + 1 else waiting[#waiting + 1] = unit .. ": " .. name .. (detail ~= nil and (": " .. tostring(detail)) or "") end
end
local function near(a, b, eps) return a and b and math.abs(a - b) <= (eps or 1e-6) end

local function new(opts)
	opts = opts or {}
	opts.files = FILES
	local W = harness(here .. "/..", opts)
	W.login()
	return W, W.ns
end

-- A reload: the saved table as the game wrote it, every file loaded again.
local function reload(W, opts)
	opts = opts or {}
	opts.db, opts.cvars = W.copy(W.ns.db), W.copy(W.cvars)
	return new(opts)
end

local function num(W, cvar) return tonumber(W.cvars[cvar]) end
-- GPU-bound: fps follows render scale and soft shadows.
local function play(W, seconds, load, opts)
	opts = opts or {}
	for _ = 1, seconds do
		local f = load * 1.07 ^ ((1 - num(W, "RenderScale")) / 0.05) * (num(W, "shadowSoft") >= 1 and 1 or 1.12)
		W.run(1, opts.fps or math.min(opts.cap or 1e9, f))
	end
end

local PROFILE = { RenderScale = 1.0, shadowSoft = 1, graphicsSSAO = 3, graphicsComputeEffects = 2, graphicsLightMode = 2, ResampleQuality = 3 }
local function withProfile(ns)
	for cvar, value in pairs(PROFILE) do ns.Profiles.SetValue("default", cvar, value) end
end

-- Cap FPS at my target through a real reload (Core's repair must keep capAtTarget).
do
	local W, ns = new()
	ns.Smart.SetCap(true)
	W.lines = {}
	W, ns = reload(W)
	waits("E1", "cap: capAtTarget survives a reload", ns.db.smart.capAtTarget == true and ns.Smart.Cap() and not W.said("repaired"), ns.db.smart.capAtTarget)
end

-- A 1.0.0 table with goal Eco (global and per location) loads as Battery Saver (Core's migration): the cap applies with
-- the box off, and the player's own cap comes back on another goal. A beta.1 table (Performance + the box) is untouched.
do
	local W, ns = new({ cvars = { useMaxFPS = "1", maxFPS = "73" } })
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	ns.db.smart.goal, ns.db.smart.goals = "eco", { raid = "eco" }
	ns.db.smart.capAtTarget = nil
	W.lines = {}
	W, ns = reload(W)
	local smart = ns.db.smart
	waits("E2", "eco: loads as Battery Saver", smart.goal == "battery" and smart.goals and smart.goals.raid == "battery" and not smart.capAtTarget and not W.said("repaired"), tostring(smart.goal) .. " " .. tostring(smart.capAtTarget))
	waits("E2", "eco: the cap applies after the load", num(W, "maxFPS") == 60 and smart.ecoCap and smart.ecoCap.maxFPS == 73 and ns.Smart.State().capped, num(W, "maxFPS"))
	ns.Smart.SetGoal("balanced")
	waits("E2", "eco: the player's own cap back on another goal", num(W, "maxFPS") == 73 and num(W, "useMaxFPS") == 1 and smart.ecoCap == nil, num(W, "maxFPS"))
	ns.Smart.SetGoal("fps")
	ns.Smart.SetCap(true)
	W, ns = reload(W)
	smart = ns.db.smart
	check("beta.1: Performance with the box is untouched", smart.goal == "fps" and smart.capAtTarget == true and num(W, "maxFPS") == 60 and not W.said("repaired"), tostring(smart.goal))
end

-- A confirmed ceiling through a real reload (Core's repair must keep confirmed).
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	ns.db.smart.ceiling = { fps = 60, t = time(), confirmed = true }
	W, ns = reload(W)
	waits("E6", "ceiling: confirmed survives a reload", ns.Smart.Limit and ns.Smart.Limit() == 60, ns.Smart.Limit and ns.Smart.Limit())
end

-- Smart off on the real Apply leaves no trace, also when switching is already off.
for _, switchingOff in ipairs({ false, true }) do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.db.smart.ceiling = { fps = 74.5, t = time(), confirmed = true }
	ns.Smart.SetTarget(75)
	ns.Smart.SetEnabled(true)
	play(W, 300, 40)
	local cut = num(W, "shadowSoft") == 0 and num(W, "RenderScale") < 1
	if switchingOff then ns.db.options.switching = false end
	ns.Smart.SetEnabled(false)
	local target, back = ns.Apply.Target(), true
	for cvar in pairs(PROFILE) do if not ns.Catalog.Same(cvar, W.cvars[cvar], target[cvar]) then back = false end end
	check("off" .. (switchingOff and " with switching off" or "") .. ": every knob back at the profile", cut and back, W.cvars.RenderScale)
end

-- Smart on with switching off turns switching on.
do
	local W, ns = new()
	ns.Apply.SetSwitching(false)
	check("on: turns switching on", ns.Smart.SetEnabled(true) and ns.db.options.switching == true and ns.Smart.Enabled())
end

-- A machine with no frame cap: 5 min heavy, then light; the steady level is not a limit and the cuts come back.
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 300, 42)
	local cut = num(W, "RenderScale") < 1 or num(W, "shadowSoft") == 0
	play(W, 3600, 95)
	check("no cap: cuts undone, no limit", cut and near(num(W, "RenderScale"), 1, 0.03) and num(W, "shadowSoft") == 1 and ns.Smart.Limit() == nil, W.cvars.RenderScale)
end

-- Seconds in the background at Max Background FPS cut nothing.
do
	local W, ns = new({ cvars = { useMaxFPS = "0", useMaxFPSBk = "1", maxFPSBk = "30" } })
	withProfile(ns)
	W.run(1)
	ns.db.smart.ceiling = { fps = 60, t = time(), confirmed = true }
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 120, 70, { cap = 60 })
	local rs, soft = W.cvars.RenderScale, W.cvars.shadowSoft
	play(W, 300, 70, { fps = 30 })
	check("background: alt-tabbed seconds cut nothing", W.cvars.RenderScale == rs and W.cvars.shadowSoft == soft, W.cvars.RenderScale)
end

-- Raises between pulls: where fights run under the lowering line, the calm seconds between them raise nothing above
-- where the pulls started (fights that no setting speeds up get their own fight cut back, nothing more).
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.db.smart.ceiling = { fps = 60, t = time(), confirmed = true }
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 300, 40, { cap = 60 })
	local raised, start = false, W.copy(W.cvars)
	for _ = 1, 3 do
		W.setCombat(true)
		play(W, 120, 40, { fps = 35 })
		W.setCombat(false)
		W.run(1)
		play(W, 300, 70, { cap = 60 })
		for cvar in pairs(PROFILE) do if num(W, cvar) > tonumber(start[cvar]) + 1e-6 then raised = true end end
	end
	check("fights: no raise between slow pulls above where they started", not raised and num(W, "shadowSoft") == 0)
end

-- Zone entry in the loading frame: FSG_LOCATION may arrive while Smart still counts the loading screen (before its own
-- PLAYER_ENTERING_WORLD). The zone's remembered position is written in that pass, the warm-up starts after it.
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 30, 70)
	ns.db.smart.areas["instance:99"] = { locKey = "dungeon", pos = 2, posAt = time() }
	W.fire("PLAYER_LEAVING_WORLD")
	W.instance = { "Deep Hold", "party", 1, "", 5, 0, false, 99 }
	local prev, loc = ns.Location.Current(), ns.Location.Read()
	local current = ns.Location.Current
	ns.Location.Current = function() return loc end
	local t0 = W.now
	ns.Fire("FSG_LOCATION", loc, prev, true)
	check("loading frame: the remembered position is written at once", W.now == t0 and num(W, "shadowSoft") == 0 and near(num(W, "RenderScale"), 0.95, 0.01), W.cvars.RenderScale)
	W.fire("PLAYER_ENTERING_WORLD", false, false)
	local n = #W.writes
	play(W, 4, 70)
	check("loading frame: the warm-up starts after it", ns.Smart.State().status == "warming" and #W.writes == n, ns.Smart.State().status)
	ns.Location.Current = current
end

-- Behind a loading screen a zone's fight position applies when it is deeper than its remembered one, through the real
-- Location and Apply in the loading frame.
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 30, 70)
	ns.db.smart.areas["instance:98"] = { locKey = "dungeon", pos = 0, posAt = time(), fightPos = 2, fightAt = time() }
	W.fire("PLAYER_LEAVING_WORLD")
	W.instance = { "Slow Hold", "party", 1, "", 5, 0, false, 98 }
	local prev, loc = ns.Location.Current(), ns.Location.Read()
	local current = ns.Location.Current
	ns.Location.Current = function() return loc end
	ns.Fire("FSG_LOCATION", loc, prev, true)
	check("fight position: deeper than the remembered one, applied behind the loading screen", num(W, "shadowSoft") == 0 and near(num(W, "RenderScale"), 0.95, 0.01), W.cvars.RenderScale)
	W.fire("PLAYER_ENTERING_WORLD", false, false)
	ns.Location.Current = current
end

-- After a login or a reload the game's own FPS dip (textures loading, seen 11-12 s long in game) is not the zone's
-- lag: it cuts nothing, and the zone keeps what it had.
do
	local W, ns = new({ cvars = { useMaxFPS = "0" } })
	withProfile(ns)
	W.run(1)
	ns.Smart.SetTarget(60)
	ns.Smart.SetEnabled(true)
	play(W, 60, 90)
	W, ns = reload(W)
	local before = W.copy(W.cvars)
	W.clearWrites()
	play(W, 20, 30)
	play(W, 60, 90)
	local cut = false
	for cvar in pairs(PROFILE) do if num(W, cvar) < tonumber(before[cvar]) - 1e-6 then cut = true end end
	check("login: the reload's FPS dip cuts nothing", not cut, W.cvars.RenderScale)
end

-- wow.lua takes print for the chat log.
for _, f in ipairs(waiting) do io.write("WAITS ON ", f, "\n") end
for _, f in ipairs(failures) do io.write("FAIL ", f, "\n") end
io.write(("smart_engine_spec: %d passed, %d failed, %d waiting on the Engine unit\n"):format(passed, #failures, #waiting))
if #failures > 0 then os.exit(1) end
