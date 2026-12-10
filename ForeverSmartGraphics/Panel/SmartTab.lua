-- Forever Smart Graphics "Smart mode" page. Row pattern adapted from Forever Controller
-- Tweaks' Tweaks tab (MIT, same author). What Smart mode does; its switch, target, Cap FPS at my target, goal (with
-- its line under it), Change settings only when I enter a new area, and render scale minimum and maximum; what it is
-- doing right now; what it learned per location (Save as profile, Reset, Reset all), the places that lagged, worst
-- first (Forget), and Advanced (Measure this machine, which starts ns.Calibrate.Measure), all folded. A, X and a
-- right-click are shortcuts for a row's buttons. Find my best settings lives on Overview. Without Smart.lua loaded the
-- page says so.
local _, ns = ...
local UI = ns.UI
local L = UI.L
local N = UI.N

local TARGET_MIN, TARGET_MAX, TARGET_STEP = 20, 240, 5
local FLOOR_MIN, FLOOR_MAX, FLOOR_STEP = 33, 100, 5
local SCALE_MAX_MIN = 100
local LINE_H, LAG_SHOWN, LAG_SHARE, FIGHT_DROP, FINISH_AFTER = 18, 10, 0.05, 0.1, 30
local LEARNED_X, LAG_X, HISTORY, ZONES_SHOWN = 192, 222, 3, 10

local window, page
local Smart
local recent, lastSeen = {}, nil

local function refresh() window:Refresh() end

local function refused(reason)
	page.refusal = reason
	refresh()
end

local function toggle()
	Smart.SetEnabled(not Smart.Enabled())
	refresh()
	UI.OfferMeasure(window, refused)
end

local function target() return ns.db.smart.target end
local function floorPercent() return math.floor(ns.db.smart.scaleFloor * 100 + 0.5) end

local function setTarget(value)
	Smart.SetTarget(math.max(TARGET_MIN, math.min(TARGET_MAX, value)))
	refresh()
end

local function nudgeTarget(dir)
	local value = target() + dir * TARGET_STEP
	if value < TARGET_MIN or value > TARGET_MAX then return false end
	setTarget(value)
end

-- This machine's highest render scale in percent; 100 when the Catalog knows nothing higher.
local function machineMax()
	if not ns.Catalog.Range then return SCALE_MAX_MIN end
	local _, high = ns.Catalog.Range("RenderScale")
	return math.floor((tonumber(high) or 1) * 100 + 0.5)
end

-- A display that tops out at 100% shows the row locked, so the player can read why it cannot go higher.
local function scaleMaxLocked() return machineMax() <= SCALE_MAX_MIN end
local function scaleMaxPercent() return math.max(SCALE_MAX_MIN, math.min(machineMax(), math.floor((ns.db.smart.scaleMax or 1) * 100 + 0.5))) end

local function setScaleMax(percent)
	if scaleMaxLocked() then return end
	Smart.SetScaleMax(math.max(SCALE_MAX_MIN, math.min(machineMax(), percent)) / 100)
	refresh()
end

local function nudgeScaleMax(dir)
	if scaleMaxLocked() then return false end
	local percent = scaleMaxPercent()
	local value = dir > 0 and (math.floor(percent / FLOOR_STEP) + 1) * FLOOR_STEP or (math.ceil(percent / FLOOR_STEP) - 1) * FLOOR_STEP
	value = math.max(SCALE_MAX_MIN, math.min(machineMax(), value))
	if value == percent then return false end
	setScaleMax(value)
end

local function setFloor(percent)
	Smart.SetFloor(math.max(FLOOR_MIN, math.min(FLOOR_MAX, percent)) / 100)
	refresh()
end

-- Steps land on multiples of 5; the 33% minimum is its own stop.
local function nudgeFloor(dir)
	local percent = floorPercent()
	local value = dir > 0 and (math.floor(percent / FLOOR_STEP) + 1) * FLOOR_STEP or (math.ceil(percent / FLOOR_STEP) - 1) * FLOOR_STEP
	value = math.max(FLOOR_MIN, math.min(FLOOR_MAX, value))
	if value == percent then return false end
	setFloor(value)
end

-- Calibration: Start closes the window (the player has to move around); Finish and Stop are also on the overlay.
local function calibrating()
	local state = ns.Calibrate and ns.Calibrate.State()
	return state and state.running and state
