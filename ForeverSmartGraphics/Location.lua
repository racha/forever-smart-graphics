-- Where the player is: a location type (city, outdoor, dungeon…) and a specific place key for overrides.
-- Fires FSG_LOCATION(loc, prev, loading) 0.3 s after the last zone event, only when the type or place changed
-- (always once after login). A loading screen reads the place at once, in its PLAYER_ENTERING_WORLD frame, so the
-- writes land behind the screen; the debounced pass still looks again in case the map was not known yet.
-- Outside an instance a read is a place only at zone level: at a loading screen the game can still report the
-- continent map with no zone name (a hearth to Thunder Bluff read map:1414 Kalimdor), so Location looks again every
-- 0.2 s and on ZONE_CHANGED_NEW_AREA, up to 5 s, and the first zone-level read fires as the loading one.
-- "Loading" means the screen is up: from PLAYER_LEAVING_WORLD or PLAYER_ENTERING_WORLD until LOADING_SCREEN_DISABLED
-- (3 s after PLAYER_ENTERING_WORLD if that never comes). A place that arrives after the screen lifted is an in-world
-- change, so its heavy settings take the countdown. After a hearth the zone often arrives seconds after the screen:
-- the bind location's name, matched to a place or a zone Smart mode remembers, stands in for it at once.
-- City means a city map: C_Map.IsCityMap on the map or one level up (a small map inside a capital), so an inn in the
-- open world stays open world. IsResting() stands in only on a client without IsCityMap. A step between city and open
-- world without a loading screen (a city gate) counts only once it held for 3 s.
-- scenario/neighborhood/interior don't exist on Forever; they fall back to dungeon/city in case the client reports one.
local _, ns = ...
local Location = {}
ns.Location = Location

Location.KEYS = { "city", "outdoor", "dungeon", "raid", "battleground", "arena" }
Location.LABELS = { city = "City", outdoor = "Open world", dungeon = "Dungeon", raid = "Raid", battleground = "Battleground", arena = "Arena" }

local DEBOUNCE, SETTLE = 0.3, 3
local POLL, POLL_LIMIT = 0.2, 5
local SCREEN_FALLBACK, HEARTH_WINDOW = 3, 20
-- Hearthstone and Astral Recall. The hearthstone toys' spell ids are not in the game's UI source.
local HEARTH = { [8690] = true, [556] = true }
-- Enum.UIMapType: Cosmic 0, World 1, Continent 2, Zone 3, Dungeon 4, Micro 5, Orphan 6.
local ZONE_TYPE = 3
local RESTING_KEYS = { city = true, outdoor = true }
local BY_TYPE = { party = "dungeon", raid = "raid", pvp = "battleground", arena = "arena", scenario = "dungeon", neighborhood = "city", interior = "city" }

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
	if ok then return a, b, c, d, e, f, g, h end
end

local function text(fn)
	local value = ns.plain(call(fn))
	return type(value) == "string" and value ~= "" and value or nil
end

-- The map's info and its parent map id (nil at the top).
local function mapInfo(mapID)
	local info = mapID and call(C_Map and C_Map.GetMapInfo, mapID)
	if type(info) ~= "table" then return nil end
	local parent = tonumber(ns.plain(info.parentMapID))
	return info, parent and parent > 0 and parent or nil
end

-- True when mapID or its parent is a city map; nil when the client has no C_Map.IsCityMap.
local function cityMap(mapID, parent)
	local isCity = C_Map and C_Map.IsCityMap
	if type(isCity) ~= "function" then return nil end
	local function test(id) return id and ns.plain(call(isCity, id)) == true end
	return not not (test(mapID) or test(parent))
end

