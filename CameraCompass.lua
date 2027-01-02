-- CameraCompass: a compass bar (N, NE, E ... and degrees) that follows the camera, not the character,
-- and a cone on the minimap that shows where the camera looks.
--
-- The game tells addons only which way the character faces. The camera's direction is worked out:
--   * Running forward with the left stick, the character runs in the stick's direction, seen from the
--     camera. So: camera = character facing - stick angle (used gently, once stick and character are
--     still).
--   * Otherwise the right stick turns the camera at a measured speed, and the turn is added up.
--   * Auto-walk: the camera swings in behind the character at cameraYawSmoothSpeed; tank controls:
--     it turns with the character at once. Mouse look: the camera looks where the character faces.
-- Quest icons: the nearest quests of the zone, at their direction on the bar.
-- Settings: /compass, the minimap button, or Options > AddOns > CameraCompass (a button there).
-- Reads only: no Blizzard frame or setting is changed.

local ADDON = ...

local WIDTH, HEIGHT = 420, 26
local SPAN = 120                 -- degrees shown across the bar
local PX = WIDTH / SPAN          -- pixels per degree

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- Profiles: CameraCompassDB.profiles[name] holds the settings, CameraCompassDB.chars[character]
-- the profile a character picked. Every character uses "Default" unless it picked another.
local P = {}   -- this character's profile: its settings
local function CharKey()
	local g = UnitGUID and UnitGUID("player")
	if g and not Secret(g) then return g end
end
local function ProfileName()
	local db, key = CameraCompassDB, CharKey()
	local n = db and db.chars and key and db.chars[key]
	if n and db.profiles and db.profiles[n] then return n end
	return "Default"
end
local function LoadProfiles()
	CameraCompassDB = CameraCompassDB or {}
	local db = CameraCompassDB
	if not db.profiles then
		-- (the settings from before profiles become the Default profile)
		local def = {}
		for k, v in pairs(db) do if k ~= "driftLog" then def[k] = v end end
		for k in pairs(def) do db[k] = nil end
		db.profiles = { Default = def }
	end
	db.profiles.Default = db.profiles.Default or {}
	db.chars = db.chars or {}
	P = db.profiles[ProfileName()]
end

--------------------------------------------------------------------------------
-- The bar
--------------------------------------------------------------------------------

local bar = CreateFrame("Frame", "CameraCompassFrame", UIParent, "BackdropTemplate")
bar:SetSize(WIDTH, HEIGHT)
bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 24)
bar:SetClampedToScreen(true)
bar:SetMovable(true)
bar:EnableMouse(true)
bar:RegisterForDrag("LeftButton")
bar:SetClipsChildren(true)
-- the background: dark in the middle, fading out to nothing at both ends
local bgHalves = {}
for _, side in ipairs({ "LEFT", "RIGHT" }) do
	local t = bar:CreateTexture(nil, "BACKGROUND")
	t:SetColorTexture(1, 1, 1, 1)
	t:SetPoint("TOP" .. side)
	t:SetPoint("BOTTOM" .. side)
	t:SetWidth(WIDTH / 2)
	local dark, clear = CreateColor(0, 0, 0, 0.6), CreateColor(0, 0, 0, 0)
	if side == "LEFT" then t:SetGradient("HORIZONTAL", clear, dark) else t:SetGradient("HORIZONTAL", dark, clear) end
	bgHalves[#bgHalves + 1] = t
end

local POINTS = { [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" }
-- All marks sit once on a long strip (three turns of 360 degrees, so it never runs out); each frame
-- only the strip moves. The bar cuts off what is outside it, and dark ends fade the edges.
local strip = CreateFrame("Frame", nil, bar)
strip:SetSize(360 * 3 * PX, HEIGHT)
local stripMarks = {}   -- [step] = { tick, letter }: step k sits at k * 5 degrees from the strip's left edge
for turn = -1, 1 do
	for deg = 0, 355, 5 do
		local x = (turn * 360 + deg + 360) * PX   -- (from the strip's left edge)
		local tex = strip:CreateTexture(nil, "ARTWORK")
		tex:SetColorTexture(1, 1, 1, 0.6)
		tex:SetSize(1, deg % 15 == 0 and 7 or 4)
		tex:SetPoint("BOTTOM", strip, "BOTTOMLEFT", x, 1)
		local step = (turn * 360 + deg + 360) / 5
		stripMarks[step] = { tex }
		if POINTS[deg] then   -- (letters only: no degree numbers on the bar)
			local text = strip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			text:SetText(POINTS[deg])
			if deg == 0 then text:SetTextColor(1, 0.3, 0.3) else text:SetTextColor(1, 0.82, 0) end
			text:SetPoint("CENTER", strip, "LEFT", x, 1)
			stripMarks[step][2] = text
		end
	end
end

-- (the fades and the centre line on a frame above the strip)
local top = CreateFrame("Frame", nil, bar)
top:SetAllPoints()
top:SetFrameLevel(strip:GetFrameLevel() + 20)   -- (above the quest icons)
local fades = {}   -- (no dark ends any more: the marks themselves fade out)

-- the middle: the degrees in a gold-edged box, in the bar itself
local center = CreateFrame("Frame", nil, top, "BackdropTemplate")
center:SetSize(40, HEIGHT)
center:SetPoint("CENTER")
center:SetFrameLevel(top:GetFrameLevel() + 1)
-- (no box: only the number, with a dark outline so it reads over the marks)
local readout = center:CreateFontString(nil, "OVERLAY", "GameFontNormal")
readout:SetPoint("CENTER", 0, 0)
readout:SetTextColor(1, 0.82, 0)
do
	local font, size = readout:GetFont()
	if font then readout:SetFont(font, size, "OUTLINE") end
end
local under = center   -- (kept for the code that shows and hides it)
-- the number on its own frame, not cut off by the bar, so it can also sit above or below it
local numFrame = CreateFrame("Frame", nil, UIParent)
numFrame:SetAllPoints(bar)
numFrame:SetFrameStrata(bar:GetFrameStrata())
numFrame:SetFrameLevel(bar:GetFrameLevel() + 30)
numFrame:EnableMouse(false)
readout:SetParent(numFrame)

bar:SetScript("OnDragStart", function(self)
	if P.barLocked then return end
	self:StartMoving()
end)
bar:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local point, _, relPoint, x, y = self:GetPoint()
	P.pos = { point, relPoint, x, y }
end)

local function Restore()
	local pos = P.pos
	bar:ClearAllPoints()
	if pos then bar:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 24) end
end

local lastDrawn, lastShown
-- 1 in the middle 55% of the bar, then down to 0 at the ends
local function EdgeFade(r)   -- r: 0 = middle, 1 = end
	if r <= 0.55 then return 1 end
	if r >= 1 then return 0 end
	local t = (1 - r) / 0.45
	return t * t * (3 - 2 * t)
end
local function Draw(heading)   -- heading: 0 = north, 90 = east (compass degrees)
	if lastDrawn and math.abs(heading - lastDrawn) < 0.05 then return end
	lastDrawn = heading
	-- the strip's degree "heading" (middle turn) goes to the bar's centre
	strip:ClearAllPoints()
	strip:SetPoint("LEFT", bar, "CENTER", -(heading + 360) * PX, 0)
	-- the marks fade out toward the ends (only the ones in view are set)
	local c, half = heading + 360, bar:GetWidth() / 2 / PX
	for k = math.floor((c - half) / 5), math.ceil((c + half) / 5) do
		local m = stripMarks[k]
		if m then
			local a = EdgeFade(math.abs(k * 5 - c) / half)
			m[1]:SetAlpha(a)
			if m[2] then m[2]:SetAlpha(a) end
		end
	end
	local whole = math.floor(heading + 0.5) % 360
	if whole ~= lastShown then
		lastShown = whole
		readout:SetFormattedText("%d°", whole)
		-- red within 5 degrees of north, like the N
		if whole <= 5 or whole >= 355 then readout:SetTextColor(1, 0.3, 0.3)
		else readout:SetTextColor(1, 0.82, 0) end
	end
end

--------------------------------------------------------------------------------
-- Quest icons: the nearest quests of this zone, at their direction on the bar
--------------------------------------------------------------------------------

-- the game's own pictures (a picture that is not there falls back to the quest !)
local ICONS = {
	turnin  = { atlas = "QuestTurnin", file = "Interface\\GossipFrame\\ActiveQuestIcon" },
	other   = { atlas = "QuestNormal", file = "Interface\\GossipFrame\\AvailableQuestIcon" },
	-- (the minimap's own pictures: no mouse-cursor tip in the corner)
	monster = { file = "Interface\\Cursor\\Attack" },   -- kill: the game's attack sword
	item    = { atlas = "Banker", file = "Interface\\Minimap\\Tracking\\Banker" },   -- loot / drop: the minimap's bag (no cursor tip)
	object  = { atlas = "questlog-icon-setting", file = "Interface\\Minimap\\Tracking\\Repair" },   -- use / click something: gear
	-- (the minimap's tombstone and the world map's pin)
	corpse  = { file = "Interface\\Minimap\\POIIcons", coords = { 0.56640625, 0.6328125, 0.001953125, 0.03515625 } },
	pin     = { atlas = "Waypoint-MapPin-Tracked", file = "Interface\\Minimap\\Ping\\ping5" },
}
local NEAR, FAR = 40, 1000          -- yards: full size and strength at NEAR, smallest and faintest at FAR
local BIG, SMALL = 22, 11           -- icon size in pixels (far away: half size)
local MAX_ICONS = 3                 -- icons per quest (one per kind of objective left)

-- (not the bar's child: the bar cuts off what sticks out, and an icon, its glow or a dot may)
local markLayer = CreateFrame("Frame", nil, UIParent)
markLayer:SetAllPoints(bar)
markLayer:SetFrameStrata(bar:GetFrameStrata())
markLayer:SetFrameLevel(strip:GetFrameLevel() + 1)
markLayer:SetShown(bar:IsShown())
bar:HookScript("OnShow", function() markLayer:Show() end)
bar:HookScript("OnHide", function() markLayer:Hide() end)

local markSet = { quest = 1, party = 1 }   -- icon sizes (ApplySettings fills it in)
local marks = {}      -- frames, reused
local targets = {}    -- { deg, dist, kinds = { ... } }, nearest first

local function SetIcon(tex, kind, class)
	tex:SetVertexColor(1, 1, 1, 1)
	if kind == "party" then   -- a party member: the minimap's dot, in the class colour
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("WhiteCircle-RaidBlips") then
			tex:SetAtlas("WhiteCircle-RaidBlips")
		else
			tex:SetTexture("Interface\\Minimap\\PartyRaidBlips")
			tex:SetTexCoord(0.875, 1, 0, 0.25)
		end
		local col = class and ((C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class))
			or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
		if col then tex:SetVertexColor(col.r, col.g, col.b, 1) end
		return
	end
	local icon = ICONS[kind] or ICONS.other
	if icon.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon.atlas) then
		tex:SetAtlas(icon.atlas)
		return
	end
	local c = icon.coords
	if c then tex:SetTexCoord(c[1], c[2], c[3], c[4]) else tex:SetTexCoord(0, 1, 0, 1) end
	if tex:SetTexture(icon.file) == false then
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestNormal") then tex:SetAtlas("QuestNormal")
		else tex:SetTexture(ICONS.other.file) end
	end
end

-- an icon's shape as a mask (the same pictures as SetIcon)
local function MaskIcon(mask, kind)
	local function HasAtlas(a) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a) end
	if kind == "party" then
		if HasAtlas("WhiteCircle-RaidBlips") then mask:SetAtlas("WhiteCircle-RaidBlips")
		else mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") end
		return
	end
	local icon = ICONS[kind] or ICONS.other
	if icon.atlas and HasAtlas(icon.atlas) then mask:SetAtlas(icon.atlas) return end
	mask:SetTexture(icon.file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	local c = icon.coords or { 0, 1, 0, 1 }
	if mask.SetTexCoord then pcall(mask.SetTexCoord, mask, c[1], c[2], c[3], c[4]) end
end

local function Mark(i)
	local m = marks[i]
	if m then return m end
	m = CreateFrame("Frame", nil, markLayer)
	m:SetSize(BIG, BIG)
	m.tex, m.out = {}, {}
	for j = 1, MAX_ICONS do
		local t = m:CreateTexture(nil, "ARTWORK")
		m.tex[j] = t
		-- the outline while in the middle: solid gold in the icon's own shape (the icon used as a
		-- mask on a gold square), a little out in 8 directions
		m.out[j] = {}
		for k = 1, 8 do
			local o = m:CreateTexture(nil, "BORDER")
			o:SetColorTexture(1, 0.82, 0, 1)
			o.mask = m:CreateMaskTexture()
			o.mask:SetAllPoints(o)
			o:AddMaskTexture(o.mask)
			o:Hide()
			m.out[j][k] = o
		end
	end
	marks[i] = m
	return m
end

local function XY(v)
	if type(v) ~= "table" then return end
	if v.GetXY then return v:GetXY() end
	return v.x, v.y
end
local vec
local function WorldPos(mapID, x, y)   -- yards: first north, then west
	if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
	vec = vec or CreateVector2D(0, 0)
	vec:SetXY(x, y)
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, vec)
	if not ok or not pos then return end
	local n, w = XY(pos)
	if not n or Secret(n) or Secret(w) then return end
	return n, w, (not Secret(cont)) and cont or nil   -- (and the continent: yards compare only on one)
end

-- the quest's icons: a ? when it is ready to hand in, else one per kind of objective left
local function Kinds(questID)
	if C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID) then return { "turnin" } end
	local kinds, seen = {}, {}
	local ok, objs = pcall(C_QuestLog.GetQuestObjectives, questID)
	if ok and type(objs) == "table" then
		for _, o in ipairs(objs) do
			if not o.finished then
				local k = ICONS[o.type] and o.type ~= "turnin" and o.type or "other"
				if not seen[k] and #kinds < MAX_ICONS then seen[k] = true kinds[#kinds + 1] = k end
			end
		end
	end
	if #kinds == 0 then kinds[1] = "other" end
	return kinds
