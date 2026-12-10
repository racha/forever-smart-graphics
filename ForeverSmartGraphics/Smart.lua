-- Forever Smart Graphics smart mode: holds a target FPS with the best look the machine allows.
-- One ordered ladder of rungs (one step of one knob each, best FPS per visible loss first): a cut takes the next rung,
-- a raise always undoes the last one. Decisions use window medians; each zone remembers its rung position and its best.
--
-- API (ns.Smart):
--   Enabled(), SetEnabled(on), SetTarget(fps) 20-240, SetFloor(scale) 0.33-1.0, SetScaleMax(scale) 1.0-2.0
--   State()                 { status, fps, target, goal, ceiling, cap, pos, best, locKey, area = { key, name } | nil,
--                             goalKey, paceKey, style, last = { cvar, from, to, t }, low1, hitches, raidSet, calm, capped,
--                             locked }
--                           (one reused table); goal = min(target, ceiling x 0.97); ceiling = the highest sustained fps
--                           (or maxFPS); low1 = 1% low fps, hitches = frames over 50 ms per minute (nil under 60 s);
--                           raidSet = the game's raid set limits Smart to render scale; calm = a raise waits for the
--                           player to stand still; capped = our frame cap at the target is applied
--                           locked = settings locked in the profile in use (Profiles.Locks), which Smart leaves alone
--                           status "off"|"warming"|"holding"|"holding (settling)"|"lowering"|"raising (testing)"|
--                           "at floor"|"best look at target"|"pre-adjusted"|"in combat"|"pre-pull"|"rival"|"paused (error)";
--                           StatusText() the player's words
--   LastError()             nil | the first error of the once-a-second loop this session (Smart stops deciding)
--   Bottleneck()            nil | { cpu = true | nil, ceiling = fps | nil } the current zone's own limit (smart mode on or off)
--   Goal(locKey), SetGoal(name), SetLocationGoal(locKey, name | nil), GOALS { { key, name, desc }, ... } (fps = Performance)
--                           battery = Battery Saver: the cap always, nothing above the profile
--   SetCap(on), Cap()       Cap FPS at my target (the box; Battery Saver caps without it): the frame cap at the target
--   Pace(), SetPace(name), PACES { { key, name, desc }, ... }
--   Ladder()                { { cvar, from, to }, ... } the rungs down from the profile for this place and goal
--   ResetLearning(locKey)   nil = every zone and the machine-wide gains (measured ones too)
--   Measure(cvar, gain)     one measured fps % for a step down on this machine -> true; Measured() { [cvar] = { gain, t } },
--                           MeasuredAt() newest t | nil
--   Adjust(locKey, values)  copy of values at this zone's rung position (Apply.Target calls it)
--   SaveAsProfile(locKey, name) -> new profile id
--   Areas()                 { { key, name, locKey, fps, minFps, lagShare, seconds, combatDrop, learned, t, hitches,
--                           fightFps }, ... } worst lag first; learned = the zone holds a settled position; hitches per
--                           minute; fightFps = median of its last fights of 15 s or more
--   ForgetArea(key)
--   Suggestion(), DismissSuggestion(key), SetSuggest(on)   the lag notice while smart mode is off
--   AdjustPlace(key), AdjustState(), CancelAdjust()         one-place search down the ladder, saved as an override
-- Shared with Calibrate.lua: _Listen(fn(fps)), _PickLower(), _PickRaise(), _IsKnob(entry),
-- _Current(cvar), _Fail(cvar). _SetCascadeFix(on): rewrite ladder knobs a preset cascade moved.
-- A zone is Location.Current().overrideKey (map:<id> / instance:<id>); a subzone becomes its own zone only when its
-- fps differs more than 15% from the zone's.
-- Messages: FSG_SMART(state), FSG_SUGGEST(suggestion), FSG_ADJUST(state). Hears FSG_RAIDSET.
local addonName, ns = ...

local Smart = {}
ns.Smart = Smart

local RING, LONG, HIST_BINS = 20, 300, 1000
local LOWER_AT, RAISE_AT = 0.93, 1.10
-- Goal: what matters. Pace: how it moves (window, steps, dwell, settle, change budget per 10 min). Nothing changes in
-- combat at any pace. regionOnly: decisions only in the window seconds after a zone's warm-up.
local GOALS = {
	fps = { name = "Performance", lowerAt = 0.97, raiseAt = 1.15, cpuFirst = true, lightMin = 0 },
	balanced = { name = "Balanced", lowerAt = LOWER_AT, raiseAt = RAISE_AT, lightMin = 1 },
	fidelity = { name = "Fidelity", lowerAt = 0.85, raiseAt = 1.05, lightMin = 1, minScale = 0.90 },
	-- Battery Saver: the frame cap at the target saves the GPU's idle time between frames; nothing goes above the profile.
	battery = { name = "Battery Saver", lowerAt = LOWER_AT, raiseAt = RAISE_AT, lightMin = 1, battery = true },
}
local PACES = {
	aggressive = { name = "Aggressive", lowerN = 5, lowerDwell = 4, fastLower = 2, raiseDwell = 20, settle = 30, budget = 12 },
	balanced = { name = "Balanced", lowerN = 10, lowerDwell = 8, fastLower = 4, raiseDwell = 20, settle = 60, budget = 6 },
	smooth = { name = "Smooth", lowerN = 10, lowerDwell = 8, fastLower = 4, raiseDwell = 8, settle = 0, budget = 6, regionOnly = true, window = 20 },
}
local COMBOS = {}
for goalKey, goal in pairs(GOALS) do
	COMBOS[goalKey] = {}
	for paceKey, pace in pairs(PACES) do
		local combo = { goal = goalKey, pace = paceKey }
		for k, v in pairs(pace) do combo[k] = v end
		for k, v in pairs(goal) do combo[k] = v end
		combo.name = goal.name .. " · " .. pace.name
		COMBOS[goalKey][paceKey] = combo
	end
end
Smart.GOALS = {
	{ key = "fps", name = "Performance", desc = "Holds your target first; trims effects early." },
	{ key = "balanced", name = "Balanced", desc = "Best mix of looks and speed for your target." },
	{ key = "fidelity", name = "Fidelity", desc = "Your target is a minimum; spends spare FPS on looks." },
	{ key = "battery", name = "Battery Saver", desc = "Saves battery: caps your FPS at the target and never raises quality above your profile." },
}
Smart.PACES = {
	{ key = "aggressive", name = "Aggressive", desc = "Changes on the go and reacts fast." },
	{ key = "balanced", name = "Balanced", desc = "Changes on the go, calmly." },
	{ key = "smooth", name = "Smooth", desc = "Changes only when you enter a new area." },
}

local TRACKS = {}
-- The ladder, ordered by FPS gained per visible loss and the probe gains
-- measured in game: one run of steps per entry. stop: step down to that value; n: at most n steps (default 1).
-- scaled: only while render scale is under 1 (resample does nothing at full scale). "floor" = the scale floor.
TRACKS.down = {
	{ cvar = "shadowSoft", stop = 0 },
	{ cvar = "RenderScale", stop = 0.90, front = true },
	{ cvar = "ResampleQuality", stop = 2, scaled = true },
	{ cvar = "graphicsSSAO" },
	{ cvar = "graphicsComputeEffects" },
	{ cvar = "RenderScale", stop = 0.85 },
	{ cvar = "graphicsLightMode" },
	{ cvar = "RenderScale", stop = 0.80 },
	{ cvar = "RenderScale", stop = "floor" },
	{ cvar = "graphicsSSAO" },
	{ cvar = "graphicsComputeEffects" },
	{ cvar = "graphicsLightMode" },
}
-- CPU levers (crowds, cities): first for the Performance goal or a zone proven CPU-bound, else after the pixel rungs.
TRACKS.cpu = {
	{ cvar = "graphicsSpellDensity" },
	{ cvar = "graphicsParticleDensity", raidMin = 2 },
	{ cvar = "groundEffectDensity", stop = 16, n = 2 },
}
TRACKS.cpuSet = {}
for _, e in ipairs(TRACKS.cpu) do TRACKS.cpuSet[e.cvar] = true end
-- Two tracks. The cost track: the ladder below the profile and, while fps sits at the ceiling, the costly knobs above it
-- (TRACKS.up, one probe each). The free track: the knobs measured at about 0% (shadow quality, view distance,
-- environment detail, depth effects, ground clutter, sun shafts), never lowered for load; raised to their top in one
-- batch at the ceiling, first; dropped back in one batch only when the cost track is at its floor and fps is still short,
-- or first in a zone that answered a render scale cut with nothing (CPU-bound). Liquid detail stays at the profile:
-- each change stutters (up to 123 ms, probe P4) for no measured gain.
TRACKS.up = { "RenderScale", "graphicsSSAO", "graphicsComputeEffects", "graphicsLightMode", "shadowSoft" }
TRACKS.free = { "graphicsViewDistance", "graphicsShadowQuality", "graphicsEnvironmentDetail", "graphicsDepthEffects", "graphicsGroundClutter", "sunShafts" }
-- Writes that stutter (probe P4: render scale ~130 ms) cost 2 from the budget.
TRACKS.hitchy = { RenderScale = true }
-- Under the game's own Raid and Battleground graphics set the game renders from its raid values: only these move fps.
TRACKS.raidSet = { RenderScale = true, ResampleQuality = true }
-- SCALE_MAX is native (100%): resample only matters under it, and the up track passes it last (supersampling costs the
-- most for its looks). The player's maximum (db.smart.scaleMax, up to 200%) caps Smart's own raises above it.
local SCALE, LIGHT, SCALE_STEP, SCALE_MAX = "RenderScale", "graphicsLightMode", 0.05, 1.0
-- The client snaps render scale to its own grid (0.75 reads back 0.7533): values within half a step are the same.
local HALF = SCALE_STEP / 2

