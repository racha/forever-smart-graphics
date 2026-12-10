-- Forever Smart Graphics "Find my best settings": a one-time guided search while the player moves through a few
-- kinds of places. Each place type is a scene searched like smart mode, only faster; Finish saves the most
-- conservative result of all scenes as one static profile used everywhere. Nothing changes after that.
--
-- API (ns.Calibrate):
--   Start(target) -> true | false, reason    Finish() -> profile id | nil, reason
--   Stop(opts) -> true | false; opts.keepOff: the caller (Restore original) leaves switching off
--   State() -> { running, target, scenes = { { locKey, label, values, fpsP10, seconds, done }, ... },
--               current = { locKey, label, status = "searching"|"holding"|"paused" (combat)|"done", seconds } | nil, ready, hint,
--               changes = { { cvar, from, to, t }, ... } (last 6 writes, newest first), last = changes[1] | nil }
-- Stop and Finish leave smart mode off. The game's own Target FPS is off while a run is active.
-- Message FSG_CALIBRATE(state) on start, every sampled second, scene changes, finish and stop.
-- Uses Smart's bucket sampler and ladder (ns.Smart._Listen/_PickLower/_PickRaise/_IsKnob/_Current/_Fail): each scene
-- walks down the ladder until the target holds, and a raise undoes the last rung.
--
-- "Measure this machine": Measure() -> true | false, reason. The player stands still; each Smart lever in turn steps one
-- step down (up when already at its lowest) and back, and the fps gained goes to ns.Smart.Measure(cvar, gain).
-- State().measure = { index, total, cvar, label, seconds (left) } while it runs. Stop, combat, a loading screen, a
-- place change or moving for more than 2 s end it with every setting put back; results so far stay with Smart.
-- The FSG_CALIBRATE that ends a measurement on its own carries state.summary, the line the overlay shows.
local addonName, ns = ...

local Calibrate = {}
ns.Calibrate = Calibrate

local RING, LOWER_BUCKETS, RAISE_BUCKETS, HOLD_BUCKETS = 20, 2, 8, 20
-- HOLD_AT: a display or frame cap at the target reads a little under it (59.94 at 60) and still holds.
local RAISE_AT, HOLD_AT, P10 = 1.08, 0.97, 0.1
local SCENE_MAX, MIN_SECONDS, SCENE_WARM, CHANGE_GAP = 120, 30, 3, 3
local TARGET_MIN, TARGET_MAX, READY_SCENES, CHANGES = 20, 240, 2, 6
local REASON, TARGET_FPS = "Find my best settings", "useTargetFPS"
local HINT_SEARCHING = "Move around here for about a minute"
local HINT_DONE = "Done here. Now go to the open world or a city"
local HINT_READY = "Ready: press Finish or visit another kind of place"
-- Measure: 8 s reads, 3 s settles, a drifting lever tried once more at the end; a lever is 2 settles and 2 reads.
-- Render scale goes first: under CPU_GAIN its step shows the place is limited by the processor, where no setting costs.
local MEASURE_READ, MEASURE_WAIT, MEASURE_MOVE, MEASURE_TOP, CPU_GAIN = 8, 3, 2, 2, 2
local MEASURE_LEVER, DRIFT, CAP_NEAR, SCALE = 2 * (MEASURE_READ + MEASURE_WAIT), 0.05, 0.95, "RenderScale"
local HINT_MEASURE = "Stand still outdoors with a wide view for about 6 minutes"
local MEASURE_MOVED = "FPS moved too much here to measure. Try again outdoors with a wide view, standing still."
local MEASURE_CPU = "This place is limited by your processor, so settings show no cost here. Measure again outdoors with a wide view."
local MEASURE_CAP = "FPS is at your frame cap (%d). Turn the cap off for the measurement, or measure in a heavier place."
local MEASURE_NONE = "No setting could be measured: fps moved too much. Try again in a steadier place."

local fpsRing, scratch = {}, {}
for i = 1, RING do fpsRing[i], scratch[i] = 0, 0 end
local run

local function say(msg) if ns.log then ns.log(msg) end end