end

-- a group member's place: from the map, else from UnitPosition (then with the player's own,
-- in the same yards). Returns its north, west and the player's north, west to compare with.
-- the zone a map belongs to (a town or cave map climbs to its zone; Enum.UIMapType.Zone = 3)
local function ZoneOf(m)
	for _ = 1, 10 do
		local info = m and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
		if not info or Secret(info.mapType) then return m end
		if info.mapType <= 3 or not info.parentMapID or info.parentMapID == 0 then return m end
		m = info.parentMapID
	end
	return m
end
local function PartyPos(mapID, unit, pn, pw, myCont)
	-- (the member's own map first, as Polestar does: a town or cave map is not the zone's;
	-- world yards are the same on both)
	local own = C_Map.GetBestMapForUnit(unit)
	if own and Secret(own) then own = nil end
	-- in another zone, or the game does not say: not shown
	if not own or ZoneOf(own) ~= ZoneOf(mapID) then return end
	for _, m in ipairs({ own or mapID, mapID }) do
		local okp, upos = pcall(C_Map.GetPlayerMapPosition, m, unit)
		if okp and upos and not Secret(upos) then
			local ux, uy = XY(upos)
			if ux and not Secret(ux) and not Secret(uy) and not (ux == 0 and uy == 0) then
				local un, uw, ucont = WorldPos(m, ux, uy)
				-- (another continent: its yards are not ours, so no direction)
				if un and (not ucont or not myCont or ucont == myCont) then return un, uw, pn, pw end
			end
		end
	end
	if UnitPosition then
		local ok1, a, b, _, i1 = pcall(UnitPosition, unit)
		local ok2, c, d, _, i2 = pcall(UnitPosition, "player")
		if ok1 and ok2 and a and c and not Secret(a) and not Secret(b) and not Secret(c) and not Secret(d)
			and not Secret(i1) and not Secret(i2) and i1 == i2 then
			return a, b, c, d
		end
	end
end
local function PartyDebug()
	local mapID = C_Map.GetBestMapForUnit("player")
	print("CameraCompass party: in group", tostring(IsInGroup()), " raid", tostring(IsInRaid()), " map", tostring(mapID),
		" setting", tostring(P.showParty))
	local raid = IsInRaid()
	for i = 1, raid and 40 or 4 do
		local unit = (raid and "raid" or "party") .. i
		if UnitExists(unit) then
			local own = C_Map.GetBestMapForUnit(unit)
			local okp, upos = pcall(C_Map.GetPlayerMapPosition, (not Secret(own) and own) or mapID, unit)
			local mx, my
			if okp and upos then
				if Secret(upos) then mx = "secret" else mx, my = XY(upos) end
			end
			local ok1, a, b = pcall(UnitPosition, unit)
			print(("  %s %s (map " .. tostring(Secret(own) and "secret" or own) .. "): pos %s,%s  world %s,%s  same unit as me %s"):format(unit, tostring(Secret(UnitName(unit)) and "secret" or UnitName(unit)),
				tostring(Secret(mx) and "secret" or mx), tostring(Secret(my) and "secret" or my),
				tostring(ok1 and (Secret(a) and "secret" or a)), tostring(ok1 and (Secret(b) and "secret" or b)),
				tostring(UnitIsUnit(unit, "player"))))
		end
	end
end

-- each icon glides to its new direction (the game gives new places only a few times a second)
local smooth = {}   -- key -> { deg, t }
local lastMarkT
-- your corpse (while dead) and the world map's pin: same continent only
local function CorpseMap(mapID)
	if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return end
	if not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
	local id, guard = mapID, 0
	while id and id > 0 and guard < 6 do
		local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, id)
		if ok and pos then
			local x, y = XY(pos)
			if type(x) == "number" and not Secret(x) and not Secret(y) and (x ~= 0 or y ~= 0) then return id, x, y end
		end
		local info = C_Map.GetMapInfo(id)
		id = info and info.parentMapID
		guard = guard + 1
	end
end
local function PinMap()
	if not (C_Map.HasUserWaypoint and C_Map.GetUserWaypoint) then return end
	local ok, has = pcall(C_Map.HasUserWaypoint)
	if not ok or has ~= true then return end
	local point = C_Map.GetUserWaypoint()
	if not (point and point.uiMapID and point.position) then return end
	local x, y = XY(point.position)
	if type(x) ~= "number" or Secret(x) or Secret(y) then return end
	return point.uiMapID, x, y
end
local function AddPlace(kind, name, id, x, y, pn, pw, myCont)
	if not id then return end
	local n, w, cont = WorldPos(id, x, y)
	if not n or (cont and myCont and cont ~= myCont) then return end
	local dn, de = n - pn, -(w - pw)
	targets[#targets + 1] = {
		deg = math.deg(math.atan2(de, dn)) % 360,
		dist = math.sqrt(dn * dn + de * de),
		kinds = { kind }, name = name, key = kind,
	}
end