function Location.Read()
	local name, instanceType, difficultyID, _, _, _, _, instanceID = call(GetInstanceInfo)
	name, instanceType = ns.plain(name), ns.plain(instanceType)
	difficultyID, instanceID = tonumber(ns.plain(difficultyID)), tonumber(ns.plain(instanceID))
	local mapID = tonumber(ns.plain(call(C_Map and C_Map.GetBestMapForUnit, "player")))
	local inside = type(instanceType) == "string" and instanceType ~= "none" and instanceType ~= ""

	local info, parent
	if not inside then info, parent = mapInfo(mapID) end
	local key = inside and BY_TYPE[instanceType]
	if not key then
		local city = cityMap(mapID, parent)
		if city == nil then city = not not ns.plain(call(IsResting)) end
		key = city and "city" or "outdoor"
	end

	local overrideKey
	if inside and instanceID then overrideKey = "instance:" .. instanceID else overrideKey = "map:" .. (mapID or 0) end
	local place = inside and type(name) == "string" and name ~= "" and name or text(GetRealZoneText) or text(GetSubZoneText) or Location.LABELS[key]
	-- One level up, so a place added on a zone also covers the smaller maps inside it.
	local parentKey = parent and "map:" .. parent or nil
	local zoneType = tonumber(ns.plain(Enum and Enum.UIMapType and Enum.UIMapType.Zone)) or ZONE_TYPE
	local mapType = type(info) == "table" and tonumber(ns.plain(info.mapType))
	local isPlace = inside or not not (mapID and text(GetRealZoneText) and not (mapType and mapType < zoneType))
	return { isPlace = isPlace, key = key, overrideKey = overrideKey, parentKey = parentKey, name = place, mapID = mapID, instanceID = instanceID, instanceType = instanceType or "none", difficultyID = difficultyID }
end

local current, dueAt, settleAt, waitUntil, screenUntil, hearthAt

function Location.Current()
	current = current or Location.Read()
	return current
end

-- The profile id for loc and where it came from: "place" (an override), "type" (the location type) or "default".
-- assigned: the place's own assignment, ignoring a held profile (a new place starts from it).
function Location.ProfileFor(loc, assigned)
	loc = loc or Location.Current()
	local held = not assigned and ns.Profiles and ns.Profiles.Held()
	if held then return held, "held" end

	local db, profiles = ns.db, ns.db.profiles
	local override = db.overrides[loc.overrideKey]
	if not (override and profiles[override.profile]) and loc.parentKey then override = db.overrides[loc.parentKey] end
	if override and profiles[override.profile] then return override.profile, "place" end

	local id = db.locations[loc.key]
	if id and profiles[id] then return id, "type" end
	return "default", "default"
end

local fired = false
local flush

-- True while a loading screen's place is not known yet (the continent map, no zone name).
function Location.Waiting() return not not waitUntil end

-- True while the loading screen is up, so a write cannot be seen.
function Location.ScreenUp() return not not screenUntil and GetTime() < screenUntil end

local function same(a, b) return a:lower():match("^%s*(.-)%s*$") == b:lower():match("^%s*(.-)%s*$") end

-- "map" when the client has C_Map.IsCityMap, else "resting" (IsResting() stands in).
function Location.CityTest() return type(C_Map and C_Map.IsCityMap) == "function" and "map" or "resting" end

-- Resting where the bind location's name is the zone or subzone: that map is where the hearth leads.
local function noteBind()
	if not (ns.db and ns.plain(call(IsResting))) then return end
	local bind = text(GetBindLocation)
	if not bind then return end
	local sub, zone = text(GetSubZoneText), text(GetRealZoneText)
	if not ((sub and same(sub, bind)) or (zone and same(zone, bind))) then return end
	local here = Location.Read()
	if not (here.isPlace and here.mapID and here.instanceType == "none") then return end
	ns.db.bindPlaces[bind] = { key = "map:" .. here.mapID, kind = here.key }
end