end

local function measuredAt() return Smart.MeasuredAt and Smart.MeasuredAt() end

-- A refusal stays on the line under the row until the next try.
local function startMeasure()
	if calibrating() then return end
	page.refusal = nil
	UI.StartMeasure(window, refused)
end

-- The raid set note: while the game's Raid and Battleground set holds, a button hands it to Smart mode (asks first);
-- once handed over, Give it back. Nil when neither applies.
local function raidNote(state)
	local Apply = ns.Apply
	if Apply.RaidSetHandedOver and Apply.RaidSetHandedOver() then
		return { text = L.RAID_HANDED_NOTE, label = L.RAID_GIVE_BACK, action = Apply.GiveBackRaidSet and function()
			Apply.GiveBackRaidSet()
			refresh()
		end }
	end
	if not state.raidSet then return end
	return { text = L.RAID_SET_NOTE, label = L.RAID_HANDOVER, action = Apply.HandOverRaidSet and function()
		UI.Confirm(window, L.RAID_HANDOVER_CONFIRM, nil, L.RAID_HANDOVER, function()
			Apply.HandOverRaidSet()
			refresh()
		end)
	end }
end

local function canFinish(state)
	if state.ready then return true end
	for _, scene in ipairs(state.scenes or {}) do if (scene.seconds or 0) >= FINISH_AFTER then return true end end
end

UI.CanFinishCalibration = canFinish

local function sliderRow(content, label, min, max, step, onStep, onSet)
	local row = UI.SettingRow(content, label)
	UI.RowSlider(row, min, max, step, onStep, onSet)
	return row
end

-- A place row: its name, a short grey detail at x from the row's left, its buttons at the right.
local function listRow(content, labels, x)
	local row = UI.SettingRow(content)
	row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.detail:SetPoint("LEFT", row, "LEFT", x, 0)
	row.detail:SetJustifyH("LEFT")
	row.detail:SetWordWrap(false)
	local used = 8
	for _, button in ipairs(UI.RowButtons(row, labels)) do used = used + button:GetWidth() + 6 end
	row.detail:SetWidth(N.ROW_W - x - used - 4)
	return row
end

local function pooled(pool, i, labels, x)
	pool[i] = pool[i] or listRow(page, labels, x)
	return pool[i]
end

