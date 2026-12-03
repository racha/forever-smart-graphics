-- Applies the wanted profile for the current location. The addon's only C_CVar.SetCVar call is in Apply.Write.
-- Order: the quality presets first (each rewrites engine cvars), then render, then hidden overrides.
-- Heavy settings (texture reloads, 0.4-0.7 s stutter) from the player's own action are written at once. Any other
-- heavy change waits: written at a loading screen, after a 10 s countdown the toast shows (paused in combat), with
-- Announce off quietly after 10 minutes, or at once with Apply now.
local addonName, ns = ...
local Apply = {}
ns.Apply = Apply

local TARGET_FPS = "useTargetFPS"
-- The player's frame cap: Apply only puts it back in RestoreOriginal (Smart's Cap FPS at my target manages it while on).
local FPS_CAP = { "maxFPS", "useMaxFPS" }
local COUNTDOWN = 10
-- Announce off: a heavy change waits for a loading screen, but never longer than this (out of combat), then lands quietly.
local QUIET_WAIT = 600
local quietAt, quietDue
local MISSES_UNSUPPORTED = 2
local TOLERANCE = 1e-3
local RENDER_SCALE, RENDER_LIMIT_FLOOR = "RenderScale", 0.5

local misses = {}
-- Nothing changes in combat unless the player asks: automatic writes wait here (latest value wins) until combat ends.
local held = {}
-- Held values a profile refresh asked for: at combat end a fresh refresh decides those again.
local heldByRefresh, refreshing = {}, false
local USER = { user = true }
local AFTER_COMBAT = "after combat"
local writing = false
-- GetTime() of the addon's last own write: the game's follow-on CVAR_UPDATEs may come after writing is reset.
local ownWriteAt
local pending, ticker
local smartWasOn

-- Chat log of real changes: every write in one go (a profile switch, a Smart step) becomes one line, sent next frame,
-- and one FSG_CHANGES({ reason, source, changes = { { cvar, label, from, to }, ... } }) whether or not it prints.
local LINE_MAX = 250
local DEFAULT_REASON = "smart mode"
local REASONS = { smart = "smart mode", loading = "loading screen" }
local SOURCES = { ["Find my best settings"] = "calibrate", ["Restore original"] = "restore", ["Apply now"] = "apply" }
-- Smart's own steps are frequent: chat shows them only with options.chatLogSmart; FSG_CHANGES always carries them.
local QUIET = { smart = true, calibrate = true }
local changes, changeOrder, flushQueued = {}, {}, false

local function sourceOf(reason)
	if reason:find("^smart mode") then return "smart" end
	return SOURCES[reason] or "profile"
end