-- Measure: a ceiling candidate is the highest 5-minute p90 (of 60 valid seconds at least) that was flat at the top (p50
-- within 2% of p90: the shape of a display, vsync or cap limit), forgotten after 24 h unseen; maxFPS when it is on. At or
-- above the target it needs no proof. Below it must be confirmed (until then goal = target): within 3% of the target, or
-- whenever a probe raise is kept with no loss at it, machine-wide. A zone's own limit: two cuts there that were expected
-- to gain 4% or more and gained under 2% (each is undone); it counts under a frame cap too, for a day. A median 5% over
-- a ceiling deletes it. "At ceiling" = window median at 98% of the candidate. Buckets
-- within 3 s of a zone change, a loading screen or our own write don't count; a hitch second (worst frame over 4x the
-- others) never does. Short = window median under goal x lowerAt with 70% of the window below.
local MEASURE = { ceilMin = 60, ceilShare = 0.9, flat = 0.98, forget = 86400, goalShare = 0.97, atCeiling = 0.98, quiet = 3, hitch = 4, below = 0.7, binsPerFps = 2 }
MEASURE.nearTarget, MEASURE.noGain, MEASURE.noLoss, MEASURE.judge, MEASURE.noGainCuts, MEASURE.over = 0.97, 2, 0.995, 4, 2, 1.05
-- This machine measured (Smart.Measure): gains only order the cost rungs (a reading of about 1% is noise in game, so
-- even 0% stays on the ladder, last); a free-track knob at 3% or more per step is a cost knob here, two steps down.
MEASURE.notFree, MEASURE.notFreeSteps = 3, 2
-- A zone's limit within 3% of the machine-wide candidate is the display's: confirmed machine-wide.
MEASURE.limitNear = 0.03
-- Frame times: every frame into a fixed histogram of whole fps (0 to 240; under 20 = a frame over 50 ms); a valid second
-- rolls into halves of 150 valid seconds (the 1% low reads the last 150 to 300) and its slow frames into the 5-minute
-- ring. Both need 60 valid seconds. A kept free batch is taken back when slow frames per minute double over the minute
-- before it and reach 2.
MEASURE.ftTop, MEASURE.slowFps, MEASURE.ftHalf, MEASURE.low, MEASURE.statMin, MEASURE.vetoBy, MEASURE.vetoMin = 240, 20, 150, 0.01, 60, 2, 2
-- Decide: a probe raise is judged on the next 8 valid seconds; kept at 98% of before (at ceiling) or 103% of the goal.
-- A reverted probe sets the zone's best; it opens again when the 60 s median moves 10% or after 24 h.
local PROBE = { judge = 8, scaleJudge = 16, keepCeiling = 0.98, keepHeadroom = 1.03, drift = 0.10, driftN = 60, reopen = 86400, wait = 120, waitMax = 900 }
-- A probe or a cut whose window median moved more than 10% the other way (the load changed) is dropped, not judged.
-- Far short (over 10% under the goal): one batch of up to 4 rungs whose estimated gains cover the gap.
-- After a cut, far short with all of the last 5 seconds under the lowering line: the next decision uses those 5.
PROBE.regime, PROBE.farShort, PROBE.batchMax, PROBE.cutForget, PROBE.fastN = 0.10, 0.10, 4, 6 * 3600, 5
-- Change budget per 10 min (pace.budget) outside zone entry; hitchy writes at least 20 s apart; a cut within 3 min of a
-- kept raise locks raises in that zone for 15 min, doubling up to 2 h.
local CALM = { budgetWindow = 600, hitchGap = 20, flapWindow = 180, lockFirst = 900, lockMax = 7200 }
-- A raise (a probe, the free batch up, the raise half of a zone entry without a loading screen) waits until the player
-- has not moved for 2 s and is not flying or on a taxi, at most 3 minutes; what the game cannot tell does not wait. An
-- ask more than 2 s after the last one starts a new wait. Cuts never wait.
CALM.still, CALM.waitMax, CALM.askGap = 2, 180, 2
-- A zone left within the last 10 minutes is entered with its cuts only: detail comes back through the normal raises, if
-- the zone has room, after 2 minutes there.
CALM.revisit, CALM.revisitHold = 600, 120
-- A ready check or a pull countdown takes the fight position now and holds raises for a minute. Another addon writing
-- 3 settings or more in 10 minutes pauses cuts and raises until its writes age out.
CALM.prePull, CALM.rivalAt = 60, 3
-- Learn: only probes and A/B/A tests feed gains. A sample is clamped to 0..2.5x the prior; the estimate shrinks to the
-- prior (5 virtual samples); learned gains reorder adjacent rungs only with 8 samples and a 50% difference.
local LEARN = { capTimes = 2.5, shrink = 5, reorderN = 8, reorderBy = 1.5, alpha = 0.3, cpuLow = 2, cpuHigh = 4, cpuTests = 2 }
-- Learning is passive: Smart never changes a setting only to learn. A sustained-load cut feeds half a sample (the median
-- of the 8 valid seconds after against the trigger window); a reverted probe feeds its cost when fps came back within 3%.
LEARN.stepWeight, LEARN.backWithin, LEARN.version, LEARN.prior, LEARN.measuredN = 0.5, 0.03, 3, 0.5, 8
-- Noise: each zone keeps the spread of its "before" windows (the two halves' medians apart, an EMA). A result within
-- 1.5x that spread is unsure: a cut is not undone and counts for nothing (no zone limit, no CPU flag); a kept raise
-- confirms no ceiling (so no double render scale step).
LEARN.noiseTimes = 1.5
-- After a login or a reload the game loads textures and FPS dips for 10 s or more: those seconds are not measured.
-- ponytail: a fixed 30 s; a slower machine with a longer dip would need it to wait for FPS to level out instead.
local WARMUP, PRE_HOLD, LOGIN_SETTLE = 5, 5, 30
local LIMITS = { targetMin = 20, targetMax = 240, floorMin = 0.33, floorMax = 1.0, topMin = 1.0, topMax = 2.0 }
-- Area fps EMAs move slowly (about 20 s) so one hitch or one good second doesn't redefine a place.
local AREA = { alpha = 0.05, cap = 300, split = 0.15, subMin = 60, sep = " · ", subKeep = 16 }
local DEFAULTS = { target = 60, scaleFloor = 0.75, scaleMax = 1.0 }
local NOTICE = { smoothLow = 0.8, smoothAfter = 30 }
-- Fight memory: a fight of 15 s or more (combat seconds outside loading and the background) is judged on its median; a
-- zone keeps the medians of its last 5 such fights, and its fight position for a day.
NOTICE.fightLong, NOTICE.fightKeep = 15, 5
-- A slow fight deepens the fight position by at most 2 rungs; one of the next 2 fights there must be faster than it by
-- half the added rungs' estimated gain and at least 2%, or the rungs it added go back (CPU ones excepted) and for a
-- day only CPU rungs deepen this zone's fights.
NOTICE.fightDeepen, NOTICE.fightChecks, NOTICE.fightHelpShare, NOTICE.fightHelpMin = 2, 2, 0.5, 2
-- A boss (a fight inside an encounter) keeps its own position, used after a wipe for 10 minutes or until a kill.
NOTICE.wipeFor = 600
local SUGGEST = { after = 60, share = 0.7, below = 0.85, snooze = 7 * 86400 }
local ADJ = { warm = 3, gap = 3, lower = 2, hold = 10, max = 90, away = 30 }

-- Sampler state: OnUpdate only adds to frames/spent/worst; a full second rolls into fixed rings. No allocation.
local sampler = CreateFrame("Frame")
local frames, spent, worstFrame = 0, 0, 0
local ringFps, ringValid, scratch = {}, {}, {}
for i = 1, RING do ringFps[i], ringValid[i] = 0, 0 end
for i = 1, PROBE.driftN do scratch[i] = 0 end
local longBin, hist, longN = {}, {}, 0
for i = 1, LONG do longBin[i] = 0 end
for i = 1, HIST_BINS do hist[i] = 0 end
sampler.ftSec, sampler.ftCur, sampler.ftPrev, sampler.slow, sampler.ftCurN, sampler.ftPrevN, sampler.slowLast = {}, {}, {}, {}, 0, 0, 0
for i = 1, MEASURE.ftTop + 1 do sampler.ftSec[i], sampler.ftCur[i], sampler.ftPrev[i] = 0, 0, 0 end
for i = 1, LONG do sampler.slow[i] = 0 end
local bucketNo, validFrom, quietUntil = 0, 0, 0
local bucketHook

local loading, pauseUntil, preUntil, lastFire, dirty = false, 0, 0, 0, false
local calm = { lastChange = -math.huge, settleUntil = 0, recovering = false, regionUntil = 0, lowFor = 0, lastHitchy = -math.huge, driftN = 0, enteredAt = -math.huge }
local changeT, changeW = {}, {}
for i = 1, 16 do changeT[i], changeW[i] = -math.huge, 0 end
local changeNo = 0
local locKey, locOverride, zoneName
local areaKey, areaName, area
local failed = {}
local areaInfo = {}
local state = { status = "off", last = {} }
local watchSeconds, watchBelow, watchSum = 0, 0, 0
local asked, suggestion, held = {}, nil, nil
local adjust, modeShown
local fight = { hist = {}, n = 0 }
for i = 1, HIST_BINS do fight.hist[i] = 0 end
local probe = { active = false }
-- The last sustained-load cut, judged on the 8 valid seconds after it.
local learnStep = { active = false }
local adjRing = {}
for i = 1, ADJ.hold do adjRing[i] = 0 end
-- The ladder for the current base values and goal: built on demand, dropped when either changes.
local ladder = { dirty = true, rungs = {}, ups = {}, bonus = {}, locked = {} }
local baseVals
local startSampler, refresh, areaEntry, openRegion, offer, decide

local function plain(v)
	if ns.plain then return ns.plain(v) end
	return v
end

local function now() return GetTime() end

local function round2(v) return math.floor(v * 100 + 0.5) / 100 end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function ema(old, v, alpha) return old and old + alpha * (v - old) or v end

local function cfg()
	local db = ns.db
	if type(db) ~= "table" then return nil end
	if type(db.smart) ~= "table" then db.smart = { enabled = false } end
	local smart = db.smart
	if type(smart.areas) ~= "table" then smart.areas = {} end
	if type(smart.gains) ~= "table" then smart.gains = {} end
	if type(smart.snoozed) ~= "table" then smart.snoozed = {} end
	return smart
end

local function setting(key)
	local smart = cfg()
	return smart and tonumber(smart[key]) or DEFAULTS[key]
end

local function getCVar(name)
	if not (C_CVar and C_CVar.GetCVar) then return nil end
	local ok, v = pcall(C_CVar.GetCVar, name)
	if not ok then return nil end
	return plain(v)
end

-- Simulated values while working out the cuts a fight would need (nothing is written then).
local shadow = {}
local function current(cvar)
	local v = shadow[cvar]
	if v ~= nil then return v end
	return tonumber(getCVar(cvar))
end

local function gameText(fn)
	if not fn then return "" end
	local ok, text = pcall(fn)
	text = ok and plain(text)
	return type(text) == "string" and text or ""
end

local function inCombat() return not not (ns.InCombat and ns.InCombat()) end

-- A taxi flight or a cinematic says nothing about the scene the player plays in.
local function elsewhere()
	if calm.cinematic then return true end
	local okTaxi, taxi = false, nil
	local okFilm, film = false, nil
	if UnitOnTaxi then okTaxi, taxi = pcall(UnitOnTaxi, "player") end
	if InCinematic then okFilm, film = pcall(InCinematic) end
	return (okTaxi and plain(taxi) == true) or (okFilm and plain(film) == true) or false
end

local function slot(b) return (b - 1) % RING + 1 end

local function takeLocation(loc)
	if type(loc) ~= "table" then return end
	locKey, locOverride, zoneName = loc.key, loc.overrideKey, loc.name
end

local function currentLocKey()
	if locKey or not (ns.Location and ns.Location.Current) then return locKey end
	local ok, loc = pcall(ns.Location.Current)
	if ok then takeLocation(loc) end
	return locKey
end

local function goalKey(key)
	local smart = cfg()
	local goals = smart and type(smart.goals) == "table" and smart.goals
	local name = key and goals and goals[key]
	if GOALS[name] then return name end
	name = smart and smart.goal
	return GOALS[name] and name or "balanced"
end

local function paceKey()
	local smart = cfg()
	local name = smart and smart.pace
	return PACES[name] and name or "balanced"
end

local function activeMode() return COMBOS[goalKey(currentLocKey())][paceKey()] end

local function isKnob(entry) return entry and entry.smart and not entry.heavy end

local function usable(cvar)
	local db = ns.db
	return not failed[cvar] and not (db and db.unsupported and db.unsupported[cvar])
end

local function scaleFloor()
	local floor = setting("scaleFloor")
	local minScale = activeMode().minScale
	return minScale and math.max(floor, minScale) or floor
end

-- The top of Smart's own render scale raises: the player's maximum within the Catalog's range.
local function scaleTop()
	local entry = ns.Catalog and ns.Catalog.Get and ns.Catalog.Get(SCALE)
	return math.min(setting("scaleMax"), entry and entry.max or SCALE_MAX)
end

-- Measure ---------------------------------------------------------------------------------------------------------

local function capCVar()
	local cap = getCVar("useMaxFPS") == "1" and tonumber(getCVar("maxFPS")) or nil
	return cap and cap > 0 and cap or nil
end

local function pushLong(fps)
	local j = (bucketNo - 1) % LONG + 1
	local old = longBin[j]
	if old > 0 then hist[old], longN = hist[old] - 1, longN - 1 end
	if not fps then
		longBin[j] = 0
		return
	end
	local b = clamp(math.floor(fps * MEASURE.binsPerFps + 0.5), 1, HIST_BINS)
	longBin[j], hist[b], longN = b, hist[b] + 1, longN + 1
end

-- The share-th fps of the valid seconds of the last 5 minutes.
local function longPercentile(share)
	local want, seen = math.ceil(longN * share), 0
	for b = 1, HIST_BINS do
		seen = seen + hist[b]
		if seen >= want then return b / MEASURE.binsPerFps end
	end
	return nil
end

-- A zone flag (freeFree, freeCost, cpu) is the time it was learned; it holds for a day.
local function recent(t) return tonumber(t) and time() - t < MEASURE.forget or false end

local function alive(c) return type(c) == "table" and tonumber(c.fps) and time() - (tonumber(c.t) or 0) < MEASURE.forget end

-- The flat-topped candidate, confirmed or not (for "at ceiling"); maxFPS when it is on.
local function candidate()
	local cap = capCVar()
	if cap then return cap end
	local smart = cfg()
	local c = smart and smart.ceiling
	return alive(c) and c.fps or nil
end

-- The ceiling the goal trusts: maxFPS; this zone's confirmed one; the machine-wide one once confirmed or at or above the
-- target. nil -> goal = target.
local function ceiling()
	local cap = capCVar()
	local smart = cfg()
	if not smart then return cap end
	local a = area or (areaKey and smart.areas[areaKey])
	if type(a) == "table" and alive(a.ceiling) and (not cap or a.ceiling.fps < cap) then return a.ceiling.fps end
	if cap then return cap end
	local c = smart.ceiling
	if alive(c) and (c.confirmed or c.fps >= setting("target")) then return c.fps end
	return nil
end

-- While Cap FPS at my target holds the frame cap, fps sits at our own cap: that is not the display's limit.
local function capHolds()
	local smart = cfg()
	return smart and type(smart.ecoCap) == "table"
end

-- Under a frame cap fps sits at the cap: that proves nothing about the display.
local function confirmCeiling()
	if capCVar() then return end
	local smart = cfg()
	local c = smart and smart.ceiling
	if not alive(c) or c.confirmed then return end
	c.confirmed = true
	if ns.debug then ns.debug("smart ceiling %.1f confirmed", c.fps) end
end

-- unflatAt: since when every read of the last 5 minutes showed no flat top (no display, vsync or cap limit in them).
local function updateCeiling()
	if longN < MEASURE.ceilMin or capHolds() then
		calm.unflatAt = nil
		return
	end
	local smart = cfg()
	if not smart then return end
	local top, mid = longPercentile(MEASURE.ceilShare), longPercentile(0.5)
	if top and mid and mid >= top * MEASURE.flat then
		calm.unflatAt = nil
	else
		calm.unflatAt = calm.unflatAt or now()
		return
	end
	local c = type(smart.ceiling) == "table" and smart.ceiling
	local t = time()
	if not c or not tonumber(c.fps) or top > c.fps / MEASURE.flat or t - (tonumber(c.t) or 0) >= MEASURE.forget then
		smart.ceiling = { fps = top, t = t, confirmed = false }
	elseif top >= c.fps * MEASURE.flat then
		c.t = t
	end
	-- A zone's own ceiling goes when something clearly higher shows up there.
	local a = area
	if type(a) == "table" and alive(a.ceiling) and top > a.ceiling.fps / MEASURE.flat then a.ceiling = nil end
	-- A zone's limit learned before the candidate showed up: the same test once it does.
	if type(a) == "table" and alive(a.ceiling) and math.abs(a.ceiling.fps - top) <= top * MEASURE.limitNear then confirmCeiling() end
end

-- goal, ceiling, cap
local function goalAndCap()
	local target, ceil = setting("target"), ceiling()
	if not ceil then return target, nil, capCVar() end
	return ceil >= target and target or ceil * MEASURE.goalShare, ceil, capCVar()
end

-- The k-th value into scratch, keeping scratch[1..k] sorted (no allocation).
local function insert(k, v)
	local j = k - 1
	while j > 0 and scratch[j] > v do
		scratch[j + 1] = scratch[j]
		j = j - 1
	end
	scratch[j + 1] = v
end

-- Median of the last n valid seconds since validFrom (sorted into scratch) and how many there were.
local function window(n)
	local k = 0
	for b = bucketNo, math.max(validFrom + 1, bucketNo - RING + 1), -1 do
		local i = slot(b)
		if ringValid[i] == 1 then
			k = k + 1
			insert(k, ringFps[i])
			if k == n then break end
		end
	end
	if k == 0 then return nil, 0 end
	return scratch[math.floor((k + 1) / 2)], k
end

-- How far apart the medians of the newer and the older half of the last n valid seconds are, relative.
function sampler.split(n)
	local h, k, m1 = math.floor(n / 2), 0, nil
	if h < 2 then return nil end
	for b = bucketNo, math.max(validFrom + 1, bucketNo - RING + 1), -1 do
		local i = slot(b)
		if ringValid[i] == 1 then
			k = k + 1
			insert(k, ringFps[i])
			if k == h and m1 then
				local m2 = scratch[math.floor((h + 1) / 2)]
				return math.abs(m1 - m2) / math.max(m1, m2, 1e-6)
			end
			if k == h then m1, k = scratch[math.floor((h + 1) / 2)], 0 end
		end
	end
end

-- How many of the k sorted window values are under line (call right after window()).
local function countBelow(k, line)
	local c = 0
	for j = 1, k do
		if scratch[j] >= line then break end
		c = c + 1
	end
	return c
end

-- Slow frames per minute over up to n valid seconds after bucket since, newest first, and how many seconds that was.
function sampler.slowRate(since, n)
	local k, sum = 0, 0
	for b = bucketNo, math.max(since + 1, bucketNo - LONG + 1), -1 do
		local j = (b - 1) % LONG + 1
		if longBin[j] > 0 then
			k, sum = k + 1, sum + sampler.slow[j]
			if k == n then break end
		end
	end
	return k > 0 and sum / k * 60 or 0, k
end

-- A second's frames: its slow frames into the ring, and into the 1% low halves when it is valid.
function sampler.second(valid)
	local ft, slow, top = sampler.ftSec, 0, MEASURE.ftTop + 1
	for b = 1, MEASURE.slowFps do slow = slow + ft[b] end
	sampler.slowLast = valid and slow or 0
	sampler.slow[(bucketNo - 1) % LONG + 1] = sampler.slowLast
	if not valid then
		for b = 1, top do ft[b] = 0 end
		return
	end
	local cur = sampler.ftCur
	for b = 1, top do cur[b], ft[b] = cur[b] + ft[b], 0 end
	sampler.ftCurN = sampler.ftCurN + 1
	if sampler.ftCurN < MEASURE.ftHalf then return end
	local prev = sampler.ftPrev
	for b = 1, top do prev[b] = 0 end
	sampler.ftPrev, sampler.ftCur, sampler.ftPrevN, sampler.ftCurN = cur, prev, sampler.ftCurN, 0
end

-- Median of the last n entries of the 5-minute ring (fps), for the drift check.
local function longMedian(n)
	local k = 0
	for d = 0, LONG - 1 do
		local b = longBin[(bucketNo - 1 - d) % LONG + 1]
		if b > 0 then
			k = k + 1
			insert(k, b / MEASURE.binsPerFps)
			if k == n then break end
		end
	end
	if k == 0 then return nil end
	return scratch[math.floor((k + 1) / 2)]
end

local function markQuiet() quietUntil = now() + MEASURE.quiet end

local function notify(force)
	local t = now()
	if not force and t - lastFire < 1 then
		dirty = true
		return
	end
	lastFire, dirty = t, false
	if ns.Fire then ns.Fire("FSG_SMART", Smart.State()) end
end

local function setStatus(status)
	if state.status == status then return end
	state.status = status
	notify()
end

-- Learn -----------------------------------------------------------------------------------------------------------

local function prior(cvar)
	local Catalog = ns.Catalog
	if Catalog and Catalog.Impact then
		local ok, _, impact = pcall(Catalog.Impact, cvar)
		if ok and tonumber(impact) and impact > 0 then return impact end
	end
	local p = Catalog and Catalog.PRIOR and Catalog.PRIOR[cvar]
	return tonumber(p) or LEARN.prior
end

-- The learned estimate, shrunk toward the prior, and how many samples it has; a measured gain stands as it is.
local function estimate(cvar)
	local smart = cfg()
	local g = smart and smart.gains[cvar]
	if type(g) == "table" and g.measured and tonumber(g.ema) then return g.ema, tonumber(g.n) or LEARN.measuredN end
	local p = prior(cvar)
	local n = g and tonumber(g.n) or 0
	if n <= 0 then return p, 0 end
	return (n * g.ema + LEARN.shrink * p) / (n + LEARN.shrink), n
end

-- One sample from a probe or an A/B/A test, clamped to 0 .. 2.5x the prior. A measured gain is not moved by them.
local function feed(cvar, gain, weight)
	local smart = cfg()
	if not (smart and cvar and gain) or (type(smart.gains[cvar]) == "table" and smart.gains[cvar].measured) then return end
	gain, weight = clamp(gain, 0, prior(cvar) * LEARN.capTimes), weight or 1
	local g = smart.gains[cvar]
	if not g then
		smart.gains[cvar] = { ema = gain, n = weight }
	else
		g.ema, g.n = (g.n or 0) > 0 and ema(g.ema, gain, LEARN.alpha * weight) or gain, (g.n or 0) + weight
	end
	ladder.dirty = true
	if ns.debug then ns.debug("smart learned %s %.1f%%", cvar, gain) end
end

-- Ladder ----------------------------------------------------------------------------------------------------------

-- The knob values the rung walk starts from: the profile in force (Apply.Target hands them to Adjust), else the
-- profile Location picks, else the knobs as they are now.
local function baseValues()
	if baseVals then return baseVals end
	local vals = {}
	local Profiles, Location = ns.Profiles, ns.Location
	if Profiles and Profiles.Effective and Location and Location.ProfileFor then
		local ok, eff = pcall(function() return Profiles.Effective(Location.ProfileFor(Location.Current and Location.Current() or nil)) end)
		if ok and type(eff) == "table" then
			for cvar, v in pairs(eff) do vals[cvar] = tonumber(v) end
		end
	end
	for _, entry in ipairs(ns.Catalog.LIST) do
		if isKnob(entry) and vals[entry.cvar] == nil then vals[entry.cvar] = current(entry.cvar) end
	end
	baseVals = vals
	return vals
end

local function zoneCpu()
	local smart = cfg()
	local a = area or (smart and areaKey and smart.areas[areaKey])
	return type(a) == "table" and recent(a.cpu)
end

-- The game's separate Raid and Battleground graphics set is the one in use here (the engine tells).
function ladder.raidSet()
	local Apply = ns.Apply
	if not (Apply and Apply.RaidSet) then return false end
	local ok, on = pcall(Apply.RaidSet)
	return ok and on == true
end

-- false only when the game says this machine cannot take the value (Engine's Catalog.Supported).
function ladder.supported(cvar, value)
	local Catalog = ns.Catalog
	if not Catalog.Supported then return true end
	local ok, yes = pcall(Catalog.Supported, cvar, value)
	return not (ok and yes == false)
end

-- The settings the player locked in the profile in use (Engine's Profiles.Locks): never a rung on any track.
function ladder.locks()
	local Profiles, Location = ns.Profiles, ns.Location
	if not (Profiles and Profiles.Locks and Location and Location.ProfileFor) then return {} end
	local ok, locks = pcall(function()
		return Profiles.Locks(Location.ProfileFor(Location.Current and Location.Current() or nil))
	end)
	return ok and type(locks) == "table" and locks or {}
end

local function buildLadder()
	local Catalog = ns.Catalog
	local m, raid, floor = activeMode(), currentLocKey() == "raid", scaleFloor()
	local raidSet, locked = ladder.raidSet(), ladder.locks()
	ladder.locked = locked
	local base = baseValues()
	local v = {}
	for cvar, value in pairs(base) do v[cvar] = value end
	local rungs, ups, bonus = {}, {}, {}
	local smart = cfg()
	local gains, measured = smart and smart.gains or {}, false
	for _, g in pairs(gains) do if type(g) == "table" and g.measured then measured = true end end
	local function measuredGain(cvar)
		local g = measured and gains[cvar]
		return type(g) == "table" and g.measured and tonumber(g.ema) or nil
	end
	-- pin: keeps its place at the front when measured gains order the rest. A value this machine does not support is
	-- passed over: the next step of that knob starts from the last value it supports.
	local skipped = {}
	local function add(list, cvar, to, pin)
		if not ladder.supported(cvar, to) then
			skipped[cvar], v[cvar] = skipped[cvar] or v[cvar], to
			return
		end
		list[#list + 1] = { cvar = cvar, from = skipped[cvar] or v[cvar], to = to, pin = pin }
		skipped[cvar], v[cvar] = nil, to
	end
	local function run(e, pin)
		local cvar = e.cvar
		local entry = Catalog.Get(cvar)
		if not (isKnob(entry) and v[cvar] ~= nil) or (raidSet and not TRACKS.raidSet[cvar]) or locked[cvar] then return end
		if cvar == SCALE then
			local stop = e.stop == "floor" and floor or math.max(e.stop, floor)
			while v[cvar] > stop + HALF do add(rungs, cvar, round2(math.max(stop, v[cvar] - SCALE_STEP)), e.front) end
			return
		end
		if e.scaled and not (v[SCALE] and v[SCALE] < SCALE_MAX - HALF) then return end
		local lowest = (cvar == LIGHT and m.lightMin) or (raid and e.raidMin) or e.stop or entry.min
		for _ = 1, e.n or (e.stop and 99) or 1 do
			local nextValue = Catalog.Step(cvar, v[cvar], -1)
			if not nextValue or nextValue < lowest - 1e-9 then return end
			add(rungs, cvar, nextValue, pin)
		end
	end
	-- A profile above native: that part goes first under load.
	if v[SCALE] and v[SCALE] > SCALE_MAX + HALF and isKnob(Catalog.Get(SCALE)) and not locked[SCALE] then
		while v[SCALE] > SCALE_MAX + HALF do add(rungs, SCALE, round2(math.max(SCALE_MAX, v[SCALE] - SCALE_STEP)), true) end
	end
	local cpuFirst = m.cpuFirst or zoneCpu()
	if cpuFirst then for _, e in ipairs(TRACKS.cpu) do run(e, true) end end
	for _, e in ipairs(TRACKS.down) do run(e) end
	if not cpuFirst then for _, e in ipairs(TRACKS.cpu) do run(e) end end
	for _, cvar in ipairs(TRACKS.free) do
		local gain = measuredGain(cvar)
		if gain and gain >= MEASURE.notFree then run({ cvar = cvar, n = MEASURE.notFreeSteps }) end
	end
	if measured then
		-- This machine's gains per visual point order the unpinned rungs; one knob's rungs keep their order.
		local keyed = {}
		for i, r in ipairs(rungs) do keyed[i] = { r = r, i = i, k = r.pin and math.huge or estimate(r.cvar) / (Catalog.Get(r.cvar).visual or 1) } end
		table.sort(keyed, function(x, y)
			if x.k ~= y.k then return x.k > y.k end
			return x.i < y.i
		end)
		for i, x in ipairs(keyed) do rungs[i] = x.r end
	else
		-- Learned gains only swap neighbours, and only with 8 samples each and a 50% difference.
		for i = 1, #rungs - 1 do
			local a, b = rungs[i], rungs[i + 1]
			if a.cvar ~= b.cvar then
				local ga, na = estimate(a.cvar)
				local gb, nb = estimate(b.cvar)
				if na >= LEARN.reorderN and nb >= LEARN.reorderN and gb > ga * LEARN.reorderBy then rungs[i], rungs[i + 1] = b, a end
			end
		end
	end
	if m.battery then return rungs, ups, bonus end
	-- Above the profile, the costly knobs (probes at the ceiling): render scale to full, then SSAO, compute, lighting,
	-- soft shadows last.
	for cvar, value in pairs(base) do v[cvar], skipped[cvar] = value, nil end
	local top = scaleTop()
	local function scaleUp(to)
		while v[SCALE] < to - HALF do add(ups, SCALE, round2(math.min(to, v[SCALE] + SCALE_STEP))) end
	end
	for _, cvar in ipairs(TRACKS.up) do
		local entry = Catalog.Get(cvar)
		if isKnob(entry) and v[cvar] ~= nil and not (raidSet and not TRACKS.raidSet[cvar]) and not locked[cvar] then
			if cvar == SCALE then
				scaleUp(math.min(SCALE_MAX, top))
			else
				while true do
					local nextValue = Catalog.Step(cvar, v[cvar], 1)
					if not nextValue then break end
					add(ups, cvar, nextValue)
				end
			end
		end
	end
	-- Above native, last: up to the player's maximum.
	if isKnob(Catalog.Get(SCALE)) and v[SCALE] ~= nil and not locked[SCALE] then scaleUp(top) end
	-- The free track: each zero-gain knob at its top, moved as one batch.
	for _, cvar in ipairs(TRACKS.free) do
		local entry, gain = Catalog.Get(cvar), measuredGain(cvar)
		local free = not (raidSet or locked[cvar] or (gain and gain >= MEASURE.notFree))
		if free and isKnob(entry) and base[cvar] ~= nil and entry.max and base[cvar] < entry.max - 1e-6 and ladder.supported(cvar, entry.max) then bonus[#bonus + 1] = { cvar = cvar, from = base[cvar], to = entry.max } end
	end
	return rungs, ups, bonus
end

local function theLadder()
	if not ladder.dirty then return ladder.rungs, ladder.ups, ladder.bonus end
	ladder.rungs, ladder.ups, ladder.bonus = buildLadder()
	ladder.dirty = false
	local h = #ladder.rungs
	for _, list in ipairs({ ladder.rungs, ladder.ups }) do
		for _, r in ipairs(list) do
			local key = r.cvar .. r.to
			for i = 1, #key do h = (h * 31 + key:byte(i)) % 2147483647 end
		end
	end
	ladder.order = h
	return ladder.rungs, ladder.ups, ladder.bonus
end

-- A zone's positions count rungs into the ladder they were taken in (its order, a hash). A ladder in another order
-- (a measurement, the CPU flag, the goal, the raid set, the render scale range) would read them as other settings:
-- they go, and the zone learns again. Before any zone's position is read or written.
function ladder.fits(a)
	if type(a) ~= "table" then return end
	theLadder()
	if a.order == ladder.order then return end
	if a.order then a.pos, a.fightPos, a.fightAt, a.bossPos, a.best, a.bestAt, a.settledFps = nil, nil, nil, nil, nil, nil, nil end
	if a.order then a.fightCheck, a.fightGive = nil, nil end
	a.order = ladder.order
end

local function dirtyLadder(newBase)
	ladder.dirty = true
	if newBase then baseVals = nil end
end

-- Half a step of the knob, as Catalog.Same.
local function tol(cvar)
	local entry = ns.Catalog and ns.Catalog.Get and ns.Catalog.Get(cvar)
	return entry and entry.step and entry.step / 2 or 1e-6
end

local function same(cvar, a, b) return a and b and math.abs(a - b) < tol(cvar) end

-- A rung is taken when its knob is at or under the rung's value (rungs of one knob go down in order); an up step when
-- its knob is at or over it.
local function rungTaken(r)
	local v = current(r.cvar)
	return v ~= nil and v < r.to + tol(r.cvar)
end

local function upTaken(r)
	local v = current(r.cvar)
	return v ~= nil and v > r.to - tol(r.cvar)
end

local function rungOk(r) return usable(r.cvar) end

-- The cost track's position: rungs taken down (positive) or costly steps taken up (negative).
local function posNow()
	local rungs, ups = theLadder()
	local down, up = 0, 0
	for _, r in ipairs(rungs) do if rungTaken(r) then down = down + 1 end end
	if down > 0 then return down end
	for _, r in ipairs(ups) do if upTaken(r) then up = up + 1 end end
	return -up
end

-- The free track: up when every zero-gain knob is at its top; any raised above the profile can come down.
local function freeOn()
	local _, _, bonus = theLadder()
	for _, r in ipairs(bonus) do if not upTaken(r) then return false end end
	return #bonus > 0
end

local function freeAny()
	local _, _, bonus = theLadder()
	for _, r in ipairs(bonus) do
		local v = current(r.cvar)
		if v and v > r.from + tol(r.cvar) then return true end
	end
	return false
end

-- Next step down on the cost track: undo the last costly raise, else the first rung not taken. -> cvar, from, to
local function pickLower()
	local rungs, ups = theLadder()
	for i = #ups, 1, -1 do
		local r = ups[i]
		if upTaken(r) and rungOk(r) then return r.cvar, current(r.cvar), r.from end
	end
	for _, r in ipairs(rungs) do
		if not rungTaken(r) and rungOk(r) then return r.cvar, current(r.cvar), r.to end
	end
	return nil
end

-- Next step up on the cost track: undo the last rung taken, else (above allowed) the next costly raise.
local function pickRaise(above)
	local rungs, ups = theLadder()
	for i = #rungs, 1, -1 do
		local r = rungs[i]
		if rungTaken(r) and rungOk(r) then return r.cvar, current(r.cvar), r.from end
	end
	if not above then return nil end
	for _, r in ipairs(ups) do
		if not upTaken(r) and rungOk(r) then return r.cvar, current(r.cvar), r.to end
	end
	return nil
end

-- Knob values at cost position pos with the free track up or not (for Adjust and zone entry).
local function valuesAt(pos, free, into)
	local rungs, ups, bonus = theLadder()
	for cvar, value in pairs(baseValues()) do
		if isKnob(ns.Catalog.Get(cvar)) then into[cvar] = value end
	end
	if pos > 0 then
		for i = 1, math.min(pos, #rungs) do into[rungs[i].cvar] = rungs[i].to end
	elseif pos < 0 then
		for i = 1, math.min(-pos, #ups) do into[ups[i].cvar] = ups[i].to end
	end
	if free then
		for _, r in ipairs(bonus) do into[r.cvar] = r.to end
	end
	return into
end

-- Zones -----------------------------------------------------------------------------------------------------------

local function evict(areas)
	local count, oldKey, oldT = 0, nil, nil
	for key, a in pairs(areas) do
		count = count + 1
		local t = type(a) == "table" and tonumber(a.t) or 0
		if not oldT or t < oldT then oldKey, oldT = key, t end
	end
	if count < AREA.cap then return end
	areas[oldKey] = nil
	return evict(areas)
end

-- The zone key: the map/instance, or map/subzone once that subzone proved different.
local function computeArea()
	local key = currentLocKey()
	if not key then return nil end
	local base, sub = locOverride or key, gameText(GetSubZoneText)
	local zone = gameText(GetRealZoneText)
	if zone == "" then zone = zoneName or key end
	local smart = cfg()
	local z = smart and smart.areas[base]
	local subs = type(z) == "table" and type(z.subs) == "table" and z.subs
	local s = sub ~= "" and subs and subs[sub]
	if type(s) == "table" and s.split then return base .. "/" .. sub, sub == zone and zone or (zone .. AREA.sep .. sub) end
	return base, zone
end

-- A zone's remembered position: a cut position older than 6 hours is stale (the load it answered is gone); a zone
-- never visited starts at the profile, with the free track as it is (it costs nothing, and moving it stutters).
-- Moving, flying or on a taxi as the game tells it (each guarded; the moving events count too).
function calm.still(t)
	local moving = calm.moving
	if GetUnitSpeed then
		local ok, speed = pcall(GetUnitSpeed, "player")
		speed = ok and tonumber(plain(speed))
		if speed and speed > 0 then moving = true end
	end
	local okFly, flying, okTaxi, taxi = false, nil, false, nil
	if IsFlying then okFly, flying = pcall(IsFlying, "player") end
	if UnitOnTaxi then okTaxi, taxi = pcall(UnitOnTaxi, "player") end
	if (okFly and plain(flying)) or (okTaxi and plain(taxi)) then moving = true end
	if moving then calm.movedAt = t end
	return t - (calm.movedAt or -math.huge) >= CALM.still
end

-- -> true when a raise may go now; while one waits State().calm is true.
function calm.mayRaise(t)
	if not calm.waitAt or t - calm.waitAt > CALM.askGap then calm.waitSince = t end
	if calm.still(t) or t - calm.waitSince >= CALM.waitMax then
		calm.waitSince, calm.waitAt = nil, nil
		return true
	end
	calm.waitAt = t
	return false
end

-- The zone's noise (the spread of its "before" windows) and whether a gain in % is within it.
function calm.noteSpread(n)
	local a, d = areaEntry(), sampler.split(n)
	if a and d then a.spread = ema(tonumber(a.spread), d, LEARN.alpha) end
end

function calm.noise()
	local a = areaEntry()
	return (a and tonumber(a.spread) or 0) * LEARN.noiseTimes
end

function calm.unsure(gain) return math.abs(gain) < calm.noise() * 100 end

-- In or just after a loading screen: Location may announce the place before or after this file hears
-- PLAYER_ENTERING_WORLD.
function calm.screen() return loading or now() - calm.enteredAt < MEASURE.quiet end

-- Behind a loading screen (deep) the zone's fight position applies when it is deeper. -> position, free track up.
local function zonePos(a, deep)
	ladder.fits(a)
	local pos = type(a) == "table" and tonumber(a.pos)
	local fightPos = deep and type(a) == "table" and recent(a.fightAt) and tonumber(a.fightPos)
	if not pos then return fightPos or nil, fightPos and a.free end
	if pos > 0 and time() - (tonumber(a.posAt) or tonumber(a.t) or 0) > PROBE.cutForget then pos = 0 end
	return fightPos and math.max(pos, fightPos) or pos, a.free
end

function areaEntry()
	if area then return area end
	local smart = cfg()
	if not (smart and areaKey) then return nil end
	area = smart.areas[areaKey]
	if area then return area end
	evict(smart.areas)
	area = { name = areaName, locKey = currentLocKey(), seconds = 0, below = 0, t = time() }
	smart.areas[areaKey] = area
	return area
end

-- Lag history (Areas, suggestions) and the subzone split check.
local function updateArea(fps, goal)
	local a = areaEntry()
	if not a then return end
	a.fps, a.minFps = ema(a.fps, fps, AREA.alpha), math.min(a.minFps or fps, fps)
	a.seconds = (a.seconds or 0) + 1
	if ringValid[slot(bucketNo)] == 1 then a.slowN, a.slowS = (a.slowN or 0) + sampler.slowLast, (a.slowS or 0) + 1 end
	if fps < goal * LOWER_AT then a.below = (a.below or 0) + 1 end
	if inCombat() then a.combatFps, a.combatAt = ema(a.combatFps, fps, AREA.alpha), time() else a.calmFps = ema(a.calmFps, fps, AREA.alpha) end
	a.t = time()
	if areaKey ~= (locOverride or locKey) or inCombat() then return end
	-- Each part of the zone ("" = no subzone) keeps its own fps; one 15% off the rest of the zone becomes a zone.
	local sub = gameText(GetSubZoneText)
	if type(a.subs) ~= "table" then a.subs = {} end
	local s = a.subs[sub]
	if not s then
		s = { n = 0 }
		a.subs[sub] = s
	end
	s.fps, s.n = ema(s.fps, fps, AREA.alpha), s.n + 1
	if sub == "" or s.split or s.n < AREA.subMin then return end
	local sum, n = 0, 0
	for other, o in pairs(a.subs) do
		if other ~= sub and type(o) == "table" and o.fps and (o.n or 0) >= AREA.subMin / 6 then sum, n = sum + o.fps * o.n, n + o.n end
	end
	if n > 0 and math.abs(s.fps - sum / n) > (sum / n) * AREA.split then s.split = true end
end

local function rememberPos(a)
	a = a or areaEntry()
	ladder.fits(a)
	if a then a.pos, a.free, a.posAt = posNow(), freeOn(), time() end
end

-- Writes ----------------------------------------------------------------------------------------------------------

-- One write through Apply. Held in combat by Apply ("combat"), which is not a failure.
-- FidelityFX sharpness follows Smart's render scale: one 0.1 step sharper (lower; the game's menu shows it reversed)
-- per 10% under the profile's scale (at most full), down to 0; the profile's own value at the profile's scale. Not
-- with Point resampling. -> value or nil.
ladder.sharp = "ResampleSharpness"
function ladder.sharpFor(scale, quality, base, top)
	scale, quality, base, top = tonumber(scale), tonumber(quality), tonumber(base), math.min(tonumber(top) or SCALE_MAX, SCALE_MAX)
	if not (scale and base) or not (ns.Catalog and ns.Catalog.Get and ns.Catalog.Get(ladder.sharp)) then return nil end
	if scale >= top - HALF or quality == 0 then return base end
	return math.max(0, math.floor((base - math.floor((top - scale) * 10 + 1e-6) * 0.1) * 10 + 0.5) / 10)
end

local function put(cvar, to, reason)
	local Apply = ns.Apply
	if not (Apply and Apply.Write) then return false end
	local ok, written, why = pcall(Apply.Write, cvar, to, reason)
	if ok and written and cvar == SCALE and not ladder.locks()[ladder.sharp] then
		local original = type(ns.db) == "table" and type(ns.db.original) == "table" and ns.db.original[ladder.sharp]
		local base = baseValues()
		local want = ladder.sharpFor(to, current("ResampleQuality"), base[ladder.sharp] or original, base[SCALE])
		local v = current(ladder.sharp)
		if want and v and math.abs(v - want) > 0.05 then pcall(Apply.Write, ladder.sharp, want, reason) end
	end
	if ok and written then return true end
	if not (ok and why == "combat") then failed[cvar] = true end
	return false
end

-- One knob write as a decision of smart mode.
local function write(cvar, from, to)
	if not put(cvar, to, "smart mode (" .. activeMode().name .. ")") then return false end
	markQuiet()
	local last = state.last
	last.cvar, last.from, last.to, last.t = cvar, from, to, time()
	return true
end

local function budgetUsed(t)
	local used = 0
	for i = 1, #changeT do
		if t - changeT[i] < CALM.budgetWindow then used = used + changeW[i] end
	end
	return used
end

local function hitchyIn(list)
	for _, c in ipairs(list) do if TRACKS.hitchy[c.cvar] then return true end end
	return false
end

-- Whether a raise or probe batch may go now: the pace's budget per 10 min (a batch costs 1, 2 with a stutter in it).
-- Cuts are never held back by the budget, only by the dwell and the 20 s between stutters.
local function canSpend(list, m, t)
	local hitchy = hitchyIn(list)
	if hitchy and t - calm.lastHitchy < CALM.hitchGap then return false end
	return budgetUsed(t) + (hitchy and 2 or 1) <= m.budget
end

local function spend(list, t)
	local hitchy = hitchyIn(list)
	changeNo = changeNo + 1
	local i = (changeNo - 1) % #changeT + 1
	changeT[i], changeW[i] = t, hitchy and 2 or 1
	if hitchy then calm.lastHitchy = t end
	calm.lastChange = t
end

-- One batch as a decision: every knob written once (its last value in the list), then remembered as the position.
local function writeBatch(list, t)
	local final, n, want = {}, 0, ladder.snap()
	for _, c in ipairs(list) do final[c.cvar] = c.to end
	for _, c in ipairs(list) do
		local to = final[c.cvar]
		if to ~= nil then
			final[c.cvar] = nil
			local from = current(c.cvar)
			if not same(c.cvar, from, to) then
				if write(c.cvar, from, to) then n, want[c.cvar] = n + 1, to else want[c.cvar] = nil end
			end
		end
	end
	if n == 0 then return 0 end
	ladder.cascade(want, list)
	spend(list, t)
	validFrom = bucketNo
	rememberPos()
	notify()
	return n
end

-- The game's graphics presets may move other settings when one is written (a cascade). Every ladder knob is read
-- back after a batch with a graphics* write; one off Smart's value is logged, and rewritten once the cascade is
-- confirmed in game (cascadeFix). Ladder knobs are never heavy.
function ladder.snap()
	local out = {}
	for _, list in ipairs({ theLadder() }) do
		for _, r in ipairs(list) do out[r.cvar] = current(r.cvar) end
	end
	return out
end

function ladder.cascade(want, list)
	local hit = false
	for _, c in ipairs(list) do if c.cvar:find("^graphics") then hit = true end end
	if not hit then return end
	for cvar, v in pairs(want) do
		local now = current(cvar)
		if now and not same(cvar, now, v) then
			if ns.debug then ns.debug("smart cascade moved %s %s -> %s", cvar, tostring(v), tostring(now)) end
			if ladder.cascadeFix then put(cvar, v, "smart mode (" .. activeMode().name .. ")") end
		end
	end
end

-- A zone the player left within the last 10 minutes (not behind a loading screen).
function ladder.revisit(a)
	return type(a) == "table" and not calm.screen() and time() - (tonumber(a.leftAt) or -math.huge) < CALM.revisit
end

-- The settings in force already match these values within one render scale rung, nothing else differing.
function ladder.near(want)
	for cvar, value in pairs(want) do
		local v = current(cvar)
		local close = v ~= nil and cvar == SCALE and math.abs(v - value) <= SCALE_STEP + 1e-6 and not (activeMode().battery and v > baseValues()[SCALE] + HALF)
		if v ~= nil and usable(cvar) and not same(cvar, v, value) and not close then return false end
	end
	return true
end

-- A zone's position in one batch (zone entry): outside the budget, one stutter for all of it. Without a loading screen
-- the raises in it wait for a calm moment (calm.held, written by decide).
local function applyPos(pos, free, cutsOnly)
	local want = valuesAt(pos, free, {})
	if ladder.near(want) then return 0 end
	local n, t = 0, now()
	local wait = not calm.screen() and not calm.still(t)
	calm.held = nil
	for cvar, value in pairs(want) do
		local v = current(cvar)
		if usable(cvar) and v ~= nil and not same(cvar, v, value) and not (cutsOnly and value > v) then
			if wait and value > v then
				calm.held = { pos = pos, free = free }
			elseif write(cvar, v, value) then
				n = n + 1
			end
		end
	end
	if calm.held then calm.mayRaise(t) end
	if n == 0 then return 0 end
	calm.lastChange, preUntil, pauseUntil, validFrom = t, t + PRE_HOLD, t + WARMUP, bucketNo
	state.status = "pre-adjusted"
	notify()
	return n
end

local function canAct() return Smart.Enabled() and not loading and ns.Catalog and ns.Catalog.LIST and ns.Apply end

-- The Smooth pace decides only in the window seconds after a zone's warm-up (it waits out the warm-up first).
function openRegion()
	local m, t = activeMode(), now()
	calm.regionUntil, calm.lowFor = t + WARMUP + (m.window or 0), 0
	if m.regionOnly and Smart.Enabled() then pauseUntil = math.max(pauseUntil, t + WARMUP) end
end

-- Outside its window the Smooth pace holds. After 30 s under 80% of the goal it raises one notice for the zone
-- (the FSG_SUGGEST kind) instead of changing anything.
local function holdRegion(goal)
	setStatus("holding")
	calm.lowFor = ringFps[slot(bucketNo)] < goal * NOTICE.smoothLow and calm.lowFor + 1 or 0
	if calm.lowFor < NOTICE.smoothAfter or not areaKey or asked[areaKey] then return end
	asked[areaKey] = true
	local med = window(RING)
	offer({ key = areaKey, name = areaName, locKey = currentLocKey(), overrideKey = locOverride, avg = math.floor((med or 0) + 0.5), goal = goal })
end

-- A new zone: its remembered position (or the location type's typical one) in one batch, then a warm-up.
local function enterArea()
	local key, name = computeArea()
	if not key or key == areaKey then return false end
	local smart, left = cfg(), areaEntry()
	if left then left.leftAt = time() end
	areaKey, areaName, area = key, name, nil
	probe.active, learnStep.active, calm.veto, calm.wipe, calm.held = false, false, nil, nil, nil
	calm.driftN, calm.cutHere = 0, false
	validFrom = bucketNo
	markQuiet()
	openRegion()
	watchSeconds, watchBelow, watchSum = 0, 0, 0
	if held and held.key ~= key then asked[held.key], held = nil, nil end
	areaInfo.key, areaInfo.name = key, name
	dirtyLadder()
	if not canAct() or inCombat() or elsewhere() then return false end
	local deep = calm.screen()
	local pos, free = zonePos(smart.areas[key], deep)
	if not pos then pos, free = zonePos(key:match("^(.-)/") and smart.areas[key:match("^(.-)/")], deep) end
	if not pos then pos, free = 0, freeOn() end
	local cutsOnly = ladder.revisit(smart.areas[key])
	if cutsOnly then calm.settleUntil = math.max(calm.settleUntil, now() + CALM.revisitHold) end
	local n = applyPos(pos, free, cutsOnly)
	local a = areaEntry()
	if a and a.pos == nil then a.pos, a.free = pos, free end
	if n == 0 then pauseUntil = math.max(pauseUntil, now() + WARMUP) end
	return n > 0
end

-- Decide ----------------------------------------------------------------------------------------------------------

-- A sustained-load cut expected to gain 4% or more that gained under 2% is undone; the second such in a zone makes its
-- fps the zone's limit for a day. One rung is also half a sample, and render scale rungs set the CPU flag.
local function finishStep(after)
	learnStep.active = false
	local before, list, expect = learnStep.before, learnStep.list, learnStep.expect
	if not (before and before > 0) then return end
	local gain = (after - before) / before * 100
	-- The load changed while it was pending (fps fell, or rose far past what the cut can give): not judged.
	if after < before * (1 - PROBE.regime) or gain > math.max(PROBE.regime * 100, expect * LEARN.capTimes) then return end
	local a, only = areaEntry(), #list == 1 and list[1].cvar
	if calm.unsure(gain) then return end
	if a and only == SCALE then
		if gain > LEARN.cpuHigh then
			a.cpu, a.cpuLow = nil, 0
		elseif gain < LEARN.cpuLow then
			a.cpuLow = (a.cpuLow or 0) + 1
			if a.cpuLow >= LEARN.cpuTests then a.cpu = time() end
		end
		dirtyLadder()
	end
	if a and expect >= MEASURE.judge and gain < MEASURE.noGain then
		local back = {}
		for i = #list, 1, -1 do back[#back + 1] = { cvar = list[i].cvar, from = list[i].to, to = list[i].from } end
		writeBatch(back, now())
		a.noGain = (a.noGain or 0) + 1
		-- Under the raid set the other settings change nothing: no zone limit is learned from it.
		if a.noGain >= MEASURE.noGainCuts and not ladder.raidSet() then
			a.ceiling, a.noGain = { fps = before, t = time() }, nil
			local cand = candidate()
			if cand and math.abs(before - cand) <= cand * MEASURE.limitNear then confirmCeiling() end
		end
		if ns.debug then ns.debug("smart cut gained %.1f%%, undone", gain) end
		return
	end
	if a and gain >= MEASURE.noGain then a.noGain = nil end
	if only then feed(only, gain, LEARN.stepWeight) end
end

-- The next n cost-track rungs down, worked out on simulated values; with need (a % to cover) it stops once the summed
-- estimates reach it. A stutter rung that may not go yet ends the list.
local function nextCuts(n, need, t)
	local list, sum = {}, 0
	for _ = 1, n do
		local cvar, from, to = pickLower()
		if not cvar then break end
		if TRACKS.hitchy[cvar] and t - calm.lastHitchy < CALM.hitchGap then break end
		list[#list + 1] = { cvar = cvar, from = from, to = to }
		shadow[cvar] = to
		sum = sum + estimate(cvar)
		if not need or sum >= need then break end
	end
	for k in pairs(shadow) do shadow[k] = nil end
	return list
end

-- With headroom (not at a ceiling): up to 4 rungs back whose estimated costs fit under it (at least one).
local function nextRaises(room)
	local list, sum = {}, 0
	for _ = 1, PROBE.batchMax do
		local cvar, from, to = pickRaise(false)
		if not cvar then break end
		local cost = estimate(cvar)
		if #list > 0 and sum + cost > room then break end
		list[#list + 1] = { cvar = cvar, from = from, to = to }
		shadow[cvar], sum = to, sum + cost
	end
	for k in pairs(shadow) do shadow[k] = nil end
	return list
end

-- Fight memory: the median of a fight of 15 s or more. Under the lowering line the zone's fight position becomes the
-- position now plus the rungs whose estimates cover the gap (only CPU rungs in a CPU-bound zone); a fight still 3% over
-- the goal without the last rung's estimated gain gives that rung back (with less, every other fight would be slow).
-- Nothing is written here: the batch waits for the warm-up after the fight.
function fight.learn()
	local n = fight.n
	local a = n >= NOTICE.fightLong and areaEntry()
	if not a then return end
	local want, seen, med = math.ceil(n / 2), 0, 0
	for b = 1, HIST_BINS do
		seen = seen + fight.hist[b]
		if seen >= want then
			med = b / MEASURE.binsPerFps
			break
		end
	end
	if fight.boss then return fight.learnBoss(a, med) end
	if type(a.fights) ~= "table" then a.fights = {} end
	table.insert(a.fights, 1, med)
	a.fights[NOTICE.fightKeep + 1] = nil
	ladder.fits(a)
	if not recent(a.fightAt) then a.fightPos = nil end
	local goal, fightPos = goalAndCap(), tonumber(a.fightPos)
	local rungs, ups = theLadder()
	local last = fightPos and (fightPos > 0 and rungs[fightPos] or ups[1 - fightPos])
	local check, at = a.fightCheck, posNow()
	if type(check) == "table" and at >= (tonumber(check.pos) or math.huge) then
		check.n, check.best = (check.n or 0) + 1, math.max(tonumber(check.best) or 0, med)
		if check.best >= (tonumber(check.med) or 0) * (1 + (tonumber(check.bar) or NOTICE.fightHelpMin) / 100) then
			a.fightCheck = nil
		elseif check.n >= NOTICE.fightChecks then
			return fight.giveBack(a, check)
		else
			return
		end
	end
	if med < goal * activeMode().lowerAt then
		local base, cpu, steps = baseValues(), zoneCpu() or recent(a.fightCpu), 0
		for _, c in ipairs(nextCuts(NOTICE.fightDeepen, (goal / med - 1) * 100, math.huge)) do
			if cpu and not TRACKS.cpuSet[c.cvar] and c.to < (base[c.cvar] or c.to) - tol(c.cvar) then break end
			steps = steps + 1
		end
		local new = math.max(fightPos or -math.huge, at + steps)
		if new > (fightPos or -math.huge) and steps > 0 then
			local gain = 0
			for i = math.max(at, fightPos or at) + 1, new do gain = gain + (rungs[i] and estimate(rungs[i].cvar) or 0) end
			local bar = math.max(NOTICE.fightHelpMin, gain * NOTICE.fightHelpShare)
			a.fightCheck = { med = med, pos = new, at = at, old = fightPos, bar = bar }
		end
		a.fightPos, a.fightAt = new, time()
	elseif fightPos and med * (1 - (last and estimate(last.cvar) or 0) / 100) >= goal * PROBE.keepHeadroom then
		a.fightPos, a.fightAt = fightPos - 1, time()
	end
	if ns.debug then ns.debug("smart fight %.1f fps, fight position %s", med, tostring(a.fightPos)) end
end

function fight.learnBoss(a, med)
	ladder.fits(a)
	if type(a.bossFights) ~= "table" then a.bossFights = {} end
	table.insert(a.bossFights, 1, med)
	a.bossFights[NOTICE.fightKeep + 1] = nil
	local goal, bossPos = goalAndCap(), recent(a.bossAt) and tonumber(a.bossPos)
	if med < goal * activeMode().lowerAt then
		local steps = #nextCuts(NOTICE.fightDeepen, (goal / med - 1) * 100, math.huge)
		a.bossPos, a.bossAt = math.max(bossPos or -math.huge, posNow() + steps), time()
	elseif bossPos and med >= goal * PROBE.keepHeadroom then
		a.bossPos, a.bossAt = bossPos - 1, time()
	end
	if ns.debug then ns.debug("smart boss fight %.1f fps, boss position %s", med, tostring(a.bossPos)) end
end

-- Another addon keeps writing graphics settings (Apply counts them for 10 minutes): Smart waits, said once a session.
function ladder.rival()
	local Apply = ns.Apply
	if not (Apply and Apply.OutsideWrites) then return false end
	local ok, o = pcall(Apply.OutsideWrites)
	if not (ok and type(o) == "table" and (tonumber(plain(o.count)) or 0) >= CALM.rivalAt) then return false end
	if not calm.rivalSaid and ns.log then ns.log("Forever Smart Graphics: another addon keeps changing graphics settings, so Smart mode is paused. It goes on 10 minutes after the changes stop.") end
	calm.rivalSaid = true
	return true
end

-- Where the batch after a fight goes: the trash fight position, or after a wipe here the boss one when deeper.
function fight.posFor(a)
	if type(a) ~= "table" then return nil end
	local p, w = recent(a.fightAt) and tonumber(a.fightPos) or nil, calm.wipe
	local b = w and w.key == areaKey and now() - w.at < NOTICE.wipeFor and recent(a.bossAt) and tonumber(a.bossPos)
	if b and (not p or b > p) then return b end
	return p
end

-- The deepening did not help: its non-CPU rungs go back (the batch after the fight writes it) and for a day only CPU
-- rungs deepen this zone's fights.
function fight.giveBack(a, check)
	local rungs, at, keep = theLadder(), tonumber(check.at) or 0, 0
	for i = at + 1, tonumber(check.pos) or at do
		local r = rungs[i]
		if not (r and TRACKS.cpuSet[r.cvar]) then break end
		keep = keep + 1
	end
	a.fightCheck, a.fightCpu, a.fightGive = nil, time(), at + keep
	a.fightPos = keep > 0 and at + keep or check.old
	if ns.debug then ns.debug("smart fight cut did not help, back to %d", at + keep) end
end

-- The free track back to the profile (or up to the top) in one batch.
local function freeBatch(up)
	local _, _, bonus = theLadder()
	local list = {}
	for _, r in ipairs(bonus) do
		local v = current(r.cvar)
		local to = up and r.to or r.from
		if v and rungOk(r) and not same(r.cvar, v, to) then list[#list + 1] = { cvar = r.cvar, from = v, to = to } end
	end
	return list
end

-- A probe: a batch judged on the next 8 valid seconds. kind "cost" (one rung up), "free" (the free track up) or "drop"
-- (the free track down at the cost floor). scale: render scale only; double: more than one rung of it.
local function startProbe(kind, list, med, atCeil, t)
	calm.noteSpread(activeMode().lowerN)
	if writeBatch(list, t) == 0 then return false end
	local scale = kind == "cost"
	for _, c in ipairs(list) do if c.cvar ~= SCALE then scale = false end end
	probe.active, probe.kind, probe.list, probe.before, probe.atCeil, probe.back = true, kind, list, med, atCeil, false
	probe.scale, probe.double = scale, scale and #list > 1
	-- A free batch is also judged on stutter, over the minute after it against the minute before.
	if kind == "free" then calm.veto = { list = list, from = bucketNo, before = (sampler.slowRate(-math.huge, 60)) } end
	probe.ceil = atCeil and candidate() or med
	learnStep.active = false
	setStatus(kind == "drop" and "lowering" or "raising (testing)")
	return true
end

-- Cut while short: one rung, or (over 10% short) one batch of up to 4 covering the gap.
-- The budget never holds a cut back. At the cost floor the free track drops in one batch; first, in a zone flagged
-- CPU-bound or where a render scale cut gained under 2% (on a GPU-bound scene it would gain nothing and come back).
local function lower(m, med, goal, t)
	calm.noteSpread(m.lowerN)
	local a = areaEntry()
	if a then
		a.best, a.settledFps, a.scaleRun = nil, nil, nil
		-- A cut within 3 min of a kept raise is a flap: raises here wait (once per flap).
		if a.lastRaise and time() - a.lastRaise < CALM.flapWindow then
			a.lockLen = a.lockLen and math.min(a.lockLen * 2, CALM.lockMax) or CALM.lockFirst
			a.lockUntil, a.lastRaise = time() + a.lockLen, nil
		end
	end
	local canDrop = freeAny() and not (a and recent(a.freeFree))
	local early = zoneCpu() or (a and (tonumber(a.cpuLow) or 0) > 0)
	if canDrop and early and startProbe("drop", freeBatch(false), med, false, t) then return end
	local far = med < goal * (1 - PROBE.farShort)
	local list = nextCuts(far and PROBE.batchMax or 1, far and (goal / med - 1) * 100 or nil, t)
	if #list == 0 then
		if pickLower() then return setStatus("lowering") end
		if canDrop and startProbe("drop", freeBatch(false), med, false, t) then return end
		return setStatus("at floor")
	end
	if writeBatch(list, t) == 0 then return setStatus("at floor") end
	-- Only cuts below the profile are judged; taking back Smart's own raises above it always stays.
	local base, expect = baseValues(), 0
	for _, c in ipairs(list) do if c.to < (base[c.cvar] or c.to) - tol(c.cvar) then expect = expect + estimate(c.cvar) end end
	learnStep.active, learnStep.list, learnStep.before, learnStep.expect = true, list, med, expect
	calm.recovering, calm.cutHere = true, true
	setStatus("lowering")
end

-- Raise: the free track first (one batch, at the ceiling), then the cost track one rung (undo a cut; at the ceiling, a
-- costly raise above the profile).
local function raise(m, med, goal, atCeil, t)
	local a = areaEntry()
	-- Above the profile at a ceiling, or on real headroom with no limit known and none for 5 minutes of reads (an
	-- uncapped strong machine; a change of scene mixes two flat tops for less than that).
	local unflat = calm.unflatAt and now() - calm.unflatAt >= LONG
	local above = atCeil or (not m.battery and med >= goal * m.raiseAt and unflat and not ceiling())
	local list
	if atCeil and not freeOn() and not (a and recent(a.freeCost)) then list = freeBatch(true) end
	local kind = list and #list > 0 and "free" or "cost"
	if kind == "cost" then
		list = med >= goal * m.raiseAt and nextRaises((med / (goal * PROBE.keepHeadroom) - 1) * 100) or {}
		local cvar, from, to = pickRaise(above)
		if #list == 0 and cvar then list = { { cvar = cvar, from = from, to = to } } end
		-- A render scale raise held here with no loss: the next takes two rungs in one write (one stutter, not two).
		if #list == 1 and cvar == SCALE and atCeil and a and a.scaleRun == "double" then
			shadow[SCALE] = to
			local cvar2, from2, to2 = pickRaise(true)
			shadow[SCALE] = nil
			if cvar2 == SCALE then list[2] = { cvar = SCALE, from = from2, to = to2 } end
		end
		-- Raises stop at the zone's fight position.
		ladder.fits(a)
		local fightPos = fight.posFor(a)
		if fightPos then for i = #list, math.max(posNow() - fightPos, 0) + 1, -1 do list[i] = nil end end
	end
	if #list == 0 then
		local cand = candidate()
		if atCeil and cand and cand >= setting("target") * MEASURE.nearTarget then confirmCeiling() end
		ladder.fits(a)
		if a and atCeil and not a.best then a.best, a.bestAt, a.settledFps = posNow(), time(), med end
		return setStatus("best look at target")
	end
	if not canSpend(list, m, t) then return setStatus("holding (settling)") end
	if not calm.mayRaise(t) then return setStatus("holding") end
	if not startProbe(kind, list, med, atCeil, t) then setStatus("holding") end
end

local function revertProbe()
	local back = {}
	for i = #probe.list, 1, -1 do
		local c = probe.list[i]
		back[#back + 1] = { cvar = c.cvar, from = c.to, to = c.from }
	end
	writeBatch(back, now())
end

-- The zone's best: where it is now, settled at the fps before the probe.
local function settle(a)
	ladder.fits(a)
	a.best, a.bestAt, a.settledFps = posNow(), time(), probe.before
	a.pos, a.posAt = a.best, time()
end

local function checkProbe(m, goal)
	local need = probe.scale and not probe.double and PROBE.scaleJudge or PROBE.judge
	local med, k = window(need)
	if k < need then return setStatus(probe.back and (probe.unsure and "holding" or "best look at target") or (probe.kind == "drop" and "lowering" or "raising (testing)")) end
	local a = areaEntry()
	-- After a revert: the cost counts only when fps came back to where it was (a clean A/B/A).
	if probe.back then
		probe.active = false
		local came = probe.before > 0 and math.abs(med - probe.before) <= probe.before * math.max(LEARN.backWithin, calm.noise())
		if probe.unsure then
			if came and a then settle(a) end
			return setStatus(came and "best look at target" or "holding")
		end
		local only = probe.kind == "cost" and #probe.list == 1 and probe.list[1]
		if only and came then feed(only.cvar, probe.cost) end
		return setStatus("best look at target")
	end
	probe.active = false
	-- The free track dropped at the cost floor: if that gained nothing it goes back up and stays up here.
	if probe.kind == "drop" then
		if a and med < probe.before * (1 + MEASURE.noGain / 100) then
			a.freeFree = time()
			revertProbe()
		elseif a then
			a.freeCost = time()
		end
		rememberPos()
		return setStatus("holding")
	end
	-- The load changed under the probe (the median moved more than 10% the other way): dropped, not judged.
	if med > probe.before * (1 + PROBE.regime) then
		rememberPos()
		return setStatus("holding")
	end
	local keep = med >= goal * PROBE.keepHeadroom or (probe.atCeil and med >= probe.ceil * PROBE.keepCeiling)
	if keep then
		-- A costly raise kept at the candidate with no loss: the fps was capped, not the scene's limit (free knobs prove
		-- nothing, they cost nothing).
		local sure = not calm.unsure((med - probe.before) / probe.before * 100)
		local noLoss = probe.atCeil and probe.kind == "cost" and med >= probe.before * MEASURE.noLoss and sure
		if noLoss then confirmCeiling() end
		rememberPos()
		if not a then return setStatus("holding") end
		-- The rung under a failed double held: the one above it is known to cost, so this is the zone's best.
		local under = probe.scale and a.scaleRun == "single"
		a.lastRaise, a.lockLen, a.backoff = time(), nil, nil
		a.scaleRun = noLoss and probe.scale and not under and "double" or nil
		if under then settle(a) end
		return setStatus(under and "best look at target" or "holding")
	end
	if a then
		a.backoff = a.backoff and math.min(a.backoff * 2, PROBE.waitMax) or PROBE.wait
		a.waitUntil = time() + a.backoff
	end
	-- A drop over 10% may be load arriving, not the probe: undone (safe), and remembered only if fps then comes back.
	local unsure = med < probe.before * (1 - PROBE.regime) and probe.kind == "cost"
	probe.active, probe.back, probe.unsure, probe.cost = true, true, unsure, probe.before > 0 and (probe.before - med) / probe.before * 100 or 0
	revertProbe()
	-- A failed double goes back to the last kept value; the rung between is tried alone next.
	if a then a.scaleRun = probe.double and "single" or nil end
	if a and not unsure then
		if probe.kind == "free" then a.freeCost = time() end
		if not probe.double then settle(a) end
	end
	calm.driftN = 0
	if ns.debug then ns.debug("smart probe %s reverted (%.1f fps)", probe.kind, med) end
	setStatus("best look at target")
end

-- A zone with a best stays closed until its 60 s median moves 10% from where it settled, or a day passes. Below its
-- best (a return that wrote only cuts) it is open up to it.
local function bestHolds(a)
	if not (a and a.best) then return false end
	if posNow() > a.best then return false end
	if a.bestAt and time() - a.bestAt > PROBE.reopen then
		a.best, a.settledFps = nil, nil
		return false
	end
	calm.driftN = calm.driftN + 1
	if calm.driftN < PROBE.driftN or not a.settledFps then return true end
	calm.driftN = 0
	local med = longMedian(PROBE.driftN)
	if med and math.abs(med - a.settledFps) > a.settledFps * PROBE.drift then
		a.best, a.settledFps = nil, nil
		return false
	end
	return true
end

function decide()
	if loading or (now() < pauseUntil and not inCombat()) then return setStatus("warming") end
	if not areaKey then enterArea() end
	local goal = goalAndCap()
	updateArea(ringFps[slot(bucketNo)], goal)
	if dirty then notify() end
	if not (ns.Catalog and ns.Catalog.LIST and ns.Apply) or not currentLocKey() then return end
	local m, t = activeMode(), now()
	if inCombat() then return setStatus("in combat") end
	if ladder.rival() then return setStatus("rival") end
	-- Before a pull nothing else moves (a render scale rung left out there would stutter now).
	if calm.pullAt and t - calm.pullAt < CALM.prePull then return setStatus("pre-pull") end
	-- The raise half of a zone entry, once the player stands still.
	local held = calm.held
	if held and calm.mayRaise(t) then
		calm.held = nil
		applyPos(held.pos, held.free)
		return
	end
	if probe.active then return checkProbe(m, goal) end
	-- The free batch kept here and still up: taken back when it doubled the slow frames (and they reach 2 a minute).
	local veto = calm.veto
	if veto then
		local up = true
		for _, c in ipairs(veto.list) do if not same(c.cvar, current(c.cvar), c.to) then up = false end end
		local rate, k = sampler.slowRate(veto.from, 60)
		if not up then calm.veto = nil end
		if up and k >= 60 then
			calm.veto = nil
			if rate >= veto.before * MEASURE.vetoBy and rate >= MEASURE.vetoMin then
				local back = {}
				for i = #veto.list, 1, -1 do back[#back + 1] = { cvar = veto.list[i].cvar, from = veto.list[i].to, to = veto.list[i].from } end
				writeBatch(back, t)
				local a = areaEntry()
				if a then a.freeCost = time() end
				if ns.debug then ns.debug("smart free batch stutters (%.1f slow frames a minute, %.1f before), undone", rate, veto.before) end
				return setStatus("holding")
			end
		end
	end
	-- After a slow fight (and the judgement of a probe it suspended): one batch down to the zone's fight position, not
	-- judged (the fights set it, not this scene).
	local fa = areaEntry()
	ladder.fits(fa)
	local give = fa and tonumber(fa.fightGive)
	if give then fa.fightGive = nil end
	if give and posNow() > give then
		applyPos(give, freeOn())
		return rememberPos()
	end
	local fightPos = fight.posFor(fa)
	local w = calm.wipe
	if fightPos and posNow() < fightPos and w and not w.from then w.from = posNow() end
	if fightPos and posNow() < fightPos then
		local list = nextCuts(fightPos - posNow(), math.huge, math.huge)
		if hitchyIn(list) and t - calm.lastHitchy < CALM.hitchGap then return setStatus("lowering") end
		if writeBatch(list, t) > 0 then
			learnStep.active = false
			return setStatus("lowering")
		end
	end
	if learnStep.active then
		local list = learnStep.list
		local want = #list == 1 and list[1].cvar == SCALE and PROBE.scaleJudge or PROBE.judge
		local after, n = window(want)
		if n < want then return setStatus("lowering") end
		finishStep(after)
	end
	if m.regionOnly and t > calm.regionUntil then return holdRegion(goal) end
	local med, k = window(m.lowerN)
	local need = m.lowerN
	-- Still far short after a cut here (judged: a cut that gains nothing must be undone first), every one of the last 5
	-- seconds under the line: the next cut needs no full window. Not the first decision after a loading screen or a
	-- zone change (fps dips while the world streams in).
	if k < need and calm.cutHere and not learnStep.active then
		local fast, n = window(PROBE.fastN)
		if n == PROBE.fastN and fast < goal * (1 - PROBE.farShort) and countBelow(n, goal * m.lowerAt) == n then med, k, need = fast, n, n end
	end
	if k < need then return setStatus(now() < preUntil and "pre-adjusted" or "holding") end
	-- Fps clearly over a ceiling disproves it (a steady scene, not the display).
	local smart, za = cfg(), areaEntry()
	if za and alive(za.ceiling) and med > za.ceiling.fps * MEASURE.over then za.ceiling = nil end
	if not capCVar() and alive(smart.ceiling) and med > smart.ceiling.fps * MEASURE.over then smart.ceiling = nil end
	goal = goalAndCap()
	local line = goal * m.lowerAt
	local short = med < line and countBelow(k, line) >= k * MEASURE.below
	if short then
		local far = med < goal * (1 - PROBE.farShort)
		if t - calm.lastChange < (far and m.fastLower or m.lowerDwell) then return end
		return lower(m, med, goal, t)
	end
	if calm.recovering then calm.recovering, calm.settleUntil = false, t + m.settle end
	local a = areaEntry()
	local cand = candidate()
	local atCeil = cand and med >= cand * MEASURE.atCeiling
	if bestHolds(a) then return setStatus(atCeil and "best look at target" or "holding") end
	local locked = a and a.lockUntil and time() < a.lockUntil
	local waiting = a and a.waitUntil and time() < a.waitUntil
	-- Fights here already run under the lowering line: a raise between pulls would make them slower.
	local fightsSlow = a and a.combatFps and recent(a.combatAt) and a.combatFps < goal * m.lowerAt
	local room = (atCeil or med >= goal * m.raiseAt) and not fightsSlow
	if room and not locked and not waiting and t >= calm.settleUntil and t - calm.lastChange >= m.raiseDwell then return raise(m, med, goal, atCeil, t) end
	setStatus(now() < preUntil and "pre-adjusted" or "holding")
end

-- Suggestions while smart mode is off -----------------------------------------------------------------------------

local function suggestOn()
	local options = type(ns.db) == "table" and ns.db.options
	return not (type(options) == "table" and options.suggest == false)
end

local function snoozed(key)
	local smart = cfg()
	local till = smart and tonumber(smart.snoozed[key])
	return till and till > time()
end

function offer(s)
	suggestion = s
	if ns.Fire then ns.Fire("FSG_SUGGEST", s) end
end

local function windowOpen() return not not (ns.UI and ns.UI.Current and ns.UI.Current()) end

local function watch(fps)
	if loading or now() < pauseUntil or not suggestOn() or windowOpen() then return end
	if not areaKey then enterArea() end
	if not areaKey or asked[areaKey] or snoozed(areaKey) then return end
	local goal = goalAndCap()
	watchSeconds, watchSum = watchSeconds + 1, watchSum + fps
	if fps < goal * SUGGEST.below then watchBelow = watchBelow + 1 end
	if watchSeconds < SUGGEST.after or watchBelow < watchSeconds * SUGGEST.share then return end
	asked[areaKey] = true
	local s = { key = areaKey, name = areaName, locKey = currentLocKey(), overrideKey = locOverride, avg = math.floor(watchSum / watchSeconds + 0.5), goal = goal }
	if inCombat() then held = s else offer(s) end
end

-- Smart adjust (one place, smart mode off) ------------------------------------------------------------------------

local function fireAdjust() if ns.Fire then ns.Fire("FSG_ADJUST", Smart.AdjustState()) end end

local function adjWrite(cvar, to) return put(cvar, to) end

local function adjMean(k)
	local sum = 0
	for b = adjust.n - k + 1, adjust.n do sum = sum + adjRing[(b - 1) % ADJ.hold + 1] end
	return sum / k
end

-- The p10 of 10 buckets is the lowest one.
local function adjLowest()
	local low = adjRing[1]
	for i = 2, ADJ.hold do low = math.min(low, adjRing[i]) end
	return low
end

-- false when nothing is left to lower.
local function adjStep(a)
	local cvar, from, to = pickLower()
	if not cvar then return false end
	if not adjWrite(cvar, to) then return true end
	if a.before[cvar] == nil then a.before[cvar] = from end
	a.now[cvar] = to
	a.changes[#a.changes + 1] = { cvar = cvar, from = from, to = to }
	a.since = 0
	return true
end

-- Writes back even in another place: with switching off nothing else would undo the lowered knobs.
local function stopAdjust()
	local a = adjust
	a.running, a.paused = false, false
	for cvar, value in pairs(a.before) do adjWrite(cvar, value) end
	refresh("smart")
	startSampler()
	fireAdjust()
end

local function finishAdjust(a)
	local Profiles, Location = ns.Profiles, ns.Location
	local ok, base = pcall(function() return Profiles.Effective(Location.ProfileFor()) end)
	local values = {}
	for cvar, value in pairs(ok and type(base) == "table" and base or {}) do values[cvar] = value end
	for _, entry in ipairs(ns.Catalog.LIST) do
		if isKnob(entry) then values[entry.cvar] = current(entry.cvar) or values[entry.cvar] end
	end
	a.running, a.done = false, true
	-- Create's FSG_PROFILES_CHANGED would refresh to the old profile for a moment; only SetOverride's refresh runs.
	local options = type(ns.db) == "table" and type(ns.db.options) == "table" and ns.db.options
	local switching = options and options.switching
	if options then options.switching = false end
	local created, id = pcall(Profiles.Create, "Smart: " .. a.place, values)
	if options then options.switching = switching end
	a.profileId = created and id or nil
	if a.profileId and a.overrideKey and Profiles.SetOverride then Profiles.SetOverride(a.overrideKey, a.place, a.profileId) end
	startSampler()
	fireAdjust()
end

local function adjustTick(fps)
	local a = adjust
	if areaKey ~= a.key then
		a.awaySince = a.awaySince or now()
		if now() - a.awaySince >= ADJ.away then return stopAdjust() end
	else
		a.awaySince = nil
	end
	a.paused = loading or inCombat() or areaKey ~= a.key
	if a.paused then
		a.warm, a.since = 0, 0
		return fireAdjust()
	end
	if a.warm == 0 then
		for cvar, value in pairs(a.now) do
			if current(cvar) ~= value then adjWrite(cvar, value) end
		end
	end
	a.warm = a.warm + 1
	a.paused = a.warm <= ADJ.warm
	if a.paused then return fireAdjust() end
	a.n, a.since, a.seconds = a.n + 1, a.since + 1, a.seconds + 1
	adjRing[(a.n - 1) % ADJ.hold + 1] = fps
	local goal = goalAndCap()
	-- Smart mode's tolerance: a cap or vsync at the goal reads 59.4-60.3 against 60.
	local line = goal * LOWER_AT
	if a.seconds >= ADJ.max or (a.since >= ADJ.hold and adjLowest() >= line) then return finishAdjust(a) end
	if a.since >= ADJ.gap and adjMean(ADJ.lower) < line and not adjStep(a) then return finishAdjust(a) end
	fireAdjust()
end

-- Sampler ---------------------------------------------------------------------------------------------------------

-- The once-a-second work after sampling. Its first error stops it for the session (Smart off and on clears it).
function sampler.tail(fps)
	if bucketHook then bucketHook(fps) end
	if adjust and adjust.running then return adjustTick(fps) end
	if Smart.Enabled() then return decide() end
	if not bucketHook then watch(fps) end
end

local function onUpdate(_, elapsed)
	frames, spent = frames + 1, spent + elapsed
	if elapsed > worstFrame then worstFrame = elapsed end
	local ft, b = sampler.ftSec, math.min(math.floor(1 / elapsed), MEASURE.ftTop) + 1
	ft[b] = ft[b] + 1
	if spent < 1 then return end
	bucketNo = bucketNo + 1
	local i = slot(bucketNo)
	-- A hitch second (worst frame over 4x the others' average) counts without that frame.
	local others = frames > 1 and (spent - worstFrame) / (frames - 1)
	local hitch = others and others > 0 and worstFrame > others * MEASURE.hitch
	local fps = hitch and 1 / others or frames / spent
	-- Minimised (one or two frames) or alt-tabbed at the background cap (flat at maxFPSBk): not a sample.
	local bk = getCVar("useMaxFPSBk") == "1" and tonumber(getCVar("maxFPSBk"))
	local away = frames <= 2 or elsewhere() or (bk and math.abs(fps - bk) <= bk * 0.03 and worstFrame <= spent / frames * 1.25) or false
	local valid = not loading and not away and now() >= quietUntil and not inCombat()
	ringFps[i], ringValid[i] = fps, valid and 1 or 0
	pushLong(valid and fps or nil)
	sampler.second(valid)
	if not (loading or away) and inCombat() then
		local b = clamp(math.floor(fps * MEASURE.binsPerFps + 0.5), 1, HIST_BINS)
		fight.hist[b], fight.n = fight.hist[b] + 1, fight.n + 1
	end
	if bucketNo % 10 == 0 then updateCeiling() end
	frames, spent, worstFrame = 0, 0, 0
	if away or calm.err then return end
	local ok, err = pcall(sampler.tail, fps)
	if ok then return end
	calm.err = tostring(err)
	if ns.debug then ns.debug("smart stopped after an error: %s", calm.err) end
	setStatus("paused (error)")
end

-- keepProbe: a fight only suspends a probe; it is judged on the valid seconds after this warm-up.
local function warm(keepProbe)
	pauseUntil, validFrom = now() + WARMUP, bucketNo
	probe.active, learnStep.active, calm.cutHere = keepProbe and probe.active, false, keepProbe and calm.cutHere
	markQuiet()
end

function startSampler()
	frames, spent, worstFrame = 0, 0, 0
	sampler:SetScript("OnUpdate", (Smart.Enabled() or bucketHook or (adjust and adjust.running) or suggestOn()) and onUpdate or nil)
end

function refresh(reason)
	local Apply = ns.Apply
	if Apply and Apply.Refresh then pcall(Apply.Refresh, reason) end
end

-- Learning from the v2 loop credited transient recoveries to cuts; it goes once. Zone lag history stays.
local function dropStaleLearning()
	local smart = cfg()
	if not smart or smart.learnVersion == LEARN.version then return end
	smart.learned, smart.gains, smart.retest, smart.learnVersion = {}, {}, nil, LEARN.version
	for _, a in pairs(smart.areas) do
		if type(a) == "table" then a.settled, a.combatSettled, a.cpu, a.values, a.settledFps = nil, nil, nil, nil, nil end
	end
end

-- Cap FPS at my target: the player's own cap is saved once when the cap takes over and written back once when it stops
-- applying (box unticked and not Battery Saver, smart mode off, restore, or a login where it no longer applies); the saved cap goes only once
-- both read back (in combat Apply holds them; combat end tries again). It caps at the target, or the
-- player's own cap when that is lower. The fps seen under our cap is then forgotten so it is never taken for the
-- display's limit.
local function syncCap()
	local smart, Apply = cfg(), ns.Apply
	if not (smart and Apply and Apply.Write) then return end
	local battery = activeMode().battery
	local reason = battery and "smart mode (Battery Saver)" or "smart mode (Cap FPS at my target)"
	if Smart.Enabled() and (smart.capAtTarget or battery) then
		if not capHolds() then smart.ecoCap = { useMaxFPS = tonumber(getCVar("useMaxFPS")) or 0, maxFPS = tonumber(getCVar("maxFPS")) or 0 } end
		local saved, target = smart.ecoCap, setting("target")
		local own = tonumber(saved.useMaxFPS) == 1 and tonumber(saved.maxFPS) or 0
		calm.capAt = own > 0 and math.min(own, target) or target
		calm.capWriting = true
		if getCVar("useMaxFPS") ~= "1" then pcall(Apply.Write, "useMaxFPS", 1, reason) end
		if tonumber(getCVar("maxFPS")) ~= calm.capAt then pcall(Apply.Write, "maxFPS", calm.capAt, reason) end
		calm.capWriting = nil
		return
	end
	if not capHolds() then return end
	local saved = smart.ecoCap
	calm.capWriting = true
	local okCap, cap = pcall(Apply.Write, "maxFPS", tonumber(saved.maxFPS) or 0, reason)
	local okOn, on = pcall(Apply.Write, "useMaxFPS", tonumber(saved.useMaxFPS) or 0, reason)
	calm.capWriting = nil
	if not (okCap and cap and okOn and on) then return end
	smart.ecoCap = nil
	for i = 1, LONG do longBin[i] = 0 end
	for i = 1, HIST_BINS do hist[i] = 0 end
	longN = 0
end

-- Re-reads the goal and pace for this place; a change is announced. Into Battery Saver, the profile comes back from
-- anything Smart had raised above it.
local function syncMode()
	syncCap()
	local key = activeMode().name
	if key == modeShown then return end
	local intoBattery = modeShown ~= nil and activeMode().battery
	modeShown = key
	dirtyLadder()
	if intoBattery and Smart.Enabled() then refresh("smart") end
	notify(true)
end

-- A changed target, goal, pace or render scale range reopens every zone's raises, and a minimum above the live render
-- scale lifts it now (never above the profile's own value).
local function settingsChanged()
	local smart = cfg()
	for _, a in pairs(smart and smart.areas or {}) do
		if type(a) == "table" then a.best, a.settledFps, a.waitUntil, a.combatFps, a.combatAt = nil, nil, nil, nil, nil end
	end
	if not (Smart.Enabled() and ns.Catalog and ns.Catalog.LIST) then return end
	local live, floor = current(SCALE), scaleFloor()
	local want = math.min(floor, baseValues()[SCALE] or floor)
	if live and live < want - HALF and usable(SCALE) and write(SCALE, live, want) then rememberPos() end
end

-- Public API ------------------------------------------------------------------------------------------------------

function Smart.Enabled()
	local smart = cfg()
	return not not (smart and smart.enabled)
end

-- Off leaves no trace: every knob back at the place's profile (Apply.Target with smart mode off), written here (Apply
-- holds them in combat).
local function restoreKnobs()
	local Apply = ns.Apply
	if not (Apply and Apply.Target and ns.Catalog and ns.Catalog.LIST) then return end
	local ok, target = pcall(Apply.Target)
	if not (ok and type(target) == "table") then return end
	for _, entry in ipairs(ns.Catalog.LIST) do
		local cvar = entry.cvar
		local want, v = tonumber(target[cvar]), current(cvar)
		if isKnob(entry) and want and v and usable(cvar) and not same(cvar, v, want) then put(cvar, want, "smart mode off") end
	end
end

-- On turns switching on first and is refused (false) while Find my best settings runs.
function Smart.SetEnabled(on)
	local smart = cfg()
	if not smart then return false end
	local Apply, Calibrate, options = ns.Apply, ns.Calibrate, ns.db.options
	if on and Calibrate and Calibrate.State and Calibrate.State().running then return false end
	-- The first time on, a target nobody chose follows the player's frame cap (theirs, not the cap we hold).
	if on and not smart.targetChosen then
		local cap = capCVar()
		if capHolds() then cap = tonumber(smart.ecoCap.useMaxFPS) == 1 and tonumber(smart.ecoCap.maxFPS) or nil end
		if cap and cap > 0 then Smart.SetTarget(cap) end
		smart.targetChosen = true
	end
	if on and Apply and Apply.SetSwitching and type(options) == "table" and options.switching == false then Apply.SetSwitching(true) end
	local was = smart.enabled
	smart.enabled, calm.err = not not on, nil
	if on and adjust and adjust.running then stopAdjust() end
	startSampler()
	if smart.enabled then warm() end
	state.status = smart.enabled and "warming" or "off"
	if smart.enabled then openRegion() end
	syncCap()
	if was and not smart.enabled then restoreKnobs() end
	refresh("smart")
	notify(true)
	return true
end

function Smart.SetTarget(fps)
	local smart = cfg()
	fps = tonumber(fps)
	if not (smart and fps) then return nil end
	smart.target, smart.targetChosen = math.floor(clamp(fps, LIMITS.targetMin, LIMITS.targetMax) + 0.5), true
	syncCap()
	settingsChanged()
	notify(true)
	return smart.target
end

-- Cap FPS at my target: with any goal, everywhere.
function Smart.SetCap(on)
	local smart = cfg()
	if not smart then return false end
	smart.capAtTarget = on and true or nil
	syncCap()
	notify(true)
	return Smart.Cap()
end

function Smart.Cap()
	local smart = cfg()
	return not not (smart and smart.capAtTarget)
end

function Smart.Goal(key) return goalKey(key or currentLocKey()) end

function Smart.Pace() return paceKey() end

function Smart.SetGoal(name)
	local smart = cfg()
	if not (smart and GOALS[name]) then return nil end
	smart.goal = name
	syncMode()
	settingsChanged()
	return name
end

-- name nil: the location type follows the overall goal again.
function Smart.SetLocationGoal(key, name)
	local smart = cfg()
	if not (smart and type(key) == "string") or (name ~= nil and not GOALS[name]) then return false end
	if type(smart.goals) ~= "table" then smart.goals = {} end
	smart.goals[key] = name
	syncMode()
	settingsChanged()
	return true
end

function Smart.SetPace(name)
	local smart = cfg()
	if not (smart and PACES[name]) then return nil end
	smart.pace = name
	openRegion()
	syncMode()
	settingsChanged()
	return name
end

function Smart.SetFloor(scale)
	local smart = cfg()
	scale = tonumber(scale)
	if not (smart and scale) then return nil end
	smart.scaleFloor = round2(clamp(scale, LIMITS.floorMin, LIMITS.floorMax))
	dirtyLadder()
	settingsChanged()
	notify(true)
	return smart.scaleFloor
end

-- A lower maximum takes back Smart's own raise above it now (never below the profile's value); remembered positions
-- past the shorter up track stop at its end when they are applied.
function Smart.SetScaleMax(scale)
	local smart = cfg()
	scale = tonumber(scale)
	if not (smart and scale) then return nil end
	local entry = ns.Catalog and ns.Catalog.Get and ns.Catalog.Get(SCALE)
	smart.scaleMax = round2(math.min(clamp(scale, LIMITS.topMin, LIMITS.topMax), entry and entry.max or LIMITS.topMax))
	dirtyLadder()
	local live, base = current(SCALE), ns.Catalog and ns.Catalog.LIST and baseValues()[SCALE]
	local keep = math.max(smart.scaleMax, base or 0)
	if Smart.Enabled() and live and live > keep + HALF and usable(SCALE) and write(SCALE, live, keep) then rememberPos() end
	settingsChanged()
	notify(true)
	return smart.scaleMax
end

function Smart.State()
	local goal, ceil, cap = goalAndCap()
	local med = window(5)
	state.fps = med and math.floor(med + 0.5) or nil
	state.target, state.goal, state.ceiling, state.cap, state.locKey = setting("target"), goal, ceil, cap, currentLocKey()
	state.goalKey, state.paceKey = goalKey(state.locKey), paceKey()
	state.style = COMBOS[state.goalKey][state.paceKey].name
	state.area = areaKey and areaInfo or nil
	local a = area
	state.pos = ns.Catalog and ns.Catalog.LIST and posNow() or 0
	state.best = a and a.best or nil
	state.free = ns.Catalog and ns.Catalog.LIST and freeOn() or false
	-- Frame times: the 1% low and slow frames (over 50 ms) per minute, from 60 valid seconds.
	local cur, prev, total = sampler.ftCur, sampler.ftPrev, 0
	state.capped = Smart.Enabled() and (Smart.Cap() or activeMode().battery == true) and capHolds()
	state.low1, state.calm, state.raidSet = nil, not not (calm.waitAt and now() - calm.waitAt <= CALM.askGap), ladder.raidSet()
	if sampler.ftCurN + sampler.ftPrevN >= MEASURE.statMin then
		for b = 1, MEASURE.ftTop + 1 do total = total + cur[b] + prev[b] end
		local want, seen = math.ceil(total * MEASURE.low), 0
		for b = 1, MEASURE.ftTop + 1 do
			seen = seen + cur[b] + prev[b]
			if seen >= want then
				state.low1 = b - 1
				break
			end
		end
	end
	local rate, k = sampler.slowRate(-math.huge, LONG)
	state.hitches = k >= MEASURE.statMin and rate or nil
	state.locked = 0
	if ns.Catalog and ns.Catalog.LIST then
		local locks = ladder.locks()
		for _, entry in ipairs(ns.Catalog.LIST) do if isKnob(entry) and locks[entry.cvar] then state.locked = state.locked + 1 end end
	end
	if not Smart.Enabled() then state.status = "off" end
	return state
end

-- The fps this machine cannot pass right now, or nil: the frame cap, else a confirmed display ceiling.
function Smart.Limit()
	local cap = capCVar()
	if cap then return cap end
	local smart = cfg()
	local c = smart and smart.ceiling
	return alive(c) and c.confirmed and c.fps or nil
end

-- The current zone's own limit: the processor (its CPU flag, or fights that did not answer to graphics) and the fps it
-- tops out at. nil when nothing is known.
function Smart.Bottleneck()
	local smart = cfg()
	local a = area or (smart and areaKey and smart.areas[areaKey])
	if type(a) ~= "table" then return nil end
	local cpu = (recent(a.cpu) or recent(a.fightCpu)) and true or nil
	local ceiling = alive(a.ceiling) and math.floor(a.ceiling.fps + 0.5) or nil
	if not (cpu or ceiling) then return nil end
	return { cpu = cpu, ceiling = ceiling }
end

local PLAIN = {
	off = "Off", warming = "Settling in", ["pre-adjusted"] = "Settling in", ["holding (settling)"] = "Settling in",
	holding = "Steady", ["best look at target"] = "Steady", lowering = "Lowering detail for FPS",
	["raising (testing)"] = "Trying more detail", ["at floor"] = "At its lowest settings", ["in combat"] = "Paused for the fight",
	["pre-pull"] = "Getting ready for the pull", rival = "Another addon is changing graphics", ["paused (error)"] = "Paused after an error",
}

-- The status in the player's words.
function Smart.StatusText()
	local s = Smart.State()
	if s.calm and s.status ~= "off" then return "Waiting for you to stand still" end
	return PLAIN[s.status] or "Steady"
end

function Smart.LastError() return calm.err end

function Smart.Ladder()
	local out = {}
	if not (ns.Catalog and ns.Catalog.LIST) then return out end
	for i, r in ipairs((theLadder())) do out[i] = { cvar = r.cvar, from = r.from, to = r.to } end
	return out
end

-- One measured result for a lever on this machine: fps % gained by one step down (negative stored as 0). -> true when
-- stored. It stands in for the estimate and is not moved by passive samples; ResetLearning() clears it.
function Smart.Measure(cvar, gain)
	local smart = cfg()
	gain = tonumber(gain)
	local entry = ns.Catalog and ns.Catalog.Get and ns.Catalog.Get(cvar)
	if not (smart and gain and isKnob(entry)) then return false end
	smart.gains[cvar] = { ema = math.max(0, gain), n = LEARN.measuredN, measured = time() }
	dirtyLadder()
	notify(true)
	return true
end

-- { [cvar] = { gain, t } } for the measured levers.
function Smart.Measured()
	local out, smart = {}, cfg()
	for cvar, g in pairs(smart and smart.gains or out) do
		if type(g) == "table" and tonumber(g.measured) then out[cvar] = { gain = g.ema, t = g.measured } end
	end
	return out
end

function Smart.MeasuredAt()
	local newest
	for _, m in pairs(Smart.Measured()) do newest = math.max(newest or m.t, m.t) end
	return newest
end

function Smart.ResetLearning(key)
	local smart = cfg()
	if not smart then return end
	if key then
		for _, a in pairs(smart.areas) do
			if type(a) == "table" and a.locKey == key then
				a.pos, a.best, a.settledFps, a.cpu, a.cpuLow, a.freeFree, a.freeCost = nil, nil, nil, nil, nil, nil, nil
				a.ceiling, a.noGain, a.lockLen, a.lockUntil, a.backoff, a.waitUntil, a.scaleRun = nil, nil, nil, nil, nil, nil, nil
				a.fightPos, a.fightAt, a.fightCheck, a.fightGive, a.fightCpu = nil, nil, nil, nil, nil
				a.bossPos, a.bossAt, a.bossFights, a.combatFps, a.combatAt = nil, nil, nil, nil, nil
			end
		end
	else
		smart.areas, smart.gains, area = {}, {}, nil
	end
	dirtyLadder()
	if smart.enabled then refresh("smart") end
	notify(true)
end

-- The location refresh asks for this zone's values: its rung position over the profile (the location type's typical
-- position for a zone seen for the first time). The zone is read fresh: Apply may refresh before Smart hears the move.
function Smart.Adjust(key, values)
	local out = {}
	for cvar, value in pairs(values or {}) do out[cvar] = value end
	local Catalog = ns.Catalog
	if not (Catalog and Catalog.Get and Catalog.LIST) then return out end
	if ns.Location and ns.Location.Current then
		local ok, loc = pcall(ns.Location.Current)
		if ok then takeLocation(loc) end
	end
	local saved = baseVals
	baseVals = {}
	for cvar, value in pairs(values or {}) do baseVals[cvar] = tonumber(value) end
	for _, entry in ipairs(Catalog.LIST) do
		if isKnob(entry) and baseVals[entry.cvar] == nil then baseVals[entry.cvar] = current(entry.cvar) end
	end
	dirtyLadder()
	local zone = key == locKey and computeArea()
	local smart = cfg()
	local a = zone and smart and smart.areas[zone]
	local pos, free = zonePos(a, calm.screen())
	if not pos then pos, free = 0, freeOn() end
	-- Moving into the zone without a loading screen: its raises wait (decide writes them once the player stands still).
	local wait = zone and not calm.exact and Smart.Enabled() and not calm.screen() and not calm.still(now())
	local want = valuesAt(pos, free, {})
	local keep = zone and not calm.exact and Smart.Enabled() and ladder.near(want)
	local cutsOnly = zone and not calm.exact and Smart.Enabled() and ladder.revisit(a)
	for cvar, value in pairs(want) do
		local v = current(cvar)
		if ladder.locked[cvar] then
			out[cvar] = value
		elseif v and (keep or cutsOnly and value > v + tol(cvar)) then
			out[cvar] = v
		elseif wait and v and value > v + tol(cvar) then
			out[cvar], calm.held = v, { pos = pos, free = free }
		else
			out[cvar] = value
		end
	end
	if calm.held then calm.mayRaise(now()) end
	local sharp = not ladder.locked[ladder.sharp] and out[SCALE] and out[ladder.sharp] and ladder.sharpFor(out[SCALE], out.ResampleQuality, out[ladder.sharp], values[SCALE])
	if sharp then out[ladder.sharp] = sharp end
	-- Another location type's values were only borrowed for this answer.
	if key ~= locKey then
		baseVals = saved
		dirtyLadder()
	end
	return out
end

function Smart.SaveAsProfile(key, name)
	local Profiles, Location = ns.Profiles, ns.Location
	if not (Profiles and Profiles.Create and Profiles.Effective) then return nil end
	local id = Location and Location.ProfileFor and Location.ProfileFor({ key = key }) or "default"
	local label = Location and Location.LABELS and Location.LABELS[key] or key
	-- A saved profile holds the zone's values, not the ones a waiting raise holds back for now.
	calm.exact = true
	local values = Smart.Adjust(key, Profiles.Effective(id))
	calm.exact = nil
	return Profiles.Create(name or (label .. " (Smart)"), values)
end

function Smart.Areas()
	local out, smart = {}, cfg()
	if not smart then return out end
	for key, a in pairs(smart.areas) do
		local seconds = a.seconds or 0
		local combatDrop = a.combatFps and a.calmFps and a.calmFps > 0 and 1 - a.combatFps / a.calmFps or nil
		local lagShare = seconds > 0 and (a.below or 0) / seconds or 0
		local fights = {}
		for i, f in ipairs(type(a.fights) == "table" and a.fights or fights) do fights[i] = f end
		table.sort(fights)
		local k = #fights
		local fightFps = k > 0 and (fights[math.floor((k + 1) / 2)] + fights[math.floor(k / 2) + 1]) / 2 or nil
		local hitches = (tonumber(a.slowS) or 0) > 0 and (tonumber(a.slowN) or 0) / a.slowS * 60 or nil
		out[#out + 1] = { key = key, name = a.name or key, locKey = a.locKey, fps = a.fps, minFps = a.minFps, lagShare = lagShare, seconds = seconds, combatDrop = combatDrop, learned = tonumber(a.pos) ~= nil, t = a.t, fightFps = fightFps, hitches = hitches }
	end
	table.sort(out, function(x, y)
		if x.lagShare ~= y.lagShare then return x.lagShare > y.lagShare end
		return x.key < y.key
	end)
	return out
end

function Smart.ForgetArea(key)
	local smart = cfg()
	if not (smart and key) then return end
	smart.areas[key] = nil
	if key == areaKey then area = nil end
	notify(true)
end

function Smart.Suggestion() return suggestion end

function Smart.DismissSuggestion(key)
	local smart = cfg()
	key = key or (suggestion and suggestion.key)
	if not (smart and key) then return end
	local t, snoozedAt = time(), smart.snoozed
	for k, till in pairs(snoozedAt) do
		if not (tonumber(till) and till > t) then snoozedAt[k] = nil end
	end
	snoozedAt[key] = t + SUGGEST.snooze
	if suggestion and suggestion.key == key then suggestion = nil end
	if held and held.key == key then held = nil end
end

function Smart.SetSuggest(on)
	local db = ns.db
	if type(db) ~= "table" then return end
	if type(db.options) ~= "table" then db.options = {} end
	db.options.suggest = not not on
	startSampler()
end

function Smart.AdjustPlace(key)
	if adjust and adjust.running then return false, "already running" end
	if Smart.Enabled() then return false, "smart mode is on" end
	if bucketHook then return false, "busy" end
	local Profiles, Apply = ns.Profiles, ns.Apply
	if not (ns.Catalog and ns.Catalog.LIST and Apply and Apply.Write and Profiles and Profiles.Create) then return false, "not loaded" end
	currentLocKey()
	if not areaKey then enterArea() end
	key = key or areaKey
	if not key or key ~= areaKey then return false, "not here" end
	asked[key] = true
	if suggestion and suggestion.key == key then suggestion = nil end
	adjust = { running = true, paused = true, key = key, name = areaName, place = zoneName or areaName or key, overrideKey = locOverride, n = 0, warm = 0, since = 0, seconds = 0, changes = {}, before = {}, now = {}, done = false }
	startSampler()
	fireAdjust()
	return true
end

function Smart.AdjustState()
	local a = adjust
	if not a then return { running = false, changes = {} } end
	local changes = {}
	for i, c in ipairs(a.changes) do changes[i] = { cvar = c.cvar, from = c.from, to = c.to } end
	return { running = a.running, paused = a.paused, key = a.key, name = a.name, seconds = a.seconds, changes = changes, done = a.done, profileId = a.profileId }
end

function Smart.CancelAdjust()
	if not (adjust and adjust.running) then return false end
	stopAdjust()
	return true
end

function Smart._Listen(fn)
	if fn and adjust and adjust.running then stopAdjust() end
	bucketHook = fn
	startSampler()
end

function Smart._PickLower() return pickLower() end

function Smart._PickRaise()
	local cvar, from, to = pickRaise(false)
	return cvar, from, to
end

Smart._IsKnob, Smart._Current = isKnob, current
function Smart._Fail(cvar) failed[cvar] = true end

-- The preset cascade's rewrite (on once the game check confirms a cascade; until then a debug line only).
function Smart._SetCascadeFix(on) ladder.cascadeFix = not not on end

-- Slash commands and events ---------------------------------------------------------------------------------------

local function onOff(word)
	if word == "on" then return true end
	if word == "off" then return false end
	return nil
end

local function say(msg) if ns.log then ns.log(msg) end end

-- Core passes the words after the command as a table; a plain string still works.
local function argText(args) return type(args) == "table" and table.concat(args, " ") or args or "" end

local function stateLine()
	local s = Smart.State()
	local cap, limit = capCVar(), Smart.Limit()
	local top = cap and (" (frame cap " .. math.floor(cap + 0.5) .. ")") or limit and (" (display tops out at " .. math.floor(limit + 0.5) .. ")") or ""
	local holding = s.goal < s.target - 0.5 and (", holding " .. math.floor(s.goal + 0.5)) or ""
	return ("Smart (%s): %s, %s fps, target %d%s%s"):format(s.style, Smart.StatusText(), tostring(s.fps or "?"), s.target, holding, top)
end

ns.On("FSG_READY", function()
	dropStaleLearning()
	local options = type(ns.db) == "table" and ns.db.options
	if type(options) == "table" and options.suggest == nil then options.suggest = true end
	startSampler()
	syncMode()
	if Smart.Enabled() then warm() end
	local commands = ns.commands
	if not commands then return end
	commands.smart = function(args)
		local word = argText(args):lower():match("%S+")
		local on = onOff(word)
		if word and on == nil then return say("Usage: /fsg smart [on|off]") end
		if on and not Smart.SetEnabled(true) then return say("Smart mode stays off while Find my best settings runs") end
		if on == false then Smart.SetEnabled(false) end
		say(stateLine())
	end
	-- One number, "80%" or a decimal ("0.8" = 80% for the scale commands); nil for anything else.
	local function number(args)
		local word = argText(args):match("^%s*(%S+)%s*$")
		return word and tonumber((word:gsub("%%$", "")))
	end
	local function percent(args)
		local n = number(args)
		return n and (n < 10 and n * 100 or n)
	end
	commands.target = function(args)
		local fps = number(args)
		if not (fps and fps >= LIMITS.targetMin and fps <= LIMITS.targetMax) then return say("Usage: /fsg target <fps 20-240>") end
		say("Target FPS " .. Smart.SetTarget(fps))
	end
	commands.floor = function(args)
		local p = percent(args)
		if not (p and p >= LIMITS.floorMin * 100 and p <= LIMITS.floorMax * 100) then return say("Usage: /fsg floor <percent 33-100>") end
		say("Render scale minimum " .. math.floor(Smart.SetFloor(p / 100) * 100 + 0.5) .. "%")
	end
	commands.maxscale = function(args)
		local p = percent(args)
		if not (p and p >= LIMITS.topMin * 100 and p <= LIMITS.topMax * 100) then return say("Usage: /fsg maxscale <percent 100-200>") end
		say("Render scale maximum " .. math.floor(Smart.SetScaleMax(p / 100) * 100 + 0.5) .. "%")
	end
	local alias = { performance = "fps", batterysaver = "battery", eco = "battery" }
	commands.cap = function(args)
		local on = onOff(argText(args):lower():match("%S+"))
		if on == nil then return say("Usage: /fsg cap on|off (cap FPS at your target)") end
		say("Cap FPS at my target: " .. (Smart.SetCap(on) and "on" or "off"))
	end
	commands.goal = function(args)
		local first, second = argText(args):lower():match("^%s*(%S*)%s*(%S*)")
		first, second = alias[first] or first, alias[second] or second
		if GOALS[first] and second == "" then
			Smart.SetGoal(first)
			return say("Smart goal: " .. GOALS[first].name)
		end
		local labels = ns.Location and ns.Location.LABELS
		local known = labels and labels[first]
		if known and (GOALS[second] or second == "default") then
			Smart.SetLocationGoal(first, GOALS[second] and second or nil)
			return say(known .. ": " .. (GOALS[second] and GOALS[second].name or ("follows " .. GOALS[Smart.Goal("")].name)))
		end
		say("Smart: " .. activeMode().name .. ". Usage: /fsg goal <performance|balanced|fidelity|battery> or /fsg goal <location> <goal|default>")
	end
	commands.pace = function(args)
		local first = argText(args):lower():match("%S+")
		if PACES[first] then
			Smart.SetPace(first)
			return say("Smart pace: " .. PACES[first].name)
		end
		say("Smart: " .. activeMode().name .. ". Usage: /fsg pace <aggressive|balanced|smooth>")
	end
end)

-- The player changes the frame cap while ours holds: that is their own cap now, and ours goes back on top. Our own
-- writes (our cap, useMaxFPS 1) are told apart by their values: the event may come after the write returns. One
-- that comes inside our own write is ours (answering it wrote again, and again).
ns.On("CVAR_UPDATE", function(name)
	local key = type(name) == "string" and name:lower()
	if calm.capWriting or not ((key == "maxfps" or key == "usemaxfps") and capHolds()) then return end
	local cap = cfg().ecoCap
	if key == "maxfps" then
		local v = tonumber(getCVar("maxFPS"))
		if not v or v == calm.capAt then return end
		cap.maxFPS = v
	else
		local v = tonumber(getCVar("useMaxFPS"))
		if not v or v == 1 then return end
		cap.useMaxFPS = v
	end
	syncCap()
end)

-- A refresh in the middle of an adjust writes the profile over its values: rewrite them and warm up again.
local function rewarmAdjust() if adjust and adjust.running then adjust.warm = 0 end end

ns.On("FSG_RAIDSET", function()
	dirtyLadder()
	notify(true)
end)

ns.On("FSG_PROFILES_CHANGED", function()
	rewarmAdjust()
	dirtyLadder(true)
end)

-- A failed write usually means the knob hit this client's limit; the next place gives it another chance.
ns.On("FSG_LOCATION", function(loc, _, screen)
	if screen then calm.enteredAt = now() end
	rewarmAdjust()
	takeLocation(loc)
	failed = {}
	dirtyLadder(true)
	warm()
	enterArea()
	syncMode()
end)

-- Location's own debounce (0.3 s) runs first, so a subzone change that also changes the map is keyed on the new map.
local function subzoneChanged()
	if C_Timer and C_Timer.After then return C_Timer.After(0.5, enterArea) end
	enterArea()
end

ns.On("ZONE_CHANGED", subzoneChanged)
ns.On("ZONE_CHANGED_INDOORS", subzoneChanged)

ns.On("PLAYER_LEAVING_WORLD", function() loading = true end)

-- Saved data: a zone keeps the subzones that split off or were seen for 60 seconds, at most 16 (split ones first, then
-- the most seen).
ns.On("PLAYER_LOGOUT", function()
	local smart = cfg()
	for _, a in pairs(smart and smart.areas or {}) do
		local subs = type(a) == "table" and type(a.subs) == "table" and a.subs
		if subs then
			local keep = {}
			for name, s in pairs(subs) do
				if type(s) == "table" and (s.split or (tonumber(s.n) or 0) >= AREA.subMin) then keep[#keep + 1] = name else subs[name] = nil end
			end
			table.sort(keep, function(x, y)
				local sx, sy = subs[x], subs[y]
				if not sx.split ~= not sy.split then return not not sx.split end
				if sx.n ~= sy.n then return (tonumber(sx.n) or 0) > (tonumber(sy.n) or 0) end
				return x < y
			end)
			for i = AREA.subKeep + 1, #keep do subs[keep[i]] = nil end
		end
	end
end)

-- Encounters: a fight inside one is a boss fight. A wipe brings the boss position to the next pull; a kill gives its
-- rungs back after that fight.
ns.On("ENCOUNTER_START", function()
	calm.encounter = true
	if inCombat() then fight.boss = true end
end)

ns.On("ENCOUNTER_END", function(_, _, _, _, success)
	calm.encounter = nil
	local w = calm.wipe
	if tonumber(plain(success)) ~= 1 then
		calm.wipe = { key = areaKey, at = now(), from = w and w.key == areaKey and w.from or nil }
		return
	end
	calm.wipe = nil
	local a = w and w.from and w.key == areaKey and areaEntry()
	if a then a.fightGive = math.max(w.from, recent(a.fightAt) and tonumber(a.fightPos) or -math.huge) end
end)

-- A ready check or a pull countdown: the zone's fight position (in an instance, its boss position when deeper) goes on
-- now, out of combat, without the stutter rungs; raises wait a minute. No fight memory, nothing.
function fight.prePull()
	if inCombat() or loading or not canAct() then return end
	local a = areaEntry()
	ladder.fits(a)
	local p = fight.posFor(a)
	local b = a and areaKey and areaKey:find("^instance:") and recent(a.bossAt) and tonumber(a.bossPos)
	if b and (not p or b > p) then p = b end
	local at = posNow()
	if not p or p <= at then return end
	local list = {}
	for _, c in ipairs(nextCuts(p - at, math.huge, math.huge)) do if not TRACKS.hitchy[c.cvar] then list[#list + 1] = c end end
	if writeBatch(list, now()) == 0 then return end
	learnStep.active, calm.pullAt = false, now()
	setStatus("pre-pull")
end

ns.On("READY_CHECK", fight.prePull)
ns.On("START_PLAYER_COUNTDOWN", fight.prePull)
ns.On("START_TIMER", fight.prePull)

ns.On("PLAYER_STARTED_MOVING", function() calm.moving = true end)
ns.On("PLAYER_STOPPED_MOVING", function() calm.moving, calm.movedAt = false, now() end)

ns.On("CINEMATIC_START", function() calm.cinematic = true end)
ns.On("PLAY_MOVIE", function() calm.cinematic = true end)
ns.On("CINEMATIC_STOP", function() calm.cinematic = false end)
ns.On("STOP_MOVIE", function() calm.cinematic = false end)

ns.On("PLAYER_ENTERING_WORLD", function(login, reload)
	loading, calm.cinematic, calm.enteredAt = false, false, now()
	warm()
	if login or reload then quietUntil, pauseUntil = now() + LOGIN_SETTLE, now() + LOGIN_SETTLE end
end)

-- A probe not yet judged is suspended, not reverted: a write at the pull would stutter and Apply would hold it to the
-- end of the fight anyway. Combat seconds are not valid; it is judged after the fight against its own "before".
ns.On("FSG_COMBAT_START", function()
	learnStep.active, fight.boss, calm.pullAt = false, calm.encounter, nil
	if fight.n == 0 then return end
	for i = 1, HIST_BINS do fight.hist[i] = 0 end
	fight.n = 0
end)

-- After a fight: a warm-up before the next decision.
ns.On("FSG_COMBAT_END", function()
	syncCap()
	if Smart.Enabled() then
		fight.learn()
		warm(true)
	end
	if not held then return end
	local s = held
	held = nil
	if windowOpen() then asked[s.key] = nil else offer(s) end
end)