-- The place the hearth leads to: the bind location's name matched to a map rested at there, a place with its own
-- profile or a zone Smart mode remembers. A place's kind comes from the same city-map test as a read (city when the client has no such test).
local function hearthGuess()
	local bind = text(GetBindLocation)
	if not bind then return nil end
	local db = ns.db
	for name, place in pairs(db.bindPlaces) do
		if same(name, bind) then return { isPlace = true, guess = true, key = place.kind, overrideKey = place.key, name = name, instanceType = "none" } end
	end
	for key, entry in pairs(db.overrides) do
		if key:find("^map:") and same(entry.name, bind) then
			local mapID = tonumber(key:match("^map:(%d+)$"))
			local _, parent = mapInfo(mapID)
			local kind = cityMap(mapID, parent) == false and "outdoor" or "city"
			return { isPlace = true, guess = true, key = kind, overrideKey = key, name = entry.name, instanceType = "none" }
		end
	end
	for key, area in pairs(type(db.smart.areas) == "table" and db.smart.areas or {}) do
		if key:find("^map:%d+$") and type(area.name) == "string" and same(area.name, bind) then
			return { isPlace = true, guess = true, key = RESTING_KEYS[area.locKey] and area.locKey or "city", overrideKey = key, name = area.name, instanceType = "none" }
		end
	end
end

local function check(guess)
	local now = guess or Location.Read()
	if not now.isPlace and waitUntil and GetTime() < waitUntil - 0.01 then return end
	if not now.isPlace and not waitUntil then return end
	-- A guess stands until a real zone-level read: after POLL_LIMIT it is kept rather than a continent read.
	local arrived = not not waitUntil
	if not guess then waitUntil = nil end
	if not now.isPlace and current and current.guess then return end
	local prev, loading = current, now.isPlace and Location.ScreenUp()
	-- The inn rule is for a step without a loading screen; a place that arrives late after one is not that.
	local resting = fired and prev and not loading and not arrived and prev.key ~= now.key and RESTING_KEYS[prev.key] and RESTING_KEYS[now.key]
	if not resting then settleAt = nil end
	if resting and not settleAt then
		settleAt, dueAt = GetTime() + SETTLE, GetTime() + SETTLE
		return C_Timer.After(SETTLE, flush)
	end
	if resting and GetTime() < settleAt - 0.01 then return end

	settleAt = nil
	current = now
	if fired and prev and prev.key == now.key and prev.overrideKey == now.overrideKey then return end

	fired = true
	ns.debug("location %s %s (%s)%s", now.key, now.overrideKey, tostring(now.name), loading and " loading" or "")
	ns.Fire("FSG_LOCATION", now, prev, loading)
end

-- One timer per burst of events: a later event moves the deadline and the timer re-arms itself until it passes.
function flush()
	local wait = dueAt and dueAt - GetTime()
	if wait and wait > 0.01 then return C_Timer.After(wait, flush) end

	dueAt = nil
	check()
	noteBind()
end

local function schedule()
	local idle = not dueAt
	dueAt = GetTime() + DEBOUNCE
	if idle then C_Timer.After(DEBOUNCE, flush) end
end

local function poll()
	if not waitUntil then return end
	check()
	if waitUntil then C_Timer.After(POLL, poll) end
end

-- After POLL_LIMIT the read is taken as it is, so a place the game never reports at zone level still gets a profile.
ns.On("PLAYER_LEAVING_WORLD", function() screenUntil = math.huge end)
ns.On("LOADING_SCREEN_ENABLED", function() screenUntil = math.huge end)
ns.On("LOADING_SCREEN_DISABLED", function() screenUntil = nil end)
-- ns.On has no unit form: every unit's casts arrive, so anything but the player's returns at once.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if ns.plain(unit) ~= "player" then return end
	if HEARTH[tonumber(ns.plain(spellID))] then hearthAt = GetTime() end
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	ns.debug("PLAYER_ENTERING_WORLD")
	local now = GetTime()
	screenUntil = now + SCREEN_FALLBACK
	local idle = not waitUntil
	waitUntil = now + POLL_LIMIT
	check()
	local guess = waitUntil and hearthAt and now - hearthAt <= HEARTH_WINDOW and hearthGuess()
	hearthAt = nil
	if guess then
		ns.debug("location after a hearth: %s", guess.name)
		check(guess)
	end
	if waitUntil then ns.debug("location not known yet, looking again") end
	if waitUntil and idle then C_Timer.After(POLL, poll) end
	schedule()
end)
ns.On("ZONE_CHANGED_NEW_AREA", function()
	if waitUntil then check() end
	schedule()
end)
for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_UPDATE_RESTING" }) do ns.On(event, schedule) end