-- Core passes the words after the command as a table; a plain string still works.
local function argText(args) return type(args) == "table" and table.concat(args, " ") or args or "" end

local function fire(summary)
	if not ns.Fire then return end
	local state = Calibrate.State()
	state.summary = summary
	ns.Fire("FSG_CALIBRATE", state)
end

local function slot(n) return (n - 1) % RING + 1 end

local function mean(k, n)
	local sum = 0
	for b = n - k + 1, n do sum = sum + fpsRing[slot(b)] end
	return sum / k
end

-- 10th-percentile bucket of the last k (insertion sort into a fixed scratch array: no allocation).
local function p10(k, n)
	for j = 1, k do
		local v, i = fpsRing[slot(n - k + j)], j - 1
		while i > 0 and scratch[i] > v do
			scratch[i + 1] = scratch[i]
			i = i - 1
		end
		scratch[i + 1] = v
	end
	return scratch[math.max(1, math.ceil(k * P10))]
end

local function knobValues()
	local out, Smart = {}, ns.Smart
	for _, entry in ipairs(ns.Catalog.LIST) do
		if Smart._IsKnob(entry) then out[entry.cvar] = Smart._Current(entry.cvar) end
	end
	return out
end

-- A write held for combat end (false, "combat") is not a failure.
local function write(cvar, value)
	local ok, written, why = pcall(ns.Apply.Write, cvar, value, REASON)
	if ok and written then return true end
	if not (ok and why == "combat") then ns.Smart._Fail(cvar) end
	return false
end

local function inCombat() return not not (ns.InCombat and ns.InCombat()) end

local function writeAll(values)
	local Smart = ns.Smart
	for cvar, value in pairs(values) do
		if Smart._Current(cvar) ~= value then write(cvar, value) end
	end
end

-- Lowest value per knob across the scenes that have a result (when minSeconds is given: done scenes and scenes with
-- at least that many seconds; a scene that converged sooner is a full result).
local function conservative(minSeconds)
	local merged
	for _, sc in ipairs(run.scenes) do
		if sc.values and (sc.done or sc.seconds >= (minSeconds or 0)) then
			merged = merged or {}
			for cvar, value in pairs(sc.values) do
				if merged[cvar] == nil or value < merged[cvar] then merged[cvar] = value end
			end
		end
	end
	return merged
end

local function record(sc)
	sc.values = knobValues()
	sc.fpsP10 = sc.n > 0 and p10(math.min(sc.n, RING), sc.n) or nil
end

local function finishScene(sc)
	record(sc)
	sc.done, sc.status = true, "done"
end