local function build(content, win)
	window, page = win, content
	Smart = ns.Smart
	page.flow = UI.Flow(content)
	if not Smart then
		page.missing = UI.Description(content, "GameFontDisableLarge")
		page.missing:SetText(L.SMART_MISSING)
		return
	end

	page.intro = UI.Description(content, "GameFontHighlight")
	page.intro:SetWidth(N.ROW_W - N.TITLE_X)
	page.intro:SetText(L.SMART_INTRO)
	page.enable = UI.SettingRow(content, L.SMART)
	UI.RowCheckbox(page.enable, toggle)
	page.enable.onClick = toggle
	page.target = sliderRow(content, L.TARGET, TARGET_MIN, TARGET_MAX, TARGET_STEP, nudgeTarget, setTarget)
	page.cap = UI.CapRow(window, content, refresh)
	if UI.SmartList("goal") then page.goal = UI.SmartPicker(window, content, "goal", refresh) end
	page.pace = UI.PaceRow(window, content, refresh)
	page.floor = sliderRow(content, L.FLOOR, FLOOR_MIN, FLOOR_MAX, 1, nudgeFloor, function(value) setFloor(value < FLOOR_STEP * 7 and FLOOR_MIN or math.floor(value / FLOOR_STEP + 0.5) * FLOOR_STEP) end)
	page.scaleMax = sliderRow(content, L.SCALE_MAX, SCALE_MAX_MIN, SCALE_MAX_MIN, 1, nudgeScaleMax, function(value) setScaleMax(math.floor(value / FLOOR_STEP + 0.5) * FLOOR_STEP) end)
	page.scaleMax:Hide()
	if ns.Calibrate and ns.Calibrate.Measure then
		page.advancedFold = UI.FoldSection(content, "advanced", L.ADVANCED)
		page.advancedFold.onToggle = refresh
		page.measure = UI.SettingRow(content, L.MEASURE)
		page.measure.button = UI.SmallButton(page.measure, L.START)
		page.measure.button:SetPoint("LEFT", page.measure, "CENTER", N.SLIDER_X, 0)
		page.measure.button.action = startMeasure
		page.measure.onClick = startMeasure
		page.measureLine = UI.Description(content, "GameFontHighlightSmall")
		page.measure:Hide()
		page.measureLine:Hide()
	end
	page.nowSection = UI.Section(content, L.RIGHT_NOW)
	page.lines = {}
	for i = 1, 5 do page.lines[i] = UI.Description(content, i == 1 and "GameFontNormal" or i == 5 and "GameFontDisableSmall" or "GameFontHighlight") end
	page.lockLine = UI.Description(content, "GameFontDisableSmall")
	page.lockLine:Hide()
	page.limitLines = UI.BottleneckLines(content)
	page.raidNote = UI.Description(content, "GameFontHighlight")
	page.raidButton = UI.ButtonLine(content, { "" })
	page.raidNote:Hide()
	page.raidButton:Hide()
	page.offLine = UI.Description(content, "GameFontDisable")
	page.offLine:SetText(L.SMART_OFF_LINE)
	page.learnedFold = UI.FoldSection(content, "learned", L.LEARNED_FOLD)
	page.learnedFold.onToggle = refresh
	page.resetAll = UI.ButtonLine(content, { L.RESET_ALL })
	page.resetAll.buttons[1].action = function()
		UI.Confirm(window, L.RESET_ALL_TEXT, nil, L.RESET, function()
			Smart.ResetLearning(nil)
			refresh()
		end)
	end
	page.noLearned = UI.Description(content, "GameFontDisable")
	page.noLearned:SetText(L.NO_LEARNED)
	page.learnedRows = {}
	page.lagFold = UI.FoldSection(content, "lagged", L.LAGGED)
	page.lagFold.onToggle = refresh
	page.noLag = UI.Description(content, "GameFontDisable")
	page.noLag:SetText(L.NO_LAGGED)
	page.lagRows = {}
	-- All start folded.
	for _, key in ipairs({ "learned", "lagged", "advanced" }) do if UI.Folded[key] == nil then UI.Folded[key] = true end end
	page.learnedFold.Paint()
	page.lagFold.Paint()
	if page.advancedFold then page.advancedFold.Paint() end
end

-- The last changes Smart made, newest first; State() keeps only the latest, so the page remembers a few.
local function noteChange(last)
	if not (last and last.cvar) or last == lastSeen or (lastSeen and last.t == lastSeen.t and last.cvar == lastSeen.cvar) then return end
	lastSeen = { cvar = last.cvar, from = last.from, to = last.to, t = last.t }
	table.insert(recent, 1, lastSeen)
	while #recent > HISTORY do table.remove(recent) end
end

-- "1% low 41 fps, 3 stutters per minute" once Smart has a minute of frame times; whole numbers from 10 up.
local function frameLine(state)
	local low, hitches = tonumber(state.low1), tonumber(state.hitches)
	if not (low and hitches) then return "" end
	local rate = hitches >= 10 and tostring(math.floor(hitches + 0.5)) or (string.format("%.1f", hitches):gsub("%.0$", ""))
	if rate == "1" then return string.format(L.FRAME_LINE_ONE, math.floor(low + 0.5)) end
	return string.format(L.FRAME_LINE, math.floor(low + 0.5), rate)
end