local function ScanQuests(count, quests, party, corpse, pin)
	wipe(targets)
	local now = GetTime()
	for k, v in pairs(smooth) do if now - v.t > 5 then smooth[k] = nil end end
	if not (C_Map and C_Map.GetBestMapForUnit and C_QuestLog and C_QuestLog.GetQuestsOnMap) then return end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID or Secret(mapID) then return end
	local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not ok or not pos or Secret(pos) then return end   -- (no position: in an instance)
	local px, py = XY(pos)
	if not px or Secret(px) or Secret(py) then return end
	local pn, pw, myCont = WorldPos(mapID, px, py)
	if not pn then return end
	local ok2, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)   -- (this zone's map only)
	if not quests or not ok2 or type(list) ~= "table" then list = {} end
	for _, q in ipairs(list) do
		if q.questID and q.x and q.y and not Secret(q.x) then
			local qn, qw = WorldPos(mapID, q.x, q.y)
			if qn then
				local dn, de = qn - pn, -(qw - pw)   -- north, east
				targets[#targets + 1] = {
					deg = math.deg(math.atan2(de, dn)) % 360,   -- compass degrees (90 = east)
					dist = math.sqrt(dn * dn + de * de),
					questID = q.questID, key = "q" .. q.questID,
				}
			end
		end
	end
	table.sort(targets, function(a, b) return a.dist < b.dist end)
	for i = #targets, count + 1, -1 do targets[i] = nil end
	for _, t in ipairs(targets) do t.kinds = Kinds(t.questID) end
	-- party (or raid) members on this map: the game gives their place in the open world only
	if party and IsInGroup and IsInGroup() then
		local raid = IsInRaid and IsInRaid()
		for i = 1, raid and 40 or 4 do
			local unit = (raid and "raid" or "party") .. i
			if UnitExists(unit) and not UnitIsUnit(unit, "player") then
				local un, uw, bn, bw = PartyPos(mapID, unit, pn, pw, myCont)
				if un then
					do
						local dn, de = un - bn, -(uw - bw)
						-- first and last name: on Forever, UnitName's second answer is the surname
						-- (other clients give a realm there: never shown)
						local name, surname = UnitName(unit)
						if Secret(name) or Secret(surname) then name, surname = nil, nil end
						if name and surname and surname ~= "" and not name:find(" ", 1, true) then
							local c = Constants and Constants.CharacterNameSeparatorConsts
							local sep = c and type(c.CHARACTERNAME_SURNAME_SEPARATOR) == "string"
								and c.CHARACTERNAME_SURNAME_SEPARATOR ~= "" and c.CHARACTERNAME_SURNAME_SEPARATOR or " "
							name = name .. sep .. surname
						end
						local _, class = UnitClass(unit)
						if Secret(class) then class = nil end
						targets[#targets + 1] = {
							deg = math.deg(math.atan2(de, dn)) % 360,
							dist = math.sqrt(dn * dn + de * de),
							kinds = { "party" }, class = class, name = name or "?", key = unit,
						}
					end
				end
			end
		end
	end
	-- (the map, x and y first: a call in the middle of the list gives only its first answer)
	if corpse then
		local id, x, y = CorpseMap(mapID)
		AddPlace("corpse", "Corpse", id, x, y, pn, pw, myCont)
	end
	if pin then
		local id, x, y = PinMap()
		AddPlace("pin", "Map pin", id, x, y, pn, pw, myCont)
	end
	table.sort(targets, function(a, b) return a.dist < b.dist end)
end

local function LayoutMarks()   -- sizes and pictures (after each scan)
	for i, t in ipairs(targets) do
		local m = Mark(i)
		-- further away: smaller and fainter
		local f = math.max(0, math.min(1, (t.dist - NEAR) / (FAR - NEAR)))
		local size = BIG - (BIG - SMALL) * math.sqrt(f)   -- (shrinks with the fade)
		-- (the sizes set in the settings; a party dot at 100% is small, like on the minimap)
		if t.kinds and t.kinds[1] == "party" then size = size * 0.55 * markSet.party
		else size = size * markSet.quest end
		t.alpha = 1 - 0.85 * math.sqrt(f)   -- (fades fast at first, so a little further is already fainter)
		local n = #t.kinds
		m:SetSize(size * n, size)
		for j = 1, MAX_ICONS do
			local tex = m.tex[j]
			if j <= n then
				SetIcon(tex, t.kinds[j], t.class)
				tex:SetSize(size, size)
				tex:ClearAllPoints()
				tex:SetPoint("LEFT", m, "LEFT", (j - 1) * size, 0)
				tex:Show()
				for k, o in ipairs(m.out[j]) do
					local a = (k - 1) * math.pi / 4
					MaskIcon(o.mask, t.kinds[j])
					o:SetSize(size, size)
					o:ClearAllPoints()
					o:SetPoint("CENTER", tex, "CENTER", 2 * math.cos(a), 2 * math.sin(a))
				end
			else
				tex:Hide()
			end
		end
		m.n, m.sel = n, nil
		-- the nearest is drawn on top
		m:SetFrameLevel(markLayer:GetFrameLevel() + #targets - i + 1)
	end
	for i = #targets + 1, #marks do marks[i]:Hide() end
end

-- the selected quest's name (and how far), under the bar
local questName
local QuestText
local nameSet = { show = true, pos = "bottom", degAt = nil }   -- (ApplySettings fills it in)
local function QuestLabel()
	if questName then return questName end
	local holder = CreateFrame("Frame", nil, UIParent)
	holder:SetAllPoints(bar)
	holder:SetFrameStrata(bar:GetFrameStrata())
	holder:SetFrameLevel(numFrame:GetFrameLevel() + 1)
	questName = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	questName:SetShadowOffset(1, -1)
	questName:Hide()
	return questName
end
local function Str(v) return type(v) == "string" and not Secret(v) and v ~= "" and v or nil end
function QuestText(id)   -- the first objective not done; done: "Turn in" and the quest's name
	local title = C_QuestLog.GetTitleForQuestID and Str(C_QuestLog.GetTitleForQuestID(id))
	local ok, done = pcall(C_QuestLog.IsComplete, id)
	if ok and done == true then return title and ("Turn in: " .. title) or "Turn in" end
	local ok2, objs = pcall(C_QuestLog.GetQuestObjectives, id)
	if ok2 and type(objs) == "table" then
		for _, o in ipairs(objs) do
			if o.finished == false and Str(o.text) then return o.text end
		end
	end
	return title
end
local function DrawMarks(heading)   -- each frame: the icons to their place on the bar
	local half = bar:GetWidth() / 2
	local picked
	local now = GetTime()
	local dt = math.min(0.25, now - (lastMarkT or now))
	lastMarkT = now
	for i, t in ipairs(targets) do
		local m = marks[i]
		local deg = t.deg
		if t.key then
			local sm = smooth[t.key]
			if not sm or now - sm.t > 1 then
				sm = { deg = t.deg }
				smooth[t.key] = sm
			else
				local d = (t.deg - sm.deg + 540) % 360 - 180
				sm.deg = (sm.deg + d * math.min(1, dt * 6)) % 360
			end
			sm.t = now
			deg = sm.deg
		end
		local off = ((deg - heading + 540) % 360 - 180) * PX
		if math.abs(off) > half then
			m:Hide()
		else
			m:ClearAllPoints()
			m:SetPoint("CENTER", bar, "CENTER", off, 0)
			-- in the middle (the icon over the centre line): outlined, glowing and fully visible
			-- (a party dot is small: it counts as in the middle within 5 degrees each side)
			local zone = m:GetWidth() / 2
			if t.kinds and t.kinds[1] == "party" then zone = math.max(zone, 5 * PX) end
			local sel = math.abs(off) <= zone
			if sel ~= m.sel then
				m.sel = sel
				for j = 1, MAX_ICONS do
					for _, o in ipairs(m.out[j]) do o:SetShown(sel and j <= m.n) end
				end
			end
			m:SetAlpha(sel and 1 or t.alpha * EdgeFade(math.abs(off) / half))
			if sel and not picked then picked = t end   -- (the nearest one in the middle)
			m:Show()
		end
	end
	local label = QuestLabel()
	if picked and nameSet.show and bar:IsShown() then
		-- the objective still to do (looked up again twice a second: the count goes up)
		local now = GetTime()
		local key = picked.questID or picked.name
		if label.key ~= key or now - (label.t or 0) > 0.5 then
			label.key, label.t = key, now
			label.title = picked.name or QuestText(picked.questID)
		end
		if label.title then
			-- above or below the bar; past the degrees when they are on the same side
			label:ClearAllPoints()
			if nameSet.pos == "top" then
				if nameSet.degAt == "top" then label:SetPoint("BOTTOM", readout, "TOP", 0, 2)
				else label:SetPoint("BOTTOM", bar, "TOP", 0, 3) end
			else
				if nameSet.degAt == "bottom" then label:SetPoint("TOP", readout, "BOTTOM", 0, -2)
				else label:SetPoint("TOP", bar, "BOTTOM", 0, -3) end
			end
			label:SetFormattedText("%s  |cffffffff%d yd|r", label.title, picked.dist)
			label:Show()
		else
			label:Hide()
		end
	else
		label:Hide()
	end
end

--------------------------------------------------------------------------------
-- The camera's direction
--------------------------------------------------------------------------------

local TWO_PI = math.pi * 2
local function Wrap(a) return (a + math.pi) % TWO_PI - math.pi end   -- to -pi .. pi

local camYaw          -- radians, like GetPlayerFacing (0 = north, counter-clockwise)
-- camera yaw change per second for a full right stick push to the right. Measured in game: 230 degrees
-- a second at full push, in a straight line down to the smallest push (no dead zone).
local turnRate = -math.rad(230)
local lastT
local lastPad   -- when a stick was last used

local bumperHeld = false
-- the right stick does not turn the camera: typing (chat), the game's cursor is on, or a circle menu
-- is open (only read; in the Gamepad UI menus it still turns the camera)
local function StickNotCamera()
	if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return true end
	if IsGamePadFreelookEnabled and IsGamePadFreelookEnabled() == false then return true end
	-- a circle menu: the game's (Start) or Controller Companion's: the right stick picks in it
	for _, name in ipairs({ "GamepadRadial", "ControllerCompanionWheel" }) do
		local w = _G[name]
		if type(w) == "table" and w.IsShown and w:IsShown() then return true end
	end
	return false
end
local function Sticks()
	if not (C_GamePad and C_GamePad.GetActiveDeviceID and C_GamePad.GetDeviceMappedState) then return end
	local id = C_GamePad.GetActiveDeviceID()
	if not id then return end
	local ok, state = pcall(C_GamePad.GetDeviceMappedState, id)
	if not ok or type(state) ~= "table" or type(state.sticks) ~= "table" then return end
	local l, r = state.sticks[1], state.sticks[2]   -- left (move), right (camera)
	-- a bumper held: the right stick picks targets (friend or enemy), it does not turn the camera
	bumperHeld = false
	if type(state.buttons) == "table" and C_GamePad.ButtonBindingToIndex then
		for _, name in ipairs({ "PADLSHOULDER", "PADRSHOULDER" }) do
			local okI, i = pcall(C_GamePad.ButtonBindingToIndex, name)
			if okI and type(i) == "number" and state.buttons[i + 1] == true then bumperHeld = true end
		end
	end
	for _, st in ipairs({ l, r }) do
		if st then
			st.x, st.y = st.x or 0, st.y or 0
			st.len = math.sqrt(st.x * st.x + st.y * st.y)
		end
	end
	return l, r
end

-- (game settings read once every 2 seconds)
local faceMax, turnWithCam, cvarT = math.rad(110), false, 0
local yawSmooth = math.rad(180)   -- radians a second
local idleRun = 0                 -- seconds moving with the left stick at rest
local function ReadCVars()
	local now = GetTime()
	if now - cvarT < 2 then return end
	cvarT = now
	local v = tonumber(GetCVar and GetCVar("GamePadFaceMovementMaxAngle") or "")
	-- (0 or unset: the character always turns to where it runs)
	faceMax = (v and v > 0) and math.rad(v) or math.rad(180)
	-- (backwards the character backs up at an angle, not facing where it goes: only the front half)
	faceMax = math.min(faceMax, math.rad(100))
	turnWithCam = GetCVar and GetCVar("GamePadTurnWithCamera") == "2"
	local ys = tonumber(GetCVar and GetCVar("cameraYawSmoothSpeed") or "")
	yawSmooth = math.rad(ys and ys > 0 and ys or 180)
end
local function MaxFaceAngle() return faceMax end

local function Facing()
	local f = GetPlayerFacing and GetPlayerFacing()
	if f == nil or Secret(f) then return end
	return f
end

-- the right stick past a small dead zone, 0 .. 1 either way (slow turns count too)
local function StickX(right)
	local rx = right and right.x or 0
	local DEAD = 0.005
	if math.abs(rx) <= DEAD then return 0 end
	return (rx > 0 and 1 or -1) * (math.abs(rx) - DEAD) / (1 - DEAD)
end
local lastFacing, lastStick
-- (a spell can turn the character to its target without the camera)
local function Casting()
	local ok, yes = pcall(function() return (UnitCastingInfo("player") or UnitChannelInfo("player")) and true or false end)
	return ok and yes
end
local driftLog   -- /compass log
local Heading
local lastMouse   -- when the mouse last moved
local padMode = false   -- the controller was used last (then mouse look, which it reports all the time, is not used)
local steadyFor = 0

-- without the Gamepad UI (mouse and keyboard): a normal compass, the character's direction
local function GamepadUI()
	local util = _G.InputUtil
	if not (util and util.IsGamepadUIEnabled) then return false end
	local ok, on = pcall(util.IsGamepadUIEnabled)
	return ok and on == true
end

local Step
Step = function(dt)
	local facing = Facing()
	if not facing then return end
	if not GamepadUI() then
		camYaw, lastFacing = facing, facing
		steadyFor, lastStick, idleRun = 0, nil, 0
		return
	end
	ReadCVars()
	local left, right = Sticks()
	local rawLeft = left and left.len or -1
	-- (the speed is a secret value in combat: then the left stick decides)
	local speed, runSpeed, flySpeed, swimSpeed = GetUnitSpeed("player")
	local moving
	if speed == nil or Secret(speed) then moving = left and (left.len or 0) > 0.2 or false
	else moving = speed > 0 end
	-- on a flight path the camera keeps its direction while the flight turns (the user checked):
	-- only the right stick turns it; nothing else is used
	local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
	if onTaxi then moving = false end
	local known
	-- the controller counts only while its sticks are used (a plugged-in pad reports sticks at rest)
	local now = GetTime()
	-- (a slight push counts too: a slow backpedal is a push of only a little)
	local sticksUsed = (left and (left.len or 0) > 0.06) or (right and math.abs(right.x or 0) > 0.005)
	if sticksUsed then lastPad, padMode = now, true end
	-- the controller stays the input until the keyboard moves the character or the mouse moves
	if moving and not sticksUsed then padMode = false end
	if GetCursorDelta then
		local dx, dy = GetCursorDelta()
		if dx and not Secret(dx) and not Secret(dy) and (dx ~= 0 or dy ~= 0) and not sticksUsed then
			padMode = false
			lastMouse = now
		end
	end
	local pad = lastPad and now - lastPad < 2
	if not pad then left, right = nil, nil end

	local stickKnown, straight = false, false
	-- (auto-run, or keys, with the controller in use: the left stick rests, the character runs
	-- the camera's way, as with the stick pushed straight ahead)
	-- (auto-run: moving with the stick at rest for a moment, not the last steps after letting go)
	-- (truly at rest: a slight push walks, and walking is not auto-walk)
	-- (and at full forward speed: backing up, which Steam Input does as a key, is slower)
	local fullSpeed = false
	if speed and not Secret(speed) and runSpeed and not Secret(runSpeed) then
		local ref = runSpeed
		if IsFlying and IsFlying() and flySpeed and not Secret(flySpeed) then ref = flySpeed
		elseif IsSwimming and IsSwimming() and swimSpeed and not Secret(swimSpeed) then ref = swimSpeed end
		fullSpeed = ref > 0 and speed >= ref * 0.9
	end
	if left and moving and fullSpeed and (left.len or 0) < 0.06 then idleRun = idleRun + dt else idleRun = 0 end
	local autoRun = idleRun >= 0.4
	local follow = false   -- moving by keys or auto-run: the camera swings in behind the character, slowly
	-- tank controls (AutoWalkCamera turns them on in auto-walk): left and right on the stick turn
	-- the character, and the camera turns with it at once
	local tank = false
	if moving and left and math.abs(left.x or 0) > 0.2 and math.abs(left.y or 0) < 0.25 then
		local t = tonumber(GetCVar and GetCVar("GamePadTankTurnSpeed") or "") or 0
		tank = t > 0
	end
	if tank then
		-- (nothing more: the turn is added below)
	elseif left and moving and (left.len or 0) > 0.5 then
		-- walking with the stick: the character faces the stick's direction (unless it backs up)
		local stick = math.atan2(-left.x, left.y)   -- 0 = forward, + = left (counter-clockwise)
		-- the game runs straight ahead when the stick is near forward (a slightly crooked push still
		-- runs straight): near forward counts as forward
		-- (no rounding to straight ahead: a slight turn of the stick turns the character that much)
		if math.abs(stick) < MaxFaceAngle() - math.rad(10) then
			known = Wrap(facing - stick)
			stickKnown, straight = true, math.abs(stick) < math.rad(30)
			-- the character does not turn at once: just after the stick moves, its facing is not yet
			-- camera + stick, and is not used (while the camera turns, it is pulled toward only a little)
			local stickMoved = lastStick and dt > 0 and math.abs(Wrap(stick - lastStick)) / dt or 0
			-- (and, with the camera still, the character has stopped turning: after left-then-right it
			-- turns on for a moment, also when the stick passes straight ahead)
			local turning = lastFacing and dt > 0 and math.abs(Wrap(facing - lastFacing)) / dt or 0
			local charStill = (not bumperHeld and not StickNotCamera() and StickX(right) ~= 0) or turning < math.rad(3)
			if stickMoved < math.rad(40) and charStill then
				steadyFor = steadyFor + dt
			else
				steadyFor = 0
			end
			lastStick = stick
			if steadyFor < 0.5 then known = nil end
			-- (only straight ahead is the facing exactly the camera's; at an angle the game does not turn
			-- the character fully to the stick, so there only its turning is used)
			if not straight then known = nil end
		end
	elseif autoRun then
		follow = true
	elseif not onTaxi and not left and lastMouse and now - lastMouse < 1 and IsMouselooking and IsMouselooking() then
		-- (only while the mouse really moves: the game reports mouse look all the time with a
		-- controller, also after auto-walk with keys)
		known = facing   -- mouse look (with a controller the game reports mouse look all the time: not used)
	elseif moving and not left then
		follow = fullSpeed   -- keyboard (not backing up or walking)
	elseif turnWithCam and not onTaxi then
		known = facing
	end

	if not stickKnown then steadyFor, lastStick = 0, nil end
	local rx = StickX(right)
	if bumperHeld or StickNotCamera() then rx = 0 end
	local mode, err = "idle", nil
	if known and camYaw then err = math.deg(Wrap(known - camYaw)) end
	if onTaxi and camYaw then
		mode = "taxi"
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
	elseif tank and camYaw then
		mode = "tank"
		if lastFacing then camYaw = Wrap(camYaw + Wrap(facing - lastFacing)) end
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
		idleRun = autoRun and idleRun or 0.4   -- (still auto-walk when the stick is let go)
	elseif follow and camYaw then
		-- auto-walk (or keys): the game swings the camera in behind the character, at most
		-- cameraYawSmoothSpeed degrees a second; the right stick can still turn it
		mode = "follow"
		err = math.deg(Wrap(facing - camYaw))
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
		local most = yawSmooth * dt
		camYaw = Wrap(camYaw + math.max(-most, math.min(most, Wrap(facing - camYaw))))
	elseif follow then
		camYaw = facing
	elseif stickKnown and not straight and steadyFor >= 0.2 and camYaw and lastFacing then
		mode = "angle"
		-- running at an angle with the stick held still: the character turns as the camera turns
		-- (only while the right stick turns the camera: without it the camera stays put, and a turn
		-- of the character is only it catching up with the stick, as after running left, then right)
		if rx ~= 0 then camYaw = Wrap(camYaw + Wrap(facing - lastFacing)) end
	elseif known and stickKnown and camYaw then
		-- the stick tells the direction: the right stick's turn is added, and the stick's direction
		-- pulls slowly (fast when running straight ahead, where it is exact)
		-- (turning: the character follows the camera a little late, so its facing pulls only gently;
		-- not turning: it has caught up, and pulls firmly)
		mode = "straight"
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
		-- (gently: drift is slow, and a small error left by the character's last turning must not show)
		local pull = rx ~= 0 and 1.5 or 2.5
		camYaw = Wrap(camYaw + Wrap(known - camYaw) * math.min(1, dt * pull))
	elseif known and stickKnown then
		camYaw = known
	elseif stickKnown and camYaw then
		mode = straight and "straightWait" or "angleWait"
		-- (the character still turns: only the right stick's turn)
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
	elseif known then
		mode = "keys"
		-- learn how fast the right stick turns the camera
		if camYaw and lastT and math.abs(rx) > 0.3 and dt > 0 then
			local rate = Wrap(known - camYaw) / dt / rx
			-- (measured, not learned: learning drifted)
		end
		camYaw = camYaw and Wrap(camYaw + Wrap(known - camYaw) * math.min(1, dt * 12)) or known
	elseif camYaw then
		mode = "still"
		-- standing still: add up the right stick's turn
		-- (the camera does not follow the character's turns: only the right stick turns it)
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
	else
		camYaw = facing
	end
	lastFacing = facing
	lastT = true
	-- /compass log: what each step did, to find where the direction drifts
	if driftLog then
		local n = #driftLog
		local last = driftLog[n]
		if not last or last.mode ~= mode or now - (driftLog.t or 0) >= 0.1 then
			driftLog.t = now
			if n < 6000 then
				driftLog[n + 1] = {
					t = math.floor(now * 100) / 100, mode = mode,
					face = math.floor((360 - math.deg(facing)) % 360 * 10) / 10,
					cam = math.floor(Heading() * 10) / 10,
					stick = lastStick and math.floor(math.deg(lastStick)) or nil,
					rx = math.floor(rx * 100) / 100,
					mv = moving and 1 or 0,
					mouse = lastMouse and math.floor((now - lastMouse) * 10) / 10 or -1,   -- seconds since the mouse moved
					pm = padMode and 1 or 0,
					ll = math.floor(rawLeft * 100) / 100,   -- left stick as the game sees it (-1: none)
					sp = (speed == nil and -2) or (Secret(speed) and -1) or math.floor(speed * 10) / 10,
					dev = C_GamePad and C_GamePad.GetActiveDeviceID and C_GamePad.GetActiveDeviceID() or -1,
					err = err and math.floor(err * 10) / 10 or nil,
				}
			end
		end
	end
end

function Heading()
	if not camYaw then return 0 end
	return (360 - math.deg(camYaw)) % 360
end

--------------------------------------------------------------------------------
-- The cone on the minimap: where the camera looks
--------------------------------------------------------------------------------

-- settings (Options > AddOns > CameraCompass), kept in CameraCompassDB
local DEFAULTS = {
	showBar = true,
	showDegrees = true,  -- the number in the middle of the bar
	degreesPos = "middle",   -- top (above the bar), middle (in it), bottom (below it)
	showCone = true,
	coneLines = 90,      -- percent
	coneFill = 20,       -- percent
	coneThick = 3,       -- border line thickness, 1 to 5 (one picture each)
	coneWidth = 60,      -- degrees (30 to 120, in steps of 10: one picture each)
	coneLength = 100,    -- percent of the minimap's size
	coneColor = "yellow",
	barLength = 100,     -- percent (a longer bar shows more of the compass)
	barHeight = 26,      -- pixels
	barLocked = false,   -- locked: the mouse cannot drag it (clicks go through it)
	mapShape = "auto",   -- auto, round, square
	showButton = true,   -- the minimap button
	buttonAngle = 200,
	showQuests = true,   -- quest icons on the bar
	questCount = 5,
	showParty = true,    -- party and raid members on the bar
	showCorpse = true,   -- your corpse while you are dead
	showPin = true,      -- the world map's pin
	questSize = 100,     -- percent
	partySize = 100,     -- percent
	showQuestName = true,   -- the name of the quest in the middle of the bar
	questNamePos = "bottom",   -- top (above the bar) or bottom (below it)      -- the nearest this many quests of the zone   -- where on the minimap's edge (degrees, 0 = right, counter-clockwise)
}
local COLORS = {
	{ "yellow", "Light yellow", 1, 0.95, 0.7 },
	{ "white", "White", 1, 1, 1 },
	{ "gold", "Gold", 1, 0.82, 0 },
	{ "cyan", "Cyan", 0.4, 0.9, 1 },
	{ "green", "Green", 0.4, 1, 0.4 },
	{ "red", "Red", 1, 0.35, 0.3 },
	{ "purple", "Purple", 0.8, 0.5, 1 },
}
local function Opt(key)
	local v = CameraCompassDB and P[key]
	if v == nil then return DEFAULTS[key] end
	return v
end

local cone   -- { holder, lines, fill }
local function MakeCone()
	local map = _G.Minimap
	if cone or not map then return end
	local holder = CreateFrame("Frame", nil, map)
	holder:SetAllPoints(map)
	holder:SetFrameLevel(map:GetFrameLevel() + 2)
	holder:EnableMouse(false)
	cone = { holder = holder }
	cone.fill = holder:CreateTexture(nil, "ARTWORK", nil, 1)
	cone.fill:SetPoint("CENTER")
	cone.lines = holder:CreateTexture(nil, "ARTWORK", nil, 2)
	cone.lines:SetPoint("CENTER")
end

-- the settings put on the cone and the bar (when one changes, and every 2 seconds)
local mapButton, PlaceMapButton   -- (made further down)
local rotateCVar, rotateT = false, 0
-- inside dungeons, raids and battlegrounds the bar and cone are hidden (the game gives no positions there),
-- and on flight paths (the camera's turns there cannot be followed)
local function InInstance()
	if UnitOnTaxi and UnitOnTaxi("player") then return true end
	local inside, kind = IsInInstance()
	return inside and kind ~= "none"
end
local function ApplySettings()
	rotateT = GetTime()
	rotateCVar = GetCVar and GetCVar("rotateMinimap") == "1"
	local away = InInstance()
	bar:SetShown(Opt("showBar") and not away)
	if not InCombatLockdown() then bar:EnableMouse(not Opt("barLocked")) end
	-- the bar's size: longer shows more degrees (the marks keep their spacing)
	local w = WIDTH * (tonumber(Opt("barLength")) or 100) / 100
	local h = tonumber(Opt("barHeight")) or HEIGHT
	if bar:GetWidth() ~= w or bar:GetHeight() ~= h then
		bar:SetSize(w, h)
		strip:SetHeight(h)
		center:SetHeight(h)
		for _, t in ipairs(bgHalves) do t:SetWidth(w / 2) end
		lastDrawn = nil
	end
	if mapButton then mapButton:SetShown(Opt("showButton")) PlaceMapButton() end
	under:SetShown(Opt("showBar") and not away)
	numFrame:SetShown(Opt("showBar") and Opt("showDegrees") and not away)
	local where = Opt("degreesPos")
	nameSet.show, nameSet.pos = Opt("showQuestName"), Opt("questNamePos")
	markSet.quest = (tonumber(Opt("questSize")) or 100) / 100
	markSet.party = (tonumber(Opt("partySize")) or 100) / 100
	nameSet.degAt = (Opt("showBar") and Opt("showDegrees")) and where or nil
	readout:ClearAllPoints()
	if where == "top" then readout:SetPoint("BOTTOM", numFrame, "TOP", 0, 2)
	elseif where == "bottom" then readout:SetPoint("TOP", numFrame, "BOTTOM", 0, -2)
	else readout:SetPoint("CENTER", numFrame, "CENTER", 0, 0) end
	if not cone then return end
	cone.holder:SetShown(Opt("showCone") and not away)
	local r, g, b = 1, 0.95, 0.7
	for _, c in ipairs(COLORS) do if c[1] == Opt("coneColor") then r, g, b = c[3], c[4], c[5] end end
	cone.lines:SetVertexColor(r, g, b, Opt("coneLines") / 100)
	cone.fill:SetVertexColor(r, g, b, Opt("coneFill") / 100)
	local width = math.floor((tonumber(Opt("coneWidth")) or 60) / 10 + 0.5) * 10
	width = math.max(30, math.min(120, width))
	local thick = math.max(1, math.min(5, math.floor((tonumber(Opt("coneThick")) or 3) + 0.5)))
	-- a square minimap: the cone reaches into the corners, and the minimap's edge cuts it off
	local shape = Opt("mapShape")
	local square = shape == "square"
	if shape == "auto" then
		-- (Miniminimap makes it square but does not say so; other addons answer GetMinimapShape)
		local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
		square = (loaded and loaded("Miniminimap"))
			or (type(GetMinimapShape) == "function" and GetMinimapShape() == "SQUARE")
		square = square and true or false
	end
	cone.holder:SetClipsChildren(square)
	local size = math.min(cone.holder:GetWidth(), cone.holder:GetHeight()) * Opt("coneLength") / 100
	if square then size = size * 1.414 end
	-- (square: the picture is shown bigger, so it has thinner lines to keep them the same)
	if cone.width ~= width or cone.thick ~= thick or cone.square ~= square then
		cone.width, cone.thick, cone.square = width, thick, square
		cone.lines:SetTexture(("Interface\\AddOns\\CameraCompass\\Textures\\ConeLines%s%d_%d"):format(square and "Sq" or "", width, thick))
		cone.fill:SetTexture("Interface\\AddOns\\CameraCompass\\Textures\\ConeFill" .. width)
	end
	cone.lines:SetSize(size, size)
	cone.fill:SetSize(size, size)
	cone.angle = nil
end

local function DrawCone(shown)   -- shown: compass degrees (0 = north, 90 = east)
	-- (settings read again every 2 seconds)
	local wait = 2
	if GetTime() - rotateT > wait then ApplySettings() end
	if not cone or not cone.holder:IsShown() then return end
	-- the cone pictures point up; SetRotation turns counter-clockwise
	local angle = -math.rad(shown)
	if rotateCVar then
		local f = Facing()   -- (a turning minimap has the character's facing at the top)
		if f then angle = angle - f end
	end
	if cone.angle and math.abs(angle - cone.angle) < 0.002 then return end
	cone.angle = angle
	cone.lines:SetRotation(angle)
	cone.fill:SetRotation(angle)
end

-- The settings window: CameraCompass's own, NOT a page in the game's Options window. (With the
-- Gamepad UI, an addon page there taints the Options window's controller code when it closes.)
local options
local OpenDrop   -- (the settings' drop-down list, made with the window)
local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function MakeOptions()
	if options then return options end
	local f = CreateFrame("Frame", "CameraCompassOptions", UIParent, "BackdropTemplate")
	f:SetSize(840, 600)
	f:SetPoint("CENTER")
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	f:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
	f:SetBackdropBorderColor(0.6, 0.6, 0.6)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -12)
	title:SetText("CameraCompass")
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	local rows, y = {}, -44
	-- two columns: the bar on the left, the minimap on the right
	local cols = {}
	for i = 1, 2 do
		local c = CreateFrame("Frame", nil, f)
		c:SetPoint("TOPLEFT", (i - 1) * 420, 0)
		c:SetSize(420, 1)
		cols[i] = c
	end
	local col = cols[1]
	local function Column(i) col, y = cols[i], -44 end
	-- a section title with a line under it
	local function Header(label)
		y = y - 4
		local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t:SetPoint("TOPLEFT", col, "TOPLEFT", 14, y)
		t:SetText(label)
		local line = f:CreateTexture(nil, "ARTWORK")
		line:SetColorTexture(1, 0.82, 0, 0.35)
		line:SetHeight(1)
		line:SetPoint("TOPLEFT", col, "TOPLEFT", 12, y - 16)
		line:SetPoint("TOPRIGHT", col, "TOPLEFT", 408, y - 16)
		y = y - 22
	end
	-- the drop-down list (own frames: no Blizzard menu code is used)
	local drop = CreateFrame("Frame", nil, f, "BackdropTemplate")
	drop:SetFrameStrata("FULLSCREEN_DIALOG")
	drop:SetFrameLevel(f:GetFrameLevel() + 50)
	drop:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	drop:SetBackdropColor(0.08, 0.08, 0.1, 0.98)
	drop:SetBackdropBorderColor(1, 0.82, 0)
	drop:EnableMouse(true)
	drop:Hide()
	local dropItems, dropRow, dropSel = {}, nil, 1
	local function DropSelect(i)
		dropSel = (i - 1) % #dropRow.list + 1
		for n, b in ipairs(dropItems) do b.hl:SetShown(n == dropSel) end
	end
	local function DropPick(i)
		if dropRow.onPick then dropRow.onPick(dropRow.list[i][1]) else P[dropRow.key] = dropRow.list[i][1] end
		ApplySettings()
		dropRow.refresh()
		drop:Hide()
	end
	function OpenDrop(row)
		dropRow = row
		for _, b in ipairs(dropItems) do b:Hide() end
		for i, c in ipairs(row.list) do
			local b = dropItems[i]
			if not b then
				b = CreateFrame("Button", nil, drop)
				b:SetSize(150, 20)
				b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				b.text:SetPoint("LEFT", 8, 0)
				b.hl = b:CreateTexture(nil, "BACKGROUND")
				b.hl:SetAllPoints()
				b.hl:SetColorTexture(1, 0.82, 0, 0.25)
				b.swatch = b:CreateTexture(nil, "ARTWORK")
				b.swatch:SetSize(14, 14)
				b.swatch:SetPoint("RIGHT", -8, 0)
				b:SetScript("OnEnter", function() DropSelect(i) end)
				dropItems[i] = b
			end
			b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
			b.text:SetText(c[2])
			-- the example: { value, name, r, g, b } is a colour; shape = "round" / "square"
			b.swatch:SetTexCoord(0, 1, 0, 1)
			if c[3] then
				b.swatch:SetTexture("Interface\\Buttons\\WHITE8X8")
				b.swatch:SetVertexColor(c[3], c[4], c[5])
				b.swatch:Show()
			elseif c.shape then
				b.swatch:SetTexture(c.shape == "round" and "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
					or "Interface\\Buttons\\WHITE8X8")
				b.swatch:SetVertexColor(0.85, 0.85, 0.85)
				b.swatch:Show()
			else
				b.swatch:Hide()
			end
			b:SetScript("OnClick", function() DropPick(i) end)
			b:Show()
		end
		local w = math.max(158, row.field and row.field:GetWidth() or 0)
		for _, b in ipairs(dropItems) do b:SetWidth(w - 8) end
		drop:SetSize(w, #row.list * 20 + 8)
		drop:ClearAllPoints()
		drop:SetPoint("TOP", row.field or row.plus, "BOTTOM", 0, -2)
		drop:Show()
		DropSelect(row.index())
	end
	-- the Settings panel's look: gold labels, check boxes, yellow square arrows, a grey field
	local COLW = 420
	local function HasAtlas(name) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) end
	local function Arrow(dir)   -- dir: "back" or "next"
		local ok, b = pcall(CreateFrame, "Button", nil, f, "WowStyle2IconButtonTemplate")
		if ok and b and HasAtlas("common-dropdown-icon-" .. dir) then
			b.normalAtlas, b.disabledAtlas = "common-dropdown-icon-" .. dir, "common-dropdown-icon-" .. dir .. "-disabled"
			if b.OnButtonStateChanged then b:OnButtonStateChanged() end
			return b
		end
		b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(22, 20)
		b:SetText(dir == "back" and "<" or ">")
		return b
	end
	local function Field()   -- the grey drop-down field: Blizzard's own (the Settings panel's)
		local ok, dd = pcall(CreateFrame, "DropdownButton", nil, f, "WowStyle2DropdownTemplate")
		if ok and dd then
			-- (only its look: our own list opens, not Blizzard's menu)
			dd:SetScript("OnMouseDown", function(self) if self.press then self.press() end end)
			dd:SetScript("OnMouseUp", nil)
			dd:SetScript("OnClick", nil)
			local fs = dd.Text
			if not fs then
				fs = dd:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				fs:SetPoint("CENTER")
			end
			dd.text = fs
			return dd
		end
		local b = CreateFrame("Button", nil, f)
		b:SetHeight(24)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		if HasAtlas("common-dropdown-c-button") then
			bg:SetAtlas("common-dropdown-c-button")
			if bg.SetTextureSliceMargins then bg:SetTextureSliceMargins(12, 12, 12, 12) end
		else
			bg:SetColorTexture(0.2, 0.2, 0.2, 0.9)
		end
		local lit = b:CreateTexture(nil, "HIGHLIGHT")
		lit:SetAllPoints()
		if HasAtlas("common-dropdown-c-button-hover-1") then
			lit:SetAtlas("common-dropdown-c-button-hover-1")
			if lit.SetTextureSliceMargins then lit:SetTextureSliceMargins(12, 12, 12, 12) end
			lit:SetBlendMode("ADD")
		else
			lit:SetColorTexture(1, 1, 1, 0.1)
		end
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.text:SetPoint("CENTER")
		return b
	end
	-- kind: "check" (value returns true/false), "number", "choice"
	local function Row(label, value, minus, plus, kind)
		local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		text:SetPoint("LEFT", col, "TOPLEFT", 16, y - 11)
		text:SetText(label)
		local entry = { col = col == cols[2] and 2 or 1 }
		local function Refresh() end
		if kind == "button" then   -- value(): the button's text; plus(): what it does
			local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
			b:SetSize(COLW - 16 - 206, 24)
			b:SetPoint("LEFT", col, "TOPLEFT", 206, y - 11)
			function Refresh() b:SetText(value()) b:SetEnabled(not minus or minus()) end
			b:SetScript("OnClick", function() plus() end)
			entry.minus, entry.plus, entry.press = b, b, b
		elseif kind == "check" then
			local c = CreateFrame("CheckButton", nil, f)
			c:SetSize(26, 26)
			c:SetPoint("LEFT", col, "TOPLEFT", 214, y - 11)
			if HasAtlas("checkbox-minimal") then
				c:SetNormalAtlas("checkbox-minimal")
				c:SetCheckedTexture(c:CreateTexture())
				c:GetCheckedTexture():SetAtlas("checkmark-minimal")
				c:GetCheckedTexture():SetAllPoints()
				c:SetHighlightAtlas("checkbox-minimal", "ADD")
			else
				c:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
				c:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
				c:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
			end
			function Refresh() c:SetChecked(value() and true or false) end
			c:SetScript("OnClick", function() plus() ApplySettings() Refresh() end)
			entry.minus, entry.plus = c, c
		else
			local m, p = Arrow("back"), Arrow("next")
			m:SetPoint("LEFT", col, "TOPLEFT", 206, y - 11)
			p:SetPoint("RIGHT", col, "TOPLEFT", COLW - 16, y - 11)
			local shown
			if kind == "choice" then
				local fld = Field()
				fld:SetPoint("LEFT", m, "RIGHT", 6, 0)
				fld:SetPoint("RIGHT", p, "LEFT", -6, 0)
				entry.field = fld
				shown = fld.text
			else
				shown = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				shown:SetPoint("LEFT", m, "RIGHT", 4, 0)
				shown:SetPoint("RIGHT", p, "LEFT", -4, 0)
			end
			function Refresh() shown:SetText(value()) end
			m:SetScript("OnClick", function() minus() ApplySettings() Refresh() end)
			p:SetScript("OnClick", function() plus() ApplySettings() Refresh() end)
			entry.minus, entry.plus = m, p
		end
		local hl = f:CreateTexture(nil, "BACKGROUND", nil, 1)
		hl:SetColorTexture(1, 0.82, 0, 0.18)
		hl:SetPoint("TOPLEFT", col, "TOPLEFT", 8, y + 2)
		hl:SetPoint("TOPRIGHT", col, "TOPLEFT", COLW - 8, y + 2)
		hl:SetHeight(26)
		hl:Hide()
		entry.refresh, entry.hl = Refresh, hl
		rows[#rows + 1] = entry
		y = y - 28
		return entry
	end
	local function Toggle(label, key)
		local function flip() P[key] = not Opt(key) end
		Row(label, function() return Opt(key) end, flip, flip, "check")
	end
	local function Number(label, key, lo, hi, step, fmt)
		Row(label, function() return (fmt or "%d%%"):format(Opt(key)) end,
			function() P[key] = Clamp(Opt(key) - step, lo, hi) end,
			function() P[key] = Clamp(Opt(key) + step, lo, hi) end, "number")
	end
	local function Choice(label, key, list)   -- list: { value, name }
		local function Index()
			for i, c in ipairs(list) do if c[1] == Opt(key) then return i end end
			return 1
		end
		local entry = Row(label, function() return list[Index()][2] end,
			function() P[key] = list[(Index() - 2) % #list + 1][1] end,
			function() P[key] = list[Index() % #list + 1][1] end, "choice")
		entry.list, entry.key, entry.index = list, key, Index
		entry.press = function() OpenDrop(entry) end
		entry.field.press = entry.press
		if entry.field:GetObjectType() ~= "DropdownButton" then entry.field:SetScript("OnClick", entry.press) end
	end
	Column(1)
	Header("Compass bar")
	Toggle("Compass bar", "showBar")
	Toggle("Degrees", "showDegrees")
	Choice("Degrees position", "degreesPos", { { "top", "Above" }, { "middle", "In the bar" }, { "bottom", "Below" } })
	Number("Bar length", "barLength", 50, 250, 10)
	Number("Bar thickness", "barHeight", 16, 60, 2, "%d")
	-- moving it with the controller: 10 pixels a press
	local function Nudge(dx, dy)
		local point, _, relPoint, x, y = bar:GetPoint()
		P.pos = { point, relPoint, math.floor(x + dx + 0.5), math.floor(y + dy + 0.5) }
		Restore()
	end
	local function Pos(i) local _, _, _, x, y = bar:GetPoint() return ("%d"):format(i == 1 and x or y) end
	Row("Move bar left / right", function() return Pos(1) end, function() Nudge(-10, 0) end, function() Nudge(10, 0) end)
	Row("Move bar down / up", function() return Pos(2) end, function() Nudge(0, -10) end, function() Nudge(0, 10) end)
	Toggle("Lock bar (no mouse drag)", "barLocked")
	Header("Quest icons and party")
	Toggle("Show quest icons", "showQuests")
	Number("Quests shown (nearest)", "questCount", 1, 10, 1, "%d")
	Number("Quest icon size", "questSize", 50, 200, 10)
	Toggle("Party members", "showParty")
	Toggle("Your corpse", "showCorpse")
	Toggle("Map pin", "showPin")
	Number("Party dot size", "partySize", 50, 200, 10)
	Toggle("Name or objective in the middle", "showQuestName")
	Choice("Objective position", "questNamePos", { { "top", "Above" }, { "bottom", "Below" } })
	Column(2)
	Header("Minimap cone")
	Toggle("Minimap cone", "showCone")
	Number("Cone border lines", "coneLines", 0, 100, 5)
	Number("Cone border thickness", "coneThick", 1, 5, 1, "%d")
	Number("Cone fill", "coneFill", 0, 100, 5)
	Number("Cone width", "coneWidth", 30, 120, 10, "%d°")
	Number("Cone length", "coneLength", 30, 100, 5)
	local colors = {}
	for _, c in ipairs(COLORS) do colors[#colors + 1] = { c[1], c[2], c[3], c[4], c[5] } end
	Choice("Cone colour", "coneColor", colors)
	Choice("Minimap shape", "mapShape", { { "auto", "Automatic" }, { "round", "Round", shape = "round" },
		{ "square", "Square", shape = "square" } })
	Header("Minimap button")
	Toggle("Minimap button", "showButton")

	-- profiles: all characters share "Default" unless one picks another
	Header("Profile")
	local function RefreshAll() for _, r in ipairs(rows) do r.refresh() end end
	local function Use(name)
		local db = CameraCompassDB
		local key = CharKey()
		if key then db.chars[key] = (name ~= "Default") and name or nil end
		P = db.profiles[name] or db.profiles.Default
		Restore()
		ApplySettings()
		RefreshAll()
	end
	local function Names()
		local list = { { "Default", "Default" } }
		local others = {}
		for n in pairs(CameraCompassDB.profiles) do if n ~= "Default" then others[#others + 1] = n end end
		table.sort(others)
		for _, n in ipairs(others) do list[#list + 1] = { n, n } end
		return list
	end
	local profRow = Row("Profile (this character)", function() return ProfileName() end,
		function() local l = Names() for i, c in ipairs(l) do if c[1] == ProfileName() then Use(l[(i - 2) % #l + 1][1]) return end end end,
		function() local l = Names() for i, c in ipairs(l) do if c[1] == ProfileName() then Use(l[i % #l + 1][1]) return end end end,
		"choice")
	profRow.list, profRow.onPick = Names(), Use
	profRow.index = function() for i, c in ipairs(profRow.list) do if c[1] == ProfileName() then return i end end return 1 end
	profRow.press = function() profRow.list = Names() OpenDrop(profRow) end
	profRow.field.press = profRow.press
	if profRow.field:GetObjectType() ~= "DropdownButton" then profRow.field:SetScript("OnClick", profRow.press) end
	-- a new profile: a copy of this one, named after the character
	Row("New profile", function() return "Copy to a new profile" end, nil, function()
		local base = UnitName("player")
		base = (type(base) == "string" and not Secret(base)) and base or "Profile"
		local name, n = base, 2
		while CameraCompassDB.profiles[name] do name, n = base .. " " .. n, n + 1 end
		local copy = {}
		for k, v in pairs(P) do copy[k] = type(v) == "table" and { unpack(v) } or v end
		CameraCompassDB.profiles[name] = copy
		Use(name)
		print(("|cffffd100CameraCompass|r: new profile \"%s\" (a copy), used by this character."):format(name))
	end, "button")
	Row("Delete profile", function() return ProfileName() == "Default" and "Default stays" or ("Delete " .. ProfileName()) end,
		function() return ProfileName() ~= "Default" end, function()
		local name = ProfileName()
		if name == "Default" then return end
		CameraCompassDB.profiles[name] = nil
		for k, v in pairs(CameraCompassDB.chars) do if v == name then CameraCompassDB.chars[k] = nil end end
		Use("Default")
		print(("|cffffd100CameraCompass|r: profile \"%s\" deleted; its characters use Default."):format(name))
	end, "button")

	local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	reset:SetSize(120, 22)
	reset:SetPoint("BOTTOM", 0, 12)
	reset:SetText("Defaults")
	reset:SetScript("OnClick", function()
		for k, v in pairs(DEFAULTS) do P[k] = v end
		ApplySettings()
		for _, r in ipairs(rows) do r.refresh() end
	end)
	rows[#rows + 1] = { refresh = function() end, plus = reset, minus = reset, press = reset }
	local resetHl = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	resetHl:SetColorTexture(1, 0.82, 0, 0.18)
	resetHl:SetPoint("TOPLEFT", reset, -6, 4)
	resetHl:SetPoint("BOTTOMRIGHT", reset, 6, -4)
	resetHl:Hide()
	rows[#rows].hl = resetHl

	-- the controller: D-pad up and down pick a row, left and right change it, A presses
	-- (on Defaults), B closes. A frame of CameraCompass's own reads the buttons; the game's
	-- bindings are not touched, and buttons the window does not use go on to the game.
	local sel = 1
	local function Select(i)
		sel = (i - 1) % #rows + 1
		for n, r in ipairs(rows) do r.hl:SetShown(n == sel) end
	end
	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOM", reset, "TOP", 0, 6)
	hint:SetText("D-pad: choose and change   Bumpers: left / right column   A: press   B: close")
	local catcher = CreateFrame("Frame", nil, UIParent)
	catcher:SetFrameStrata("TOOLTIP")
	catcher:SetSize(1, 1)
	catcher:SetPoint("TOPLEFT")
	catcher:Hide()
	local down = {}
	local function Propagate(on)
		if not InCombatLockdown() then catcher:SetPropagateKeyboardInput(on) end
	end
	local KEYS = { PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true, PAD1 = true, PAD2 = true,
		PADLSHOULDER = true, PADRSHOULDER = true }
	-- the bumpers: to the other column, at the same place in it (or its last row)
	local function ToColumn(c)
		local r = rows[sel]
		if r.col == c then return end
		local place = 0
		for n = 1, sel do if rows[n].col == r.col then place = place + 1 end end
		local found, count = nil, 0
		for n, row in ipairs(rows) do
			if row.col == c then
				count = count + 1
				found = n
				if count == place then break end
			end
		end
		if found then Select(found) end
	end
	catcher:SetScript("OnGamePadButtonDown", function(_, key)
		local handled = f:IsShown() and KEYS[key] == true
		Propagate(not handled)
		if not handled then return end
		down[key] = true
		if drop:IsShown() then
			if key == "PADDUP" then DropSelect(dropSel - 1)
			elseif key == "PADDDOWN" then DropSelect(dropSel + 1)
			elseif key == "PAD1" then DropPick(dropSel)
			elseif key == "PAD2" then drop:Hide() end
			return
		end
		local r = rows[sel]
		if key == "PADDUP" then Select(sel - 1)
		elseif key == "PADDDOWN" then Select(sel + 1)
		elseif key == "PADDLEFT" then r.minus:Click()
		elseif key == "PADDRIGHT" then r.plus:Click()
		elseif key == "PAD1" then
			if type(r.press) == "function" then r.press() else (r.press or r.plus):Click() end
		elseif key == "PAD2" then f:Hide()
		elseif key == "PADLSHOULDER" then ToColumn(1)
		elseif key == "PADRSHOULDER" then ToColumn(2) end
	end)
	catcher:SetScript("OnGamePadButtonUp", function(_, key)
		local handled = down[key] == true
		down[key] = nil
		Propagate(not handled)
		if not f:IsShown() and next(down) == nil then catcher:Hide() end
	end)
	-- BumperTap (Steam Input sends a key on a bumper tap, bound to targeting): those keys work as
	-- the bumpers here too. Found the same way: keys (not controller buttons) bound to targeting;
	-- "previous" goes with the left bumper, "nearest"/"next" with the right, and the wheel up/down.
	local TAP_ACTIONS = {
		TARGETPREVIOUSENEMY = 1, TARGETPREVIOUSENEMYPLAYER = 1, TARGETPREVIOUSFRIEND = 1,
		TARGETPREVIOUSFRIENDPLAYER = 1, TARGETPREVIOUSANY = 1,
		TARGETNEARESTENEMY = 2, TARGETNEARESTENEMYPLAYER = 2, TARGETNEARESTFRIEND = 2,
		TARGETNEARESTFRIENDPLAYER = 2, TARGETNEARESTANY = 2,
	}
	local tapKeys = {}
	local function FindTapKeys()
		wipe(tapKeys)
		for action, c in pairs(TAP_ACTIONS) do
			for _, key in ipairs({ GetBindingKey(action) }) do
				if type(key) == "string" and not key:find("PAD", 1, true) then
					local base = key:match("([^%-]+)$")
					tapKeys[base] = (base == "MOUSEWHEELUP" and 1) or (base == "MOUSEWHEELDOWN" and 2) or c
				end
			end
		end
	end
	catcher:SetScript("OnKeyDown", function(_, key)
		if type(key) ~= "string" or key:find("PAD", 1, true) then return end   -- (the controller's own buttons: above)
		local c = f:IsShown() and tapKeys[key]
		Propagate(not c)
		if c then ToColumn(c) end
	end)
	catcher:SetScript("OnKeyUp", function(_, key)
		if type(key) == "string" and not key:find("PAD", 1, true) then Propagate(true) end
	end)
	f:SetScript("OnShow", function()
		for _, r in ipairs(rows) do r.refresh() end
		Select(sel)
		wipe(down)
		if not InCombatLockdown() then
			FindTapKeys()
			catcher:Show()
			catcher:EnableGamePadButton(true)
			catcher:EnableKeyboard(true)
			Propagate(true)
		end
	end)
	f:SetScript("OnHide", function()
		drop:Hide()
		-- (the release of the button that closed it is still kept from the game)
		if next(down) == nil or InCombatLockdown() then catcher:Hide() end
	end)
	f:Hide()
	options = f
	return f
end

local function ToggleOptions()
	if InCombatLockdown() then
		print("|cffffd100CameraCompass|r: the settings open after combat.")
		return
	end
	local o = MakeOptions()
	o:SetShown(not o:IsShown())
end

-- A button on the minimap's edge: click opens the settings; drag it along the edge.
function PlaceMapButton()
	local map = _G.Minimap
	if not (mapButton and map) then return end
	local a = math.rad(Opt("buttonAngle"))
	local x, y = math.cos(a), math.sin(a)
	local w, h = map:GetWidth() / 2, map:GetHeight() / 2
	if cone and cone.square then
		-- (square: out to the edge, not the circle)
		local k = 1 / math.max(math.abs(x), math.abs(y))
		x, y = x * k, y * k
	end
	mapButton:ClearAllPoints()
	mapButton:SetPoint("CENTER", map, "CENTER", x * (w + 4), y * (h + 4))
end
local function MakeMapButton()
	local map = _G.Minimap
	if mapButton or not map then return end
	local b = CreateFrame("Button", "CameraCompassMinimapButton", map)
	b:SetSize(28, 28)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(map:GetFrameLevel() + 8)
	b:RegisterForClicks("LeftButtonUp")
	b:RegisterForDrag("LeftButton")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetSize(20, 20)
	bg:SetPoint("CENTER")
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetTexture("Interface\\AddOns\\CameraCompass\\Textures\\Icon")
	icon:SetSize(20, 20)
	icon:SetPoint("CENTER")
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	b:SetScript("OnClick", ToggleOptions)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("CameraCompass")
		GameTooltip:AddLine("Click: settings. Drag: move along the edge.", 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = GetCursorPosition()
			local s = map:GetEffectiveScale()
			local cx, cy = map:GetCenter()
			P.buttonAngle = math.deg(math.atan2(my / s - cy, mx / s - cx))
			PlaceMapButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	mapButton = b
	PlaceMapButton()
end

-- In the game's Options window (AddOns): only a button that opens the CameraCompass window.
-- (No settings there: an addon's settings in that window taint its controller code.)
local function RegisterOptionsButton()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local panel = CreateFrame("Frame")
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("CameraCompass")
	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(220, 26)
	open:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
	open:SetText("Open CameraCompass settings")
	open:SetScript("OnClick", function()
		local o = MakeOptions()
		o:Show()
		o:Raise()
	end)
	local note = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	note:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -12)
	note:SetWidth(420)
	note:SetJustifyH("LEFT")
	note:SetText("The settings open in their own window. Also: /compass, or the button on the minimap.")
	pcall(function()
		local category = Settings.RegisterCanvasLayoutCategory(panel, "CameraCompass")
		Settings.RegisterAddOnCategory(category)
	end)
end

local acc = 0
local shownHeading
local questT = 1
local cpu   -- /compass cpu: { ms, frames, seconds } while measuring
-- (its own frame: it keeps running when the bar is hidden, for the cone)
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed)
	local t0 = cpu and debugprofilestop()
	-- 60 times a second: the controller is read, the direction worked out and the bar moved
	acc = acc + elapsed
	if acc >= 1 / 60 then
		Step(math.min(acc, 0.25))
		acc = 0
	end
	-- every frame the bar glides toward the worked-out direction (cheap: one strip to move)
	local target = Heading()
	if not shownHeading then shownHeading = target end
	local diff = (target - shownHeading + 540) % 360 - 180
	shownHeading = (shownHeading + diff * math.min(1, elapsed * 20)) % 360
	Draw(shownHeading)
	DrawCone(shownHeading)
	-- quest icons: the zone's quests looked up 4 times a second, moved every frame
	questT = questT + elapsed
	if questT >= 0.25 then
		questT = 0
		if (Opt("showQuests") or Opt("showParty") or Opt("showCorpse") or Opt("showPin")) and bar:IsShown() then
			ScanQuests(Opt("questCount"), Opt("showQuests"), Opt("showParty"), Opt("showCorpse"), Opt("showPin"))
		else wipe(targets) end
		LayoutMarks()
	end
	if #targets > 0 then DrawMarks(shownHeading) elseif questName then questName:Hide() end
	if cpu then
		cpu.ms = cpu.ms + (debugprofilestop() - t0)
		cpu.frames = cpu.frames + 1
		cpu.seconds = cpu.seconds + elapsed
	end
end)

--------------------------------------------------------------------------------
-- Events and the slash command
--------------------------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, name)
	if name == ADDON then
		LoadProfiles()
		Restore()
		MakeCone()
		MakeMapButton()
		ApplySettings()
		RegisterOptionsButton()
	end
end)
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
	local before = P
	LoadProfiles()
	if P ~= before then Restore() ApplySettings() end
end)
local zoner = CreateFrame("Frame")
zoner:RegisterEvent("PLAYER_ENTERING_WORLD")
zoner:RegisterEvent("ZONE_CHANGED_NEW_AREA")
zoner:RegisterEvent("PLAYER_CONTROL_LOST")     -- (a flight starts)
zoner:RegisterEvent("PLAYER_CONTROL_GAINED")   -- (a flight ends)
zoner:SetScript("OnEvent", function() if P then ApplySettings() end end)
local saver = CreateFrame("Frame")
saver:RegisterEvent("PLAYER_LOGOUT")
saver:SetScript("OnEvent", function()
	CameraCompassDB = CameraCompassDB or {}
	-- (left over from the research versions)
	CameraCompassDB.turnRate, CameraCompassDB.signScore = nil, nil
	CameraCompassDB.probes, CameraCompassDB.log, CameraCompassDB.curve = nil, nil, nil
end)

SLASH_CAMERACOMPASS1 = "/compass"
SlashCmdList.CAMERACOMPASS = function(msg)
	msg = (msg or ""):lower()
	if msg == "reset" then
		P.pos = nil
		Restore()
		print("|cffffd100CameraCompass|r: position reset.")
	elseif msg == "info" then
		local left, right = Sticks()
		print(("|cffffd100CameraCompass|r: facing %s, camera %s, turn rate %.2f"):format(
			tostring(Facing() and math.floor((360 - math.deg(Facing())) % 360)), tostring(math.floor(Heading())), turnRate))
		print(("  left stick %s   right stick %s"):format(
			left and ("%.2f,%.2f"):format(left.x or 0, left.y or 0) or "none",
			right and ("%.2f,%.2f"):format(right.x or 0, right.y or 0) or "none"))
	elseif msg == "cpu" then
		cpu = { ms = 0, frames = 0, seconds = 0 }
		print("|cffffd100CameraCompass|r: measuring for 10 seconds. Play normally.")
		C_Timer.After(10, function()
			local c = cpu
			cpu = nil
			if not c or c.frames == 0 then return end
			print(("|cffffd100CameraCompass|r: %.3f ms per frame (%d frames, %.0f fps), %.2f%% of the frame time."):format(
				c.ms / c.frames, c.frames, c.frames / c.seconds, c.ms / (c.seconds * 1000) * 100))
		end)
	elseif msg == "party" then
		PartyDebug()
	elseif msg == "log" then
		-- (the log is saved by /reload as it is: no stop needed; typing it again keeps the same log)
		if driftLog then
			print(("|cffffd100CameraCompass|r: already logging (%d lines). Type /reload to save it."):format(#driftLog))
		else
			driftLog = {}
			CameraCompassDB.driftLog = driftLog
			print("|cffffd100CameraCompass|r: logging. Play until it drifts, run straight ahead a moment, then type /reload.")
		end
	elseif msg == "hide" then
		P.showBar = false ApplySettings()
	elseif msg == "show" then
		P.showBar = true ApplySettings()
	elseif msg == "" or msg == "options" or msg == "config" or msg == "settings" then
		ToggleOptions()
	else
		print("|cffffd100CameraCompass|r: /compass opens the settings. Drag the bar to move it. /compass reset, /compass hide, /compass show, /compass info")
	end
end
