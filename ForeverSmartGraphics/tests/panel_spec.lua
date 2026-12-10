-- Settings window, toast and entry points over a stub ns and
-- the panel stub: lua ForeverSmartGraphics/tests/panel_spec.lua. Opens each page, steps a profile row, opens More,
-- renames through the name box, toggles smart mode, shows the toast and presses Apply now, closes on combat, and
-- checks that no Blizzard UI the panel must avoid was touched and no stray global was made.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local dir = here .. "/.."
local W = dofile(here .. "/panel_stub.lua")
local FILES = { "Panel/Shared.lua", "Panel/Window.lua", "Panel/ProfilesTab.lua", "Panel/LocationsTab.lua", "Panel/SmartTab.lua", "Panel/GeneralTab.lua", "Panel/OverviewTab.lua", "Panel/Toast.lua", "Panel/Calibrate.lua", "Panel/WhatsNew.lua", "Panel/Panel.lua" }

local checks = 0
local function check(ok, msg)
	checks = checks + 1
	if not ok then error("FAIL: " .. msg, 2) end
end

-- The engine as the contract describes it, in memory; calls are recorded.
local function stubNS(withSmart)
	local ns, handlers, calls = { commands = {} }, {}, {}
	ns.calls = calls
	local function call(name, ...) calls[#calls + 1] = { name, ... } end
	function ns.On(event, fn)
		handlers[event] = handlers[event] or {}
		table.insert(handlers[event], fn)
		if event == "FSG_READY" and ns.ready then fn() end
	end
	function ns.Fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(...) end end
	function ns.log(msg) W.log[#W.log + 1] = msg end
	function ns.plain(v) return v end
	function ns.TogglePanel() end
	function ns.InCombat() return W.combat end
	-- The news contract over a fake state the spec sets; Close records what it was given.
	local news = {}
	ns.news = news
	ns.News = {
		Running = function() return news.running end,
		Pending = function() return news.pending end,
		Current = function() return news.current end,
		Website = function() return news.website end,
		Close = function(never)
			call("NewsClose", never)
			news.pending = nil
			if never == true then news.never = true end
		end,
	}

	ns.db = {
		options = { switching = true, debug = false, minimap = { shown = true, angle = 200 } },
		profiles = {
			default = { id = "default", name = "Default", values = { graphicsShadowQuality = 3 } },
			p1 = { id = "p1", name = "City", values = { RenderScale = 0.8 } },
		},
		profileOrder = { "default", "p1" }, nextId = 2,
		locations = { city = "p1" },
		overrides = { ["map:84"] = { profile = "p1", name = "Stormwind City" } },
		smart = { enabled = false, measureOffered = true, target = 60, scaleFloor = 0.6, goal = "balanced", pace = "balanced", goals = {}, learned = { city = { values = { RenderScale = 0.75 }, gains = { RenderScale = { ema = 5, n = 3 } }, t = 1700000000 } } },
		unsupported = { vrsValar = true },
		limits = { shadowSoft = 0 },
	}
	local db = ns.db

	local LIST = {
		{ cvar = "graphicsShadowQuality", group = "quality", label = "Shadow quality", desc = "How sharp and how far shadows draw.", impact = "medium", kind = "level", min = 0, max = 5, step = 1, names = { [0] = "Low", "Fair", "Good", "High", "Ultra", "Ultra High" } },
		{ cvar = "graphicsTextureResolution", group = "quality", label = "Texture resolution", kind = "level", min = 0, max = 2, step = 1, heavy = true, names = { [0] = "Low", "Good", "High" } },
		{ cvar = "graphicsViewDistance", group = "quality", label = "View distance", kind = "level", min = 0, max = 9, step = 1 },
		{ cvar = "vrsValar", group = "hidden", label = "Variable rate shading", kind = "level", min = 0, max = 2, step = 1, names = { [0] = "Off", "Standard", "Aggressive" } },
		{ cvar = "RenderScale", group = "render", label = "Render scale", kind = "scale", min = 0.33, max = 1, step = 0.05 },
		{ cvar = "shadowSoft", group = "hidden", label = "Soft shadows", kind = "level", min = 0, max = 1, step = 1, names = { [0] = "Off", "On" } },
		{ cvar = "groundEffectDensity", group = "hidden", label = "Grass density", kind = "range", min = 16, max = 256, step = 16 },
		{ cvar = "shadowTextureSize", group = "hidden", label = "Shadow map size", kind = "choice", choices = { 512, 1024, 2048 }, min = 512, max = 2048 },
	}
	-- Enough Detail rows that the editor scrolls.
	for i = 1, 14 do LIST[#LIST + 1] = { cvar = "detail" .. i, group = "hidden", label = "Detail " .. i, kind = "level", min = 0, max = 3, step = 1 } end
	local byName = {}
	for _, entry in ipairs(LIST) do byName[entry.cvar] = entry end
	ns.Catalog = {
		Preset = function(key) for _, p in ipairs(ns.Catalog.PRESETS) do if p.key == key then return p end end end,
		BuildPreset = function(key) local p = ns.Catalog.Preset(key) return p and p.build() end,
		LIST = LIST, GROUPS = { "quality", "render", "hidden" },
		PRESETS = {
			{ key = "low", name = "Low", build = function() return { graphicsShadowQuality = 0, RenderScale = 1 } end },
			{ key = "fair", name = "Fair", build = function() return { graphicsShadowQuality = 1, RenderScale = 1 } end },
			{ key = "good", name = "Good", build = function() return { graphicsShadowQuality = 2, RenderScale = 1 } end },
			{ key = "high", name = "High", build = function() return { graphicsShadowQuality = 3, RenderScale = 1 } end },
			{ key = "ultra", name = "Ultra", build = function() return { graphicsShadowQuality = 4, RenderScale = 1 } end },
			{ key = "beyond", name = "Beyond Ultra", build = function() return { graphicsShadowQuality = 5, RenderScale = 1, shadowSoft = 1 } end },
			{ key = "fps", name = "Max FPS", build = function() return { graphicsShadowQuality = 0, RenderScale = 0.6 } end },
		},
		Same = function(cvar, a, b)
			a, b = tonumber(a), tonumber(b)
			return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6
		end,
		Get = function(cvar) return byName[cvar] end,
		Range = function(cvar) local e = byName[cvar] return e and e.min, e and e.max end,
		Clamp = function(cvar, v)
			local e = byName[cvar]
			if not e then return nil end
			if e.choices then return e.choices[1] end
			return math.max(e.min, math.min(e.max, math.floor(v / e.step + 0.5) * e.step))
		end,
		Step = function(cvar, v, d)
			local e = byName[cvar]
			if e.choices then
				for i, c in ipairs(e.choices) do if c == v then return e.choices[i + d] end end
				return nil
			end
			local n = math.floor((v + d * e.step) * 100 + 0.5) / 100
			if n < e.min or n > e.max then return nil end
			return n
		end,
		Impact = function(cvar)
			if cvar == "graphicsShadowQuality" then return "high", 11, "measured" end
			if cvar == "RenderScale" then return "very high", nil, "probe" end
			local e = byName[cvar]
			return e and e.impact
		end,
		Format = function(cvar, v)
			if cvar == "RenderScale" then return string.format("%d%%", math.floor(v * 100 + 0.5)) end
			local names = byName[cvar] and byName[cvar].names
			return names and names[v] or tostring(v)
		end,
	}

	local P = {}
	ns.Profiles = P
	function P.List()
		local list = {}
		for _, id in ipairs(db.profileOrder) do list[#list + 1] = { id = id, name = db.profiles[id].name } end
		return list
	end
	function P.Get(id) return db.profiles[id] end
	-- The hold contract: one profile everywhere until released; refused while switching is off.
	function P.Hold(id)
		call("Hold", id)
		if db.options.switching == false or (id and not db.profiles[id]) then return false end
		if db.held == id then return true end
		local previous = db.held
		db.held = id
		ns.Fire("FSG_PROFILES_CHANGED", id or previous)
		return true
	end
	function P.Held() return db.held and db.profiles[db.held] and db.held or nil end
	function P.Create(name, values)
		local id = "p" .. db.nextId
		db.nextId = db.nextId + 1
		db.profiles[id] = { id = id, name = name, values = values or {} }
		db.profileOrder[#db.profileOrder + 1] = id
		call("Create", name)
		return id
	end
	function P.FromPreset(key) call("FromPreset", key) return P.Create(key) end
	function P.FromCurrent(name) call("FromCurrent", name) return P.Create(name) end
	function P.Copy(id) call("Copy", id) return P.Create(db.profiles[id].name .. " 2") end
	function P.Rename(id, name) call("Rename", id, name) db.profiles[id].name = name return name end
	function P.Delete(id)
		call("Delete", id)
		db.profiles[id] = nil
		for i, v in ipairs(db.profileOrder) do if v == id then table.remove(db.profileOrder, i) end end
	end
	function P.SetValue(id, cvar, value) call("SetValue", id, cvar, value) db.profiles[id].values[cvar] = value; ns.Fire("FSG_PROFILES_CHANGED", id) end
	-- The profile-locks contract (Engine): own locks per profile, Default's cover every other profile.
	local function locksOf(id) return (db.profiles[id] or {}).locks or {} end
	function P.SetLock(id, cvar, on)
		call("SetLock", id, cvar, on)
		if not db.profiles[id] then return false end
		db.profiles[id].locks = db.profiles[id].locks or {}
		db.profiles[id].locks[cvar] = on and true or nil
		ns.Fire("FSG_PROFILES_CHANGED", id)
		return true
	end
	function P.Locked(id, cvar)
		if id ~= "default" and locksOf("default")[cvar] then return "default" end
		if locksOf(id)[cvar] then return "own" end
	end
	function P.Inherited(id, cvar)
		if id ~= "default" and db.profiles.default.values[cvar] ~= nil then return db.profiles.default.values[cvar], "Default" end
		return 1, "your original"
	end
	function P.Effective(id)
		local out = {}
		for _, entry in ipairs(LIST) do
			local own = db.profiles[id] and db.profiles[id].values[entry.cvar]
			out[entry.cvar] = own ~= nil and own or (P.Inherited(id, entry.cvar))
		end
		return out
	end
	function P.Assign(key, id) call("Assign", key, id) db.locations[key] = id end
	function P.AssignAll(id) call("AssignAll", id) end
	function P.SetOverride(key, name, id) call("SetOverride", key, name, id) db.overrides[key] = { profile = id, name = name } end
	function P.RemoveOverride(key) call("RemoveOverride", key) db.overrides[key] = nil end

	local KEYS = { "city", "outdoor", "dungeon", "raid", "battleground", "arena" }
	local loc = { key = "city", overrideKey = "map:1453", name = "Stormwind Keep" }
	ns.Location = {
		KEYS = KEYS,
		LABELS = { city = "City", outdoor = "Open world", dungeon = "Dungeon", raid = "Raid", battleground = "Battleground", arena = "Arena" },
		Current = function() return loc end,
		ProfileFor = function(l, assigned)
			call("ProfileFor", l, assigned)
			if db.held and not assigned then return db.held, "held" end
			return "p1", "type"
		end,
	}
	ns.Apply = {
		Active = function()
			if ns.activeOverride then return ns.activeOverride end
			if db.held then return { loc = loc, profileId = db.held, profileName = db.profiles[db.held].name, source = "held" } end
			return { loc = loc, profileId = "p1", profileName = "City", source = "type" }
		end,
		SetSwitching = function(on) call("SetSwitching", on) db.options.switching = on end,
		RestoreOriginal = function() call("RestoreOriginal") end,
		ApplyPending = function(...) call("ApplyPending", ...) end,
		Refresh = function(...) call("Refresh", ...) end,
		Target = function() return ns.target or {} end,
		Pending = function() return ns.pending end,
		OutsideWrites = function() return ns.outsideWrites end,
	}
	if withSmart then
		ns.Smart = {
			Enabled = function() return db.smart.enabled end,
			SetEnabled = function(on) call("SetEnabled", on) db.smart.enabled = on end,
			SetTarget = function(fps) call("SetTarget", fps) db.smart.target = fps end,
			SetFloor = function(scale) call("SetFloor", scale) db.smart.scaleFloor = scale end,
			SetScaleMax = function(scale)
				call("SetScaleMax", scale)
				db.smart.scaleMax = math.max(1, math.min(2, byName.RenderScale.max, scale))
				return db.smart.scaleMax
			end,
			Areas = function() return ns.areas end,
			ForgetArea = function(key) call("ForgetArea", key) end,
			State = function() return ns.smartState or { status = db.smart.enabled and (ns.preAdjusted and "pre-adjusted" or "holding") or "off", area = ns.preAdjusted and { key = "map:85", name = "Orgrimmar" }, fps = 58, target = db.smart.target, cap = 73, locKey = "city", locked = ns.smartLocked, last = { cvar = "RenderScale", from = 0.75, to = 0.7, t = 1 } } end,
			ResetLearning = function(key) call("ResetLearning", key) end,
			DismissSuggestion = function(key) call("DismissSuggestion", key) end,
			AdjustPlace = function(key)
				call("AdjustPlace", key)
				if ns.adjustRefusal then return false, ns.adjustRefusal end
				return true
			end,
			SetSuggest = function(on) call("SetSuggest", on) db.options.suggest = on end,
			Cap = function() return not not db.smart.capAtTarget end,
			LastError = function() return ns.smartError end,
			SetCap = function(on) call("SetCap", on) db.smart.capAtTarget = on or nil end,
			GOALS = {
				{ key = "fps", name = "Performance", desc = "Holds your target first; trims effects early." },
				{ key = "balanced", name = "Balanced", desc = "The best picture that holds the target." },
				{ key = "fidelity", name = "Fidelity", desc = "The target is a minimum; spends headroom on looks." },
				{ key = "battery", name = "Battery Saver", desc = "Saves battery: caps your FPS at the target and never raises quality above your profile." },
			},
			PACES = {
				{ key = "aggressive", name = "Aggressive", desc = "Changes on the go, reacts in a second or two." },
				{ key = "balanced", name = "Balanced", desc = "Changes on the go with calm rules." },
				{ key = "smooth", name = "Smooth", desc = "Changes only when you enter a new area." },
			},
			Goal = function(locKey) return db.smart.goals[locKey or "city"] or db.smart.goal end,
			Pace = function() return db.smart.pace end,
			SetGoal = function(key) call("SetGoal", key) db.smart.goal = key end,
			SetPace = function(key) call("SetPace", key) db.smart.pace = key end,
			SetLocationGoal = function(locKey, key) call("SetLocationGoal", locKey, key) db.smart.goals[locKey] = key end,
			CancelAdjust = function() call("CancelAdjust") end,
			Suggestion = function() return ns.suggestion end,
			AdjustState = function() return ns.adjust or { running = false } end,
			SaveAsProfile = function(key, name) call("SaveAsProfile", key, name) return P.Create(name) end,
		}
	end
	ns.areas = {
		{ key = "map:85", name = "Orgrimmar", locKey = "city", fps = 52, minFps = 31, lagShare = 0.4, seconds = 600, combatDrop = 0.25, learned = true, t = 1700000000 },
		{ key = "map:1", name = "Durotar", locKey = "outdoor", fps = 64, minFps = 50, lagShare = 0.12, seconds = 300 },
	}
	if withSmart then
		local cal = { running = false, target = 60, scenes = {} }
		ns.cal = cal
		ns.Calibrate = {
			Start = function(fps)
				call("CalStart", fps)
				cal.running, cal.target = true, fps
				cal.scenes = { { locKey = "city", label = "City", seconds = 10, done = false }, { locKey = "outdoor", label = "Open world", seconds = 0, done = false } }
				cal.current = { locKey = "city", label = "City", status = "searching", seconds = 10 }
				cal.hint = "Walk around a city."
			end,
			Finish = function() call("CalFinish") cal.running = false return P.Create("Best for 60 FPS") end,
			Stop = function() call("CalStop") cal.running, cal.measure = false, nil end,
			State = function() return cal end,
			-- Contract 1: the machine measurement, refused with ns.measureRefusal.
			Measure = function()
				call("Measure")
				if ns.measureRefusal then return false, ns.measureRefusal end
				cal.running, cal.measure = true, { index = 1, total = 12, cvar = "graphicsShadowQuality", label = "Shadow quality", seconds = 0 }
				return true
			end,
		}
	end
	return ns
end

local function last(ns, name)
	for i = #ns.calls, 1, -1 do if ns.calls[i][1] == name then return ns.calls[i] end end
end

local before = {}
for k in pairs(_G) do before[k] = true end

local function load(ns)
	for _, file in ipairs(FILES) do assert(loadfile(dir .. "/" .. file))("ForeverSmartGraphics", ns) end
	ns.ready = true
	ns.Fire("FSG_READY")
	return ns.UI
end

local ns = stubNS(true)
local UI = load(ns)
local L = UI.L

-- Entry points: the minimap button, /fsg replaced, the compartment opens on the next frame.
check(ForeverSmartGraphicsMinimapButton and ForeverSmartGraphicsMinimapButton:IsShown(), "minimap button shown")
ForeverSmartGraphics_OnCompartmentClick()
check(UI.Current() == nil, "compartment waits a frame")
W.advance(0.05)
local main = UI.Main()
local N = UI.N
check(main and UI.Current() == main and main:IsShown(), "compartment opens the window")
check(main.w == 920 and main.h == 724, "window is the Settings panel's 920 x 724")
check(main.NineSlice.Text:GetText() == "Forever Smart Graphics", "title")
check(main.portrait and main.portrait.texture == "Interface\\AddOns\\ForeverSmartGraphics\\Media\\portrait" and main.portrait.w == 62 and main.portrait.x == -5 and main.portrait.y == 7, "the round portrait: our logo, 62 at -5, 7")
check(main.portraitMask.texture == "Interface\\CharacterFrame\\TempPortraitAlphaMask" and main.portrait.masks and main.portrait.masks[1] == main.portraitMask, "masked round by the native portrait mask")
check(main.NineSlice.Text.point == "LEFT" and main.NineSlice.Text.x == 58, "the title moves right of the portrait")
ns.TogglePanel()
check(UI.Current() == nil and not main:IsShown(), "/fsg closes")
ns.TogglePanel()
check(main:IsShown(), "/fsg opens")

local function nodeWhere(pred)
	for _, node in ipairs(main.nodes) do if pred(node) then return node end end
end
local function labelled(text) return nodeWhere(function(n) return not n.category and n.region.label and n.region.label:GetText() == text end) end
local function category(key) return nodeWhere(function(n) return n.category == key end) end
local function row(cvar) return nodeWhere(function(n) return n.region.cvar == cvar end) end
local function buttonNode(label) return nodeWhere(function(n) return n.region:GetText() == label end) end
local function open(key) category(key).region:Click() end
local function listRows() return UI.List.Frame().rows end
local function tooltipFrame()
	for _, f in ipairs(W.frames) do if f.lines and f.actions and f.title then return f end end
end
local function tipLineOf(text)
	for _, fs in ipairs(tooltipFrame().lines) do if fs:IsShown() and fs:GetText() == text then return fs end end
end

-- The page list (Graphics: Overview, Profiles, Locations, Smart mode; Addon: Options); the window opens on Overview.
local cats = {}
for _, n in ipairs(main.nodes) do if n.category then cats[#cats + 1] = n.category end end
check(table.concat(cats, ",") == "overview,profiles,locations,smart,general", "pages: " .. table.concat(cats, ","))
check(main.list.headers[1].label:GetText() == L.CAT_GRAPHICS and main.list.headers[2].label:GetText() == L.CAT_ADDON, "two headers: Graphics and Addon")
check(UI.Selection().key == "overview" and main.canvas.title:GetText() == L.TAB_OVERVIEW, "opens on Overview")
check(category("overview").region.texture.atlas == "Options_List_Active" and category("general").region.label:GetText() == "Options", "native list, Options renamed")
check(main.nodes[1].category == nil, "the page's first control comes first in the focus order")

-- The status strip: Here > Profile > Smart, the FPS against the goal; each segment a link.
local strip = main.strip
check(strip.x == 62 and strip.y == -27 and strip.h == 37, "strip in the native tab band, right of the portrait")
check(strip.here.value.w >= #strip.here.value:GetText() * 6 and strip.here.w >= 8 * 2 + strip.here.caption:GetStringWidth() + 6 + strip.here.value.w - 1, "the Here value keeps its whole text inside its segment, clear of the chevron")
check(strip.here.value:GetText() == "Stormwind Keep · City" and strip.profile.value:GetText() == "City" and strip.smart.value:GetText() == L.STRIP_OFF, "Here, Profile, Smart off")
check(strip.fps:GetText() == "60 fps" and strip.target:GetText() == "target 60" and strip.fps.textColor[2] == 1 and strip.fps.textColor[1] < 0.5, "FPS green at the goal, its target")
check(math.abs(strip.fill.w - 96 * 60 / 90) < 1e-6, "the meter fills fps / (goal x 1.5)")
strip.here:Fire("OnEnter")
check(UI.TooltipOwner() == strip.here and tipLineOf("Stormwind Keep counts as city."), "Here tooltip")
strip.here:Fire("OnLeave")
strip.profile:Fire("OnEnter")
check(tipLineOf("City zones use the profile City."), "Profile tooltip: the why line")
strip.profile:Fire("OnLeave")
strip.here:Click()
check(UI.Selection().key == "locations", "Here opens Locations")
strip.profile:Click()
check(UI.Selection().key == "profile" and UI.Selection().id == "p1", "Profile opens the active profile's editor")
strip.smart:Click()
check(UI.Selection().key == "smart", "Smart opens Smart mode")
check(main.status:GetText() == "", "the bottom line is empty until a confirmation")

-- Overview: why, the profile here and its preset, Smart mode, target, style, Find my best settings, by location.
open("overview")
local page = labelled("Profile for City").region:GetParent()
check(page.why:GetText():find("Stormwind Keep", 1, true) and page.why:GetText():find("City zones use the profile", 1, true) and page.why:GetText():find(L.WHY_EXACT, 1, true), "why sentence: " .. page.why:GetText())
local here = labelled("Profile for City")
check(here.region.choice.text:GetText() == "City" and here.region.buttons[1]:GetText() == L.EDIT, "Profile for City with Edit")
here.region:Click()
check(UI.List.IsOpen() and listRows()[1].name:GetText() == "Default" and listRows()[2].name:GetText() == "City", "the profile list")
listRows()[1]:Click()
check(last(ns, "Assign")[2] == "city" and last(ns, "Assign")[3] == nil, "picking Default clears the type")
labelled("Profile for City").region:Click()
listRows()[2]:Click()
check(last(ns, "Assign")[3] == "p1", "picking a profile assigns it")
labelled("Profile for City").region.buttons[1]:Click()
check(UI.Selection().key == "profile" and UI.Selection().id == "p1", "Edit opens the editor")
open("overview")
local preset = labelled(L.QUALITY_PRESET)
check(preset.region.choice.text:GetText() == L.PRESET_CUSTOM, "City matches no preset: Custom")
preset.region:Click()
check(listRows()[1].name:GetText() == "Max FPS" and listRows()[7].name:GetText() == "Beyond Ultra", "presets left to right: Max FPS ... Beyond Ultra")
listRows()[5]:Click()
check(UI.DialogShown() and ForeverSmartGraphicsDialog.Text:GetText() == "Replace City's settings with High?", "Custom asks before replacing")
local calls = #ns.calls
ForeverSmartGraphicsDialog.Button1:Click()
local p1 = ns.db.profiles.p1.values
check(p1.graphicsShadowQuality == 3 and p1.RenderScale == 1 and #ns.calls > calls, "the preset's values replace the profile's own")
W.advance(0.05)
check(labelled(L.QUALITY_PRESET).region.choice.text:GetText() == "High", "it now reads High")
calls = #ns.calls
main:Focus(labelled(L.QUALITY_PRESET))
W.press(main, "PADDLEFT")
check(not UI.DialogShown() and p1.graphicsShadowQuality == 2, "a matching preset steps without asking (left = more FPS)")
ns.db.profiles.p1.values = { RenderScale = 0.8 }
p1 = ns.db.profiles.p1.values
main:Refresh()
local smartRow = labelled(L.SMART)
check(smartRow.region.hint:GetText() == L.SMART_HINT and not smartRow.region.control.check:IsShown(), "Smart mode off, with its hint")
check(labelled(L.GOAL) == nil and labelled(L.PACE) == nil and page.goal and page.goal.label.font == "GameFontDisable" and page.pace.disabled and not page.pace.control:IsEnabled(), "Goal and the pace box are greyed (not focus stops) while Smart is off")
main:Focus(labelled(L.TARGET))
W.press(main, "PADDRIGHT")
check(last(ns, "SetTarget")[2] == 65, "Target FPS steps by 5, Smart off too")
labelled(L.SMART).region:Click()
check(last(ns, "SetEnabled")[2] == true, "the Smart mode checkbox")
check(labelled(L.GOAL) and labelled(L.PACE), "Goal and the pace box come on with Smart")
check(page.goal.desc:GetText() == "The best picture that holds the target.", "the goal with its line")
check(labelled(L.GOAL).tip.lines[2] == "Performance: Holds your target first; trims effects early.", "the tooltip lists every goal")
labelled(L.GOAL).region:Click()
check(not (listRows()[5] and listRows()[5]:IsShown()) and listRows()[1].name:GetText() == "Performance" and listRows()[2].name:GetText() == "Balanced" and listRows()[3].name:GetText() == "Fidelity" and listRows()[4].name:GetText() == "Battery Saver", "Goal: Performance, Balanced, Fidelity, Battery Saver")
listRows()[1]:Click()
check(last(ns, "SetGoal")[2] == "fps", "Goal picks")
local paceNode = labelled(L.PACE)
check(paceNode.region == page.pace and page.pace.flowY > page.goal.flowY and not page.pace.control.check:IsShown() and paceNode.tip.title == L.PACE_SMOOTH and page.pace.hint:GetText() == L.PACE_SMOOTH and paceNode.tip.lines[1] == L.PACE_SMOOTH_TIP, "P1: the pace box in the Pace row's place, unticked at Balanced, its tip")
check(not nodeWhere(function(n) return n.picker == "pace" end), "P1: no Pace dropdown")
page.pace.control:Click()
check(last(ns, "SetPace")[2] == "smooth" and page.pace.control.check:IsShown(), "P1: ticked is Smooth")
main:Focus(labelled(L.PACE))
W.press(main, "PAD1")
check(last(ns, "SetPace")[2] == "balanced" and not page.pace.control.check:IsShown(), "P1: unticked is Balanced (pad)")
ns.db.smart.pace = "aggressive"
main:Refresh()
check(not page.pace.control.check:IsShown(), "P1: Aggressive shows unticked")
labelled(L.PACE).region:Click()
check(last(ns, "SetPace")[2] == "smooth", "P1: a click on the row ticks it")
check(page.why:GetText():find("and Smart mode adjusts it to hold", 1, true), "the why sentence follows Smart")
check(strip.smart.value:GetText() == "Holding · Performance", "P1: the strip shows the status and the goal only: " .. strip.smart.value:GetText())
check(page.summary:GetText():find("City", 1, true) and page.summary:GetText():find("1 specific place", 1, true), "by location summary: " .. page.summary:GetText())
local summaryLines = {}
for line in page.summary:GetText():gmatch("[^\n]+") do summaryLines[#summaryLines + 1] = line end
local dangling = false
for _, line in ipairs(summaryLines) do dangling = dangling or line:find("·%s*$") or line:find("^%s*·") end
check(#summaryLines > 1 and not dangling and summaryLines[#summaryLines]:find("1 specific place$"), "by location breaks between places only, no dangling separator: " .. table.concat(summaryLines, " / "))
buttonNode(L.SET_UP_LOCATIONS).region:Click()
check(UI.Selection().key == "locations", "Set up locations")
open("overview")
buttonNode(L.START).region:Click()
check(UI.DialogShown() and not last(ns, "CalStart"), "Start asks first")
ForeverSmartGraphicsDialog.Button1:Click()
check(last(ns, "CalStart")[2] == 65 and UI.Current() == nil, "then calibrates at the target and closes the window")
UI.OpenPanel("overview")
local banner = page.banner
check(banner:IsShown() and banner.text:GetText():find("Finding your best settings · 65 fps", 1, true) and banner.buttons[1]:GetText() == L.FINISH and not banner.buttons[1]:IsEnabled(), "calibration card, Finish waits for ready")
check(labelled("Profile for City") == nil and labelled(L.SMART) == nil and labelled(L.SMART) == nil, "what it would fight with is greyed")
check(page.smart.hint:GetText() == L.SMART_PAUSED and strip.smart.value:GetText() == L.STRIP_CALIBRATING, "Paused, and the strip says so")
ns.cal.ready = true
main:Refresh()
check(banner.buttons[1]:IsEnabled(), "Finish when ready")
banner.buttons[2]:Click()
check(last(ns, "CalStop") and not banner:IsShown(), "Stop ends it, the card goes")
ns.cal.ready = nil
ns.db.options.switching = false
main:Refresh()
check(banner:IsShown() and banner.text:GetText() == L.WHY_OFF and strip.profile.value:GetText() == L.STRIP_NONE, "switching off: notice, strip Profile None")
banner.buttons[1]:Click()
check(last(ns, "SetSwitching")[2] == true, "Turn on")
ns.pending = { values = { graphicsTextureResolution = 2 }, seconds = 5 }
main:Refresh()
check(banner.text:GetText() == "Texture resolution will change in a moment." and banner.buttons[1]:GetText() == L.APPLY_NOW, "a heavy change waiting")
banner.buttons[1]:Click()
check(last(ns, "ApplyPending"), "Apply now")
ns.pending = nil
ns.adjust = { running = true, key = "map:1453", name = "Stormwind Keep", seconds = 10, changes = { { cvar = "RenderScale", from = 1, to = 0.9 } } }
main:Refresh()
check(banner.text:GetText() == "Adjusting Stormwind Keep...\nLast change: Render scale 100% to 90%", "Smart adjust running")
banner.buttons[1]:Click()
check(last(ns, "CancelAdjust"), "Stop cancels it")
ns.adjust = nil
ns.db.smart.enabled = false
ns.suggestion = { key = "map:1453/Old Town", overrideKey = "map:1453", name = "Stormwind Keep", avg = 41.6, goal = 60 }
main:Refresh()
check(banner.text:GetText() == "This place has run under your target: avg 42 of 60 fps.", "this place lagged (a suggestion for here)")
banner.buttons[1]:Click()
check(last(ns, "AdjustPlace")[2] == "map:1453/Old Town", "Smart adjust")
ns.suggestion = nil
ns.areas[3] = { key = "map:1453", name = "Stormwind Keep", fps = 40, minFps = 20, lagShare = 0.6 }
main:Refresh()
check(banner.text:GetText() == "This place has run under your target: avg 40 of 65 fps.", "or its own lag record (goal 65)")
banner.buttons[2]:Click()
check(last(ns, "SetOverride")[2] == "map:1453" and UI.Selection().key == "locations" and main.focus and main.focus.placeKey == "map:1453", "Change profile adds the place and focuses it")
ns.areas[3] = nil
ns.db.overrides["map:1453"] = nil

-- Profiles: one row per profile with where it is used; New profile... in the bar; a row opens its editor.
open("profiles")
check(main.canvas.title:GetText() == L.TAB_PROFILES and buttonNode(L.NEW_PROFILE), "Profiles with New profile... in the bar")
local defaultRow = nodeWhere(function(n) return n.profileRowId == "default" end)
local cityRow = nodeWhere(function(n) return n.profileRowId == "p1" end)
check(defaultRow.region.usage:GetText() == "Used everywhere without its own profile", "Default's usage, short enough for its line: " .. defaultRow.region.usage:GetText())
check(cityRow.region.usage:GetText() == "Used in City, Stormwind City (specific place)" and cityRow.region.tag:IsShown() and not defaultRow.region.tag:IsShown(), "City: used in, own count, In use here now")
check(cityRow.region.h == 44 and cityRow.region.edit:GetText() == L.EDIT, "44 tall rows with Edit")
cityRow.region:Click()
check(UI.Selection().key == "profile" and UI.Selection().id == "p1" and main.canvas.title:GetText() == "City", "a click on the row opens the editor")
check(main.canvas.subtitle:GetText() == "Used in City, Stormwind City (specific place)", "the editor's title shows where it is used")

-- The editor: a fixed bar, the legend, the preset, fold sections; Detail folded unless it sets something there.
for _, label in ipairs({ L.ALL_PROFILES, L.COPY, L.RENAME, L.DELETE, L.USE_EVERYWHERE }) do check(buttonNode(label) and buttonNode(label).region:IsEnabled(), label .. " in the bar") end
local editor = row("RenderScale").region:GetParent()
check(editor.legend:GetText() == L.LEGEND, "legend")
local folds = {}
for _, n in ipairs(main.nodes) do if n.foldKey then folds[n.foldKey] = n end end
check(folds.quality and folds.render and folds.hidden, "Quality, Render, Detail fold headers")
check(folds.quality.region.count:GetText() == "3 settings · 0 set here" and folds.quality.region.valueCaption:GetText() == L.COLUMN_VALUE_SHORT and folds.quality.region.impact:GetText() == L.COLUMN_IMPACT, "fold count and column captions")
check(row("detail1") == nil and row("RenderScale"), "Detail starts folded, the others open")
folds.hidden.region:Click()
check(row("detail1") and row("vrsValar"), "a click opens Detail")
main:Focus(nodeWhere(function(n) return n.foldKey == "hidden" end))
W.press(main, "PAD1")
check(row("detail1") == nil, "A on the header folds it again")
folds = {}
for _, n in ipairs(main.nodes) do if n.foldKey then folds[n.foldKey] = n end end
folds.hidden.region:Click()
local shadow = row("graphicsShadowQuality")
local r = shadow.region
check(r.choice.text:GetText() == "High" and r.choice.text.font == "GameFontDisable" and not r.reset:IsShown(), "inherited: grey value, no reset")
check(r.impact:GetText() == "High" and r.impact.textColor[2] == 0.5, "impact column")
main:Focus(shadow)
W.press(main, "PADDRIGHT")
check(last(ns, "SetValue")[3] == "graphicsShadowQuality" and last(ns, "SetValue")[4] == 4, "D-pad right steps the row")
check(last(ns, "Refresh")[2] == "user" and last(ns, "Refresh")[4].user == true, "a window edit reaches the engine as the player's own")
check(row("graphicsShadowQuality").region.reset:IsShown() and row("graphicsShadowQuality").region.choice.text.font == "GameFontHighlight", "own: white value, reset")
W.press(main, "PAD3")
check(last(ns, "SetValue")[4] == nil, "X puts it back to following")
local vrs = row("vrsValar").region
check(vrs.label.font == "GameFontDisable" and not vrs.control:IsShown() and vrs.off:IsShown() and vrs.off:GetText() == L.UNSUPPORTED, "unsupported: grey, no control, the reason in its place")
ns.db.smart.enabled = true
ns.target = { RenderScale = 0.7 }
main:Refresh()
local now = row("RenderScale").region.now
check(now:IsShown() and now:GetText() == "now 70%", "Smart running it differently: now <value>")
main:Focus(row("RenderScale"))
check(tipLineOf(string.format(L.NOW_TIP, "70%", "80%")), "and the tooltip says so")
ns.target = nil
ns.db.smart.enabled = false
main:Refresh()
check(not row("RenderScale").region.now:IsShown(), "no note when it runs the profile's value")
main:Focus(row("detail14"))
check(main.scroll.offset > 0, "focusing a row below the view scrolls it in")
W.press(main, "PAD2")
check(UI.Selection().key == "profiles" and main.focus and main.focus.profileRowId == "p1", "B goes back to the list, on this profile's row")
W.press(main, "PAD2")
check(main.focus and main.focus.category == "profiles", "B again: the page list")

-- Editor actions.
cityRow = nodeWhere(function(n) return n.profileRowId == "p1" end)
cityRow.region:Click()
buttonNode(L.COPY).region:Click()
check(last(ns, "Copy")[2] == "p1" and UI.Selection().id ~= "p1", "Copy opens the copy's editor")
buttonNode(L.DELETE).region:Click()
check(UI.DialogShown(), "Delete asks first")
ForeverSmartGraphicsDialog.Button1:Click()
check(last(ns, "Delete") and UI.Selection().key == "profiles", "deleted, back to the list")
nodeWhere(function(n) return n.profileRowId == "default" end).region:Click()
local renameNode, deleteNode = buttonNode(L.RENAME), buttonNode(L.DELETE)
check(not renameNode.region:IsEnabled() and not deleteNode.region:IsEnabled() and renameNode.tip.lines[1] == L.DEFAULT_LOCKED, "Rename and Delete greyed on Default, with the reason")
check(row("RenderScale").region:GetParent().legend:GetText() == L.LEGEND_DEFAULT, "Default's legend")
calls = #ns.calls
renameNode.select()
check(#ns.calls == calls and not UI.Name.IsOpen(), "and do nothing")
UI.OpenPanel("profile", "p1")
buttonNode(L.USE_EVERYWHERE).region:Click()
ForeverSmartGraphicsDialog.Button1:Click()
check(last(ns, "AssignAll")[2] == "p1" and main.status:GetText() == "City is now used everywhere", "Use everywhere, confirmed on the bottom line")
W.advance(5.1)
check(main.status:GetText() == "", "the confirmation clears after 4 s (on the next 1 s tick)")
buttonNode(L.RENAME).region:Click()
check(UI.Name.IsOpen() and W.focus:GetText() == "City", "Rename opens the name box")
W.focus:SetText("Raid night")
W.focus:Fire("OnEnterPressed")
check(last(ns, "Rename")[3] == "Raid night" and main.canvas.title:GetText() == "Raid night", "renamed")
buttonNode(L.ALL_PROFILES).region:Click()
check(UI.Selection().key == "profiles", "All profiles")

-- New profile: a name and what it starts from; Create opens its editor.
local Create = UI.CreateProfile
buttonNode(L.NEW_PROFILE).region:Click()
local dialog = Create.Frame()
check(Create.IsOpen() and dialog:IsShown() and dialog.shade:IsShown() and dialog.w == 380, "the dialog, 380 wide, the window dimmed")
check(W.focus == dialog.edit and dialog.edit:GetText() == "Profile 1", "the name is focused and prefilled")
check(dialog.choices[1].note:GetText() == L.START_EMPTY_NOTE and dialog.choices[8].label:GetText() == "Beyond Ultra" and dialog.choices[8].note:GetText() == L.START_HEAVIEST, "grey notes on Empty and Beyond Ultra")
dialog.edit:SetText("Raid")
dialog.edit:Fire("OnEnterPressed")
check(last(ns, "Create")[2] == "Raid" and next(ns.db.profiles[UI.Selection().id].values) == nil and UI.Selection().key == "profile", "Enter creates an empty profile and opens its editor")
open("profiles")
buttonNode(L.NEW_PROFILE).region:Click()
dialog.choices[2]:Click()
dialog.create:Click()
check(last(ns, "FromCurrent")[2] == "Profile 1", "from the current settings")
open("profiles")
buttonNode(L.NEW_PROFILE).region:Click()
dialog.edit:ClearFocus()
W.press(main, "PADDDOWN")
W.press(main, "PADDDOWN")
W.press(main, "PAD1")
check(dialog.choices[3].check:IsShown(), "pad: the name is skipped, down picks a start")
for _ = 1, 12 do W.press(main, "PADDDOWN") end
W.press(main, "PAD1")
check(last(ns, "FromPreset")[2] == "low" and not Create.IsOpen(), "pad: down to Create, A creates")
open("profiles")
buttonNode(L.NEW_PROFILE).region:Click()
W.press(main, "PAD2")
check(not Create.IsOpen() and not dialog.shade:IsShown(), "B cancels")

-- Locations: one table, each type's profile and Smart style; specific places with Remove.
open("locations")
local switch = labelled(L.SWITCHING)
check(switch.region.hint:GetText() == L.SWITCHING_HINT, "Switch by location with its hint")
local city = labelled("City")
check(city.region.here:IsShown() and city.region.choice.text:GetText() == "Raid night" and city.region.choice.x == 192 and city.region.second.x == 410 and city.region.second.w == 168 + 44, "City row: you are here, Profile at 192, Smart goal at 410, 168 wide")
check(city.region.second.text:GetText() == "Same as Smart mode" and city.region.second.off, "the goal shows its value, greyed while Smart is off")
local locPage = city.region:GetParent()
check(locPage.placeCaption:IsShown() and locPage.placeCaption.flowY > locPage.placesWin.flowY, "the places' Profile header sits over their rows, under the line that explains them")
local savedOverrides = ns.db.overrides
ns.db.overrides = {}
main:Refresh()
check(not locPage.placeCaption:IsShown() and locPage.empty:IsShown(), "no places: no Profile header over the empty line")
ns.db.overrides = savedOverrides
main:Refresh()
check(nodeWhere(function(n) return n.styleKey end) == nil, "greyed goals take no focus")
main:Focus(city)
W.press(main, "PADDLEFT")
check(last(ns, "Assign")[2] == "city", "left steps the profile")
ns.db.smart.enabled = true
main:Refresh()
local perKindRow = labelled(L.COLUMN_STYLE)
check(perKindRow and perKindRow.region.hint:GetText() == L.PER_KIND and perKindRow.tip.title == L.PER_KIND and perKindRow.region.flowY < labelled("City").region.flowY and not perKindRow.region.control.check:IsShown(), "P5: Different goal per kind of place above the table, unticked with no goal set")
check(not labelled("City").region.second:IsShown() and not locPage.styleCaption:IsShown() and nodeWhere(function(n) return n.styleKey end) == nil, "P5: unticked, no Smart goal column")
main:Focus(perKindRow)
W.press(main, "PAD1")
check(perKindRow.region.control.check:IsShown() and labelled("City").region.second:IsShown() and locPage.styleCaption:IsShown(), "P5: ticked, the column shows")
local style = nodeWhere(function(n) return n.styleKey == "city" end)
check(style and not labelled("City").region.second.off, "the goal column comes on with Smart")
check(main.list and labelled("City").region:GetParent().styleCaption:GetText() == L.COLUMN_STYLE, "column caption Smart goal")
style.region:Click()
check(listRows()[1].name:GetText() == "Same as Smart mode" and listRows()[4].name:GetText() == "Fidelity" and listRows()[5].name:GetText() == "Battery Saver" and not (listRows()[6] and listRows()[6]:IsShown()), "Locations: Default, then the four goals, Battery Saver last")
listRows()[4]:Click()
check(last(ns, "SetLocationGoal")[2] == "city" and last(ns, "SetLocationGoal")[3] == "fidelity", "a goal per location type")
nodeWhere(function(n) return n.styleKey == "city" end).region:Click()
listRows()[1]:Click()
check(last(ns, "SetLocationGoal")[3] == nil, "Default clears it")
main:Focus(labelled("Arena"))
for _ = 1, 8 do W.press(main, "PADDRIGHT") end
check(main.focus.styleKey == "arena" or main.focus.region == labelled("Arena").region, "right past the profile's end moves on to the style")
ns.Smart.SetLocationGoal("city", "fidelity")
ns.Smart.SetLocationGoal("raid", "fps")
labelled(L.COLUMN_STYLE).region:Click()
check(next(ns.db.smart.goals) == nil and not labelled("City").region.second:IsShown(), "P5: unticking clears every per-kind goal and hides the column")
ns.Smart.SetLocationGoal("arena", "balanced")
main:Refresh()
check(labelled(L.COLUMN_STYLE).region.control.check:IsShown() and labelled("City").region.second:IsShown(), "P5: a per-kind goal set elsewhere shows it ticked")
ns.Smart.SetLocationGoal("arena", nil)
main:Refresh()
labelled(L.COLUMN_STYLE).region:Click()
check(labelled("City").region.second:IsShown() and next(ns.db.smart.goals) == nil, "P5: ticked again with no goal set, the column stays")
local place = labelled("Stormwind City")
check(place and place.region.remove:GetText() == L.REMOVE and not place.region.second, "a place row: profile and Remove, no style")
main:Focus(place)
W.press(main, "PAD3")
check(last(ns, "RemoveOverride")[2] == "map:84", "X removes a place")
ns.db.overrides["map:84"] = { profile = "p1", name = "Stormwind City" }
main:Refresh()
labelled("Stormwind City").region.remove:Click()
check(last(ns, "RemoveOverride")[2] == "map:84", "Remove too")
ns.db.overrides["map:84"] = { profile = "p1", name = "Stormwind City" }
main:Refresh()
local add = buttonNode(string.format(L.ADD_THIS_PLACE, "Stormwind Keep"))
add.region:Click()
check(last(ns, "SetOverride")[2] == "map:1453" and last(ns, "ProfileFor")[3] == true, "Add this place, from its own assignment")
ns.db.overrides["map:1453"] = nil
labelled(L.SWITCHING).region:Click()
check(last(ns, "SetSwitching")[2] == false and labelled("City") == nil, "switching off greys the table")
labelled(L.SWITCHING).region:Click()
ns.db.smart.enabled = false

-- Smart mode: switch, target, style with its line, floor; right now; learned and lagged folded.
open("smart")
check(labelled(L.CALIBRATE) == nil, "Find my best settings is not on this page")
local smartPage = labelled(L.SMART).region:GetParent()
check(smartPage.intro:GetText() == L.SMART_INTRO and smartPage.offLine:IsShown(), "intro, and the off line while Smart is off")
labelled(L.SMART).region:Click()
check(last(ns, "SetEnabled")[2] == true and smartPage.lines[1]:GetText():find("Holding · 58 fps, target", 1, true), "right now: " .. smartPage.lines[1]:GetText())
check(smartPage.lines[4]:GetText() == "Last change: Render scale 75% to 70%", "last change")
check(smartPage.goal.desc:GetText() == "Holds your target first; trims effects early." and smartPage.pace.control.check:IsShown() and smartPage.pace.flowY > smartPage.goal.flowY, "P1: goal with its line, the pace box ticked at Smooth")
check(smartPage.lines[1]:GetText():find("Performance", 1, true) and not smartPage.lines[1]:GetText():find("Smooth", 1, true), "P1: right now names the goal only")
ns.smartState = { status = "holding", fps = 74, target = 75, goal = 72, ceiling = 74 }
W.advance(1.1)
check(not smartPage.lines[1]:GetText():find("tops out", 1, true), "a ceiling Smart has not proved is not called the display's limit")
ns.Smart.Limit = function() return 74 end
W.advance(1.1)
check(smartPage.lines[1]:GetText():find("Holding · 74 fps, target 72 (display tops out at 74)", 1, true), "Smart's goal, with the display's ceiling: " .. smartPage.lines[1]:GetText())
ns.Smart.Limit = nil
ns.smartState = nil
W.advance(1.1)
check(not smartPage.lines[1]:GetText():find("tops out", 1, true), "no ceiling known: no aside")
smartPage.goal:Click()
listRows()[2]:Click()
check(last(ns, "SetGoal")[2] == "balanced", "the Smart page's Goal")
main:Focus(labelled(L.FLOOR))
W.press(main, "PADDLEFT")
check(math.abs(last(ns, "SetFloor")[2] - 0.55) < 1e-9, "floor steps by 5%")

-- Render scale maximum: under the minimum, 100% up to this machine's highest render scale, only when that is above 100%.
check(L.FLOOR == "Render scale minimum" and L.SCALE_MAX == "Render scale maximum", "minimum / maximum labels")
for key, text in pairs(L) do check(type(text) ~= "string" or not text:lower():find("floor", 1, true), key .. " no longer says floor") end
local renderScale = ns.Catalog.Get("RenderScale")
local function scaleMaxNode() return labelled(L.SCALE_MAX) end
local function nodeIndex(node) for i, n in ipairs(main.nodes) do if n == node then return i end end end
-- A 100% display: the row stays in its place, greyed like any setting that cannot change, with the reason as its tip.
local function checkLocked(when)
	local node, row = scaleMaxNode(), smartPage.scaleMax
	local slider = row.slider
	check(node and row:IsShown() and nodeIndex(node) == nodeIndex(labelled(L.FLOOR)) + 1 and row.flowY > smartPage.floor.flowY, when .. ": the maximum row under the minimum, in the D-pad order")
	check(row.disabled and row.label.font == "GameFontDisable" and slider.alpha == 0.5 and not slider.bar:IsMouseEnabled() and not slider.steppers[-1]:IsEnabled() and not slider.steppers[1]:IsEnabled(), when .. ": greyed, no drag, no steppers")
	check(slider.value:GetText() == "100%", when .. ": shows 100%")
	main:Focus(node)
	check(tipLineOf(L.SCALE_MAX_LOCKED_TIP) and not tipLineOf(L.SCALE_MAX_TIP), when .. ": the tooltip is the reason only")
	local stored, calls = ns.db.smart.scaleMax, #ns.calls
	W.press(main, "PADDRIGHT")
	W.press(main, "PADDLEFT")
	slider.bar:Fire("OnValueChanged", 150)
	check(#ns.calls == calls and ns.db.smart.scaleMax == stored, when .. ": nudges and a drag never call SetScaleMax")
	check(main.focus == node and slider.value:GetText() == "100%", when .. ": the focus stays, still 100%")
end
checkLocked("a 100% machine")
renderScale.max = 2
ns.db.smart.scaleMax = nil
open("smart")
local high = scaleMaxNode()
main:Focus(high)
check(not smartPage.scaleMax.disabled and smartPage.scaleMax.slider.bar:IsMouseEnabled() and tipLineOf(L.SCALE_MAX_TIP) and not tipLineOf(L.SCALE_MAX_LOCKED_TIP), "a 2.0 machine: enabled, the normal tooltip")
check(high and smartPage.scaleMax:IsShown() and nodeIndex(high) == nodeIndex(labelled(L.FLOOR)) + 1, "a 2.0 machine: the maximum row right under the minimum")
check(smartPage.scaleMax.flowY > smartPage.floor.flowY and smartPage.nowSection.flowY > smartPage.scaleMax.flowY, "placed under the minimum")
check(smartPage.scaleMax.slider.value:GetText() == "100%", "nil scaleMax reads as 100%")
main:Focus(high)
W.press(main, "PADDRIGHT")
check(math.abs(last(ns, "SetScaleMax")[2] - 1.05) < 1e-9 and smartPage.scaleMax.slider.value:GetText() == "105%", "right: 105%")
W.press(main, "PADDLEFT")
local calls = #ns.calls
W.press(main, "PADDLEFT")
check(#ns.calls == calls and ns.db.smart.scaleMax == 1, "stops at 100%")
ns.db.smart.scaleMax = 2
open("smart")
main:Focus(scaleMaxNode())
calls = #ns.calls
W.press(main, "PADDRIGHT")
check(#ns.calls == calls and smartPage.scaleMax.slider.value:GetText() == "200%", "stops at 200%")
smartPage.scaleMax.slider.bar:Fire("OnValueChanged", 147)
check(math.abs(last(ns, "SetScaleMax")[2] - 1.45) < 1e-9, "a drag to 147 lands on 145")
renderScale.max = 1.5
ns.db.smart.scaleMax = 1.45
open("smart")
main:Focus(scaleMaxNode())
W.press(main, "PADDRIGHT")
calls = #ns.calls
W.press(main, "PADDRIGHT")
check(ns.db.smart.scaleMax == 1.5 and #ns.calls == calls and smartPage.scaleMax.slider.value:GetText() == "150%", "a 1.5 machine ends at 150%")
local setScaleMax = ns.Smart.SetScaleMax
ns.Smart.SetScaleMax = nil
open("smart")
check(scaleMaxNode() == nil and not smartPage.scaleMax:IsShown(), "no SetScaleMax: no maximum row")
ns.Smart.SetScaleMax = setScaleMax
renderScale.max = 1
open("smart")
checkLocked("back to a 100% machine with 150% stored")
local learnedFold = nodeWhere(function(n) return n.foldKey == "learned" end)
check(learnedFold and learnedFold.region.count:GetText() == "1 location" and labelled("City") == nil, "What it learned starts folded")
learnedFold.region:Click()
local learnedRow = labelled("City")
check(learnedRow.region.buttons[1]:GetText() == L.SAVE_PROFILE and learnedRow.region.detail:GetText():find("^1 zone "), "learned row: zones, Save as profile, Reset")
check(learnedRow.tip.lines[2] == "Zones: Orgrimmar", "learned row: its tooltip names the zones")
learnedRow.region.buttons[2]:Click()
check(last(ns, "ResetLearning")[2] == "city", "Reset")
labelled("City").region.buttons[1]:Click()
check(last(ns, "SaveAsProfile")[3] == "City (smart)", "Save as profile")
local lagFold = nodeWhere(function(n) return n.foldKey == "lagged" end)
lagFold.region:Click()
local lag = labelled("Orgrimmar")
check(lag and lag.region.detail:GetText() == "avg 52 · low 31 fps · 40% under target · fights -25%", "lag row")
lag.region.buttons[1]:Click()
check(last(ns, "ForgetArea")[2] == "map:85", "Forget")

-- Options.
open("general")
check(main.canvas.title:GetText() == "Options", "Options page")
local chat = labelled(L.CHAT_LOG)
check(chat and not chat.region.control.check:IsShown() and ns.db.options.chatLog == nil, "Log setting changes in chat: off when unset")
chat.region:Click()
check(ns.db.options.chatLog == true, "the checkbox turns it on")
labelled(L.CHAT_LOG).region:Click()
check(ns.db.options.chatLog == false, "and off")
local noticeRows = {}
for _, n in ipairs(main.nodes) do if n.region.label then noticeRows[#noticeRows + 1] = n.region.label:GetText() end end
local order = table.concat(noticeRows, "|")
check(order:find(table.concat({ L.SMART_NOTICE, L.PROFILE_NOTICE, L.SUGGEST, L.ANNOUNCE, L.CHAT_LOG, L.CHAT_LOG_SMART, L.FPS_PULSE }, "|"), 1, true), "Notifications: the six notices, then the FPS pulse, in order: " .. order)
check(L.SECTION_NOTICES == "Notifications" and L.ANNOUNCE == "Announce texture changes before they stutter", "the section and its rows say what they show")
local noticeDesc = labelled(L.SMART_NOTICE).region:GetParent().sections[1].desc
check(noticeDesc and noticeDesc:GetText() == "Off by default, except the minimap pulse.", "All off by default, under the header")
for _, label in ipairs({ L.SMART_NOTICE, L.PROFILE_NOTICE, L.SUGGEST, L.ANNOUNCE, L.CHAT_LOG_SMART }) do check(not labelled(label).region.control.check:IsShown(), label .. ": off by default") end
check(labelled(L.FPS_PULSE).region.control.check:IsShown(), "the FPS pulse: on by default")
labelled(L.MINIMAP).region:Click()
check(ns.db.options.minimap.shown == false and not ForeverSmartGraphicsMinimapButton:IsShown(), "minimap button off")
check(labelled(L.DEBUG) and labelled(L.CONTROLS), "Debug log and Controls rows")
local restore = buttonNode(L.RESTORE)
main:Focus(restore)
W.press(main, "PAD1")
check(UI.DialogShown(), "restore asks first")
W.key(main, "ESCAPE")
check(not UI.DialogShown() and not last(ns, "RestoreOriginal"), "Esc cancels")
W.press(main, "PADRSHOULDER")
check(UI.Selection().key == "general", "R1 stops at the last page")
W.press(main, "PADLSHOULDER")
check(UI.Selection().key == "smart", "L1 goes back a page")
open("general")

-- Two looks: auto follows the last input.
ns.db.options.input = "bogus"
check(UI.InputSetting() == "auto", "unknown input setting repairs to auto")
W.press(main, "PADDUP")
W.advance(0.05)
check(UI.Mode() == "pad" and main.footer:IsShown() and main.glow:IsShown(), "pad press: footer and glow")
category("general").region:Click()
W.advance(0.05)
check(UI.Mode() == "mouse" and not main.footer:IsShown() and not main.cursor:IsShown(), "a mouse click: mouse look")
labelled(L.CONTROLS).region:Click()
listRows()[2]:Click()
check(ns.db.options.input == "mouse", "Controls: Mouse and keyboard")
W.press(main, "PADDUP")
check(UI.Mode() == "mouse", "a pad press keeps a pinned mouse look")
labelled(L.CONTROLS).region:Click()
listRows()[1]:Click()
check(ns.db.options.input == "auto", "back to Automatic")

-- Every focus node takes the mouse on every page.
ns.db.smart.enabled = true
for _, key in ipairs({ "overview", "profiles", "locations", "smart", "general" }) do
	open(key)
	for _, node in ipairs(main.nodes) do check(node.region:IsMouseEnabled(), key .. ": node takes the mouse") end
end
UI.OpenPanel("profile", "p1")
for _, node in ipairs(main.nodes) do check(node.region:IsMouseEnabled(), "editor: node takes the mouse") end
ns.db.smart.enabled = false
UI.CloseAll()

-- Shared controls and the window's keys (the 1.0 fix round).
local restoreCalls = function() local n = 0 for _, c in ipairs(ns.calls) do if c[1] == "RestoreOriginal" then n = n + 1 end end return n end
ns.db.options.input = "auto"
ns.TogglePanel()
open("general")
check(main.strata == "DIALOG" and main.drag and main.drag.scripts.OnDragStart and main.drag.scripts.OnDragStop, "the window is DIALOG strata, its title bar drags it")
-- W4: a hover leaves Enter, Space and the arrows to the game; a keyboard focus takes them; only Enter confirms.
local restoreNode = buttonNode(L.RESTORE)
restoreNode.region:Hover()
check(main.focus == restoreNode and main.byHover, "hover focuses Restore")
for _, key in ipairs({ "SPACE", "ENTER", "UP", "LEFT" }) do
	W.key(main, key)
	check(main.propagate == true and not UI.DialogShown() and main.focus == restoreNode, key .. " under a hover goes to the game")
end
restoreNode.region:Leave()
check(main.focus == nil, "leaving drops the focus")
W.key(main, "ENTER")
check(main.propagate == true and not UI.DialogShown(), "Enter with nothing focused goes to the game")
W.key(main, "DOWN")
check(main.propagate == false and main.focus ~= nil and not main.byHover, "an arrow with nothing focused starts the keyboard focus")
main:Focus(restoreNode)
W.key(main, "SPACE")
check(main.propagate == false and UI.DialogShown(), "Space presses a keyboard focus")
local restored = restoreCalls()
W.key(main, "SPACE")
check(UI.DialogShown() and restoreCalls() == restored and main.propagate == true, "Space does not confirm a dialog")
W.key(main, "ENTER")
check(not UI.DialogShown() and restoreCalls() == restored + 1, "Enter confirms it")
-- A held arrow repeats until its key comes up.
main:Focus(main.nodes[1])
main:Fire("OnKeyDown", "DOWN")
local first = main.focus
W.advance(0.8)
check(main.repeatDir and main.focus ~= first, "a held Down repeats")
main:Fire("OnKeyUp", "DOWN")
check(main.repeatDir == nil, "and stops when it comes up")
-- W20: Escape with the mouse closes at once; the editor still steps back to its list first.
buttonNode(L.RESTORE).region:Hover()
W.key(main, "ESCAPE")
check(not main:IsShown(), "mouse Escape on a page closes at once")
UI.OpenPanel("profile", "p1")
main.nodes[2].region:Hover()
W.key(main, "ESCAPE")
check(main:IsShown() and UI.Selection().key == "profiles", "mouse Escape in the editor goes back to the list")
main.nodes[1].region:Hover()
W.key(main, "ESCAPE")
check(not main:IsShown(), "and the next one closes")
ns.TogglePanel()
open("general")

-- W5: a slider takes no mouse wheel, so the wheel scrolls the page.
local probe = UI.SettingRow(main.canvas, "Probe")
local slider = UI.RowSlider(probe, 0, 10, 1, function() end, function() end)
check(slider.scripts.OnMouseWheel == nil and not slider.mouseWheel, "a slider takes no mouse wheel")

-- W7: a greyed row is dead to a click and to A; every control on it greys, the first one missing or not.
local hits = 0
local dead = UI.SettingRow(main.canvas, "Dead")
dead.onClick, dead.onRightClick = function() hits = hits + 1 end, function() hits = hits + 1 end
UI.RowCheckbox(dead, function() hits = hits + 1 end)
dead.second, dead.button = CreateFrame("Button", nil, dead), UI.SmallButton(dead, "Go")
UI.SetRowEnabled(dead, false)
dead:Click()
dead:Click("RightButton")
check(hits == 0, "a greyed row ignores left and right clicks")
check(not dead.control:IsEnabled() and not dead.second:IsEnabled() and not dead.button:IsEnabled(), "a greyed row greys its checkbox, second control and button")
local partial = UI.SettingRow(main.canvas, "Partial")
partial.button = UI.SmallButton(partial, "Go")
UI.SetRowEnabled(partial, false)
check(not partial.button:IsEnabled(), "a missing first control does not stop the greying")
main:Focus(UI.Node(main, dead, function() hits = hits + 1 end))
W.press(main, "PAD1")
main:Focus(UI.Node(main, dead.button, function() hits = hits + 1 end))
W.press(main, "PAD1")
check(hits == 0, "A on a greyed row or its button does nothing")
UI.SetRowEnabled(dead, true)
main:Focus(UI.Node(main, dead, function() hits = hits + 1 end))
W.press(main, "PAD1")
check(hits == 1, "enabled again, A acts")
ns.db.options.input = "auto"
UI.NoteInput("mouse")

-- W24b: enabled again, a dropdown's arrow at an end stays greyed.
local drop = UI.Choice(main.canvas, 100, function() end, function() end)
drop:Set("First", true, false)
drop:SetEnabledState(false)
drop:SetEnabledState(true)
check(not drop.steppers[-1]:IsEnabled() and drop.steppers[1]:IsEnabled() and drop.steppers[-1].icon.atlas == "common-dropdown-icon-back-disabled", "the back arrow stays greyed at the first value")

-- W27b: a dropdown's list is as wide as its longest entry, at least its button, at most the window.
local function listWidth(names)
	local entries = {}
	for i, name in ipairs(names) do entries[i] = { id = i, name = name } end
	UI.OpenChoice(main, drop, entries, 1, function() end)
	local width = UI.List.Frame().w
	UI.List.Close()
	return width
end
check(listWidth({ "A", "B" }) == drop.button:GetWidth(), "short entries: the button's width")
check(listWidth({ "A", string.rep("W", 40) }) == 40 * 6.5 + 60, "a long entry widens the list")
check(listWidth({ string.rep("W", 400) }) == main:GetWidth(), "never wider than the window")

-- W16: the name box shades the window; no list or dialog opens over it.
main:Focus(buttonNode(L.RESTORE))
UI.Name.Open({ window = main, cell = buttonNode(L.RESTORE).region, title = "Name", text = "x", onOK = function() end })
local shade
for _, f in ipairs(W.frames) do
	if f.parent == UIParent and f:IsShown() and f:IsMouseEnabled() and main.overlays[f] and f.level == main.treeTop + 2 then shade = f end
end
check(UI.Name.IsOpen() and shade, "the name box shades the window")
UI.OpenChoice(main, drop, { { id = 1, name = "A" } }, 1, function() end)
check(not UI.List.IsOpen() and main.modal == UI.Name and not drop.open, "no list opens over the name box")
UI.Confirm(main, "Sure?", nil, "Yes", function() end)
check(not UI.DialogShown(), "no dialog opens over the name box")
-- Keyboard: the box's edit box leaves up and down to the box.
check(W.focus and W.focus.scripts.OnArrowPressed, "the name box's edit box hands up and down on")
W.focus:Fire("OnArrowPressed", "DOWN")
check(UI.Name.IsOpen(), "and an arrow there does not close it")
W.key(main, "ESCAPE")
check(not UI.Name.IsOpen() and not shade:IsShown(), "Escape closes the box and its shade")
local edit = CreateFrame("EditBox", nil, main)
UI.EditArrows(edit)
main:Focus(main.nodes[1])
edit:Fire("OnArrowPressed", "DOWN")
check(main.focus ~= main.nodes[1], "an edit box's Down moves the window's focus")

-- W10: combat closing a box with the window leaves no tooltip behind.
local tipNode = buttonNode(L.RESTORE)
main:Focus(tipNode)
check(UI.TooltipOwner(), "a focus shows its tooltip")
UI.CreateProfile.Open(main)
ns.Fire("FSG_COMBAT_START")
check(not main:IsShown() and not UI.CreateProfile.IsOpen() and not UI.TooltipOwner(), "combat closes window and box, no tooltip left")
-- The resume notice is checked with the combat checks; the notice frame must not exist before them.
UI.resume = nil
ns.TogglePanel()

-- W24a: a redraw keeps a tooltip whose owner is still under the pointer.
main.strip.profile:Hover()
local stripOwner = UI.TooltipOwner()
main:Refresh()
check(stripOwner and UI.TooltipOwner() == stripOwner, "a redraw keeps the strip's tooltip under the pointer")
main.strip.profile:Leave()

-- W26: the window's frame walk waits for a redraw; presets are built once until FSG_LIMIT.
main:Refresh()
main:Focus(buttonNode(L.RESTORE))
check(type(main.treeTop) == "number", "the window's top level is measured once")
main.treeTop = 5
main:Focus(buttonNode(L.RESTORE))
check(tooltipFrame().level == 5 + 8, "a focus change uses the kept level")
main:Refresh()
check(main.treeTop ~= 5, "a redraw measures again")
local builds, build = 0, ns.Catalog.BuildPreset
ns.Catalog.BuildPreset = function(key) builds = builds + 1 return build(key) end
ns.Fire("FSG_LIMIT")
UI.PresetOf("p1")
local once = builds
UI.PresetOf("p1")
check(once > 0 and builds == once, "presets are built once")
ns.Fire("FSG_LIMIT")
UI.PresetOf("p1")
check(builds > once, "a machine limit builds them again")
ns.Catalog.BuildPreset = build

-- W13: a preset step leaves alone what neither preset covers.
local p1 = ns.db.profiles.p1
p1.values = { RenderScale = 1, groundEffectDensity = 128, shadowSoft = 1 }
check(UI.PresetOf("p1") == "high", "set up as High")
UI.ApplyPreset(main, "p1", "ultra")
check(p1.values.graphicsShadowQuality == 4 and p1.values.groundEffectDensity == 128 and p1.values.shadowSoft == 1, "High to Ultra keeps grass and soft shadows")
p1.values = { graphicsShadowQuality = 5, RenderScale = 1, shadowSoft = 1, groundEffectDensity = 128 }
check(UI.PresetOf("p1") == "beyond", "set up as Beyond Ultra")
UI.ApplyPreset(main, "p1", "ultra")
check(p1.values.shadowSoft == nil and p1.values.groundEffectDensity == 128, "what the old preset set and the new one does not goes; grass stays")
p1.values = { RenderScale = 0.8 }

-- W29, W28: a missing atlas lookup is no error; the dead helpers are gone.
local atlasInfo = C_Texture.GetAtlasInfo
C_Texture.GetAtlasInfo = function() error("missing") end
check(pcall(UI.Glyph, main, 24, "PAD1"), "a glyph draws without GetAtlasInfo")
C_Texture.GetAtlasInfo = atlasInfo
check(UI.At == nil and UI.GlyphAtlas == nil and N.CAT_INDENT == nil, "dead helpers are gone")
UI.CloseAll()
W.advance(0.1)

-- The game font has no arrow or minus sign: no U+2192 or U+2212 anywhere in the panel's Lua.
for _, file in ipairs(FILES) do
	local fh = assert(io.open(dir .. "/" .. file, "rb"))
	local text = fh:read("*a")
	fh:close()
	check(not text:find("\226\134\146", 1, true) and not text:find("\226\136\146", 1, true), file .. " has no arrow or minus sign glyph")
end

-- Show FPS on minimap: off by default (and repaired to off), the General checkbox shows it, coloured against the goal.
ns.db.options.minimapFps = "yes"
check(UI.MinimapFpsOn() == false and ns.db.options.minimapFps == false, "minimapFps repairs to off")
check(not ForeverSmartGraphicsMinimapFps or not ForeverSmartGraphicsMinimapFps:IsShown(), "no FPS readout by default")
UI.OpenPanel("general")
local fpsRow = nodeWhere(function(n) return n.region.label and n.region.label:GetText() == L.MINIMAP_FPS end)
check(fpsRow, "General: Show FPS on minimap")
fpsRow.region:Click()
local readout = ForeverSmartGraphicsMinimapFps
check(ns.db.options.minimapFps == true and readout:IsShown() and readout.text:GetText() == "60 fps", "checkbox shows the readout: " .. tostring(readout and readout.text:GetText()))
check(readout.rel == Minimap and readout.parent == UIParent and readout.anchor == "minimap", "no zone bar: under the minimap, parented to UIParent")
check(readout.h == 23 and readout.text.font == "GameFontHighlightSmall", "the zone box's height and the zone text's font")
local fpsW = readout.w
check(fpsW == math.ceil(#"999 fps" * 5.5) + 16 and readout.text.point == "CENTER" and readout.text.x == 0, "one width: the widest reading, 999 fps, plus the padding, the number centred: " .. tostring(fpsW))
for _, fps in ipairs({ 9, 60, 144 }) do
	W.fps = fps
	W.advance(0.6)
	check(readout.w == fpsW and readout.text:GetText() == fps .. " fps", "the box keeps its width at " .. fps .. " fps")
end
W.fps = 60
W.advance(0.6)
local slices = readout.slices
check(slices and #slices == 3 and slices[1].texture == "Interface/HUD/MinimapHeader" and slices[2].texture == slices[1].texture, "the zone box's own atlas file, in three slices")
check(math.abs(slices[1].coords[2] - (0.25 + 0.15 * 10 / 152)) < 1e-9 and slices[1].w == 10 and slices[3].w == 10 and slices[3].coords[2] == 0.4, "fixed 10 wide ends cut from the atlas, the middle stretched")
local plain
for k, child in pairs(readout) do if type(child) == "table" and child.color and k ~= "parent" and k ~= "rel" then plain = k end end
check(not plain and not rawget(readout, "NineSlice") and not rawget(readout, "Center") and not rawget(readout, "TopLeftCorner"), "no stand-in background and no nine-slice: " .. tostring(plain))
ns.db.smart.target = 60
W.advance(0.6)
check(readout.text.textColor[1] == 1 and readout.text.textColor[2] == 1 and readout.text.textColor[3] == 1, "white at the goal")
MinimapCluster = { ZoneTextButton = W.new("Button", UIParent) }
W.advance(0.6)
check(readout.anchor == "zone" and readout.rel == MinimapCluster.ZoneTextButton and readout.point == "TOPLEFT" and readout.x == 0 and readout.y == 1, "under the zone box, left edges aligned, 1 overlap like the addon count")
MinimapCluster.ZoneTextButton.scale = 0.8
W.advance(0.6)
check(math.abs(readout:GetScale() - 0.8) < 1e-9, "at the minimap cluster's scale")
MinimapCluster.Tracking = W.new("Frame", UIParent)
MinimapCluster.Tracking.scale = 0.9
local tracking = MinimapCluster.Tracking
local trackingWas = table.concat({ tostring(tracking.point), tostring(tracking.rel), tostring(tracking.w), tostring(tracking.h), tostring(tracking.shown) }, ",")
W.advance(0.6)
check(readout.anchor == "tracking" and readout.rel == tracking and readout.point == "RIGHT" and readout.relPoint == "LEFT" and readout.x == -4 and readout.y == 0, "left of the magnifier, a small gap, centred on it")
check(math.abs(readout:GetScale() - 0.9) < 1e-9, "at the magnifier's scale")
check(table.concat({ tostring(tracking.point), tostring(tracking.rel), tostring(tracking.w), tostring(tracking.h), tostring(tracking.shown) }, ",") == trackingWas and tracking.scale == 0.9, "the magnifier is only read")
tracking.shown = false
W.advance(0.6)
check(readout.anchor == "zone" and readout.rel == MinimapCluster.ZoneTextButton and readout.point == "TOPLEFT", "magnifier hidden: back under the zone box")
tracking.shown = true
W.advance(0.6)
check(readout.anchor == "tracking" and readout.rel == tracking, "magnifier shown again: left of it again")
MinimapCluster.Tracking = W.new("Frame", UIParent)
W.advance(0.6)
check(readout.rel == MinimapCluster.Tracking, "a new magnifier frame: anchored to it, not the old one")
AddonCompartmentFrame = W.new("Button", MinimapCluster.Tracking)
AddonCompartmentFrame.scale = 0.7
local count = AddonCompartmentFrame
local countWas = table.concat({ tostring(count.point), tostring(count.rel), tostring(count.w), tostring(count.h), tostring(count.shown) }, ",")
W.advance(0.6)
check(readout.anchor == "addons" and readout.rel == count and readout.point == "RIGHT" and readout.relPoint == "LEFT" and readout.x == -4 and readout.y == 0, "left of the addon count first, a small gap, centred on it")
check(math.abs(readout:GetScale() - 0.7) < 1e-9 and readout.w == fpsW, "at the addon count's scale, the same width")
check(table.concat({ tostring(count.point), tostring(count.rel), tostring(count.w), tostring(count.h), tostring(count.shown) }, ",") == countWas and count.scale == 0.7, "the addon count is only read")
count.shown = false
W.advance(0.6)
check(readout.anchor == "tracking" and readout.rel == MinimapCluster.Tracking, "no addon count: left of the magnifier")
count.shown = true
W.advance(0.6)
check(readout.anchor == "addons", "the addon count back: left of it again")
MinimapCluster.Tracking.shown = false
W.advance(0.6)
check(readout.anchor == "zone", "addon count hidden with its parent, no magnifier: under the zone box")
AddonCompartmentFrame = nil
MinimapCluster.Tracking = nil
MinimapCluster.ZoneTextButton.shown = false
W.advance(0.6)
check(readout.anchor == "minimap", "zone box hidden: under the minimap")
MinimapCluster = nil
W.advance(0.6)
check(readout.anchor == "minimap", "back under the minimap")
check(UI.FpsColor(75, 60) == "good" and UI.FpsColor(60, 60) == "good" and UI.FpsColor(52, 60) == "warn" and UI.FpsColor(50, 60) == "bad", "colour thresholds: at goal, within 15%, below")
ns.db.smart.target = 60
W.fps = 45
W.advance(0.6)
check(readout.text:GetText() == "45 fps" and readout.text.textColor[1] == 1 and readout.text.textColor[2] < 0.5, "updates every half second, red well under the goal")
W.fps = 55
W.advance(0.6)
check(readout.text.textColor[1] == 1 and readout.text.textColor[2] == 1 and readout.text.textColor[3] == 0, "yellow a little under")
Minimap.shown = false
W.advance(0.6)
check(not readout:IsShown(), "hidden with the minimap")
Minimap.shown = true
W.advance(0.6)
check(readout:IsShown(), "back with the minimap")
readout:Fire("OnEnter")
check(UI.TooltipOwner() == readout, "tooltip on hover")
readout:Fire("OnLeave")
-- The quiet signal for changes: one gold pulse, no mark, the box keeps its width; the tooltip lists them.
local function tipLines()
	local lines = {}
	for _, f in ipairs(W.frames) do if f.lines and f.actions and f.title and f:IsShown() then for _, fs in ipairs(f.lines) do if fs:IsShown() then lines[#lines + 1] = fs:GetText() end end end end
	return lines
end
local glowAnim = readout.pulse
check(readout.glow.texture:find("glow$") and readout.glow.vertexColor[2] == 0.82 and readout.glow:GetAlpha() == 0, "a gold glow behind the box, at rest unseen")
local function noMark()
	if rawget(readout, "mark") then return false end
	for _, child in pairs(readout) do if type(child) == "table" and child ~= readout.text and child ~= readout.glow and child.IsShown and child.parent == readout and child.font == nil and child.atlas and child.atlas ~= "" and not child.atlas:find("header") then return false end end
	return readout.text.x == 0 and readout.w == fpsW
end
ns.Fire("FSG_CHANGES", { source = "smart", reason = "smart", changes = { { cvar = "RenderScale", from = 0.8, to = 0.85 } } })
check(glowAnim.plays == 1 and noMark(), "a raise: one pulse, no mark, the same width")
W.advance(3)
check(noMark(), "during the change: the same width, the number centred")
W.advance(3.1)
check(noMark() and readout.point == "TOP", "after: the same width, the box not moved")
ns.Fire("FSG_CHANGES", { source = "smart", reason = "smart", changes = { { cvar = "graphicsShadowQuality", from = 3, to = 2 } } })
check(glowAnim.plays == 2 and noMark(), "a lower: one pulse, no mark")
ns.Fire("FSG_CHANGES", { source = "profile", reason = "City", changes = { { cvar = "RenderScale", from = 1, to = 0.8 } } })
check(glowAnim.plays == 3 and noMark(), "a profile switch: one pulse, no mark")
readout:Fire("OnEnter")
local tl = table.concat(tipLines(), "\n")
check(tl:find(L.FPS_TIP_CHANGES, 1, true) and tl:find("just now · profile: Render scale 100% to 80%", 1, true) and tl:find("smart mode: Shadow quality High to Good", 1, true), "the tooltip lists the last changes, newest first: " .. tl)
readout:Fire("OnLeave")
W.advance(7)
ns.smartState = { status = "raising (testing)", fps = 60, goal = 60 }
W.advance(0.5)
check(glowAnim.plays == 3 and noMark(), "testing a raise: no dot, no pulse")
ns.smartState = nil
W.advance(0.5)
ns.db.options.fpsPulse = false
ns.Fire("FSG_CHANGES", { source = "smart", reason = "smart", changes = { { cvar = "RenderScale", from = 0.8, to = 0.85 } } })
check(glowAnim.plays == 3, "the option off: no pulse")
check(L.FPS_PULSE_TIP == "The minimap FPS glows once when a setting changes. Needs Show FPS on minimap.", "the pulse tip speaks of the glow only")
ns.db.options.fpsPulse = nil
UI.CloseAll()
readout:Click()
check(UI.Current() == main, "a click opens the window")
UI.OpenPanel("general")
nodeWhere(function(n) return n.region.label and n.region.label:GetText() == L.MINIMAP_FPS end).region:Click()
check(not readout:IsShown() and ns.db.options.minimapFps == false, "checkbox hides it again")
W.fps = 60
UI.CloseAll()

-- With every notification option at its default (off), nothing makes or shows the notice frame.
UI.CloseAll()
local function fireEveryKind()
	ns.Fire("FSG_CHANGES", { source = "profile", reason = "City", changes = { { cvar = "RenderScale", from = 1, to = 0.8 } } })
	ns.Fire("FSG_CHANGES", { source = "smart", reason = "smart", changes = { { cvar = "RenderScale", from = 0.8, to = 0.9 } } })
	ns.Fire("FSG_SUGGEST", { key = "map:85/Valley of Strength", overrideKey = "map:85", name = "Orgrimmar", avg = 42, goal = 60 })
	ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 10 })
	ns.Fire("FSG_CHANGES", { source = "smart", reason = "after combat", changes = { { cvar = "RenderScale", from = 0.9, to = 0.8 } } })
	ns.Fire("FSG_ADJUST", { running = true, key = "map:85", name = "Orgrimmar", seconds = 30, changes = {} })
end
ns.smartState = { status = "holding", fps = 60, goal = 60 }
fireEveryKind()
W.advance(5)
check(ForeverSmartGraphicsToast == nil, "defaults: no notice frame is ever made")
local function shownKinds()
	local list = {}
	for _, child in ipairs(ForeverSmartGraphicsToast and ForeverSmartGraphicsToast.children or {}) do if child.item and child:IsShown() then list[#list + 1] = child.item.kind end end
	table.sort(list)
	return table.concat(list, ",")
end
for _, case in ipairs({ { "smartNotice", "adjust,done,smart" }, { "notifyProfile", "profile" }, { "suggest", "suggest" }, { "announce", "pending" } }) do
	ns.db.options[case[1]] = true
	fireEveryKind()
	check(shownKinds() == case[2], case[1] .. " on shows only its own kinds: " .. shownKinds())
	UI.Notify.Poll(GetTime() + 10)
	for _, kind in ipairs({ "smart", "profile", "suggest", "pending", "done", "adjust" }) do UI.Notify.Hide(kind) end
	ns.db.options[case[1]] = nil
end
ns.smartState = nil
for _, key in ipairs({ "smartNotice", "notifyProfile", "suggest", "announce" }) do ns.db.options[key] = true end

-- Notifications: one light frame, a pill per notification, newest on top, at most 3.
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 10 })
local note = ForeverSmartGraphicsToast
local function slotOf(kind)
	for _, child in ipairs(note.children) do if child.item and child.item.kind == kind and child:IsShown() then return child end end
end
local pend = slotOf("pending")
check(note:IsShown() and pend and pend.text:GetText() == "Texture resolution: High", "pending names the change: " .. tostring(pend and pend.text:GetText()))
-- One dark glow behind centred words with a shadow: densest at the title's top centre, no gradient rectangles, no
-- border, box or icon.
local glow = pend.glow
check(glow.texture == "Interface\\AddOns\\ForeverSmartGraphics\\Media\\glow" and glow.vertexColor[1] == 0 and glow.vertexColor[4] == 0.7, "a black radial glow, 70% at its peak")
check(glow.point == "TOP" and glow.rel == pend and math.abs(glow.y - (glow.h * 0.25 - 8)) < 1e-6 and glow.w > pend:GetWidth() and glow.h > pend:GetHeight(), "its peak at the title's top centre, reaching past the words all round")
local gradients = 0
for _, child in pairs(pend) do if type(child) == "table" and child.kind == "Texture" and child.gradient then gradients = gradients + 1 end end
check(not pend.band and not pend.fade and gradients == 0, "no band, no gradient rectangles")
check(pend:GetWidth() <= 264, "the words are at most 264 wide: " .. pend:GetWidth())
check(not rawget(pend, "NineSlice") and not rawget(pend, "TopLeftCorner") and not rawget(pend, "Center") and not rawget(pend, "icon") and not rawget(pend, "pill"), "no border, no NineSlice, no box, no icon")
check(pend.text.font == "GameFontNormal" and pend.sub.font == "GameFontHighlightSmall" and pend.third.font == "GameFontHighlightSmall" and pend.text.justifyH == "CENTER" and pend.text.shadowOffset[1] == 1 and pend.text.shadowColor[4] == 1, "a gold title and small white details, centred, with a shadow")
check(pend.buttons[1]:GetText() == L.APPLY_NOW and pend.buttons[1].point == "TOPLEFT" and pend.buttons[1].rel == pend, "Apply now as quiet text under the words")
check(pend.line[1].gradient.from.a == 0 and pend.line[2].gradient.to.a == 0 and pend.line[1].point == "RIGHT" and pend.line[2].point == "LEFT" and pend.line[1].rel == pend.text and pend.line[1].h == 1, "a thin gold line under the title, fading at both ends, from the middle out")
for _, tex in ipairs(pend.line) do check(tex.rel ~= pend, "no line along the foot") end
W.advance(0.2)
check(pend.item.born and pend:GetAlpha() > 0 and pend:GetAlpha() < 1, "a new notice fades in")
W.advance(0.5)
check(pend:GetAlpha() == 1 and not pend.item.born, "over 0.6 s")
check(not note.keyboard and not pend.close.keyboard, "never takes the keyboard")
local half = pend.text:GetStringWidth() * 0.4
check(2 * half < pend.text:GetStringWidth(), "the gold line is shorter than the title")
local startW = pend.line[1].w
W.advance(2)
local after = pend.line[1].w
check(after < startW and pend.line[2].w == after and math.abs(after / half - 0.715) < 0.03, "the line shrinks from both ends with the countdown: " .. tostring(after / half))
W.advance(0.25)
check(pend.line[1].w < after, "smoothly, not by whole seconds")
W.combat = true
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 7, waitingCombat = true })
pend = slotOf("pending")
local paused = pend.line[1].w
W.advance(1)
check(pend.line[1].w == paused and pend.line[1].alpha == 0.35, "in combat the line stops and dims")
check(pend.text:GetText() == "Texture resolution: High" .. L.NOTIFY_WAITS, "and says it waits for combat")
W.combat = false
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 7, waitingCombat = false })
W.advance(0.5)
check(slotOf("pending").line[1].w < paused and slotOf("pending").line[1].alpha == 1, "it runs on after combat")
function note.GetLeft() return 700 end
function note.GetTop() return 1000 end
pend:Fire("OnDragStart")
pend:Fire("OnDragStop")
local saved, centre = ns.db.options.notifyPos, (700 + note.w / 2) / 1920
check(math.abs(saved.cx - centre) < 1e-9 and math.abs(saved.fy - 1000 / 1080) < 1e-9, "a drag saves the top centre as screen fractions")
check(note.point == "TOP" and note.relPoint == "BOTTOMLEFT", "and anchors the notice by its top centre, so a wider one stays centred")
UIParent:SetSize(1280, 720)
note:Hide()
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 5 })
check(math.abs(note.x - centre * 1280) < 1e-6 and math.abs(note.y - 1000 / 1080 * 720) < 1e-6, "a smaller screen keeps the same place")
UIParent:SetSize(1920, 1080)
ns.db.options.notifyPos = { fx = 0.25, fy = 0.5 }
note:Hide()
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 5 })
saved = ns.db.options.notifyPos
check(saved.fx == nil and math.abs(saved.cx - (0.25 + note.w / 2 / 1920)) < 1e-9 and math.abs(note.x - saved.cx * 1920) < 1e-6, "an older top-left save moves to the centre once")
ns.db.options.notifyPos = { x = 700, y = 1000 }
note:Hide()
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 5 })
check(ns.db.options.notifyPos == nil and note.relPoint == "TOP", "an old absolute position repairs to the default")
pend = slotOf("pending")
pend.close:Click()
check(not note:IsShown(), "x closes it")
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 6 })
check(not note:IsShown(), "the same change stays closed")
ns.db.options.notifyPos = "bad"
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 1 }, seconds = 10 })
check(note:IsShown() and ns.db.options.notifyPos == nil and note.relPoint == "TOP", "a newer change shows again; a bad position repairs to the default")
slotOf("pending").buttons[1]:Click()
check(last(ns, "ApplyPending") and not note:IsShown(), "Apply now applies")
ns.Fire("FSG_PENDING", nil)

-- Suggestions: Change, Smart adjust, x; the General option turns them off.
local suggestion = { key = "map:85/Valley of Strength", overrideKey = "map:85", name = "Orgrimmar", locKey = "city", avg = 42.4, goal = 60 }
ns.Fire("FSG_SUGGEST", suggestion)
local sug = slotOf("suggest")
check(sug and sug.text:GetText() == "Low FPS in Orgrimmar: avg 42, target 60", "suggestion text: " .. tostring(sug and sug.text:GetText()))
check(sug.buttons[1]:GetText() == L.CHANGE_BUTTON and sug.buttons[2]:GetText() == L.SMART_ADJUST, "Change and Smart adjust buttons")
sug.buttons[1]:Click()
local over = last(ns, "SetOverride")
check(over and over[2] == "map:85" and over[3] == "Orgrimmar" and over[4] == "p1", "Change adds the place with the current profile")
check(main:IsShown() and UI.Selection().key == "locations" and main.focus and main.focus.region.label:GetText() == "Orgrimmar", "Change opens Locations on that place")
check(not slotOf("suggest"), "Change closes the suggestion")
UI.CloseAll()
calls = #ns.calls
ns.Fire("FSG_SUGGEST", suggestion)
slotOf("suggest").buttons[1]:Click()
check(not last(ns, "SetOverride") or #ns.calls == calls, "an existing place is not added again")
UI.CloseAll()
ns.Fire("FSG_SUGGEST", suggestion)
slotOf("suggest").buttons[2]:Click()
check(last(ns, "AdjustPlace")[2] == "map:85/Valley of Strength" and not slotOf("suggest"), "Smart adjust starts the search for the place")
ns.adjustRefusal = "busy"
ns.Fire("FSG_SUGGEST", suggestion)
slotOf("suggest").buttons[2]:Click()
check(slotOf("suggest") and slotOf("notice") and slotOf("notice").text:GetText() == "Smart adjust can't start: busy", "a refused Smart adjust keeps the suggestion and says why")
W.advance(4.1)
check(not slotOf("notice") and slotOf("suggest"), "the notice goes after 4 s")
ns.adjustRefusal = nil
UI.Notify.Hide("suggest")
UI.CloseAll()
ns.db.overrides["map:85"] = nil
W.combat = true
calls = #ns.calls
ns.Fire("FSG_SUGGEST", suggestion)
slotOf("suggest").buttons[1]:Click()
check(#ns.calls == calls and UI.Current() == nil and slotOf("suggest"), "Change in combat does nothing (no override, no window)")
W.combat = false
UI.Notify.Hide("suggest")
ns.Fire("FSG_SUGGEST", suggestion)
slotOf("suggest").close:Click()
check(last(ns, "DismissSuggestion")[2] == "map:85/Valley of Strength" and not slotOf("suggest"), "x dismisses the suggestion")
UI.OpenPanel("general")
local suggestRow = nodeWhere(function(n) return n.region.label and n.region.label:GetText() == L.SUGGEST end)
check(suggestRow and suggestRow.region.control.check:IsShown(), "General: Suggest changes when FPS drops, on")
suggestRow.region:Click()
check(ns.db.options.suggest == false and last(ns, "SetSuggest")[2] == false, "the checkbox turns suggestions off through Smart")
UI.CloseAll()
ns.Fire("FSG_SUGGEST", suggestion)
check(not slotOf("suggest"), "no suggestion while it is off")
ns.db.options.suggest = "x"
check(UI.SuggestOn() == false, "only true is on")
ns.db.options.suggest = true

-- Smart adjust progress, then what it saved, gone after 6 s.
ns.Fire("FSG_ADJUST", { running = true, key = "map:85", name = "Orgrimmar", seconds = 30, changes = { { cvar = "graphicsShadowQuality", from = 3, to = 2 } } })
local adj = slotOf("adjust")
check(adj and adj.text:GetText() == "Adjusting Orgrimmar..." and adj.sub:GetText() == "Shadow quality High to Good", "adjust shows the place and its latest change")
check(math.abs(adj.line[1].w / (adj.text:GetStringWidth() * 0.4) - 60 / 90) < 0.02, "the line is the 90 s limit")
ns.Fire("FSG_ADJUST", { running = true, paused = true, key = "map:85", name = "Orgrimmar", seconds = 30, changes = {} })
local held = adj.line[1].w
W.advance(1)
check(adj.line[1].w == held and adj.line[1].alpha == 0.35, "a paused adjust holds its line")
adj.buttons[1]:Click()
check(last(ns, "CancelAdjust"), "Cancel stops the adjust")
ns.Fire("FSG_ADJUST", { done = true, key = "map:85", name = "Orgrimmar", profileId = "p9" })
adj = slotOf("adjust")
check(adj and adj.text:GetText() == 'Saved "Smart: Orgrimmar" for this place' and #(adj.item.buttons or {}) == 0, "done says what it saved")
W.advance(6.1)
check(not slotOf("adjust") and not note:IsShown(), "and hides after 6 s")

-- At most three, newest on top.
for _, kind in ipairs({ "a", "b", "c", "d" }) do UI.Notify.Show(kind, { text = kind }) end
local list = UI.Notify.Items()
check(#list == 3 and list[1].kind == "d" and list[3].kind == "b", "stack capped at 3, newest first")
check(slotOf("d").top == 0 and slotOf("b").top > slotOf("c").top, "newest on top, older below")
for _, kind in ipairs({ "b", "c", "d" }) do UI.Notify.Hide(kind) end
check(not note:IsShown(), "empty frame hides")

-- Every change shows: FSG_CHANGES batches drive the notices. Smart's notice updates in place for every batch, then a
-- summary; a profile switch says "Now using"; none of Smart's in combat or with the window open.
UI.CloseAll()
local function kinds()
	local out = {}
	for _, item in ipairs(UI.Notify.Items()) do out[#out + 1] = item.kind end
	return table.concat(out, ",")
end
local function smartSlot() return slotOf("smart") end
local function batch(source, changes, reason) ns.Fire("FSG_CHANGES", { source = source, reason = reason or source, changes = changes }) end
local function tipOf(slot)
	slot:Fire("OnEnter")
	local lines = {}
	for _, f in ipairs(W.frames) do if f.lines and f.actions and f.title and f:IsShown() then for _, fs in ipairs(f.lines) do if fs:IsShown() then lines[#lines + 1] = fs:GetText() end end end end
	slot:Fire("OnLeave")
	return lines
end
local st = { status = "holding", fps = 75, goal = 75, target = 75 }
ns.smartState = st
ns.db.smart.enabled = true
local burst = { "graphicsShadowQuality", "graphicsViewDistance", "shadowSoft", "detail1", "graphicsViewDistance" }
for i, cvar in ipairs(burst) do batch("smart", { { cvar = cvar, from = i, to = i + 1 } }) end
local act = smartSlot()
check(kinds() == "smart" and act, "a burst of Smart batches: one notice, whatever the status")
check(act.text:GetText() == L.ACTIVITY_RAISE, "Optimizing graphics, the tag kept out of the title: " .. act.text:GetText())
check(act.sub:GetText() == "View distance 5 to 6   +4 more" and act.subIcon.atlas == "minimal-scrollbar-arrow-top", "the latest change, up, +4 more: " .. act.sub:GetText())
check(act.third:GetText() == "75 / 75 fps |cff9e9e9e· " .. UI.SmartStyle() .. "|r" and act.item.shimmer, "fps against the target, the muted tag, the working line: " .. act.third:GetText())
check(act.third.w >= act.third:GetStringWidth() and act.third.w <= 264 - 2 * 12, "the fps line is as wide as its words, not cut short")
local goal0, pace0 = ns.db.smart.goal, ns.db.smart.pace
ns.db.smart.goal, ns.db.smart.pace = "fidelity", "smooth"
check(UI.SmartStyle() == "Fidelity", "P1: the style tag is the goal only: " .. UI.SmartStyle())
ns.db.smart.goal, ns.db.smart.pace = goal0, pace0
local w0 = act.line[1].w
W.advance(0.4)
check(act.line[1].w ~= w0 and act.line[1]:IsShown(), "the line breathes while it works")
batch("smart", { { cvar = "RenderScale", from = 1, to = 0.9 } })
check(smartSlot().text:GetText():find("^" .. L.ACTIVITY_LOWER) and smartSlot().subIcon.atlas == "minimal-scrollbar-arrow-bottom", "a batch that lowers: Easing graphics for FPS, down")
W.advance(4.5)
act = smartSlot()
check(act and act.text:GetText() == "Graphics optimized" and not act.item.shimmer and act.sub:GetText() == "5 settings changed" and not act.sub:GetText():find("...", 1, true), "no batch for 4 s: the summary, its count said once, the list too long for the line left to the tooltip: " .. tostring(act and act.sub:GetText()))
local tipLines = tipOf(act)
check(#tipLines == 5 and tipLines[1] == "Shadow quality Fair to Good" and tipLines[2] == "View distance 2 to 6" and tipLines[5] == "Render scale 100% to 90%", "the tooltip lists the net changes, oldest first")
W.mouseOver = act
W.advance(7)
check(smartSlot(), "hover keeps it open")
W.mouseOver = nil
W.advance(6.5)
check(not smartSlot(), "then it fades out (6 s)")
batch("smart", { { cvar = "RenderScale", from = 0.8, to = 0.75 } })
batch("smart", { { cvar = "RenderScale", from = 0.75, to = 0.8 } })
check(smartSlot(), "a flip shows while it works")
W.advance(4.5)
check(not smartSlot(), "but a net-zero run shows no summary")
batch("smart", { { cvar = "RenderScale", from = 0.8, to = 0.75 } })
batch("smart", { { cvar = "graphicsShadowQuality", from = 3, to = 2 } })
batch("smart", { { cvar = "RenderScale", from = 0.75, to = 0.8 } })
W.advance(4.5)
check(smartSlot() and smartSlot().text:GetText() == "Eased for FPS" and smartSlot().sub:GetText():find("^1 setting changed") and #tipOf(smartSlot()) == 1, "a flip nets out of the summary")
UI.Notify.Hide("smart")
-- The title follows the newest change, whatever most of the batch did; no fps reading yet is "--", never 0.
st.fps = nil
batch("smart", { { cvar = "RenderScale", from = 0.8, to = 0.7 }, { cvar = "shadowSoft", from = 3, to = 2 }, { cvar = "graphicsShadowQuality", from = 2, to = 3 } })
check(smartSlot().text:GetText() == L.ACTIVITY_RAISE and smartSlot().subIcon.atlas == "minimal-scrollbar-arrow-top", "a raise last shows Optimizing graphics: " .. smartSlot().text:GetText())
check(smartSlot().third:GetText():find("^%-%- / 75 fps") and not smartSlot().third:GetText():find("^0 "), "no fps yet: -- / 75 fps, never 0: " .. smartSlot().third:GetText())
batch("smart", { { cvar = "RenderScale", from = 0.7, to = 0.6 } })
check(smartSlot().text:GetText() == L.ACTIVITY_LOWER, "a lower last: Easing graphics for FPS")
st.fps = 75
UI.Notify.Hide("smart")
ns.db.options.smartNotice = false
batch("smart", { { cvar = "RenderScale", from = 0.9, to = 0.95 } })
check(not smartSlot(), "the option off: no Smart notice")
ns.db.options.smartNotice = true
UI.OpenPanel("overview")
batch("smart", { { cvar = "RenderScale", from = 0.95, to = 1 } })
check(not smartSlot(), "no Smart notice while the window is open")
UI.CloseAll()

-- A profile switch: "Now using <profile> · <location>" with what it changed, 5 s; with nothing changed, 2.5 s.
batch("profile", { { cvar = "graphicsShadowQuality", from = 3, to = 2 }, { cvar = "RenderScale", from = 1, to = 0.8 } }, "City")
local prof = slotOf("profile")
check(prof and prof.text:GetText() == "Now using City · City" and prof.sub:GetText() == "2 settings changed", "a profile batch: Now using, with the change count")
check(prof.item.sub == "2 settings changed: Shadow quality High to Good, Render scale 100% to 80%", "the list stays in the item for a line wide enough")
check(#tipOf(prof) == 2, "its tooltip lists the batch")
W.advance(5.5)
check(not slotOf("profile"), "gone after 5 s")
ns.activeOverride = { loc = { key = "raid", name = "Molten Core" }, profileId = "default", profileName = "Default", source = "default" }
ns.Fire("FSG_LOCATION")
W.advance(0.05)
prof = slotOf("profile")
check(prof and prof.text:GetText() == "Now using Default · Raid" and prof.sub:GetText() == "", "a switch that changes nothing still says Now using")
W.advance(3)
check(not slotOf("profile"), "for 2.5 s")
ns.activeOverride = nil
ns.db.options.notifyProfile = false
batch("profile", { { cvar = "RenderScale", from = 1, to = 0.8 } }, "City")
check(not slotOf("profile"), "the option off: no profile notice")
ns.db.options.notifyProfile = true
batch("restore", { { cvar = "RenderScale", from = 0.8, to = 1 } }, "Restore original")
check(slotOf("done") and slotOf("done").text:GetText() == L.RESTORED, "a restore says so")
UI.Notify.Hide("done")
batch("apply", { { cvar = "graphicsTextureResolution", from = 1, to = 2 } }, "Apply now")
check(slotOf("done") and slotOf("done").text:GetText() == L.APPLIED_TEXTURE, "Apply now says the texture change applied")
UI.Notify.Hide("done")
ns.adjust = { running = true, key = "map:85", name = "Orgrimmar", seconds = 10, changes = {} }
ns.Fire("FSG_ADJUST", ns.adjust)
batch("adjust", { { cvar = "RenderScale", from = 1, to = 0.9 } }, "Smart adjust")
check(slotOf("adjust").sub:GetText() == "Render scale 100% to 90%" and #tipOf(slotOf("adjust")) == 1, "a Smart adjust batch shows in its notice")
ns.adjust = nil
ns.Fire("FSG_ADJUST", nil)

-- Low FPS in a fight: a notice with Lower now and After combat; nothing changes on its own.
W.combat = true
ns.Fire("FSG_COMBAT_START")
batch("smart", { { cvar = "RenderScale", from = 1, to = 0.95 } })
check(not smartSlot(), "no activity notice in combat")
ns.Fire("FSG_COMBAT_LOW", { fps = 48.2, goal = 75, cuts = { "graphicsShadowQuality", { cvar = "RenderScale" } } })
check(not slotOf("combat"), "P2: no Low FPS in this fight notice")
W.combat = false
ns.Fire("FSG_COMBAT_END")
batch("profile", { { cvar = "graphicsShadowQuality", from = 3, to = 2 }, { cvar = "RenderScale", from = 1, to = 0.9 } }, "after combat")
check(slotOf("done") and slotOf("done").text:GetText() == "Applied after combat: 2 changes", "the after-combat summary")
W.advance(5.5)
check(not slotOf("done"), "and it fades")
ns.smartState = nil
ns.db.smart.enabled = false
UI.Notify.Hide("pending")
ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 5 })
slotOf("pending").buttons[1]:Click()
check(last(ns, "ApplyPending") and #last(ns, "ApplyPending") == 1, "Apply now calls ApplyPending with no argument")
ns.Fire("FSG_PENDING", nil)

-- Combat closes the window and offers it again after.
ns.TogglePanel()
check(main:IsShown(), "open again")
ns.Fire("FSG_COMBAT_START")
check(not main:IsShown() and UI.Current() == nil, "combat start closes the window")
W.combat = true
ns.TogglePanel()
check(UI.Current() == nil, "no opening in combat")
W.combat = false
ns.Fire("FSG_COMBAT_END")
W.advance(0.6)
local offer = slotOf("resume")
check(UI.Current() == nil and offer and offer.item.text == L.RESUME_TEXT and #offer.item.buttons == 1, "resume offered after combat as a notice, no window takes the keys")
offer.buttons[1]:Click()
check(UI.Current() == main and main:IsShown() and not slotOf("resume"), "resume reopens the window and the notice goes")
-- A profile held by a macro: the why line, the Overview banner with Back to automatic, the strip and the minimap
-- tooltip say so; without a hold none of it shows.
local function readoutTip()
	ForeverSmartGraphicsMinimapFps:Fire("OnEnter")
	local lines = {}
	for _, fs in ipairs(tooltipFrame().lines) do if fs:IsShown() then lines[#lines + 1] = fs:GetText() end end
	ForeverSmartGraphicsMinimapFps:Fire("OnLeave")
	return table.concat(lines, "\n")
end
ns.db.options.minimapFps = true
UI.UpdateMinimapFps()
UI.OpenPanel("overview")
local overview = labelled(L.SMART).region:GetParent()
check(UI.WhyLine() == string.format(L.WHY_TYPE, "City", "City") and strip.profile.value:GetText() == "City", "not held: the usual why line and profile")
check(not (overview.banner:IsShown() and overview.banner.buttons[1]:GetText() == L.HOLD_RELEASE) and not readoutTip():find("(held)", 1, true), "not held: no banner, no (held) in the minimap tooltip")
local longName = "Raid night with every shadow on!"
check(#longName == 32, "a 32-letter name")
ns.db.profiles.long = { id = "long", name = longName, values = {} }
local cityBefore, placesBefore = ns.db.locations.city, ns.db.overrides
check(ns.Profiles.Hold("long"), "a macro holds it")
main:Refresh()
W.advance(1.1)
check(UI.WhyLine() == string.format(L.WHY_HELD, longName), "held: the why line says so: " .. UI.WhyLine())
check(strip.profile.value:GetText() == longName .. " (held)", "held: the strip's profile ends in (held)")
check(overview.banner:IsShown() and overview.banner.text:GetText() == string.format(L.WHY_HELD, longName) and overview.banner.buttons[1]:GetText() == "Back to automatic", "held: the Overview banner with Back to automatic")
check(readoutTip():find(longName .. " (held)", 1, true), "held: the minimap tooltip's profile ends in (held)")
for _, kind in ipairs({ "profile", "smart", "done" }) do UI.Notify.Hide(kind) end
local cutHeld = W.truncated()
check(#cutHeld == 0, "held with a 32-letter name: nothing cut in the window: " .. table.concat(cutHeld, "; "))
check(ns.db.locations.city == cityBefore and ns.db.overrides == placesBefore and ns.db.overrides["map:84"].profile == "p1", "the hold leaves the assignments alone")
overview.banner.buttons[1]:Click()
check(last(ns, "Hold")[2] == nil and ns.Profiles.Held() == nil and not (overview.banner:IsShown() and overview.banner.buttons[1]:GetText() == L.HOLD_RELEASE), "Back to automatic releases the hold")
check(strip.profile.value:GetText() == "City" and UI.WhyLine() == string.format(L.WHY_TYPE, "City", "City"), "and the strip and why line go back")
ns.db.profiles.long = nil
UI.CloseAll()

-- No text is cut on any page at the default scale (W.truncated measures as the store screenshots did).
for _, key in ipairs({ "overview", "profiles", "profile", "locations", "smart", "general" }) do
	UI.OpenPanel(key, key == "profile" and "p1" or nil)
	W.advance(1.1)
	local cut = W.truncated()
	check(#cut == 0, key .. ": no text cut: " .. table.concat(cut, "; "))
end
open("general")
local announce = labelled(L.ANNOUNCE).region
check(announce.control.x == 340 and announce.label.w == 293 and labelled(L.CONTROLS).region.choice.x == 340, "Options: one control column at 340, labels up to it")
UI.CloseAll()

-- What's new: opens on its own once after an update through the gates and one ticker; only the close action stores.
do
	local nn = stubNS(true)
	local UIn = load(nn)
	local Ln = UIn.L
	assert(loadfile(dir .. "/tests/news_fixture.lua"))("ForeverSmartGraphics", nn)
	local NEWS, news = nn.NEWS, nn.news
	news.running, news.website = "1.0.0", "https://github.com/owner/forever-smart-graphics"
	news.pending = { entries = { NEWS[1], NEWS[2] }, older = true, from = "1.0.0-beta.1" }
	-- Tickers other files started before this point are not counted.
	local others = {}
	for _, t in ipairs(W.timers) do if t.ticker then others[t] = true end end
	local function liveTickers()
		local n = 0
		for _, t in ipairs(W.timers) do if t.ticker and not t.cancelled and not others[t] then n = n + 1 end end
		return n
	end
	local function shown() local win = UIn.WhatsNew() return win and win:IsShown() and UIn.Current() == win end
	local function closes() local n = 0 for _, c in ipairs(nn.calls) do if c[1] == "NewsClose" then n = n + 1 end end return n end

	W.advance(5)
	check(not shown() and liveTickers() == 0, "news: nothing before the first PLAYER_ENTERING_WORLD")
	nn.Fire("LOADING_SCREEN_ENABLED")
	nn.Fire("PLAYER_ENTERING_WORLD")
	W.advance(2.9)
	check(not shown() and liveTickers() == 0, "news: the first check waits 3 s")
	W.advance(0.2)
	check(not shown() and liveTickers() == 1, "news: a loading screen holds it, one ticker waits")
	nn.Fire("LOADING_SCREEN_DISABLED")
	W.combat = true
	W.advance(2.1)
	check(not shown(), "news: combat holds it")
	W.combat = false
	UIn.OpenPanel("overview")
	W.advance(2.1)
	check(not shown() and UIn.Current() == UIn.Main(), "news: another window of ours holds it")
	UIn.CloseAll()
	nn.cal.running = true
	W.advance(2.1)
	check(not shown(), "news: a Find my best settings run holds it")
	nn.cal.running = false
	IsOnlyCoreBindingSetActive = function() return false end
	W.advance(2.1)
	check(not shown(), "news: a busy pad holds it")
	IsOnlyCoreBindingSetActive = function() error("missing") end
	nn.Fire("PLAYER_ENTERING_WORLD")
	check(liveTickers() == 1, "news: a later PLAYER_ENTERING_WORLD arms nothing more")
	W.advance(2.1)
	IsOnlyCoreBindingSetActive = nil
	local win = UIn.WhatsNew()
	check(shown() and liveTickers() == 0, "news: all gates open, it shows and the ticker is gone")

	-- The window per the kit.
	check(win.w == 560 and win.h == 520 and win.strata == "DIALOG" and win.scale == 1, "news: 560 x 520, DIALOG, full scale on a big screen")
	check(win.NineSlice.Text:GetText() == "Forever Smart Graphics · What's new", "news: title")
	check(win.portrait.texture == "Interface\\AddOns\\ForeverSmartGraphics\\Media\\portrait" and win.portrait.w == 62, "news: the round portrait")
	check(win.glow.x == -20 and win.glow.y == 24, "news: the large portrait focus glow's offsets")
	check(win.Bg.alpha == 0.75 and not win.underlay:IsShown() and win:GetAlpha() == 1 and win.NineSlice:GetAlpha() == 1 and win.portrait:GetAlpha() == 1, "news: body at 0.75 without the underlay, frame and portrait at 1")
	check(win.version:GetText() == "Version 1.0.0 · updated from 1.0.0-beta.1" and win.version.x == 62 and win.version.y == -31, "news: the version line names the old version")
	check(win.row.point == "TOPRIGHT" and win.row.x == -24 and win.row.y == -24 and win.row.w == 176 and win.row.h == 29, "news: the checkbox row top right")
	check(not win.ticked and not win.row.children[1].check:IsShown() and win.label:GetText() == "Never show again", "news: the box opens unticked")
	check(win.divider.atlas == "Options_HorizontalDivider" and win.divider.y == -60, "news: the divider")
	check(win.scroll.x == 24 and win.scroll.y == -68 and win.scroll.w == 512 and win.scroll.h == 436, "news: the notes area")
	local heads = {}
	for _, h in ipairs(win.headers) do if h:IsShown() then heads[#heads + 1] = h.text:GetText() end end
	check(#heads == 2 and heads[1] == NEWS[1].version .. "  ·  " .. NEWS[1].date and heads[2] == NEWS[2].version .. "  ·  " .. NEWS[2].date, "news: version headers newest first: " .. table.concat(heads, ", "))
	check(win.headers[1].w == 201 and win.headers[1].h == 32 and win.headers[1].x == (490 - 201) / 2, "news: headers 201 x 32, centred")
	local bullets, older = 0, nil
	for _, fs in ipairs(win.texts) do
		if fs:IsShown() and fs.text == "•" then bullets = bullets + 1; check(fs.x == 8, "news: depth 1 bullet at 8") end
		if fs:IsShown() and fs.text:find("^Older versions") then older = fs end
	end
	check(bullets == 12, "news: one bullet per changelog bullet: " .. bullets)
	check(older and older.text == "Older versions: https://github.com/owner/forever-smart-graphics" and older.font == "GameFontDisable", "news: the older versions line")
	check(not win.bar:IsShown(), "news: no scrollbar when the notes fit")
	check(#W.truncated() == 0, "news: nothing cut: " .. table.concat(W.truncated(), "; "))

	-- Pad: focus on the notes; A does nothing there; Up at the top reaches the box; A ticks; Down comes back.
	W.press(win, "PADDDOWN")
	check(UIn.Mode() == "pad" and win.focus and win.focus.region.w == 1 and not win.wash:IsShown(), "news: the first press focuses the notes")
	local function prompts()
		local keys = {}
		for _, p in ipairs(win.footer.prompts) do if p:IsShown() then keys[#keys + 1] = p.key end end
		return table.concat(keys, ",")
	end
	check(prompts() == "PAD2" and win.hint:IsShown() and win.hint.key == "PADDUP", "news: notes focused: Close only, D-pad Up hint: " .. prompts())
	W.press(win, "PAD1")
	check(not win.ticked, "news: A on the notes does nothing")
	W.press(win, "PADDUP")
	check(win.focus.region == win.row and win.wash:IsShown() and win.hint.key == "PAD1" and prompts() == "PAD1,PAD2", "news: Up at the top focuses the box: " .. prompts())
	local tip
	for _, f in ipairs(W.frames) do if f.owner == win.row and f:IsShown() and f.title then tip = f end end
	check(tip and tip.title:GetText() == "Never show again" and tip.lines[1]:GetText():find("/fsg whatsnew", 1, true) and tip.point == "TOPRIGHT" and tip.rel == win.row and tip.y == -4, "news: the tooltip under the row names the command")
	W.press(win, "PADDLEFT")
	check(win.focus.region == win.row, "news: left does nothing")
	W.press(win, "PAD1")
	check(win.ticked and win.row.children[1].check:IsShown() and closes() == 0, "news: A ticks the box, nothing stored")
	W.press(win, "PADDDOWN")
	check(win.focus == win.nodes[1], "news: Down goes back to the notes")

	-- Combat hides it without a close: nothing stored, the tick dropped, one re-open after the fight.
	W.combat = true
	nn.Fire("FSG_COMBAT_START")
	check(not win:IsShown() and closes() == 0 and UIn.resume == nil, "news: combat closes it, stores nothing, offers no resume")
	W.advance(3)
	check(not win:IsShown(), "news: no re-open in combat")
	W.combat = false
	nn.Fire("FSG_COMBAT_END")
	W.advance(2.1)
	check(shown() and not win.ticked and closes() == 0, "news: re-opens once after the fight, unticked")
	check(not (UIn.Message and UIn.Message() and UIn.Message():IsShown()), "news: the main window's resume offer is not used")
	win.row:Click()
	check(win.ticked, "news: a click on the row ticks the box")
	win.ClosePanelButton:Click()
	check(not win:IsShown() and last(nn, "NewsClose")[2] == true and news.never, "news: the X closes and stores never")

	-- At most once per session on its own, the one re-open used.
	news.pending = { entries = { NEWS[1] }, from = "1.0.0-beta.1" }
	nn.Fire("PLAYER_ENTERING_WORLD")
	W.advance(6)
	check(not shown() and liveTickers() == 0, "news: never twice in a session")

	-- The command: this version's notes, unticked; B, Escape and the close keys close and store.
	news.current = { entries = { NEWS[1] } }
	UIn.OpenPanel("smart")
	nn.ShowWhatsNew()
	check(shown() and not UIn.Main():IsShown() and win.version:GetText() == "Version 1.0.0" and not win.ticked, "news: the command opens this version's notes, unticked")
	local count = 0
	for _, h in ipairs(win.headers) do if h:IsShown() then count = count + 1 end end
	check(count == 1, "news: one version from the command")
	W.press(win, "PAD2")
	check(not win:IsShown() and last(nn, "NewsClose")[2] == false and closes() == 2, "news: B closes and stores, unticked")
	check(UIn.Selection().key == "smart" and UIn.resume == nil, "news: the main window's page and resume are untouched")
	nn.ShowWhatsNew()
	W.key(win, "ESCAPE")
	check(not win:IsShown() and closes() == 3, "news: Escape closes and stores")
	nn.ShowWhatsNew()
	W.press(win, "PADFORWARD")
	check(not win:IsShown() and closes() == 4, "news: the menu key closes and stores")
	nn.ShowWhatsNew()
	W.combat = true
	nn.Fire("FSG_COMBAT_START")
	W.combat = false
	nn.Fire("FSG_COMBAT_END")
	W.advance(5)
	check(not shown() and closes() == 4, "news: a command window hidden by combat stores nothing and does not come back")

	news.current = { entries = { NEWS[1] }, dev = true }
	nn.ShowWhatsNew()
	check(win.version:GetText() == "Development build · notes for " .. NEWS[1].version, "news: the dev build line")
	UIn.CloseAll()
	news.current = { entries = {} }
	nn.ShowWhatsNew()
	local empty
	for _, fs in ipairs(win.texts) do if fs:IsShown() and fs.text == Ln.NEWS_EMPTY then empty = fs end end
	check(shown() and empty and not win.headers[1]:IsShown(), "news: no notes for this version says so")
	UIn.CloseAll()
	news.current = nil
	local logs = #W.log
	nn.ShowWhatsNew()
	check(not shown() and W.log[logs + 1] == Ln.NEWS_EMPTY, "news: no data file: the chat line, no window")
	news.current = { entries = { NEWS[1] } }
	W.combat = true
	nn.ShowWhatsNew()
	check(not shown() and W.log[#W.log] == Ln.COMBAT, "news: combat: the usual out-of-combat line")
	W.combat = false

	-- Long notes: the bar, the Scroll prompt, D-pad, wheel and stick scrolling, nested bullets.
	local blocks = { { "h", "Section" }, { "p", "A paragraph." }, { "b", "Nested.", 2 } }
	for i = 1, 40 do blocks[#blocks + 1] = { "b", "Line " .. i, 1 } end
	news.current = { entries = { { version = "1.0.0-beta.2", date = "2026-11-19", blocks = blocks } } }
	nn.ShowWhatsNew()
	check(win.bar:IsShown() and win.bar.x == 528 and win.bar.y == -68 and prompts() == "GAMEPAD_STICK_RIGHT_VERTICAL,PAD2", "news: long notes: the bar and the Scroll prompt: " .. prompts())
	local section, nested
	for _, fs in ipairs(win.texts) do
		if fs:IsShown() and fs.text == "Section" then section = fs end
		if fs:IsShown() and fs.text == "Nested." then nested = fs end
	end
	check(section.font == "GameFontNormal" and section.x == 4 and nested.x == 34 and nested.w == 456, "news: gold section title, depth 2 indented 16")
	check(win.scroll.vscroll == 0 and win.focus == win.nodes[1], "news: in the pad look it opens on the notes, at the top")
	W.press(win, "PADDDOWN")
	check(math.abs(win.scroll.vscroll - 43.2) < 1e-6, "news: Down scrolls 3 lines")
	W.press(win, "PADDUP")
	check(win.scroll.vscroll == 0 and win.focus == win.nodes[1], "news: Up scrolls back before it reaches the box")
	win.scroll:Fire("OnMouseWheel", -1)
	check(math.abs(win.scroll.vscroll - 43.2) < 1e-6, "news: the wheel scrolls 3 lines")
	win:Fire("OnGamePadStick", "Left", 0, -1)
	W.advance(0.1)
	check(math.abs(win.scroll.vscroll - 43.2) < 1e-6, "news: the left stick does nothing")
	win:Fire("OnGamePadStick", "Right", 0, -1)
	W.advance(0.1)
	win:Fire("OnGamePadStick", "Right", 0, 0)
	local after = win.scroll.vscroll
	W.advance(0.1)
	check(after > 43.2 + 40 and win.scroll.vscroll == after, "news: the right stick scrolls smoothly and stops")
	UIn.CloseAll()

	-- A long version pair falls back to the version alone rather than cut; small screens scale it down.
	news.running = "1.0.0-beta.13"
	news.pending = { entries = { NEWS[1] }, from = "1.0.0-beta.12" }
	UIParent:SetSize(1280, 560)
	local fresh = stubNS(true)
	local UIf = load(fresh)
	fresh.news.running, fresh.news.pending = news.running, news.pending
	fresh.Fire("PLAYER_ENTERING_WORLD")
	W.advance(3.1)
	local small = UIf.WhatsNew()
	check(small and small:IsShown() and small.version:GetText() == "Version 1.0.0-beta.13" and #W.truncated() == 0, "news: a version line too long for its room shows the version alone")
	check(small.scale < 1, "news: scaled to fit a small screen")
	UIf.CloseAll()
	UIParent:SetSize(1920, 1080)

	for key, text in pairs(Ln) do
		if type(key) == "string" and key:find("^NEWS_") then
			local rest = text:gsub("\194\183", ""):gsub("\226\128\162", "")
			check(not rest:find("[\128-\255]"), key .. ": ASCII apart from the middle dot and the bullet")
		end
	end
end

-- The 1.0 fix round, pages: one check per fix, over the first stub.
do
	local db = ns.db
	db.options.switching, db.smart.enabled, db.held, ns.pending, ns.adjust, ns.suggestion = true, false, nil, nil, nil, nil
	ns.cal.running = false
	UI.OpenPanel("overview")
	local page
	for _, c in ipairs(main.scroll.children) do if c.banner then page = c end end

	-- Contract 6: the master switch's words.
	check(L.SWITCHING == "Manage my graphics" and L.WHY_OFF == "Forever Smart Graphics is turned off. The game's own settings are in use.", "contract 6: Manage my graphics, turned off sentence")

	-- W6 / contract 3: a quiet pending change has no countdown notice, but the Overview banner offers Apply now.
	db.options.announce = true
	UI.Notify.Hide("pending")
	ns.pending = { values = { graphicsTextureResolution = 2 }, seconds = 500, quiet = true }
	ns.Fire("FSG_PENDING", ns.pending)
	check(not slotOf("pending"), "W6: no countdown notice while quiet")
	main:Refresh()
	check(page.banner:IsShown() and page.banner.buttons[1]:GetText() == L.APPLY_NOW, "W6: the banner shows a quiet change")
	page.banner.buttons[1]:Click()
	check(last(ns, "ApplyPending") and #last(ns, "ApplyPending") == 1, "W6: the banner's Apply now takes no argument")
	ns.pending = nil
	ns.Fire("FSG_PENDING", nil)

	-- Rounding: a fractional goal is shown whole.
	db.smart.enabled = true
	ns.smartState = { status = "holding", fps = 58, target = 60, goal = 59.6 }
	main:Refresh()
	check(main.strip.target:GetText() == "target 60", "rounding: the strip's target " .. main.strip.target:GetText())

	-- W14: a long Smart text gets only the room left before the meter, cut, with its whole text in the tooltip.
	ns.smartState = { status = "raising (testing) with a very long status for the strip", fps = 58, target = 60, goal = 60 }
	main:Refresh()
	local strip = main.strip
	local used = strip.here.w + strip.profile.w + strip.smart.w
	check(strip.smart.cut and used < strip.w - 96 - 10, "W14: the Smart segment stops before the meter: " .. used)
	strip.smart:Hover()
	check(tipLineOf(strip.smart.value:GetText()), "W14: the whole Smart text is in the tooltip")
	strip.smart:Leave()
	ns.smartState = nil

	-- W23: a held profile greys the place's profile and preset rows; the sentence does not repeat the banner.
	db.held = "p1"
	main:Refresh()
	check(labelled("Profile for Stormwind Keep") == nil and labelled(L.QUALITY_PRESET) == nil and page.profile.disabled and page.preset.disabled, "W23: held, the profile and preset rows are greyed")
	check(not page.why:GetText():find("holding", 1, true) and page.banner.text:GetText():find("holding", 1, true), "W23: the banner says it once: " .. page.why:GetText())
	db.held = nil

	-- W7, W22, card words: while Find my best settings runs, Start is off, Finish follows the overlay's rule.
	ns.Calibrate.Start(60)
	ns.cal.scenes[1].seconds = 31
	main:Refresh()
	check(not page.calibrate.button:IsEnabled(), "W7: Start is disabled with its row")
	check(page.banner.buttons[1]:IsEnabled(), "W22: Finish after 30 s in a scene, as the overlay")
	check(page.banner.text:GetText():find("City: searching", 1, true) and page.banner.text:GetText():find("Open world: waiting", 1, true), "card: scene words")
	open("locations")
	local lpage
	for _, c in ipairs(main.scroll.children) do if c.typeRows then lpage = c end end
	check(labelled(L.SWITCHING) == nil and lpage.toggle.disabled, "W7: Manage my graphics is greyed while it runs")
	ns.cal.running = false
	ns.cal.scenes[1].seconds = 10

	-- W7: no Add this place stop when the place already has its row.
	db.overrides["map:1453"] = { profile = "p1", name = "Stormwind Keep" }
	main:Refresh()
	check(buttonNode(lpage.add.buttons[1]:GetText()) == nil, "W7: a greyed Add this place takes no focus")

	-- W25: a place row has no right-click Remove.
	labelled("Stormwind Keep").region:Click("RightButton")
	check(db.overrides["map:1453"] ~= nil, "W25: right-click does not remove a place")
	db.overrides["map:1453"] = nil

	-- W22: Y on a location type moves to its Smart goal; the profile is not stepped.
	main:Refresh()
	local city = nodeWhere(function(n) return n.tip and n.tip.title == "City" and not n.styleKey end)
	main:Focus(city)
	local assigned = #ns.calls
	W.press(main, "PAD4")
	check(main.focus and main.focus.styleKey == "city" and #ns.calls == assigned, "W22: Y goes to the goal, nothing assigned")

	-- W12, W25, plurals: only real lag is listed; rows do nothing on a row click.
	ns.areas[2].lagShare = 0.01
	open("smart")
	local spage
	for _, c in ipairs(main.scroll.children) do if c.lagFold then spage = c end end
	if not spage.lagFold.IsOpen() then spage.lagFold.Toggle() end
	check(spage.lagFold.count:GetText() == "1 place" and labelled("Durotar") == nil, "W12: an area under 5% is not a place that lagged")
	if not spage.learnedFold.IsOpen() then spage.learnedFold.Toggle() end
	local saves = #ns.calls
	labelled("City").region:Click()
	labelled("City").region:Click("RightButton")
	check(#ns.calls == saves, "W25: a learned row's own buttons act, the row does not")
	ns.areas[2].lagShare = 0.12

	-- W15: a long "Used in" line gives way to its count.
	for i = 1, 8 do db.overrides["map:" .. (500 + i)] = { profile = "p1", name = "A place with a long name " .. i } end
	UI.OpenPanel("profile", "p1")
	check(main.canvas.subtitle:GetText() == "Used in 9 places" and main.canvas.subtitle.wordWrap == false, "W15: the subtitle falls back: " .. main.canvas.subtitle:GetText())
	for i = 1, 8 do db.overrides["map:" .. (500 + i)] = nil end

	-- Default's row says it is used where nothing else is only when that is true.
	open("profiles")
	local defaultRow = nodeWhere(function(n) return n.profileRowId == "default" end)
	check(defaultRow.region.usage:GetText() == L.USED_BY_DEFAULT, "Default: used where a type has none")
	for _, key in ipairs(ns.Location.KEYS) do db.locations[key] = db.locations[key] or "p1" end
	main:Refresh()
	defaultRow = nodeWhere(function(n) return n.profileRowId == "default" end)
	check(defaultRow.region.usage:GetText() == L.NOT_USED, "Default: every type has its own profile: " .. defaultRow.region.usage:GetText())
	for _, key in ipairs(ns.Location.KEYS) do if key ~= "city" then db.locations[key] = nil end end

	-- A limit on the low side says so.
	db.limits, db.limitSides = { shadowSoft = 0 }, { shadowSoft = "min" }
	UI.Folded["hidden:default"] = false
	UI.OpenPanel("profile", "default")
	main:Focus(row("shadowSoft"))
	check(tipLineOf("lowest on this machine: Off"), "a minimum-side limit reads lowest on this machine")
	db.limitSides = nil

	-- W21: a long notice title wraps instead of being cut.
	ns.Fire("FSG_SUGGEST", { key = "map:9", overrideKey = "map:9", name = "Eastern Plaguelands Outskirts, the far end", avg = 41, goal = 60 })
	local sug = slotOf("suggest")
	check(sug and sug.text.wordWrap and sug.text.w <= 240, "W21: the title wraps in the notice width")
	UI.Notify.Hide("suggest")

	-- W24c: x on Smart's notice clears it for the run, with no summary after, while another notice keeps the frame up.
	db.options.smartNotice = true
	UI.CloseAll()
	ns.Fire("FSG_PENDING", { values = { graphicsTextureResolution = 2 }, seconds = 30 })
	ns.Fire("FSG_CHANGES", { reason = "smart mode", source = "smart", changes = { { cvar = "RenderScale", label = "Render scale", from = 1, to = 0.95 } } })
	ns.Fire("FSG_CHANGES", { reason = "smart mode", source = "smart", changes = { { cvar = "RenderScale", label = "Render scale", from = 0.95, to = 0.9 } } })
	local smart = slotOf("smart")
	check(smart, "W24c: Smart's notice is up")
	smart.close:Click()
	W.advance(0.5)
	check(not slotOf("smart"), "W24c: closed, it does not come back")
	W.advance(5)
	check(not slotOf("smart"), "W24c: and no summary follows")
	ns.Fire("FSG_CHANGES", { reason = "after combat", source = "profile", changes = { { cvar = "RenderScale", from = 1, to = 0.9 } } })
	check(slotOf("done") and slotOf("done").text:GetText() == "Applied after combat: 1 change", "plural: one change")
	db.options.smartNotice, db.smart.enabled = nil, false
	ns.Fire("FSG_PENDING", nil)
	UI.Notify.Hide("done")
end

-- This round's pages (G1 to G5), with the other units' halves stubbed per their contracts.
do
	local db = ns.db
	db.options.switching, db.smart.enabled, db.held, ns.pending, ns.adjust, ns.suggestion = true, true, nil, nil, nil, nil
	ns.cal.running, ns.cal.measure = false, nil
	local function smartPageNow()
		for _, c in ipairs(main.scroll.children) do if c.lagFold then return c end end
	end

	-- G1: the frame-time line under the status, and the fight fps on a lagged place.
	ns.smartState = { status = "holding", fps = 58, target = 60, low1 = 41.4, hitches = 3 }
	UI.OpenPanel("smart")
	local sp = smartPageNow()
	check(sp.lines[2]:GetText() == "1% low 41 fps, 3 stutters per minute" and sp.lines[2]:IsShown() and sp.lines[2].flowY > sp.lines[1].flowY and sp.lines[2].flowY < sp.lines[4].flowY, "G1: the frame-time line under the status: " .. sp.lines[2]:GetText())
	ns.smartState.hitches = 1
	W.advance(1.1)
	check(sp.lines[2]:GetText() == "1% low 41 fps, 1 stutter per minute", "G1: one stutter")
	ns.smartState.hitches = 0.42
	W.advance(1.1)
	check(sp.lines[2]:GetText() == "1% low 41 fps, 0.4 stutters per minute", "G1: under 10 with one decimal: " .. sp.lines[2]:GetText())
	ns.smartState.low1 = nil
	main:Refresh()
	check(sp.lines[2]:GetText() == "" and not sp.lines[2]:IsShown(), "G1: no line under a minute of numbers")
	ns.areas[1].fightFps = 38.2
	if not sp.lagFold.IsOpen() then sp.lagFold.Toggle() end
	main:Refresh()
	check(labelled("Orgrimmar").region.detail:GetText() == "avg 52 · low 31 fps · 40% under target · fights 38 fps", "G1: a lagged place with its fight fps: " .. labelled("Orgrimmar").region.detail:GetText())
	check(#W.truncated() == 0, "G1: nothing cut: " .. table.concat(W.truncated(), "; "))
	ns.areas[1].fightFps = nil
	main:Refresh()
	check(labelled("Orgrimmar").region.detail:GetText():find("fights -25%", 1, true), "G1: without fight fps the drop stays")

	-- G4: the raid set note, and the calm wait in the status.
	ns.smartState = { status = "holding", fps = 58, target = 60, raidSet = true, calm = true }
	main:Refresh()
	W.advance(1.1)
	check(sp.raidNote:IsShown() and sp.raidNote:GetText() == L.RAID_SET_NOTE and sp.raidNote.flowY > sp.nowSection.flowY and sp.raidNote.flowY < sp.lines[1].flowY, "G4: the raid set note under Right now")
	check(sp.lines[1]:GetText():find("^Waiting for you to stand still · 58 fps") and main.strip.smart.value:GetText():find("^Waiting for you to stand still"), "G4: the status while a raise waits: " .. sp.lines[1]:GetText())
	ns.smartState = { status = "holding", fps = 58, target = 60 }
	main:Refresh()
	check(not sp.raidNote:IsShown() and sp.lines[1]:GetText():find("^Holding"), "G4: neither, as before")
	db.smart.enabled = false
	ns.smartState = { status = "off", raidSet = true }
	main:Refresh()
	check(not sp.raidNote:IsShown(), "G4: no note while Smart mode is off")
	ns.smartState = nil

	-- G3: Measure this machine: never measured, asks first, closes, refusal, measured, greyed while it runs.
	ns.Smart.MeasuredAt = nil
	main:Refresh()
	local advancedNode = nodeWhere(function(n) return n.foldKey == "advanced" end)
	check(advancedNode and not sp.measure:IsShown() and not sp.advancedFold.IsOpen() and sp.advancedFold.flowY > sp.lagFold.flowY, "P3: Measure sits in Advanced, the last fold, folded at first")
	advancedNode.region:Click()
	check(sp.measure:IsShown() and sp.measure.label:GetText() == L.MEASURE and sp.measure.button:GetText() == L.START and sp.measureLine:GetText() == L.MEASURE_NEVER and sp.measureLine.flowY > sp.measure.flowY and sp.measure.flowY > sp.advancedFold.flowY, "G3: the row, Start, the line under it")
	local startNode = nodeWhere(function(n) return n.region == sp.measure.button end)
	check(startNode and startNode.tip.title == L.MEASURE, "G3: Start is a focus stop for the pad and keyboard")
	main:Focus(startNode)
	W.press(main, "PAD1")
	check(UI.DialogShown() and ForeverSmartGraphicsDialog.Text:GetText() == L.MEASURE_CONFIRM and not last(ns, "Measure"), "G3: Start asks first")
	W.key(main, "ESCAPE")
	check(not UI.DialogShown() and not last(ns, "Measure") and main:IsShown(), "G3: Esc cancels")
	ns.measureRefusal = "FPS is at your frame cap (60). Turn the cap off for the measurement, or measure in a heavier place."
	sp.measure.button:Click()
	ForeverSmartGraphicsDialog.Button1:Click()
	check(last(ns, "Measure") and main:IsShown() and sp.measureLine:GetText() == ns.measureRefusal, "G3: a refusal keeps the window and shows its reason")
	ns.measureRefusal = nil
	sp.measure:Click()
	ForeverSmartGraphicsDialog.Button1:Click()
	check(not main:IsShown() and UI.Current() == nil and ns.cal.running and ns.cal.measure, "G3: started, the window closes")
	UI.OpenPanel("smart")
	check(sp.measure.disabled and not sp.measure.button:IsEnabled() and nodeWhere(function(n) return n.region == sp.measure.button end) == nil, "G3: greyed while it runs")
	ns.Calibrate.Stop()
	ns.Calibrate.Start(60)
	main:Refresh()
	check(sp.measure.disabled, "G3: greyed while Find my best settings runs")
	ns.Calibrate.Stop()
	ns.Smart.MeasuredAt = function() return time() - 3 * 86400 - 5 end
	main:Refresh()
	check(not sp.measure.disabled and sp.measure.button:GetText() == L.MEASURE_AGAIN and sp.measureLine:GetText() == "Measured 3 days ago." and sp.measure.button.w >= #L.MEASURE_AGAIN * 6, "G3: measured: " .. sp.measureLine:GetText())
	check(#W.truncated() == 0, "G3: nothing cut: " .. table.concat(W.truncated(), "; "))
	ns.Smart.MeasuredAt = nil

	-- G5: a measured cost says where it was measured.
	UI.Folded["quality:p1"] = false
	UI.OpenPanel("profile", "p1")
	main:Focus(row("graphicsShadowQuality"))
	check(tipLineOf("FPS impact: High (about 11% per step, measured on this computer)"), "G5: measured on this computer")
	UI.CloseAll()

	-- G2: the report window.
	ns.Report = function() return "Forever Smart Graphics 1.0.0\nClient 1.60.1\nRender scale 80%" end
	ns.ShowReport()
	local rep = UI.Report()
	local edit = rep.edit
	check(rep:IsShown() and UI.Current() == rep and rep.NineSlice.Text:GetText() == L.REPORT_TITLE and edit:GetText() == ns.Report(), "G2: /fsg report shows ns.Report()'s text")
	check(W.focus == edit and edit.highlighted and edit.highlighted[1] == 0 and edit.highlighted[2] == -1, "G2: focused with everything selected")
	check(rep.hint:GetText() == L.REPORT_HINT and #W.truncated() == 0, "G2: the copy hint, nothing cut: " .. table.concat(W.truncated(), "; "))
	edit:SetText("typed")
	edit:Fire("OnTextChanged", true)
	check(edit:GetText() == ns.Report(), "G2: read-only: typing puts the text back")
	edit:Fire("OnEscapePressed")
	check(not rep:IsShown() and UI.Current() == nil and W.focus == nil, "G2: Escape in the box closes and gives the keyboard back")
	ns.ShowReport("custom text")
	check(edit:GetText() == "custom text" and W.focus == edit, "G2: the text it is given")
	rep.close:Click()
	check(not rep:IsShown() and W.focus == nil, "G2: Close")
	ns.ShowReport()
	edit:ClearFocus()
	W.key(rep, "ESCAPE")
	check(not rep:IsShown(), "G2: Escape on the window closes it too")
	ns.ShowReport()
	W.press(rep, "PAD2")
	check(not rep:IsShown() and W.focus == nil, "G2: B closes")
	ns.ShowReport()
	check(UI.Pad() and rep.focus and rep.focus.region == rep.scroll, "G2: the pad starts on the text")
	W.press(rep, "PADDDOWN")
	check(rep.focus and rep.focus.region == rep.close, "G2: down reaches Close once the text cannot scroll")
	W.press(rep, "PADDUP")
	check(rep.focus.region == rep.scroll, "G2: up goes back to the text")
	W.press(rep, "PADDDOWN")
	W.press(rep, "PAD1")
	check(not rep:IsShown(), "G2: A on Close closes")
	ns.ShowReport()
	W.key(rep, "W")
	check(rep.propagate == true, "G2: with the box unfocused, other keys stay the game's")
	local long = {}
	for i = 1, 60 do long[i] = "line " .. i end
	ns.ShowReport(table.concat(long, "\n"))
	rep:Focus(rep.nodes[1])
	W.press(rep, "PADDDOWN")
	check(rep.focus.region == rep.scroll and (rep.scroll.vscroll or 0) > 0 and rep.bar:IsShown(), "G2: long text scrolls with the D-pad before Close")
	ns.Fire("FSG_COMBAT_START")
	check(not rep:IsShown() and W.focus == nil and UI.Current() == nil, "G2: combat closes it and clears the focus")
	W.combat = true
	ns.ShowReport()
	check(not rep:IsShown(), "G2: it does not open in combat")
	W.combat = false
	ns.Fire("FSG_COMBAT_END")
	ns.Report = nil
end

-- Cap FPS at my target: a checkbox row under Target FPS on the Smart page and Overview; Eco is gone.
do
	local db = ns.db
	db.options.switching, db.smart.enabled, db.smart.capAtTarget, db.held = true, true, nil, nil
	UI.OpenPanel("smart")
	local sp
	for _, c in ipairs(main.scroll.children) do if c.lagFold then sp = c end end
	local capNode = labelled(L.CAP_TARGET)
	check(capNode and sp.cap.flowY > sp.target.flowY and sp.goal.flowY > sp.cap.flowY and not sp.cap.control.check:IsShown(), "cap: Smart page, right under Target FPS, off by default")
	check(capNode.tip.title == L.CAP_TARGET and capNode.tip.lines[1] == L.CAP_TARGET_TIP, "cap: its tooltip")
	capNode.region:Hover()
	check(tipLineOf(L.CAP_TARGET_TIP), "cap: hover shows the tip")
	capNode.region:Leave()
	sp.cap.control:Click()
	check(last(ns, "SetCap")[2] == true and sp.cap.control.check:IsShown(), "cap: a click on the box ticks it")
	labelled(L.CAP_TARGET).region:Click()
	check(last(ns, "SetCap")[2] == false and not sp.cap.control.check:IsShown(), "cap: a click on the row unticks it")
	main:Focus(labelled(L.CAP_TARGET))
	W.press(main, "PAD1")
	check(last(ns, "SetCap")[2] == true, "cap: A on the pad")
	main:Focus(labelled(L.CAP_TARGET))
	W.key(main, "ENTER")
	check(last(ns, "SetCap")[2] == false, "cap: Enter on the keyboard")
	main:Focus(labelled(L.TARGET))
	W.press(main, "PADDDOWN")
	check(main.focus and main.focus.region == sp.cap, "cap: down from Target FPS")
	check(#W.truncated() == 0, "cap: nothing cut on the Smart page: " .. table.concat(W.truncated(), "; "))

	UI.OpenPanel("overview")
	check(page.cap and page.cap.flowY > page.target.flowY and page.goal.flowY > page.cap.flowY and labelled(L.CAP_TARGET).tip.lines[1] == L.CAP_TARGET_TIP, "cap: Overview, under Target FPS, same tip")
	page.cap.control:Click()
	check(last(ns, "SetCap")[2] == true and page.cap.control.check:IsShown(), "cap: Overview's box")
	main:Focus(labelled(L.CAP_TARGET))
	W.press(main, "PAD1")
	check(last(ns, "SetCap")[2] == false, "cap: Overview, A on the pad")
	check(#W.truncated() == 0, "cap: nothing cut on Overview: " .. table.concat(W.truncated(), "; "))
	db.options.switching = false
	main:Refresh()
	check(page.target.disabled and page.cap.disabled and not page.cap.control:IsEnabled() and labelled(L.CAP_TARGET) == nil, "cap: greyed with Target FPS")
	db.options.switching = true
	main:Refresh()
	check(not page.cap.disabled and page.cap.control:IsEnabled() and labelled(L.CAP_TARGET), "cap: back with Target FPS")

	-- Battery Saver always caps: the box ticked and greyed, out of reach, the saved value untouched.
	db.smart.capAtTarget = nil
	for _, where in ipairs({ "overview", "smart" }) do
		UI.OpenPanel(where)
		local row = where == "smart" and (function() for _, c in ipairs(main.scroll.children) do if c.lagFold then return c.cap end end end)() or page.cap
		db.smart.goal = "battery"
		main:Refresh()
		local calls = #ns.calls
		check(row.control.check:IsShown() and row.disabled and not row.control:IsEnabled() and labelled(L.CAP_TARGET) == nil, where .. ": Battery Saver, the cap ticked and greyed")
		check(row.hint:IsShown() and row.hint:GetText() == L.CAP_BATTERY, where .. ": Battery Saver, the line beside the box")
		row.control:Click()
		row:Click()
		W.press(main, "PAD1")
		W.key(main, "ENTER")
		local changed = false
		for i = calls + 1, #ns.calls do if ns.calls[i][1] == "SetCap" then changed = true end end
		check(not changed and db.smart.capAtTarget == nil, where .. ": mouse, pad and keyboard cannot change it; the saved value untouched")
		check(#W.truncated() == 0, where .. ": the Battery Saver line fits: " .. table.concat(W.truncated(), "; "))
		db.smart.goal = "balanced"
		main:Refresh()
		check(not row.control.check:IsShown() and not row.disabled and row.control:IsEnabled() and labelled(L.CAP_TARGET) and (row.hint:GetText() or "") == "", where .. ": another goal, the saved value again, live")
		row.control:Click()
		check(last(ns, "SetCap")[2] == true and db.smart.capAtTarget == true, where .. ": live again: a click ticks it")
		db.smart.capAtTarget = nil
		main:Refresh()
	end
	db.smart.goals.city = "battery"
	UI.OpenPanel("overview")
	check(page.cap.control.check:IsShown() and page.cap.disabled, "a kind of place on Battery Saver: the cap locked while it is the goal in use")
	db.smart.goals.city = nil
	UI.CloseAll()

	for k, v in pairs(L) do check(not ("_" .. k .. "_"):find("_ECO_") and not (type(v) == "string" and v:find("%f[%a]Eco%f[%A]")), "no Eco in L: " .. k) end
	local names = {}
	for _, entry in ipairs(UI.SmartEntries("goal")) do names[#names + 1] = entry.name end
	check(table.concat(names, ", ") == "Performance, Balanced, Fidelity, Battery Saver", "the goal dropdowns (Smart page, Overview, Locations) list four, Battery Saver last: " .. table.concat(names, ", "))
	for _, goal in ipairs(UI.SmartList("goal")) do check(goal.name ~= "Eco" and goal.name ~= "FPS", "no Eco or FPS goal name: " .. goal.name) end

	-- A Smart without the cap switch: no row on either page.
	local noCap = stubNS(true)
	noCap.Smart.SetCap, noCap.Smart.Cap = nil, nil
	local UI3 = load(noCap)
	UI3.OpenPanel("smart")
	local found, targets = false, 0
	local function scan()
		for _, node in ipairs(UI3.Main().nodes) do
			local label = node.region.label and node.region.label:GetText()
			if label == L.CAP_TARGET then found = true end
			if label == L.TARGET then targets = targets + 1 end
		end
	end
	scan()
	UI3.OpenPanel("overview")
	scan()
	check(not found and targets == 2, "cap: no row without Smart.SetCap, Target FPS still on both pages")
	UI3.CloseAll()
end

-- This round's beta fixes (P3 to P7), with Smart's and Engine's halves stubbed per their contracts.
do
	local db = ns.db
	db.options.switching, db.held, ns.smartState = true, nil, nil
	ns.cal.running, ns.cal.measure = false, nil
	local function smartPageNow()
		for _, c in ipairs(main.scroll.children) do if c.lagFold then return c end end
	end
	local function dialog() return ForeverSmartGraphicsDialog end
	local function measures()
		local n = 0
		for _, c in ipairs(ns.calls) do if c[1] == "Measure" then n = n + 1 end end
		return n
	end

	-- P3: Measure is offered once, the first time Smart mode is turned on from the window.
	ns.Smart.MeasuredAt = nil
	db.smart.enabled, db.smart.measureOffered = false, nil
	UI.OpenPanel("smart")
	local measured = measures()
	labelled(L.SMART).region:Click()
	check(UI.DialogShown() and dialog().Text:GetText() == L.MEASURE_CONFIRM and dialog().Button1:GetText() == L.START and dialog().Button2:GetText() == L.NOT_NOW and db.smart.measureOffered, "P3: turning Smart on offers Measure, Start / Not now")
	dialog().Button2:Click()
	check(not UI.DialogShown() and measures() == measured and main:IsShown(), "P3: Not now measures nothing")
	labelled(L.SMART).region:Click()
	labelled(L.SMART).region:Click()
	check(not UI.DialogShown(), "P3: offered once only")
	db.smart.enabled, db.smart.measureOffered = false, nil
	UI.OpenPanel("overview")
	page.smart:Click()
	check(UI.DialogShown() and db.smart.measureOffered, "P3: Overview's switch offers it too")
	dialog().Button1:Click()
	check(measures() == measured + 1 and not main:IsShown() and ns.cal.measure, "P3: Start measures and closes the window")
	ns.Calibrate.Stop()
	db.smart.enabled, db.smart.measureOffered = false, nil
	ns.Smart.MeasuredAt = function() return time() - 60 end
	UI.OpenPanel("smart")
	labelled(L.SMART).region:Click()
	check(not UI.DialogShown() and not db.smart.measureOffered, "P3: a measured machine is not asked")
	ns.Smart.MeasuredAt = nil
	db.smart.measureOffered = true
	UI.CloseAll()

	-- P4: the plain status from Smart.StatusText everywhere it is shown; the raw word never.
	db.smart.enabled, db.options.minimapFps = true, true
	ns.smartState = { status = "holding", fps = 58, target = 60, calm = true }
	ns.Smart.StatusText = function() return "Steady" end
	UI.UpdateMinimapFps()
	UI.OpenPanel("smart")
	W.advance(1.1)
	local sp = smartPageNow()
	check(sp.lines[1]:GetText():find("^Steady · 58 fps") and main.strip.smart.value:GetText():find("^Steady"), "P4: the Smart page and the strip: " .. sp.lines[1]:GetText())
	main.strip.smart:Hover()
	check(tipLineOf("Status: Steady"), "P4: the strip's tooltip")
	main.strip.smart:Leave()
	local tip = readoutTip()
	check(tip:find("Smart: Steady", 1, true) and not tip:find("holding", 1, true), "P4: the minimap tooltip: " .. tip)
	ns.Smart.StatusText = nil
	main:Refresh()
	W.advance(1.1)
	check(sp.lines[1]:GetText():find("^Waiting for you to stand still"), "P4: without StatusText, today's words")
	ns.smartState = nil
	UI.CloseAll()

	-- P6: what limits fps here, and the busiest addons.
	local asked
	ns.Smart.Bottleneck = function() return ns.bottleneck end
	ns.TopAddons = function(n)
		asked = n
		return ns.topAddons or {}
	end
	UI.OpenPanel("smart")
	sp = smartPageNow()
	local limitLine, addonsLine = sp.limitLines[1], sp.limitLines[2]
	check(not limitLine:IsShown() and not addonsLine:IsShown(), "P6: nothing known, no line")
	ns.bottleneck, ns.topAddons = { cpu = true, ceiling = 50 }, { { name = "Details", share = 12.4 }, { name = "WeakAuras", share = 6 } }
	main:Refresh()
	check(limitLine:IsShown() and limitLine:GetText() == L.LIMIT_CPU and limitLine.flowY > sp.nowSection.flowY and limitLine.flowY < sp.learnedFold.flowY, "P6: the processor line in Right now")
	check(addonsLine:IsShown() and addonsLine:GetText() == "Busiest addons: Details 12%, WeakAuras 6%" and addonsLine.flowY > limitLine.flowY and asked == 3, "P6: the busiest addons under it: " .. addonsLine:GetText())
	ns.bottleneck, ns.topAddons = { ceiling = 47.6 }, nil
	main:Refresh()
	check(limitLine:GetText() == "This place tops out around 48 fps." and not addonsLine:IsShown(), "P6: a place's ceiling, no addons line when the list is empty")
	db.smart.enabled = false
	main:Refresh()
	check(limitLine:IsShown(), "P6: shown with Smart mode off too")
	db.smart.enabled = true
	UI.OpenPanel("overview")
	local ov = page.limitLines[1]
	check(ov:IsShown() and ov:GetText() == "This place tops out around 48 fps." and ov.flowY > page.pace.flowY and (not page.calibrate or ov.flowY < page.calibrate.flowY), "P6: Overview's Smart section")
	ns.bottleneck = nil
	main:Refresh()
	check(not ov:IsShown(), "P6: Overview, nothing known")
	ns.Smart.Bottleneck, ns.TopAddons = nil, nil
	UI.CloseAll()

	-- P7: hand the Raid and Battleground set to Smart mode, and give it back.
	local Apply = ns.Apply
	ns.smartState = { status = "holding", fps = 58, target = 60, raidSet = true }
	UI.OpenPanel("smart")
	sp = smartPageNow()
	local raidButton = sp.raidButton.buttons[1]
	check(sp.raidNote:IsShown() and sp.raidNote:GetText() == L.RAID_SET_NOTE and not sp.raidButton:IsShown(), "P7: without the handover, the note alone")
	Apply.RaidSetHandedOver = function() return db.smart.raidSetWas == true end
	Apply.HandOverRaidSet = function()
		ns.calls[#ns.calls + 1] = { "HandOverRaidSet" }
		db.smart.raidSetWas = true
	end
	Apply.GiveBackRaidSet = function()
		ns.calls[#ns.calls + 1] = { "GiveBackRaidSet" }
		db.smart.raidSetWas = nil
	end
	main:Refresh()
	local handNode = nodeWhere(function(n) return n.region == raidButton end)
	check(sp.raidButton:IsShown() and raidButton:GetText() == L.RAID_HANDOVER and sp.raidButton.flowY > sp.raidNote.flowY and sp.raidButton.flowY < sp.lines[1].flowY and handNode, "P7: Let Smart mode handle raids under the note, a focus stop")
	raidButton:Click()
	check(UI.DialogShown() and ForeverSmartGraphicsDialog.Text:GetText() == L.RAID_HANDOVER_CONFIRM, "P7: it asks first")
	ForeverSmartGraphicsDialog.Button2:Click()
	check(not db.smart.raidSetWas, "P7: Cancel keeps the set")
	main:Focus(handNode)
	W.press(main, "PAD1")
	ForeverSmartGraphicsDialog.Button1:Click()
	check(last(ns, "HandOverRaidSet") and sp.raidNote:GetText() == L.RAID_HANDED_NOTE and raidButton:GetText() == L.RAID_GIVE_BACK, "P7: handed over, the note and Give it back")
	ns.smartState = { status = "holding", fps = 58, target = 60 }
	main:Refresh()
	check(sp.raidNote:IsShown() and raidButton:IsShown(), "P7: the handed-over note stays when the set no longer holds")
	check(#W.truncated() == 0, "P7: nothing cut: " .. table.concat(W.truncated(), "; "))
	raidButton:Click()
	check(last(ns, "GiveBackRaidSet") and not db.smart.raidSetWas and not sp.raidNote:IsShown() and not sp.raidButton:IsShown(), "P7: Give it back")
	db.smart.raidSetWas = true
	db.smart.enabled = false
	main:Refresh()
	check(not sp.raidNote:IsShown() and not sp.raidButton:IsShown(), "P7: nothing while Smart mode is off")
	db.smart.enabled, db.smart.raidSetWas = true, nil
	Apply.RaidSetHandedOver, Apply.HandOverRaidSet, Apply.GiveBackRaidSet, ns.smartState = nil, nil, nil, nil
	UI.CloseAll()
end

-- 1.1.0-beta.4 P1: the health line on Overview, under the Smart mode row, only when something is wrong.
do
	local db = ns.db
	db.options.switching, db.smart.enabled = true, true
	local healthOf = function() for _, c in ipairs(main.scroll.children) do if c.health then return c end end end
	for _, input in ipairs({ "mouse", "pad" }) do
		db.options.input = input
		ns.outsideWrites, ns.smartError = nil, nil
		UI.OpenPanel("overview")
		local ov = healthOf()
		check(ov and not ov.health:IsShown(), input .. ": healthy, no health line")
		ns.outsideWrites = { count = 2, cvar = "RenderScale", at = 1 }
		main:Refresh()
		check(not ov.health:IsShown(), input .. ": two outside writes are not yet a problem")
		ns.outsideWrites = { count = 4, cvar = "RenderScale", at = 1 }
		main:Refresh()
		local want = string.format(L.HEALTH_OUTSIDE, ns.Catalog.Get("RenderScale").label, 4)
		check(ov.health:IsShown() and ov.health:GetText() == want, input .. ": another addon's writes: " .. tostring(ov.health:GetText()))
		check(ov.health.flowY > ov.smart.flowY and ov.target.flowY > ov.health.flowY, input .. ": right under the Smart mode row")
		ns.smartError = "Smart.lua:1: boom"
		main:Refresh()
		check(ov.health:GetText() == want .. "\n" .. L.HEALTH_ERROR, input .. ": both lines, the error second")
		ns.outsideWrites = nil
		main:Refresh()
		check(ov.health:IsShown() and ov.health:GetText() == L.HEALTH_ERROR, input .. ": the error line alone")
		local focusable = false
		for _, node in ipairs(main.nodes) do if node.region == ov.health then focusable = true end end
		check(not focusable, input .. ": the line never takes focus")
		check(ov.target.flowY >= ov.health.flowY + ov.health:GetStringHeight(), input .. ": the rows below make room for it")
		check(#W.truncated() == 0, input .. ": nothing cut: " .. table.concat(W.truncated(), "; "))
		if input == "pad" then
			main:Focus(labelled(L.SMART))
			W.press(main, "PADDDOWN")
			check(main.focus and main.focus.region == ov.target, "pad: down from Smart mode skips the line to Target FPS")
		end
		ns.smartError = nil
		main:Refresh()
		check(not ov.health:IsShown(), input .. ": healthy again, the line goes")
		UI.CloseAll()
	end
	db.options.input = "auto"
	local outside, lastError = ns.Apply.OutsideWrites, ns.Smart.LastError
	ns.Apply.OutsideWrites, ns.Smart.LastError = nil, nil
	ns.outsideWrites, ns.smartError = { count = 9, cvar = "RenderScale", at = 1 }, "boom"
	UI.OpenPanel("overview")
	check(not healthOf().health:IsShown(), "without Engine's and Smart's new functions: no line, no error")
	UI.CloseAll()
	ns.Apply.OutsideWrites, ns.Smart.LastError = outside, lastError
	ns.outsideWrites, ns.smartError = nil, nil
end

-- 1.1.1-beta.1: profile locks. A padlock right of the reset arrow; mouse click, Y on the pad; Default's lock dimmed
-- elsewhere and fixed there; one tip line; the Smart page counts the locks.
do
	local db = ns.db
	local function openProfile(id)
		UI.CloseAll()
		db.options.input = "mouse"
		UI.OpenPanel("profiles")
		nodeWhere(function(n) return n.profileRowId == id end).region:Click()
	end
	local function lastTip(node) local lines = node.tip.lines; return lines[#lines] and lines[#lines].text end
	local function hasLine(node, text) for _, l in ipairs(node.tip.lines) do if type(l) == "table" and l.text == text then return true end end end
	local function prompted(node, key, text) for _, p in ipairs(node.prompts or {}) do if p[1] == key and p[2] == text then return true end end end
	openProfile("p1")
	main:Focus(row("RenderScale"))
	local shadow = row("graphicsShadowQuality")
	local r = shadow.region
	check(r.lock and r.lock.icon.atlas == "charactercreate-customize-dropdown-icon-lock" and r.lock:IsShown() and r.lock:GetAlpha() == 0, "unlocked, not hovered or focused: the padlock is there but unseen")
	check(r.lock.x == UI.N.LOCK_X and UI.N.LOCK_X >= UI.N.RESET_X + 18 and UI.N.LOCK_X + 14 <= UI.N.IMPACT_X, "right of the reset arrow, clear of the impact column")
	r:Hover()
	check(r.lock:GetAlpha() == 1, "hovering the row shows it")
	r:Leave()
	r.lock:Hover()
	check(r.lock:GetAlpha() == 1, "moving onto the padlock keeps it")
	check(tipLineOf(L.LOCK_TIP) and r.lockTip.title == L.LOCK, "its tip: Lock, the line")
	check(hasLine(shadow, L.LOCK_TIP), "the row tip: Lock it to keep Smart mode from changing it.")
	r.lock:Click()
	r.lock:Leave()
	check(last(ns, "SetLock")[2] == "p1" and last(ns, "SetLock")[3] == "graphicsShadowQuality" and last(ns, "SetLock")[4] == true, "a click locks it")
	shadow, r = row("graphicsShadowQuality"), row("graphicsShadowQuality").region
	local want = string.format(L.LOCKED_TIP, "High")
	check(r.lock:GetAlpha() == 1 and r.lockTip.title == L.UNLOCK and r.lockTip.lines[1] == want and hasLine(shadow, want), "locked: always shown, Unlock, " .. want)
	r.lock:Click()
	check(last(ns, "SetLock")[4] == false and row("graphicsShadowQuality").region.lock:GetAlpha() == 0, "a second click unlocks it")
	-- The pad: Y on a focused row.
	db.options.input = "pad"
	main:Refresh()
	main:Focus(row("graphicsShadowQuality"))
	r = row("graphicsShadowQuality").region
	check(r.lock:GetAlpha() == 1 and prompted(row("graphicsShadowQuality"), "PAD4", L.LOCK), "focused: shown, Y Lock prompt")
	W.press(main, "PAD4")
	check(last(ns, "SetLock")[4] == true and prompted(main.focus, "PAD4", L.UNLOCK), "Y locks; the prompt says Unlock")
	W.press(main, "PAD4")
	check(last(ns, "SetLock")[4] == false, "Y again unlocks")
	check(#W.truncated() == 0, "pad: nothing cut: " .. table.concat(W.truncated(), "; "))
	local vrs = row("vrsValar") or nil
	if not vrs then for _, n in ipairs(main.nodes) do if n.foldKey == "hidden" then n.region:Click() end end vrs = row("vrsValar") end
	check(vrs and not vrs.region.lock:IsShown() and not prompted(vrs, "PAD4", L.LOCK), "unsupported rows: no padlock")
	-- Default's lock: set in Default, dimmed and fixed on City.
	openProfile("default")
	row("graphicsShadowQuality").region.lock:Click()
	check(last(ns, "SetLock")[2] == "default", "Default locks its own row")
	openProfile("p1")
	shadow, r = row("graphicsShadowQuality"), row("graphicsShadowQuality").region
	local calls = #ns.calls
	want = string.format(L.LOCKED_DEFAULT_TIP, "High")
	check(r.lock:IsShown() and math.abs(r.lock:GetAlpha() - 0.45) < 1e-9 and r.lockTip.lines[1] == want and hasLine(shadow, want), "Default's lock on City: dimmed, " .. want)
	r.lock:Click()
	db.options.input = "pad"
	main:Refresh()
	main:Focus(row("graphicsShadowQuality"))
	check(not prompted(main.focus, "PAD4", L.LOCK) and not prompted(main.focus, "PAD4", L.UNLOCK), "no Y prompt for Default's lock")
	W.press(main, "PAD4")
	local changed = false
	for i = calls + 1, #ns.calls do if ns.calls[i][1] == "SetLock" then changed = true end end
	check(not changed and ns.Profiles.Locked("p1", "graphicsShadowQuality") == "default", "Default's lock cannot be changed on City by mouse or pad")
	db.profiles.default.locks = nil
	db.options.input = "mouse"
	check(#W.truncated() == 0, "mouse: nothing cut: " .. table.concat(W.truncated(), "; "))
	UI.CloseAll()
	-- The Smart page line under the status.
	db.smart.enabled = true
	for _, n in ipairs({ 0, 1, 2 }) do
		ns.smartLocked = n
		UI.OpenPanel("smart")
		local sp
		for _, c in ipairs(main.scroll.children) do if c.lagFold then sp = c end end
		if n == 0 then
			check(not sp.lockLine:IsShown(), "Smart page: no line with nothing locked")
		else
			local text = n == 1 and "1 setting locked in this profile. Smart mode leaves it alone." or "2 settings locked in this profile. Smart mode leaves them alone."
			check(sp.lockLine:IsShown() and sp.lockLine:GetText() == text and sp.lockLine.flowY > sp.lines[1].flowY and sp.lines[4].flowY > sp.lockLine.flowY, "Smart page: " .. text)
		end
		UI.CloseAll()
	end
	ns.smartLocked = nil
	-- Without Engine's lock functions: no padlock, no tip line, no Y.
	local noLocks = stubNS(true)
	noLocks.Profiles.SetLock, noLocks.Profiles.Locked = nil, nil
	local UIx = load(noLocks)
	UIx.OpenPanel("profiles")
	local mainx = UIx.Main()
	for _, n in ipairs(mainx.nodes) do if n.profileRowId == "p1" then n.region:Click() end end
	local bare
	for _, n in ipairs(mainx.nodes) do if n.region.cvar == "graphicsShadowQuality" then bare = n end end
	check(bare and not bare.region.lock and not hasLine(bare, L.LOCK_TIP) and not prompted(bare, "PAD4", L.LOCK), "without the lock functions: no padlock, no line, no Y")
	UIx.CloseAll()
end

-- No Smart.lua: the Smart tab says so.
local bare = stubNS(false)
local UI2 = load(bare)
UI2.OpenPanel("smart")
local main2 = UI2.Main()
check(main2:IsShown() and UI2.Selection().key == "smart" and #main2.nodes == 6, "Smart page without Smart.lua: only the categories and Close")
check(pcall(UI2.LocationsTab.Focus, "map:1"), "focusing a place before the Locations tab is built does not throw")
UI2.CloseAll()

check(#W.trapped == 0, "no forbidden Blizzard UI touched: " .. table.concat(W.trapped, ", "))
local ALLOWED_GLOBALS = { ForeverSmartGraphicsCalibrate = true, ForeverSmartGraphics_OnCompartmentClick = true, ForeverSmartGraphics_OnCompartmentEnter = true, ForeverSmartGraphics_OnCompartmentLeave = true, ForeverSmartGraphicsDialog = true, ForeverSmartGraphicsMinimapButton = true, ForeverSmartGraphicsMinimapFps = true, ForeverSmartGraphicsCreate = true, MinimapCluster = true, AddonCompartmentFrame = true, ForeverSmartGraphicsToast = true }
for k in pairs(_G) do check(before[k] or ALLOWED_GLOBALS[k], "stray global " .. tostring(k)) end

io.write(checks .. " checks passed\n")