local function tick()
	if not Smart then return end
	local state = Smart.State() or {}
	noteChange(state.last)
	local lines = page.lines
	local goal = state.goal or (state.cap and math.min(state.target or target(), state.cap)) or state.target or target()
	local loc = ns.Location.Current() or {}
	local fps = state.fps and tostring(math.floor(state.fps + 0.5)) or "--"
	local ceiling = state.ceiling and Smart.Limit and Smart.Limit() and string.format(L.NOW_CEILING, math.floor(state.ceiling + 0.5)) or ""
	lines[1]:SetText(string.format(L.NOW_LINE, (UI.SmartStatus(state):gsub("^%l", string.upper)), fps, math.floor(goal + 0.5), ceiling, ns.Location.LABELS[loc.key] or L.UNKNOWN_PLACE, UI.SmartStyle()))
	lines[2]:SetText(frameLine(state))
	lines[3]:SetText(state.cap and string.format(L.CAP, state.cap) or "")
	local text = UI.ChangeText(state.last)
	lines[4]:SetText(text and string.format(L.LAST, text) or L.NO_LAST)
	local older = {}
	for i = 2, #recent do older[#older + 1] = UI.ChangeText(recent[i]) end
	lines[5]:SetText(#older > 0 and string.format(L.BEFORE_THAT, table.concat(older, " · ")) or "")
end

local function age(t)
	local seconds = math.max(0, time() - (t or 0))
	if seconds < 60 then return L.AGO_NOW end
	if seconds < 3600 then return string.format(L.AGE_MIN, math.floor(seconds / 60)) end
	if seconds < 86400 then return string.format(L.AGE_HOURS, math.floor(seconds / 3600)) end
	local days = math.floor(seconds / 86400)
	return days == 1 and L.AGE_DAY or string.format(L.AGE_DAYS, days)
end

-- Smart remembers a settled position per zone; the list groups them by location type, which is what Save as profile
-- and Reset act on.
local function learnedItems()
	local items, byKey = {}, {}
	for _, area in ipairs(Smart.Areas and Smart.Areas() or {}) do
		local locKey = area.locKey
		if area.learned and locKey then
			local item = byKey[locKey]
			if not item then
				item = { key = locKey, label = UI.PlaceLabel(locKey), zones = 0, t = 0, names = {}, seen = {} }
				byKey[locKey], items[#items + 1] = item, item
			end
			item.zones, item.t = item.zones + 1, math.max(item.t, area.t or 0)
			local name = area.name
			if name and not item.seen[name] then item.seen[name], item.names[#item.names + 1] = true, name end
		end
	end
	table.sort(items, function(a, b) return a.label < b.label end)
	return items
end

-- The tooltip names the zones behind a row, the first ZONES_SHOWN alphabetically.
local function zoneList(names)
	table.sort(names)
	local shown = {}
	for i = 1, math.min(#names, ZONES_SHOWN) do shown[i] = names[i] end
	local text = table.concat(shown, ", ")
	if #names > ZONES_SHOWN then text = text .. string.format(L.LEARNED_MORE, #names - ZONES_SHOWN) end
	return string.format(L.LEARNED_ZONES, text)
end

-- The worst places first, as Smart sorts them: those under the target at least LAG_SHARE of the time, the top
-- LAG_SHOWN only.
local function lagItems()
	local items = {}
	for _, area in ipairs(Smart.Areas and Smart.Areas() or {}) do
		if #items == LAG_SHOWN then break end
		if (area.lagShare or 0) >= LAG_SHARE then items[#items + 1] = area end
	end
	return items
end

local function percent(share) return math.floor((share or 0) * 100 + 0.5) end

local function lagDetail(area)
	local text = string.format(L.LAG_ROW, math.floor((area.fps or 0) + 0.5), math.floor((area.minFps or 0) + 0.5), percent(area.lagShare))
	if area.fightFps then return text .. string.format(L.LAG_FIGHT_FPS, math.floor(area.fightFps + 0.5)) end
	if area.combatDrop and area.combatDrop >= FIGHT_DROP then text = text .. string.format(L.LAG_FIGHTS, percent(area.combatDrop)) end
	return text
end

local function saveAsProfile(item)
	local id = Smart.SaveAsProfile(item.key, string.format(L.SMART_NAME, item.label))
	local profile = id and ns.Profiles.Get(id)
	if profile then
		ns.log(string.format(L.SAVED_AS, profile.name))
		UI.ProfilesTab.Select(id)
	end
	refresh()
end

local function resetOne(item)
	Smart.ResetLearning(item.key)
	refresh()
end

local function forgetArea(area)
	Smart.ForgetArea(area.key)
	refresh()
end

local function rowNode(row, tip, extra, select)
	local node = extra or {}
	node.cursorX, node.onFocus, node.tipRegion, node.tip = N.LABEL_X - 6, UI.RowFocus(row), row.tipAnchor, tip
	return UI.Node(window, row, select or row.onClick, node)
end

local function buttonNode(button, tip) return UI.Node(window, button, button.action, { tip = { title = button:GetText(), lines = { tip }, side = "right" } }) end

local function sliderNode(row, title, tip, onDir)
	return rowNode(row, { title = title, lines = { tip, UI.ByMode(L.STEPPER_TIP, L.SLIDER_TIP_MOUSE) }, side = "above" }, { noSide = true, onDir = onDir })
end

local function foldNode(fold, title) return UI.Node(window, fold, function() fold.Toggle() end, { cursorX = 0, foldKey = fold.key, tip = { title = title, lines = { L.FOLD_TIP }, side = "right" } }) end

local function refreshPage(content)
	local flow, nodes = content.flow, {}
	flow:Start()
	if not Smart then
		flow:Add(content.missing, 20, N.ROW_GAP, N.LABEL_X)
		flow:Finish()
		return nodes
	end

	tick()
	local on = Smart.Enabled()
	local busy = calibrating()
	flow:Add(content.intro, content.intro:GetStringHeight(), N.ROW_GAP, N.TITLE_X)
	flow:Add(content.enable, N.ROW_H)
	content.enable.control:Set(on)
	UI.SetRowEnabled(content.enable, not busy)
	if not busy then nodes[#nodes + 1] = rowNode(content.enable, { title = L.SMART, lines = { L.SMART_TIP_FULL }, side = "above" }) end
	local value = target()
	content.target.slider:Set(value, tostring(value))
	flow:Add(content.target, N.ROW_H)
	nodes[#nodes + 1] = sliderNode(content.target, L.TARGET, L.TARGET_TIP, nudgeTarget)
	for _, kind in ipairs({ "cap", "goal", "pace" }) do
		if content[kind] then content[kind].Draw(flow, nodes, true) end
	end
	local floor = floorPercent()
	content.floor.slider:Set(floor, floor .. "%")
	flow:Add(content.floor, N.ROW_H)
	nodes[#nodes + 1] = sliderNode(content.floor, L.FLOOR, L.FLOOR_TIP, nudgeFloor)
	if Smart.SetScaleMax then
		local row, percent, locked = content.scaleMax, scaleMaxPercent(), scaleMaxLocked()
		row.slider:SetRange(SCALE_MAX_MIN, math.max(SCALE_MAX_MIN, machineMax()), 1)
		row.slider:Set(percent, percent .. "%")
		UI.SetRowEnabled(row, not locked)
		flow:Add(row, N.ROW_H)
		local tip = locked and { title = L.SCALE_MAX, lines = { L.SCALE_MAX_LOCKED_TIP }, side = "above" }
		nodes[#nodes + 1] = tip and rowNode(row, tip, { noSide = true, onDir = nudgeScaleMax }) or sliderNode(row, L.SCALE_MAX, L.SCALE_MAX_TIP, nudgeScaleMax)
	else
		content.scaleMax:Hide()
	end

	flow:Add(content.nowSection, N.SECTION_H, 0)
	local raid = on and raidNote(Smart.State())
	if raid then
		local note, button = content.raidNote, content.raidButton.buttons[1]
		note:SetText(raid.text)
		flow:Add(note, note:GetStringHeight(), 4, N.LABEL_X)
		if raid.action then
			button:SetText(raid.label)
			button:SetWidth((button:GetTextWidth() or 0) + 24)
			button.action = raid.action
			flow:Add(content.raidButton, N.BUTTON_H, 6)
			nodes[#nodes + 1] = buttonNode(button, raid.text)
		end
	end
	if on then
		local locked = tonumber((Smart.State() or {}).locked) or 0
		content.lockLine:SetText(locked == 1 and L.LOCKED_LINE_ONE or string.format(L.LOCKED_LINE, locked))
		for i, line in ipairs(content.lines) do
			if line:GetText() ~= "" then flow:Add(line, LINE_H, 2, N.LABEL_X) end
			if i == 1 and locked > 0 then flow:Add(content.lockLine, LINE_H, 2, N.LABEL_X) end
		end
	else
		flow:Add(content.offLine, LINE_H, 2, N.LABEL_X)
	end
	UI.DrawBottleneck(flow, content.limitLines)

	local items = learnedItems()
	local learnedFold = content.learnedFold
	learnedFold.count:SetText(#items == 1 and L.LEARNED_COUNT_ONE or string.format(L.LEARNED_COUNT, #items))
	flow:Add(learnedFold, N.SECTION_H, 0)
	nodes[#nodes + 1] = foldNode(learnedFold, L.LEARNED_FOLD)
	if learnedFold.IsOpen() then
		if #items == 0 then flow:Add(content.noLearned, 14, N.ROW_GAP, N.LABEL_X) end
		for i, item in ipairs(items) do
			local row = pooled(content.learnedRows, i, { L.SAVE_PROFILE, L.RESET }, LEARNED_X)
			flow:Add(row, N.ROW_H)
			row.label:SetText(item.label)
			row.detail:SetText(string.format(item.zones == 1 and L.LEARNED_ROW_ONE or L.LEARNED_ROW, item.zones, item.t > 0 and age(item.t) or "-"))
			-- Only the row's own buttons act on a click.
			local save = function() saveAsProfile(item) end
			row.buttons[1].action, row.buttons[2].action = save, function() resetOne(item) end
			nodes[#nodes + 1] = rowNode(row, { title = item.label, lines = { L.LEARNED_TIP, zoneList(item.names) }, actions = { { "PAD1", L.SAVE_PROFILE }, { "PAD3", L.RESET } }, side = "above" }, {
				prompts = { { "PAD3", L.RESET } },
				onKey = function(key)
					if key ~= "PAD3" then return end
					resetOne(item)
					return true
				end,
			}, save)
			nodes[#nodes + 1] = buttonNode(row.buttons[1], L.LEARNED_TIP)
			nodes[#nodes + 1] = buttonNode(row.buttons[2], L.RESET_ALL_TIP)
		end
		local resetAll = content.resetAll.buttons[1]
		resetAll:SetEnabled(#items > 0)
		flow:Add(content.resetAll, N.BUTTON_H)
		if #items > 0 then nodes[#nodes + 1] = buttonNode(resetAll, L.RESET_ALL_TIP) end
	end

	local areas = lagItems()
	local lagFold = content.lagFold
	lagFold.count:SetText(#areas == 1 and L.LAGGED_COUNT_ONE or string.format(L.LAGGED_COUNT, #areas))
	flow:Add(lagFold, N.SECTION_H, 0)
	nodes[#nodes + 1] = foldNode(lagFold, L.LAGGED)
	if lagFold.IsOpen() then
		if #areas == 0 then flow:Add(content.noLag, 14, N.ROW_GAP, N.LABEL_X) end
		for i, area in ipairs(areas) do
			local row = pooled(content.lagRows, i, { L.FORGET }, LAG_X)
			flow:Add(row, N.ROW_H)
			row.label:SetText(area.name or area.key)
			row.detail:SetText(lagDetail(area))
			row.buttons[1].action = function() forgetArea(area) end
			nodes[#nodes + 1] = rowNode(row, { title = area.name or area.key, lines = { lagDetail(area), L.LAG_TIP }, actions = { { "PAD3", L.FORGET } }, side = "above" }, {
				prompts = { { "PAD3", L.FORGET } },
				onKey = function(key)
					if key ~= "PAD3" then return end
					forgetArea(area)
					return true
				end,
			})
			nodes[#nodes + 1] = buttonNode(row.buttons[1], L.LAG_TIP)
		end
	end

	local advancedFold, measure = content.advancedFold, content.measure
	if advancedFold then
		flow:Add(advancedFold, N.SECTION_H, 0)
		nodes[#nodes + 1] = foldNode(advancedFold, L.ADVANCED)
	end
	if measure and advancedFold.IsOpen() then
		local t, refusal = measuredAt(), content.refusal
		measure.button:SetText(t and L.MEASURE_AGAIN or L.START)
		measure.button:SetWidth(math.max(56, (measure.button:GetTextWidth() or 0) + 24))
		UI.SetRowEnabled(measure, not busy)
		flow:Add(measure, N.ROW_H, 2)
		local line = content.measureLine
		line:SetText(refusal or (t and string.format(L.MEASURED_AT, age(t))) or L.MEASURE_NEVER)
		flow:Add(line, line:GetStringHeight(), N.ROW_GAP, N.LABEL_X)
		if not busy then nodes[#nodes + 1] = UI.Node(window, measure.button, startMeasure, { tip = { title = L.MEASURE, lines = { L.MEASURE_NEVER }, side = "right" } }) end
	end
	flow:Finish()
	return nodes
end

UI.AddPage({ key = "smart", order = 3, title = function() return L.TAB_SMART end, build = build, refresh = refreshPage, tick = tick })