local function flushChanges()
	flushQueued = false
	local options = ns.db.options
	for _, reason in ipairs(changeOrder) do
		local prefix, line, parts, real = "Changed (" .. reason .. "): ", nil, {}, {}
		for _, change in ipairs(changes[reason]) do
			local cvar, from, to = change.cvar, change.from, change.to
			if not ns.Catalog.Same(cvar, from, to) then
				real[#real + 1] = change
				parts[#parts + 1] = change.label .. " " .. ns.Catalog.Format(cvar, from) .. " to " .. ns.Catalog.Format(cvar, to)
			end
		end
		local source = sourceOf(reason)
		if real[1] then ns.Fire("FSG_CHANGES", { reason = reason, source = source, changes = real }) end
		if not options.chatLog or (QUIET[source] and not options.chatLogSmart) then parts = {} end
		for _, part in ipairs(parts) do
			if line and #line + 2 + #part > LINE_MAX then
				ns.log(line)
				line = nil
			end
			line = line and line .. ", " .. part or prefix .. part
		end
		if line then ns.log(line) end
		changes[reason] = nil
	end
	for i = #changeOrder, 1, -1 do changeOrder[i] = nil end
end

-- Several writes of one cvar in a batch keep the first value and the last.
local function noteChange(cvar, from, to, reason)
	local entry = ns.Catalog.Get(cvar)
	if not (entry and from and to) then return end

	local list = changes[reason]
	if not list then
		list = {}
		changes[reason], changeOrder[#changeOrder + 1] = list, reason
	end
	for _, change in ipairs(list) do
		if change.cvar == entry.cvar then
			change.to = to
			return
		end
	end
	list[#list + 1] = { cvar = entry.cvar, label = entry.label, from = from, to = to }
	if not flushQueued then
		flushQueued = true
		C_Timer.After(0, flushChanges)
	end
end

-- Profile switches read "Open world: Default"; Smart's and the loading screen's own words otherwise.
-- The chat log's reason for a value Smart.Adjust shaped: "smart mode (Fidelity)".
local function goalName(key)
	local Smart = ns.Smart
	for _, goal in ipairs(Smart and type(Smart.GOALS) == "table" and Smart.GOALS or {}) do
		if goal.key == key then return goal.name end
	end
end

local function smartReason(locKey)
	local Smart = ns.Smart
	local name = goalName(Smart and Smart.Goal and Smart.Goal(locKey))
	return "smart mode" .. (name and " (" .. name .. ")" or "")
end

-- Whether FPS is capped at the target: Smart's State().capped (the box or Battery Saver), else the box as Smart
-- reads it, else the saved option.
local function capped()
	local Smart = ns.Smart
	local ok, state = pcall(function() return Smart and Smart.State and Smart.State() end)
	if ok and type(state) == "table" and type(state.capped) == "boolean" then return state.capped end
	local okCap, on = pcall(function() return Smart and Smart.Cap and Smart.Cap() end)
	if okCap and on ~= nil then return on == true end
	return ns.db.smart.capAtTarget == true
end

local function readable(reason)
	if REASONS[reason] then return REASONS[reason] end
	local loc = ns.Location.Current()
	local id, source = ns.Location.ProfileFor(loc)
	local profile = ns.Profiles.Get(id)
	local name = profile and profile.name or "Default"
	if source == "held" then return "held: " .. name end
	return (ns.Location.LABELS[loc.key] or loc.key) .. ": " .. name
end

local function smartOn() return ns.Smart and ns.Smart.Enabled() or false end
local function same(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < TOLERANCE end
local function format(value) return string.format("%.6g", value) end

-- RenderScale's real bounds are GetMin/MaxRenderScale (the Catalog already uses them): only a reading inside
-- 0.5..max may cap it, so a stray readback never blocks Smart from lowering it.
local function clamped(entry, value, readback)
	if entry.kind ~= "choice" and math.abs(readback - value) < entry.step - TOLERANCE then return false end
	if entry.cvar ~= RENDER_SCALE then return true end

	local ok, max = pcall(GetMaxRenderScale)
	max = ok and tonumber(ns.plain(max))
	return readback >= RENDER_LIMIT_FLOOR and (not max or readback <= max)
end

-- reason: the chat log's words for why ("Restore original"); Smart and Calibrate may leave it out.
-- opts.user: the player asked for it (a button, a slash command), so it may write in combat. Any other write in combat
-- is held for combat end and returns false, "combat": held, not failed.
function Apply.Write(cvar, value, reason, opts)
	value = tonumber(value)
	if type(cvar) ~= "string" or ns.Catalog.NEVER[cvar:lower()] or not value then return false, nil end
	if not (C_CVar and C_CVar.SetCVar) then return false, nil end
	-- What the game says this machine lacks is never tried, so it never counts as a miss.
	if not ns.Catalog.Supported(cvar, value) then return false, "unsupported" end
	if ns.InCombat() and not (opts and opts.user) then
		held[cvar], heldByRefresh[cvar] = value, refreshing or nil
		ns.debug("held %s %s for combat end (%s)", cvar, format(value), tostring(reason))
		return false, "combat"
	end

	local before = tonumber(ns.Get(cvar))
	writing = true
	local ok, result = pcall(C_CVar.SetCVar, cvar, format(value))
	writing = false
	ownWriteAt = GetTime()
	local readback = tonumber(ns.Get(cvar))
	noteChange(cvar, before, readback, reason or DEFAULT_REASON)
	ok = ok and ns.plain(result) ~= false and ns.Catalog.Same(cvar, readback, value)
	ns.debug("write %s %s -> %s%s", cvar, format(value), tostring(readback), ok and "" or " (not taken)")
	if ok then
		misses[cvar] = nil
		return true, readback
	end

	-- A full step short of the value asked at a legal value, moved or kept: the client clamped it (or would not leave
	-- that side), so that is this machine's limit on that side for this session, not a setting it lacks.
	local entry = ns.Catalog.Get(cvar)
	local legal = entry and readback and readback >= entry.min - TOLERANCE and readback <= entry.max + TOLERANCE
	if legal and clamped(entry, value, readback) then
		local db = ns.db
		db.limits[entry.cvar], db.limitSides[entry.cvar] = readback, readback < value and "max" or "min"
		ns.Fire("FSG_LIMIT", entry.cvar, readback)
		return false, readback
	end
	if readback and not same(readback, before) then return false, readback end

	misses[cvar] = (misses[cvar] or 0) + 1
	if entry and misses[cvar] >= MISSES_UNSUPPORTED and not ns.db.unsupported[entry.cvar] then
		ns.db.unsupported[entry.cvar] = true
		ns.Fire("FSG_UNSUPPORTED", entry.cvar)
	end
	return false, readback
end

function Apply.Target()
	local loc = ns.Location.Current()
	local values = ns.Profiles.Effective((ns.Location.ProfileFor(loc)))
	if smartOn() then values = ns.Smart.Adjust(loc.key, values) end
	return values
end

function Apply.Active()
	local loc = ns.Location.Current()
	local id, source = ns.Location.ProfileFor(loc)
	local profile = ns.Profiles.Get(id)
	return { loc = loc, profileId = id, profileName = profile and profile.name or "Default", source = source }
end

local function quietSeconds() return math.max(0, math.ceil((quietAt or GetTime()) - GetTime())) end

-- { values, seconds, reason, waitingCombat, quiet }: quiet (Announce off) has no countdown; seconds is the time left
-- until it lands by itself.
function Apply.Pending()
	if pending and pending.quiet then pending.seconds = quietSeconds() end
	return pending
end

local function stopTicker()
	if ticker then ticker:Cancel() end
	ticker = nil
end

local function clearPending()
	quietAt = nil
	stopTicker()
	if not pending then return end
	pending = nil
	ns.Fire("FSG_PENDING", nil)
end

local function writeOrdered(values, reason, opts)
	for _, entry in ipairs(ns.Catalog.LIST) do
		local value = values[entry.cvar]
		if value ~= nil then Apply.Write(entry.cvar, value, reason, opts) end
	end
end

-- One batch at combat end: Catalog order, then the extras; values already in place are skipped.
local function flushHeld()
	if not next(held) then return end
	local values = held
	held = {}
	local function put(cvar, value)
		if value ~= nil and not ns.Catalog.Same(cvar, ns.Get(cvar), value) then Apply.Write(cvar, value, AFTER_COMBAT) end
	end
	for _, entry in ipairs(ns.Catalog.LIST) do put(entry.cvar, values[entry.cvar]) end
	for cvar, value in pairs(values) do
		if not ns.Catalog.Get(cvar) then put(cvar, value) end
	end
end

-- reason: the countdown's end passes the reason the change was queued with; it never runs in combat (tick waits).
local function applyPending(reason)
	if not pending then return false end

	local values = pending.values
	pending, quietAt = nil, nil
	stopTicker()
	writeOrdered(values, reason, USER)
	ns.Fire("FSG_PENDING", nil)
	return true
end

-- The player's Apply now (window, notice, /fsg applynow). Takes no argument.
function Apply.ApplyPending() return applyPending("Apply now") end

local function tick()
	if not pending then return stopTicker() end
	if ns.InCombat() then
		if not pending.waitingCombat then
			pending.waitingCombat = true
			ns.Fire("FSG_PENDING", pending)
		end
		return
	end

	pending.seconds = pending.seconds - 1
	if pending.seconds <= 0 then return applyPending(pending.reason) end
	ns.Fire("FSG_PENDING", pending)
end

local function samePending(values, quiet)
	if not pending or pending.quiet ~= quiet then return false end
	for cvar, value in pairs(values) do if pending.values[cvar] ~= value then return false end end
	for cvar in pairs(pending.values) do if values[cvar] == nil then return false end end
	return true
end

-- quiet: no countdown and no per-second message; it lands at the next loading screen or after QUIET_WAIT.
local function queue(values, reason, quiet)
	if not next(values) then return clearPending() end
	quiet = quiet or nil
	if samePending(values, quiet) then return end

	if quiet then
		stopTicker()
		if not quietAt then
			quietAt = GetTime() + QUIET_WAIT
			C_Timer.After(QUIET_WAIT, quietDue)
		end
	else
		quietAt = nil
		if not ticker then ticker = C_Timer.NewTicker(1, tick) end
	end
	pending = { values = values, seconds = quiet and quietSeconds() or COUNTDOWN, waitingCombat = ns.InCombat(), reason = reason, quiet = quiet }
	ns.Fire("FSG_PENDING", pending)
end

-- A hidden cvar is written only when a profile, Default or Smart sets it; otherwise the quality presets' own
-- engine values stay (forcing the original would undo every preset change).
local function wanted(entry, target, effective, profileId)
	local cvar = entry.cvar
	if entry.group ~= "hidden" then return ns.Catalog.Clamp(cvar, target[cvar]) end
	-- db.overridden: hidden cvars a profile wrote (kept across sessions); once none wants them they go back to the original.
	local overridden = ns.db.overridden
	if ns.Profiles.Sets(profileId, cvar) or not same(target[cvar], effective[cvar]) then
		overridden[cvar] = true
		return ns.Catalog.Clamp(cvar, target[cvar])
	end
	-- The flag stays until the cvar is back: a restore held for combat or a heavy one replaced before it landed
	-- would otherwise leave the profile's value for good.
	if overridden[cvar] then
		local original = ns.db.original[cvar]
		if original == nil or ns.Catalog.Same(cvar, ns.Get(cvar), original) then overridden[cvar] = nil return end
		return ns.Catalog.Clamp(cvar, original)
	end
end

-- Re-arms itself when the deadline moved; in combat FSG_COMBAT_END picks it up.
function quietDue()
	if not quietAt then return end
	local wait = quietAt - GetTime()
	if wait > 0.01 then return C_Timer.After(wait, quietDue) end
	if ns.InCombat() then return end

	Apply.Refresh("heavy", true)
end

-- opts.user: the player did it (a profile edit, a preset, /fsg use, a hold, switching on), so it writes even in combat
-- and heavy settings land at once.
function Apply.Refresh(reason, loading, opts)
	if not (ns.db and ns.db.options.switching) then return end

	local user = opts and opts.user
	loading = loading or user or ns.Location.ScreenUp()
	local db = ns.db
	local loc = ns.Location.Current()
	local profileId = ns.Location.ProfileFor(loc)
	local target, effective = Apply.Target(), ns.Profiles.Effective(profileId)
	local heavy, written, waiting = {}, 0, 0
	local why = readable(reason)
	refreshing = true
	for _, entry in ipairs(ns.Catalog.LIST) do
		local cvar = entry.cvar
		local value = not db.unsupported[cvar] and wanted(entry, target, effective, profileId)
		-- Read right before the write: an earlier preset write may have changed this cvar.
		local current = ns.Get(cvar)
		-- Only the player's own value wants it: leave it as the game has it, even outside the Catalog range.
		local own = ns.Profiles.Sets(profileId, cvar) or not same(target[cvar], effective[cvar])
		if not own and ns.Catalog.Same(cvar, current, db.original[cvar]) then value = nil end
		if value and not ns.Catalog.Same(cvar, current, value) then
			if entry.heavy and not loading then
				heavy[cvar], waiting = value, waiting + 1
			else
				local shaped = smartOn() and not ns.Catalog.Same(cvar, value, effective[cvar])
				Apply.Write(cvar, value, shaped and smartReason(loc.key) or why, opts)
				written = written + 1
			end
		end
	end

	local wantTarget = smartOn() and 0 or tonumber(db.original[TARGET_FPS])
	if wantTarget and not ns.Catalog.Same(TARGET_FPS, ns.Get(TARGET_FPS), wantTarget) then Apply.Write(TARGET_FPS, wantTarget, why, opts) end
	refreshing = false

	queue(heavy, why, not db.options.announce)
	ns.debug("refresh %s: %d written, %d heavy waiting", tostring(reason), written, waiting)
end

-- Before switching off: Smart mode first (its write-back still refreshes), then nothing waits: no heavy change and
-- nothing held for combat end.
local function quiesce()
	if smartOn() then ns.Smart.SetEnabled(false) end
	clearPending()
	held, heldByRefresh = {}, {}
end

function Apply.SetSwitching(on)
	on = not not on
	if ns.db.options.switching == on then return end

	if not on then quiesce() end
	ns.db.options.switching = on
	ns.Fire("FSG_SWITCHING", on)
	if on then Apply.Refresh("switching", nil, USER) end
end

-- Ends with switching off, whatever Find my best settings or Smart mode did on the way.
function Apply.RestoreOriginal()
	local db, Calibrate = ns.db, ns.Calibrate
	if Calibrate and Calibrate.State and Calibrate.State().running then Calibrate.Stop({ keepOff = true }) end
	if ns.Smart and ns.Smart.CancelAdjust then ns.Smart.CancelAdjust() end
	quiesce()
	db.smart.enabled = false
	db.held = nil
	Apply.GiveBackRaidSet()

	local original, why = db.original, "Restore original"
	for _, entry in ipairs(ns.Catalog.LIST) do
		local cvar = entry.cvar
		local value = tonumber(original[cvar])
		if value and not ns.Catalog.Same(cvar, ns.Get(cvar), value) then Apply.Write(cvar, value, why, USER) end
	end
	local target = tonumber(original[TARGET_FPS])
	if target then Apply.Write(TARGET_FPS, target, why, USER) end
	for _, cvar in ipairs(FPS_CAP) do
		local value = tonumber(original[cvar])
		if value and not ns.Catalog.Same(cvar, ns.Get(cvar), value) then Apply.Write(cvar, value, why, USER) end
	end
	db.overridden = {}
	db.options.switching = false
	ns.Fire("FSG_SWITCHING", false)
end

-- Location fires its loading-screen FSG_LOCATION before this file's PLAYER_ENTERING_WORLD handler runs.
ns.On("FSG_LOCATION", function(_, _, loading) Apply.Refresh("location", loading) end)
-- Profiles change only by the player's hand (the window, /fsg use, Find my best settings' Finish).
ns.On("FSG_PROFILES_CHANGED", function() Apply.Refresh("profiles", nil, USER) end)
-- After Location's handler in the same frame: a same-place loading screen still writes waiting heavy ones. While
-- Location still waits for the new place, its loading FSG_LOCATION does that instead.
ns.On("PLAYER_ENTERING_WORLD", function()
	if ns.Location.Waiting() then return end
	Apply.Refresh("loading", true)
end)
ns.On("LOADING_SCREEN_DISABLED", function() ns.debug("LOADING_SCREEN_DISABLED") end)
ns.On("FSG_COMBAT_START", function()
	if not pending or pending.quiet then return end
	pending.waitingCombat = true
	ns.Fire("FSG_PENDING", pending)
end)
-- What a refresh held is decided again by one fresh refresh; only Smart's and Find my best settings' own values are
-- written as held.
ns.On("FSG_COMBAT_END", function()
	local any = next(held)
	for cvar in pairs(heldByRefresh) do held[cvar] = nil end
	heldByRefresh = {}
	flushHeld()
	if any then Apply.Refresh(AFTER_COMBAT) end
	if quietAt and GetTime() >= quietAt then Apply.Refresh("heavy", true) end
	if not pending or pending.quiet then return end
	pending.waitingCombat, pending.seconds = false, COUNTDOWN
	ns.Fire("FSG_PENDING", pending)
end)
ns.On("FSG_SMART", function()
	local on = smartOn()
	if on == smartWasOn then return end
	smartWasOn = on
	Apply.Refresh("smart")
end)
ns.On("FSG_READY", function() smartWasOn = smartOn() end)

-- A change made outside the addon (the game's own Options) is the player's new value for anything no profile and no
-- Smart mode decides, so the next refresh keeps it instead of putting the old one back.
local function outsideCvar(name)
	local entry = ns.Catalog.Get(name)
	if entry then return entry.cvar end
	for _, cvar in ipairs(ns.EXTRA_CVARS) do if cvar:lower() == name:lower() then return cvar end end
end

-- The game's separate Raid and Battleground graphics set: while it is in use the engine renders from the raid*
-- cvars, so the normal ones the addon writes do not show. GetCurrentGraphicsSetting: 0 normal, 1 raid set.
local RAID_CVAR = "RAIDsettingsEnabled"
local raidWas = false

function Apply.RaidSet()
	if ns.Get(RAID_CVAR) ~= "1" or type(GetCurrentGraphicsSetting) ~= "function" then return false end
	local ok, set = pcall(GetCurrentGraphicsSetting)
	return ok and tonumber(ns.plain(set)) == 1 or false
end

local function checkRaidSet()
	local on = Apply.RaidSet()
	if on == raidWas then return end
	raidWas = on
	ns.debug("raid graphics set %s", on and "in use" or "not in use")
	ns.Fire("FSG_RAIDSET", on)
end

ns.On("FSG_LOCATION", checkRaidSet)

-- Handing the raid set to Smart mode turns the game's option off (a cvar outside the Catalog, so it never shows in a
-- profile or the chat log) and remembers that, so it is given back exactly once: Smart mode off, /fsg restore, or a
-- login with Smart mode off.
function Apply.RaidSetHandedOver() return ns.db.smart.raidSetWas == true end

local function setRaidOption(on)
	ns.db.smart.raidSetWas = not on or nil
	Apply.Write(RAID_CVAR, on and 1 or 0, "raid set", USER)
	raidWas = Apply.RaidSet()
	ns.Fire("FSG_RAIDSET", raidWas)
end

function Apply.HandOverRaidSet()
	if Apply.RaidSetHandedOver() or ns.Get(RAID_CVAR) ~= "1" then return false end
	setRaidOption(false)
	return true
end

function Apply.GiveBackRaidSet()
	if not Apply.RaidSetHandedOver() then return false end
	setRaidOption(true)
	return true
end

ns.On("FSG_SMART", function() if not smartOn() then Apply.GiveBackRaidSet() end end)
ns.On("PLAYER_LOGIN", function() if ns.db and not ns.db.smart.enabled then Apply.GiveBackRaidSet() end end)

-- Outside writes to the cvars the addon manages, as bursts { cvar, at = time(), last = GetTime() } of the latest write,
-- oldest first, kept OUTSIDE_WINDOW s. One Apply in the game's menu writes many cvars at once: one burst.
-- Within OUTSIDE_GAP of the addon's own write it is the game following that write, not counted.
local OUTSIDE_WINDOW, OUTSIDE_GAP = 600, 2
local outside = {}

local function dropOldOutside()
	local now = time()
	while outside[1] and now - outside[1].at >= OUTSIDE_WINDOW do table.remove(outside, 1) end
end

local function noteOutside(cvar)
	local now = GetTime()
	if ownWriteAt and now - ownWriteAt <= OUTSIDE_GAP then return end
	dropOldOutside()
	local burst = outside[#outside]
	if not (burst and now - burst.last <= OUTSIDE_GAP) then
		burst = {}
		outside[#outside + 1] = burst
	end
	burst.cvar, burst.at, burst.last = cvar, time(), now
end

-- nil, or { count (bursts), cvar and at (the last write) } over the last OUTSIDE_WINDOW seconds.
function Apply.OutsideWrites()
	dropOldOutside()
	local last = outside[#outside]
	if not last then return nil end
	return { count = #outside, cvar = last.cvar, at = last.at }
end

ns.On("CVAR_UPDATE", function(name)
	if writing or not ns.db or type(name) ~= "string" then return end
	if name:lower() == RAID_CVAR:lower() then return checkRaidSet() end
	local cvar = outsideCvar(name)
	-- Only the cvars the addon manages: sound, map and addon cvars change all the time and would fill the log.
	if not cvar then return end
	ns.debug("cvar %s changed outside the addon", name)
	noteOutside(cvar)
	-- In combat or behind a loading screen it is another addon's or the game's own change, not the player's choice.
	if ns.InCombat() or ns.Location.ScreenUp() then return end
	local value = not smartOn() and not ns.Profiles.Sets(ns.Location.ProfileFor(), cvar) and ns.Get(cvar)
	if value then ns.db.original[cvar] = value end
end)

local function fps()
	local ok, value = pcall(GetFramerate)
	value = ok and tonumber(ns.plain(value))
	return value and string.format("%.0f", value) or "?"
end

-- Smart mode's plain status and its raw word; the plain one only from a Smart that has StatusText.
local function smartWords()
	local Smart = ns.Smart
	if not (Smart and Smart.Enabled()) then return "off", "off" end
	local ok, state = pcall(Smart.State)
	local raw = ok and type(state) == "table" and state.status or "on"
	local okText, text = pcall(function() return Smart.StatusText and Smart.StatusText() end)
	text = okText and type(text) == "string" and text ~= "" and text or nil
	return text or raw, raw, text
end

local OFF = "is turned off; turn it on in /fsg"
local SOURCE_WORDS = { place = "set for this place", type = "set for this kind of place", default = "no profile set for this place", held = "held" }

function ns.commands.status()
	local active = Apply.Active()
	local loc = active.loc
	local smart = smartWords()
	local switching = ns.db.options.switching and "" or " (turned off)"
	local source = SOURCE_WORDS[active.source] or active.source
	ns.log(string.format("%s · %s: %s (%s)%s · smart %s · %s fps", tostring(loc.name), ns.Location.LABELS[loc.key], active.profileName, source, switching, smart, fps()))
	local info = Apply.Pending()
	if info then
		local when = info.waitingCombat and not info.quiet and " for combat to end" or " " .. info.seconds .. " s (/fsg applynow applies it)"
		ns.log("texture change waiting" .. when)
	end
	if ns.Smart and ns.Smart.Enabled() then
		local goal = ns.Smart.Goal and ns.Smart.Goal(loc.key) or ns.db.smart.goal
		ns.log(string.format("smart goal %s · FPS capped at target: %s", goalName(goal) or tostring(goal), capped() and "yes" or "no"))
	end
	if Apply.RaidSet() then ns.log("the game's Raid and Battleground graphics set is in use here") end
end

-- A bug report a stranger can read: one fact per line, a label then the value. No character, realm, account or guild
-- name, no chat and no file paths, so it is safe to paste in public.
local OTHER_ADDONS = { "graphic", "fps", "frame", "perf" }

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then return ns.plain(a), ns.plain(b), ns.plain(c), ns.plain(d) end
end

local function onOff(cvar)
	local value = ns.Get(cvar)
	return value == "1" and "on" or value == "0" and "off" or "n/a"
end

local function cap(value, use)
	if onOff(use) == "off" then return "off" end
	return ns.Get(value) or "n/a"
end

local function adapters()
	local list = call(C_VideoOptions and C_VideoOptions.GetGxAdapterInfo)
	if type(list) ~= "table" then return nil end
	local names = {}
	for _, adapter in ipairs(list) do
		local name = type(adapter) == "table" and ns.plain(adapter.name)
		if type(name) == "string" and name ~= "" then names[#names + 1] = name end
	end
	return names[1] and table.concat(names, ", ") or nil
end

local function otherAddons()
	local AddOns = C_AddOns
	local count = tonumber(call(AddOns and AddOns.GetNumAddOns)) or 0
	local found = {}
	for i = 1, count do
		local name = call(AddOns.GetAddOnInfo, i)
		local loaded = type(name) == "string" and name ~= addonName and call(AddOns.IsAddOnLoaded, i)
		local lower = loaded and name:lower()
		for _, word in ipairs(OTHER_ADDONS) do
			if lower and lower:find(word, 1, true) then
				found[#found + 1] = name
				break
			end
		end
	end
	return found[1] and table.concat(found, ", ") or "none"
end

-- The values the game says this machine does not offer, over each checked setting's range.
local function notOffered()
	local out = {}
	for _, entry in ipairs(ns.Catalog.LIST) do
		local values = {}
		if entry.kind == "level" then
			for value = entry.min, entry.max do
				if not ns.Catalog.Supported(entry.cvar, value) then values[#values + 1] = ns.Catalog.Format(entry.cvar, value) end
			end
		end
		if values[1] then out[#out + 1] = entry.label .. " " .. table.concat(values, ", ") end
	end
	return out[1] and table.concat(out, "; ") or "none"
end

local BUSIEST = 3

local function smartLines(add)
	local smart, Smart = ns.db.smart, ns.Smart
	if not Smart then return add("Smart mode", "not loaded") end
	local ok, state = pcall(Smart.State)
	state = ok and type(state) == "table" and state or {}
	local _, raw, plain = smartWords()
	add("Smart mode", plain and plain .. " (" .. raw .. ")" or raw)
	local goal = state.goalKey or smart.goal
	add("Smart goal and pace", (goalName(goal) or tostring(goal)) .. ", " .. tostring(state.paceKey or smart.pace))
	add("FPS capped at target", capped() and "yes" or "no")
	add("Smart target", tostring(smart.target) .. " fps" .. (state.fps and ", now " .. state.fps .. " fps" or ""))
	add("Smart render scale", ns.Catalog.Format(RENDER_SCALE, smart.scaleFloor) .. " to " .. ns.Catalog.Format(RENDER_SCALE, smart.scaleMax))
	local at = Smart.MeasuredAt and call(Smart.MeasuredAt)
	add("Machine measured", tonumber(at) and date("%Y-%m-%d", at) or "never")
	local okLimit, limit = pcall(function() return Smart.Bottleneck and Smart.Bottleneck() end)
	limit = okLimit and type(limit) == "table" and limit
	if not limit then return end
	local ceiling = tonumber(limit.ceiling)
	add("Limit here", limit.cpu and "processor" or ceiling and string.format("%d fps", math.floor(ceiling + 0.5)) or "unknown")
	local busy = {}
	for _, addon in ipairs(ns.TopAddons(BUSIEST)) do busy[#busy + 1] = string.format("%s %d%%", addon.name, math.floor(addon.share + 0.5)) end
	if busy[1] then add("Busiest addons", table.concat(busy, ", ")) end
end

-- Signs that something is wrong: other writers, a stopped Smart loop, which city test the client allows.
local function healthLines(add)
	local writes = Apply.OutsideWrites()
	if writes then
		local ago = math.floor(math.max(0, time() - writes.at) / 60)
		add("Outside changes", string.format("%d in 10 min (last: %s, %d min ago)", writes.count, writes.cvar, ago))
	else
		add("Outside changes", "none")
	end
	local Smart = ns.Smart
	local ok, err = pcall(function() return Smart and Smart.LastError and Smart.LastError() end)
	err = ok and type(err) == "string" and err ~= "" and err:gsub("%s+", " "):sub(1, LINE_MAX) or nil
	add("Smart error", err or "none")
	add("City test", ns.Location.CityTest())
end

function ns.Report()
	local lines = {}
	local function add(label, value) lines[#lines + 1] = label .. ": " .. tostring(value) end
	local db, Catalog = ns.db, ns.Catalog

	lines[1] = "Forever Smart Graphics report"
	local version = call(C_AddOns and C_AddOns.GetAddOnMetadata, addonName, "Version")
	-- A copy run from source has the packager's @project-version@ placeholder, no number.
	add("Addon version", version and (tostring(version):find("%d") and version or "development build") or "n/a")
	local version, build, _, interface = call(GetBuildInfo)
	add("Client", tostring(version) .. " build " .. tostring(build) .. ", interface " .. tostring(interface))
	add("Graphics API", ns.Get("gxApi") or "n/a")
	add("Graphics cards", adapters() or "n/a")
	local width, height = call(GetPhysicalScreenSize)
	add("Window size", width and height and width .. " x " .. height or "n/a")
	local low, high = Catalog.Range(RENDER_SCALE)
	add("Render scale", Catalog.Format(RENDER_SCALE, ns.Get(RENDER_SCALE)) .. " (this machine " .. Catalog.Format(RENDER_SCALE, low) .. " to " .. Catalog.Format(RENDER_SCALE, high) .. ")")
	add("Frame cap", cap("maxFPS", "useMaxFPS"))
	add("Background frame cap", cap("maxFPSBk", "useMaxFPSBk"))
	add("Vertical sync", onOff("vsync"))
	add("Current fps", fps())
	local active = Apply.Active()
	local loc = active.loc
	add("Place", tostring(loc.name) .. " (" .. tostring(ns.Location.LABELS[loc.key] or loc.key) .. ", " .. tostring(loc.overrideKey) .. ")")
	add("Profile", active.profileName .. " (" .. (SOURCE_WORDS[active.source] or active.source) .. ")" .. (db.options.switching and "" or ", addon turned off"))
	local locked = {}
	for cvar in pairs(ns.Profiles.Locks(active.profileId)) do locked[#locked + 1] = Catalog.Get(cvar).label end
	table.sort(locked)
	add("Locked", locked[1] and table.concat(locked, ", ") or "none")
	smartLines(add)
	local limits = {}
	for cvar, value in pairs(db.limits) do limits[#limits + 1] = Catalog.Get(cvar).label .. " " .. (db.limitSides[cvar] or "max") .. " " .. Catalog.Format(cvar, value) end
	table.sort(limits)
	add("Machine limits", limits[1] and table.concat(limits, ", ") or "none")
	local refused = {}
	for cvar in pairs(db.unsupported) do refused[#refused + 1] = Catalog.Get(cvar).label end
	table.sort(refused)
	add("Settings this machine refused", refused[1] and table.concat(refused, ", ") or "none")
	add("Values the game does not offer here", notOffered())
	add("Raid and Battleground graphics set", (Apply.RaidSet() and "in use" or "not in use") .. " (option " .. onOff("RAIDsettingsEnabled") .. ")")
	add("Other graphics addons", otherAddons())
	lines[#lines + 1] = "Health:"
	healthLines(add)
	lines[#lines + 1] = "Settings now:"
	for _, entry in ipairs(Catalog.LIST) do add(entry.label .. " (" .. entry.cvar .. ")", Catalog.Format(entry.cvar, ns.Get(entry.cvar) or "n/a")) end
	return table.concat(lines, "\n")
end

function ns.commands.report() ns.ShowReport(ns.Report()) end

function ns.commands.use(args)
	local name = table.concat(args, " ")
	if name == "" then return ns.log("Usage: /fsg use <profile name>") end
	local id = ns.Profiles.FindByName(name)
	if not id then return ns.log("no profile named \"" .. name .. "\"") end

	ns.Profiles.AssignAll(id)
	local off = not ns.db.options.switching and " (Smart Graphics is turned off, so nothing changes until you turn it on)" or ""
	ns.log(ns.Profiles.Get(id).name .. " is now used everywhere" .. off)
end

local NONE_HELD = "no profile is held"

-- /fsg profile <name> | auto | toggle <name>, or alone to report. A profile's full name wins over the toggle form;
-- auto is the keyword only as the whole argument.
function ns.commands.profile(args)
	local Profiles = ns.Profiles
	local held, name = Profiles.Held(), table.concat(args, " ")
	if name == "" then return ns.log(held and "holding " .. Profiles.Get(held).name or NONE_HELD) end
	if not ns.db.options.switching then return ns.log(OFF) end

	local id = Profiles.FindByName(name)
	local release = not id and name:lower() == "auto"
	if not id and not release then
		if (args[1] or ""):lower() ~= "toggle" then return ns.log("no profile named \"" .. name .. "\"") end
		local rest = table.concat(args, " ", 2)
		if rest == "" then return ns.log("Usage: /fsg profile toggle <profile name>") end
		id = Profiles.FindByName(rest)
		if not id then return ns.log("no profile named \"" .. rest .. "\"") end
		release = id == held
	end
	if release then
		if not held then return ns.log(NONE_HELD) end
		Profiles.Hold(nil)
		return ns.log("back to switching by location")
	end

	Profiles.Hold(id)
	ns.log("holding " .. Profiles.Get(id).name .. " everywhere (/fsg profile auto goes back)")
end

function ns.commands.restore()
	Apply.RestoreOriginal()
	ns.log("put your original settings back and " .. OFF)
end

function ns.commands.applynow()
	if not Apply.ApplyPending() then ns.log("nothing is waiting") end
end
