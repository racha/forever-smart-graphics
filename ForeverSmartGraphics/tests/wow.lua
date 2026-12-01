-- Shared WoW stubs for the specs (adapted from Forever Controller Tweaks' harness). Not a spec itself.
-- local W = dofile(here .. "/wow.lua")(here .. "/..", { db = ..., cvars = ..., files = ... })
--   W.cvars[name]         the CVar store (strings); W.ignore[name] = value makes a write read back that value instead.
--   W.clamp[name] = n caps a write at n, like a client limit.
--   W.cascade[name] = fn(value) runs after a write, like a graphics* preset rewriting engine cvars.
--   W.instance / W.resting / W.mapID / W.zone / W.subzone / W.bind   what the location APIs return (W.bind: GetBindLocation).
--   W.cityMaps[mapID]     true for a city map (C_Map.IsCityMap); defaults to the capitals.
--   opts.maxScale / opts.aa   what GetMaxRenderScale and AntiAliasingSupported return (read when the Catalog loads).
--   W.meta[field]         what C_AddOns.GetAddOnMetadata returns (Version, X-Website).
--   W.writes              every SetCVar call in order: { cvar, value }.
--   W.run(seconds, fps)   advances the clock frame by frame, running OnUpdate, tickers and timers.
--   W.graphicsSet         what GetCurrentGraphicsSetting returns (0 normal, 1 the Raid and Battleground set).
--   W.vrn[cvar][value]    the error index the game's value-support checks return (nil: supported).
--   W.addons              other addons { name, loaded }; W.profiler { recent, peak, top, app, all } or nil (no profiler).
--   W.titles[name]        an addon's title (C_AddOns.GetAddOnTitle), colour codes and all.
--   W.player              the character, realm, account and guild names the report must never show.
local ENGINE = { "Core.lua", "NewsData.lua", "News.lua", "Catalog.lua", "Profiles.lua", "Location.lua", "Apply.lua" }

local DEFAULT_CVARS = {
	graphicsShadowQuality = "3", graphicsLiquidDetail = "2", graphicsPBRLiquidDetail = "1", graphicsParticleDensity = "4",
	graphicsSSAO = "3", graphicsDepthEffects = "2", graphicsComputeEffects = "2", graphicsOutlineMode = "1",
	graphicsTextureResolution = "2", graphicsSpellDensity = "1", graphicsProjectedTextures = "1", graphicsLightMode = "1",
	graphicsViewDistance = "5", graphicsEnvironmentDetail = "5", graphicsGroundClutter = "5",
	RenderScale = "0.75", ResampleQuality = "3", textureFilteringMode = "5",
	shadowSoft = "0", groundEffectDensity = "64", groundEffectDist = "200", groundEffectFade = "100", terrainLodDist = "450",
	wmoLodDist = "650", horizonStart = "1500", lodObjectCullSize = "20", lodObjectFadeScale = "90", sunShafts = "1",
	weatherDensity = "2", ffxglow = "1", reflectionMode = "1", shadowTextureSize = "2048", vrsValar = "0", shadowrt = "0",
	shadowNumCascades = "3", assaoBlurPassCount = "2", ResampleAlwaysSharpen = "0", ResampleSharpness = "1", doodadLodScale = "100",
	ffxAntiAliasingMode = "1", useTargetFPS = "1", targetFPS = "60", maxFPS = "73", useMaxFPS = "1",
}

return function(dir, opts)
	opts = opts or {}
	local W = { now = 100, combat = false, lines = {}, frames = {}, tickers = {}, timers = {}, writes = {}, fps = 60 }

	local function copy(v)
		if type(v) ~= "table" then return v end
		local o = {}
		for k, x in pairs(v) do o[k] = copy(x) end
		return o
	end
	W.copy = copy

	function W.same(a, b)
		if type(a) ~= "table" or type(b) ~= "table" then return a == b end
		for k, v in pairs(a) do if not W.same(v, b[k]) then return false end end
		for k in pairs(b) do if a[k] == nil then return false end end
		return true
	end

	W.cvars = copy(DEFAULT_CVARS)
	for k, v in pairs(opts.cvars or {}) do W.cvars[k] = v end
	W.ignore, W.cascade, W.clamp = {}, {}, {}
	W.instance = { "", "none", 0, "", 0, 0, false, 0 }
	W.resting, W.mapID, W.zone, W.subzone, W.bind = false, 1412, "Mulgore", "", "Thunder Bluff"
	W.levels = opts.levels

	local function lowerKey(name)
		for k in pairs(W.cvars) do if k:lower() == name:lower() then return k end end
		return name
	end

	function print(msg) W.lines[#W.lines + 1] = tostring(msg) end
	function date() return "12:00:00 " end
	function GetTime() return W.now end
	function time() return math.floor(W.now) end
	function GetFramerate() return W.fps end
	function InCombatLockdown() return W.combat end
	function UnitAffectingCombat() return W.combat end
	function GetBuildInfo() return "1.60.1", "12345", "", 16001 end
	function GetMinRenderScale() return 0.33 end
	function GetMaxRenderScale() return opts.maxScale or 2.0 end
	-- opts.aa = { fxaa, cmaa, cmaa2 } (default all supported); false removes the API.
	AntiAliasingSupported = opts.aa ~= false and function() return (table.unpack or unpack)(opts.aa or { true, true, true }) end or nil
	function GetInstanceInfo() return (table.unpack or unpack)(W.instance) end
	function IsResting() return W.resting end
	function GetRealZoneText() return W.zone end
	function GetSubZoneText() return W.subzone end
	function GetBindLocation() return W.bind end
	-- Stormwind, Ironforge, Undercity, Thunder Bluff, Darnassus, Orgrimmar as zone maps (84..90) and as 1453..1458.
	W.cityMaps = { [84] = true, [85] = true, [87] = true, [88] = true, [89] = true, [90] = true }
	for id = 1453, 1458 do W.cityMaps[id] = true end
	C_Map = { GetBestMapForUnit = function() return W.mapID end, IsCityMap = function(id) return W.cityMaps[id] == true end }
	-- Optional table { [cvar] = { [level] = value } }; nil makes the Catalog fall back to its straight line.
	function GetGraphicsCVarValueForQualityLevel(cvar, level)
		if not W.levels then error("no quality table") end
		local row = W.levels[cvar]
		return row and row[level] or level
	end
	SlashCmdList = {}
	-- Version defaults to the repo checkout's dev build; set W.meta.Version (or opts.meta) per test.
	W.meta = opts.meta or { Version = "@project-version@", ["X-Website"] = "https://example.invalid/fsg" }
	W.graphicsSet, W.vrn, W.addons, W.titles = 0, {}, {}, {}
	W.player = { name = "Zorbadin", realm = "Moonglade", account = "ZorbAccount#1234", guild = "Knights of Zorb" }
	function GetCurrentGraphicsSetting() return W.graphicsSet end
	function IsGraphicsCVarValueSupported(cvar, value) return (W.vrn[cvar] or {})[value] end
	function IsGraphicsSettingValueSupported(cvar, value) return (W.vrn[cvar] or {})[value] end
	function GetPhysicalScreenSize() return 2560, 1440 end
	function UnitName() return W.player.name end
	function GetRealmName() return W.player.realm end
	function GetNormalizedRealmName() return W.player.realm end
	function GetGuildInfo() return W.player.guild end
	function BNGetInfo() return nil, W.player.account end
	-- A spec may set C_VideoOptions before new() (secondary lighting): kept, the adapter list added.
	C_VideoOptions = C_VideoOptions or {}
	C_VideoOptions.GetGxAdapterInfo = function() return { { name = "Apple M2 Pro", isLowPower = false, isExternal = false } } end
	-- W.profiler.top = { { addon, ms } } busiest first, .app / .all the game's and all addons' time (GetTopKAddOnsForMetric).
	C_AddOnProfiler = {
		IsEnabled = function() return W.profiler ~= nil end,
		GetAddOnMetric = function(_, metric) return W.profiler and (metric == 4 and W.profiler.peak or W.profiler.recent) or 0 end,
		GetApplicationMetric = function() return W.profiler and W.profiler.app or 0 end,
		GetOverallMetric = function() return W.profiler and W.profiler.all or 0 end,
		GetTopKAddOnsForMetric = function(_, k)
			local out = {}
			for i, row in ipairs(W.profiler and W.profiler.top or {}) do
				if i <= k then out[i] = { addOnName = row[1], metricValue = row[2] } end
			end
			return out
		end,
	}
	C_AddOns = {
		GetAddOnMetadata = function(_, field) return W.meta[field] end,
		GetAddOnTitle = function(name) return W.titles[name] or name end,
		GetNumAddOns = function() return #W.addons end,
		GetAddOnInfo = function(i) return W.addons[i][1], W.addons[i][1] end,
		IsAddOnLoaded = function(i) return W.addons[i][2], W.addons[i][2] end,
	}

	C_CVar = {
		GetCVar = function(name) return W.cvars[lowerKey(name)] end,
		SetCVar = function(name, value)
			local key = lowerKey(name)
			W.writes[#W.writes + 1] = { key, value }
			local limit = W.clamp[key]
			if limit and tonumber(value) > limit then value = limit end
			W.cvars[key] = W.ignore[key] or tostring(value)
			W.fire("CVAR_UPDATE", key)
			if W.cascade[key] then W.cascade[key](value) end
			return true
		end,
	}

	function CreateFrame()
		local f = { events = {}, scripts = {}, shown = true }
		function f:RegisterEvent(e) self.events[e] = true end
		function f:SetScript(name, fn) self.scripts[name] = fn end
		function f:Show() self.shown = true end
		function f:Hide() self.shown = false end
		W.frames[#W.frames + 1] = f
		return f
	end

	C_Timer = {
		NewTicker = function(interval, fn)
			local t = { fn = fn, interval = interval, nextAt = W.now + interval }
			function t:Cancel() self.cancelled = true end
			W.tickers[#W.tickers + 1] = t
			return t
		end,
		After = function(delay, fn) W.timers[#W.timers + 1] = { at = W.now + delay, fn = fn } end,
	}

	ForeverSmartGraphicsDB = opts.db
	W.ns = {}
	for _, file in ipairs(opts.files or ENGINE) do
		assert(loadfile(dir .. "/" .. file))("ForeverSmartGraphics", W.ns)
	end

	function W.fire(event, ...)
		for _, f in ipairs(W.frames) do
			if f.events[event] then f.scripts.OnEvent(f, event, ...) end
		end
	end

	function W.run(seconds, fps)
		fps = fps or 30
		for _ = 1, math.max(1, math.floor((seconds or 0.2) * fps + 0.5)) do
			W.now = W.now + 1 / fps
			for _, f in ipairs(W.frames) do
				if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1 / fps) end
			end
			for _, t in ipairs(W.tickers) do
				if not t.cancelled and W.now >= t.nextAt - 1e-9 then
					t.nextAt = t.nextAt + t.interval
					t.fn()
				end
			end
			local due = {}
			for i = #W.timers, 1, -1 do if W.timers[i].at <= W.now + 1e-9 then table.insert(due, 1, table.remove(W.timers, i)) end end
			for _, t in ipairs(due) do t.fn() end
		end
	end

	function W.liveTickers()
		local n = 0
		for _, t in ipairs(W.tickers) do if not t.cancelled then n = n + 1 end end
		return n
	end

	function W.login()
		W.fire("ADDON_LOADED", "ForeverSmartGraphics")
		W.fire("PLAYER_LOGIN")
		W.fire("PLAYER_ENTERING_WORLD", true, false)
		W.fire("LOADING_SCREEN_DISABLED")
		W.run(1)
	end

	function W.setCombat(on)
		W.combat = on
		W.fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
	end

	function W.slash(msg) SlashCmdList.FOREVERSMARTGRAPHICS(msg) end

	function W.said(pattern)
		for _, line in ipairs(W.lines) do if line:find(pattern) then return true end end
		return false
	end

	function W.wrote(cvar)
		for i, w in ipairs(W.writes) do if w[1] == cvar then return i, w[2] end end
	end

	function W.clearWrites() W.writes = {} end

	return W
end