local function newScene(loc)
	local sc = run.current
	if sc and not sc.done then record(sc) end
	local key = type(loc) == "table" and loc.key or "outdoor"
	local labels = ns.Location and ns.Location.LABELS
	sc = { locKey = key, label = labels and labels[key] or key, seconds = 0, n = 0, warm = 0, since = 0, done = false, status = "searching" }
	run.scenes[#run.scenes + 1] = sc
	run.current = sc
	local start = conservative()
	if start and inCombat() then run.pendingStart = start elseif start then writeAll(start) end
end

local function step(sc, cvar, to)
	local from = ns.Smart._Current(cvar)
	if not write(cvar, to) then return false end
	run.nChanges = run.nChanges + 1
	local c = run.changes[(run.nChanges - 1) % CHANGES + 1]
	c.cvar, c.from, c.to, c.t = cvar, from, to, GetTime()
	sc.since, sc.status = 0, "searching"
	return true
end

local function decide(sc)
	local target, n, Smart = run.target, sc.n, ns.Smart
	local hold = target * HOLD_AT
	if n >= SCENE_MAX then return finishScene(sc) end
	if sc.since >= HOLD_BUCKETS and n >= HOLD_BUCKETS and p10(HOLD_BUCKETS, n) >= hold then return finishScene(sc) end
	if sc.since < CHANGE_GAP then return end
	local recent = mean(LOWER_BUCKETS, n)
	if recent < hold then
		local cvar, _, to = Smart._PickLower()
		if cvar and step(sc, cvar, to) then return end
	elseif n >= RAISE_BUCKETS then
		local low = p10(RAISE_BUCKETS, n)
		if low >= target * RAISE_AT then
			local cvar, _, to = Smart._PickRaise()
			if cvar and step(sc, cvar, to) then return end
		end
	end
	sc.status = recent >= hold and "holding" or "searching"
end

-- In combat the search pauses (nothing written) and warms up again after the fight.
local function onBucket(fps)
	local sc = run and run.current
	if not sc or sc.done then return end
	if inCombat() then
		sc.warm, sc.status = 0, "paused"
		return fire()
	end
	if run.pendingStart then
		writeAll(run.pendingStart)
		run.pendingStart = nil
	end
	sc.warm = sc.warm + 1
	if sc.warm <= SCENE_WARM then return end
	sc.n, sc.since = sc.n + 1, sc.since + 1
	sc.seconds = sc.n
	fpsRing[slot(sc.n)] = fps
	decide(sc)
	fire()
end

-- Saved before a run's first write, cleared when it ends: a run cut off without PLAYER_LOGOUT is undone at the next load.
local function saveUndo(r)
	if type(ns.db) ~= "table" then return end
	local targetFPS = tonumber(ns.Get and ns.Get(TARGET_FPS)) == 1 and 1 or nil
	ns.db.calibrateUndo = { values = r.snapshot, switching = r.wasSwitching, smart = r.wasSmart, targetFPS = targetFPS }
end

local function endRun(keepOff)
	local r = run
	run = nil
	if type(ns.db) == "table" then ns.db.calibrateUndo = nil end
	ns.Smart._Listen(nil)
	if r.targetFPS then pcall(ns.Apply.Write, TARGET_FPS, r.targetFPS, REASON) end
	if ns.Apply.SetSwitching and not keepOff then pcall(ns.Apply.SetSwitching, r.wasSwitching) end
	if r.wasSmart and not keepOff then ns.Smart.SetEnabled(true) end
end

function Calibrate.State()
	if not run then return { running = false, scenes = {}, ready = false, changes = {} } end
	local m = run.measure
	if m then
		local lever = m.levers[math.min(m.index, #m.levers)]
		local measure = { index = math.min(m.index, #m.levers), total = #m.levers, cvar = lever.cvar, label = lever.label, seconds = m.left }
		return { running = true, measure = measure, scenes = {}, ready = false, hint = HINT_MEASURE, changes = {} }
	end
	local scenes, done = {}, 0
	for i, sc in ipairs(run.scenes) do
		scenes[i] = { locKey = sc.locKey, label = sc.label, values = sc.values, fpsP10 = sc.fpsP10, seconds = sc.seconds, done = sc.done }
		if sc.done then done = done + 1 end
	end
	local sc = run.current
	local ready = done >= READY_SCENES
	local hint = ready and HINT_READY or (sc and sc.done and HINT_DONE) or HINT_SEARCHING
	local current = sc and { locKey = sc.locKey, label = sc.label, status = sc.status, seconds = sc.seconds }
	local changes = {}
	for k = run.nChanges, math.max(1, run.nChanges - CHANGES + 1), -1 do
		local c = run.changes[(k - 1) % CHANGES + 1]
		changes[#changes + 1] = { cvar = c.cvar, from = c.from, to = c.to, t = c.t }
	end
	return { running = true, target = run.target, scenes = scenes, current = current, ready = ready, hint = hint, changes = changes, last = changes[1] }
end

function Calibrate.Start(target)
	if run then return false, "already running" end
	local Smart, Apply, Catalog, Profiles = ns.Smart, ns.Apply, ns.Catalog, ns.Profiles
	if not (Smart and Smart._Listen and Apply and Apply.Write and Catalog and Catalog.LIST and Profiles) then return false, "not loaded" end
	local db = type(ns.db) == "table" and ns.db or {}
	target = tonumber(target) or tonumber(db.smart and db.smart.target) or 60
	local limit = tonumber(Smart.Limit and Smart.Limit())
	target = math.floor(math.max(TARGET_MIN, math.min(TARGET_MAX, limit or TARGET_MAX, target)) + 0.5)
	if Smart.Enabled() then Smart.SetEnabled(false) end
	if Smart.CancelAdjust then Smart.CancelAdjust() end
	local wasSwitching = not (type(db.options) == "table" and db.options.switching == false)
	local changes = {}
	for i = 1, CHANGES do changes[i] = {} end
	run = { target = target, scenes = {}, snapshot = knobValues(), wasSwitching = wasSwitching, changes = changes, nChanges = 0 }
	saveUndo(run)
	if Apply.SetSwitching then pcall(Apply.SetSwitching, false) end
	-- The game's own Target FPS lowers settings by itself and would fight the search.
	if tonumber(ns.Get and ns.Get(TARGET_FPS)) == 1 and pcall(Apply.Write, TARGET_FPS, 0, REASON) then run.targetFPS = 1 end
	local ok, loc = pcall(function() return ns.Location and ns.Location.Current() end)
	newScene(ok and loc or nil)
	Smart._Listen(onBucket)
	fire()
	return true
end

function Calibrate.Finish()
	if not run or run.measure then return nil, "not running" end
	local target, sc = run.target, run.current
	if sc and not sc.done then record(sc) end
	local result = conservative(MIN_SECONDS)
	if not result then return nil, "needs 30 seconds in one place (or one finished place) first" end
	local Profiles = ns.Profiles
	local values = {}
	for cvar, value in pairs(Profiles.Effective("default") or {}) do values[cvar] = value end
	for cvar, value in pairs(result) do values[cvar] = value end
	local name = ("Best for %d FPS"):format(target)
	local id = Profiles.Create(name, values)
	if id and Profiles.AssignAll then Profiles.AssignAll(id) end
	endRun()
	local profile = id and Profiles.Get and Profiles.Get(id)
	say(('Saved "%s" and set it everywhere.'):format(profile and profile.name or name))
	fire()
	return id
end

-- Measure this machine ---------------------------------------------------------------------------------------------

local function measureLevers()
	local out, Smart, Catalog = {}, ns.Smart, ns.Catalog
	local unsupported = type(ns.db) == "table" and ns.db.unsupported or {}
	for _, entry in ipairs(Catalog.LIST) do
		local cvar = entry.cvar
		local from = Smart._IsKnob(entry) and not unsupported[cvar] and Smart._Current(cvar)
		local down = from and Catalog.Step(cvar, from, -1)
		if down and Catalog.Supported and not Catalog.Supported(cvar, down) then down = nil end
		local to = down or (from and Catalog.Step(cvar, from, 1))
		if to and Catalog.Supported and not Catalog.Supported(cvar, to) then to = nil end
		if to then table.insert(out, cvar == SCALE and 1 or #out + 1, { cvar = cvar, label = entry.label or cvar, from = from, to = to, up = not down }) end
	end
	return out
end

local function moving()
	if not GetUnitSpeed then return false end
	local ok, speed = pcall(GetUnitSpeed, "player")
	return ok and (tonumber(ns.plain(speed)) or 0) > 0
end

local function median(list, n)
	for i = 1, n do scratch[i] = list[i] end
	for j = 2, n do
		local v, i = scratch[j], j - 1
		while i > 0 and scratch[i] > v do
			scratch[i + 1] = scratch[i]
			i = i - 1
		end
		scratch[i + 1] = v
	end
	return n % 2 == 1 and scratch[(n + 1) / 2] or (scratch[n / 2] + scratch[n / 2 + 1]) / 2
end

-- The fps at the cap cannot rise when a setting is lowered: every gain would read as 0.
local function capReason(fps)
	local limit = tonumber(ns.Smart.Limit and ns.Smart.Limit())
	if not (limit and fps and fps >= limit * CAP_NEAR) then return nil end
	return (MEASURE_CAP):format(math.floor(limit + 0.5))
end

local function measured(m)
	local n, top = #m.results, {}
	if n == 0 then return MEASURE_NONE end
	table.sort(m.results, function(a, b) return a.gain > b.gain end)
	for i = 1, math.min(MEASURE_TOP, n) do
		local r = m.results[i]
		top[i] = ("%s %d%%"):format(r.label, math.floor(math.max(0, r.gain) + 0.5))
	end
	local text = ("Measured %d setting%s. Biggest: %s."):format(n, n == 1 and "" or "s", table.concat(top, ", "))
	if m.skipped > 0 then text = text .. (" %d could not be measured: fps moved too much."):format(m.skipped) end
	return text
end

local function endMeasure(text)
	local m = run.measure
	writeAll(run.snapshot)
	endRun()
	local kept = #m.results
	if text and kept > 0 and not text:find("^Measured") then text = text .. (" The %d measured so far are kept."):format(kept) end
	if text then say(text) end
	fire(text)
end

local function stopMeasure(why) return endMeasure(("Measuring stopped: %s. Your settings are back as they were."):format(why)) end

-- Steps the next lever from the baseline just read; the run is done when none is left.
local function stepLever(m)
	local lever = m.levers[m.index]
	while lever and not write(lever.cvar, lever.to) do
		m.index = m.index + 1
		lever = m.levers[m.index]
	end
	if not lever then return endMeasure(measured(m)) end
	m.phase, m.count = "down", 0
	fire()
end

-- A lever whose baselines drifted apart goes once more to the end of the run, then counts as skipped. Render scale
-- gates the rest, so it is retried at once and a second drift ends the run.
local function judge(m, back)
	local lever, before = m.levers[m.index], m.before
	local scale = lever.cvar == SCALE
	m.before, m.index = back, m.index + 1
	if math.abs(back - before) > before * DRIFT then
		if scale and lever.again then return endMeasure(MEASURE_MOVED) end
		if lever.again then
			m.skipped = m.skipped + 1
		else
			lever.again, m.left = true, m.left + MEASURE_LEVER
			table.insert(m.levers, scale and m.index or #m.levers + 1, lever)
		end
		return stepLever(m)
	end
	local base, after = (before + back) / 2, m.after
	local gain = lever.up and (base - after) / after * 100 or (after - base) / base * 100
	if scale and gain < CPU_GAIN then return endMeasure(MEASURE_CPU) end
	if ns.Smart.Measure then ns.Smart.Measure(lever.cvar, gain) end
	m.results[#m.results + 1] = { label = lever.label, gain = gain }
	stepLever(m)
end

local WAIT_NEXT = { settle = "base", down = "after", rest = "back" }

-- Waits and reads count still seconds only; moving more than 2 s in a row ends the run.
local function onMeasure(fps)
	local m = run and run.measure
	if not m then return end
	if inCombat() then return stopMeasure("you entered combat") end
	if moving() then
		m.moving = m.moving + 1
		if m.moving > MEASURE_MOVE then return stopMeasure("you moved") end
		return fire()
	end
	m.moving, m.count, m.left = 0, m.count + 1, math.max(0, m.left - 1)
	local phase = m.phase
	if WAIT_NEXT[phase] then
		if m.count >= MEASURE_WAIT then m.phase, m.count = WAIT_NEXT[phase], 0 end
		return fire()
	end
	m.reads[m.count] = fps
	if m.count < MEASURE_READ then return fire() end
	local med = median(m.reads, MEASURE_READ)
	m.count = 0
	if phase == "base" then
		local capped = capReason(med)
		if capped then return endMeasure(capped) end
		m.before = med
		return stepLever(m)
	end
	if phase == "back" then return judge(m, med) end
	local lever = m.levers[m.index]
	m.after, m.phase = med, "rest"
	write(lever.cvar, lever.from)
	fire()
end

function Calibrate.Measure()
	if run then return false, "already running" end
	local Smart, Apply, Catalog = ns.Smart, ns.Apply, ns.Catalog
	if not (Smart and Smart._Listen and Apply and Apply.Write and Catalog and Catalog.LIST) then return false, "not loaded" end
	if inCombat() then return false, "in combat" end
	if moving() then return false, "stand still first" end
	local ok, fps = pcall(GetFramerate)
	local capped = capReason(ok and tonumber(ns.plain(fps)))
	if capped then return false, capped end
	local wasSmart = Smart.Enabled()
	if wasSmart then Smart.SetEnabled(false) end
	if Smart.CancelAdjust then Smart.CancelAdjust() end
	local levers = measureLevers()
	if #levers == 0 then
		if wasSmart then Smart.SetEnabled(true) end
		return false, "nothing to measure"
	end
	local db = type(ns.db) == "table" and ns.db or {}
	local okLoc, loc = pcall(function() return ns.Location and ns.Location.Current() end)
	local m = { levers = levers, index = 1, phase = "settle", count = 0, moving = 0, skipped = 0, reads = {}, results = {} }
	m.left, m.locKey = MEASURE_WAIT + MEASURE_READ + #levers * MEASURE_LEVER, okLoc and type(loc) == "table" and loc.key or nil
	local wasSwitching = not (type(db.options) == "table" and db.options.switching == false)
	run = { measure = m, snapshot = knobValues(), wasSwitching = wasSwitching, wasSmart = wasSmart }
	saveUndo(run)
	if Apply.SetSwitching then pcall(Apply.SetSwitching, false) end
	if tonumber(ns.Get and ns.Get(TARGET_FPS)) == 1 and pcall(Apply.Write, TARGET_FPS, 0, REASON) then run.targetFPS = 1 end
	Smart._Listen(onMeasure)
	fire()
	return true
end

function Calibrate.Stop(opts)
	if not run then return false end
	writeAll(run.snapshot)
	endRun(opts and opts.keepOff)
	fire()
	return true
end

ns.On("FSG_LOCATION", function(loc, _, loading)
	local m = run and run.measure
	if m and (loading or (m.locKey and type(loc) == "table" and loc.key ~= m.locKey)) then return stopMeasure("you changed place") end
	local sc = run and run.current
	if not sc then return end
	if loading or type(loc) ~= "table" or loc.key ~= sc.locKey then
		newScene(loc)
		fire()
	end
end)

-- Out of combat only; FSG_COMBAT_END tries again.
local function putBack()
	local db = type(ns.db) == "table" and ns.db
	local undo = db and db.calibrateUndo
	if run or type(undo) ~= "table" or inCombat() then return end
	db.calibrateUndo = nil
	local Smart, Apply = ns.Smart, ns.Apply
	for cvar, value in pairs(type(undo.values) == "table" and undo.values or {}) do
		if Smart._Current(cvar) ~= value then pcall(Apply.Write, cvar, value, REASON) end
	end
	if undo.targetFPS then pcall(Apply.Write, TARGET_FPS, undo.targetFPS, REASON) end
	if Apply.SetSwitching then pcall(Apply.SetSwitching, undo.switching ~= false) end
	if undo.smart then Smart.SetEnabled(true) end
	say("Put back the settings a measurement had changed when the game closed.")
end

ns.On("PLAYER_LOGOUT", function() if run then Calibrate.Stop() end end)
ns.On("FSG_COMBAT_END", putBack)
ns.On("PLAYER_LEAVING_WORLD", function() if run and run.measure then stopMeasure("a loading screen") end end)
ns.On("FSG_COMBAT_START", function() if run and run.measure then stopMeasure("you entered combat") end end)

ns.On("FSG_READY", function()
	putBack()
	local commands = ns.commands
	if not commands then return end
	commands.findbest = function(args)
		local ok, reason = Calibrate.Start(argText(args):match("%d+"))
		local target = run and run.target
		say(ok and ("Finding your best settings for %d FPS. Move around, visit a few kinds of places, then /fsg finish."):format(target) or ("Can't start: " .. tostring(reason)))
	end
	commands.finish = function()
		local id, reason = Calibrate.Finish()
		if not id then say(reason == "not running" and "Find my best settings is not running." or ("Not yet: " .. tostring(reason))) end
	end
	commands.stop = function()
		if run and run.measure then
			Calibrate.Stop()
			return say("Stopped measuring. Your settings are back as they were.")
		end
		say(Calibrate.Stop() and "Stopped. Your settings are back as they were. Smart mode is off." or "Find my best settings is not running.")
	end
	commands.measure = function()
		local ok, reason = Calibrate.Measure()
		say(ok and "Measuring this machine. Stand still outdoors with a wide view for about 6 minutes; /fsg stop ends it." or ("Can't measure: " .. tostring(reason)))
	end
end)
