-- CameraCompass: a compass bar (N, NE, E ... and degrees) that follows the camera, not the character,
-- and a cone on the minimap that shows where the camera looks.
--
-- The game tells addons only which way the character faces. The camera's direction is worked out:
--   * While you walk with the left stick, the character walks in the stick's direction, seen from the
--     camera. So: camera = character facing - stick angle.
--   * Standing still, the right stick turns the camera at a measured speed, and the turn is added up
--     (it can drift a little; the next walk corrects it).
--   * Mouse look, keyboard walking, or "turn with camera" always: the camera looks where the
--     character faces.
-- Settings: /compass, the minimap button, or Options > AddOns > CameraCompass (a button there).
-- Reads only: no Blizzard frame or setting is changed.

local ADDON = ...

local WIDTH, HEIGHT = 420, 26
local SPAN = 120                 -- degrees shown across the bar
local PX = WIDTH / SPAN          -- pixels per degree

local function Secret(v) return issecretvalue and issecretvalue(v) end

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
if bar.SetBackdrop then
	bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
	bar:SetBackdropColor(0, 0, 0, 0.45)
	bar:SetBackdropBorderColor(0, 0, 0, 0.9)
end

local POINTS = { [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" }
-- All marks sit once on a long strip (three turns of 360 degrees, so it never runs out); each frame
-- only the strip moves. The bar cuts off what is outside it, and dark ends fade the edges.
local strip = CreateFrame("Frame", nil, bar)
strip:SetSize(360 * 3 * PX, HEIGHT)
for turn = -1, 1 do
	for deg = 0, 355, 5 do
		local x = (turn * 360 + deg + 360) * PX   -- (from the strip's left edge)
		local tex = strip:CreateTexture(nil, "ARTWORK")
		tex:SetColorTexture(1, 1, 1, 0.6)
		tex:SetSize(1, deg % 15 == 0 and 7 or 4)
		tex:SetPoint("BOTTOM", strip, "BOTTOMLEFT", x, 1)
		if POINTS[deg] then   -- (letters only: no degree numbers on the bar)
			local text = strip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			text:SetText(POINTS[deg])
			if deg == 0 then text:SetTextColor(1, 0.3, 0.3) else text:SetTextColor(1, 0.82, 0) end
			text:SetPoint("CENTER", strip, "LEFT", x, 1)
		end
	end
end

-- (the fades and the centre line on a frame above the strip)
local top = CreateFrame("Frame", nil, bar)
top:SetAllPoints()
top:SetFrameLevel(strip:GetFrameLevel() + 2)
local FADE = WIDTH * 0.2
local fades = {}
for _, side in ipairs({ "LEFT", "RIGHT" }) do
	local f = top:CreateTexture(nil, "OVERLAY", nil, 1)
	f:SetColorTexture(1, 1, 1, 1)
	f:SetPoint("TOP" .. side)
	f:SetPoint("BOTTOM" .. side)
	f:SetWidth(FADE)
	fades[#fades + 1] = f
	local dark, clear = CreateColor(0, 0, 0, 0.9), CreateColor(0, 0, 0, 0)
	if side == "LEFT" then f:SetGradient("HORIZONTAL", dark, clear) else f:SetGradient("HORIZONTAL", clear, dark) end
end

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

bar:SetScript("OnDragStart", function(self)
	if CameraCompassDB and CameraCompassDB.barLocked then return end
	self:StartMoving()
end)
bar:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local point, _, relPoint, x, y = self:GetPoint()
	CameraCompassDB = CameraCompassDB or {}
	CameraCompassDB.pos = { point, relPoint, x, y }
end)

local function Restore()
	local pos = CameraCompassDB and CameraCompassDB.pos
	bar:ClearAllPoints()
	if pos then bar:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 24) end
end

local lastDrawn, lastShown
local function Draw(heading)   -- heading: 0 = north, 90 = east (compass degrees)
	if lastDrawn and math.abs(heading - lastDrawn) < 0.05 then return end
	lastDrawn = heading
	-- the strip's degree "heading" (middle turn) goes to the bar's centre
	strip:ClearAllPoints()
	strip:SetPoint("LEFT", bar, "CENTER", -(heading + 360) * PX, 0)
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

local function Sticks()
	if not (C_GamePad and C_GamePad.GetActiveDeviceID and C_GamePad.GetDeviceMappedState) then return end
	local id = C_GamePad.GetActiveDeviceID()
	if not id then return end
	local ok, state = pcall(C_GamePad.GetDeviceMappedState, id)
	if not ok or type(state) ~= "table" or type(state.sticks) ~= "table" then return end
	local l, r = state.sticks[1], state.sticks[2]   -- left (move), right (camera)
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
local function ReadCVars()
	local now = GetTime()
	if now - cvarT < 2 then return end
	cvarT = now
	local v = tonumber(GetCVar and GetCVar("GamePadFaceMovementMaxAngle") or "")
	faceMax = v and math.rad(v) or math.rad(110)
	turnWithCam = GetCVar and GetCVar("GamePadTurnWithCamera") == "2"
end
local function MaxFaceAngle() return faceMax end

local function Facing()
	local f = GetPlayerFacing and GetPlayerFacing()
	if f == nil or Secret(f) then return end
	return f
end

local Step
Step = function(dt)
	local facing = Facing()
	if not facing then return end
	ReadCVars()
	local left, right = Sticks()
	-- (the speed is a secret value in combat: then the left stick decides)
	local speed = GetUnitSpeed("player")
	local moving
	if speed == nil or Secret(speed) then moving = left and (left.len or 0) > 0.2 or false
	else moving = speed > 0 end
	local known
	-- the controller counts only while its sticks are used (a plugged-in pad reports sticks at rest)
	local now = GetTime()
	if (left and (left.len or 0) > 0.15) or (right and math.abs(right.x or 0) > 0.005) then lastPad = now end
	local pad = lastPad and now - lastPad < 2
	if not pad then left, right = nil, nil end

	if left and moving and (left.len or 0) > 0.5 then
		-- walking with the stick: the character faces the stick's direction (unless it backs up)
		local stick = math.atan2(-left.x, left.y)   -- 0 = forward, + = left (counter-clockwise)
		-- the game runs straight ahead when the stick is near forward (a slightly crooked push still
		-- runs straight): near forward counts as forward
		if math.abs(stick) < math.rad(20) then stick = 0 end
		if math.abs(stick) < MaxFaceAngle() - math.rad(10) then
			known = Wrap(facing - stick)
		end
	elseif not left and IsMouselooking and IsMouselooking() then
		known = facing   -- mouse look (with a controller the game reports mouse look all the time: not used)
	elseif moving and not left then
		known = facing   -- keyboard
	elseif turnWithCam then
		known = facing
	end

	-- the right stick past a small dead zone, 0 .. 1 either way (slow turns count too)
	local rx = right and right.x or 0
	local DEAD = 0.005
	if math.abs(rx) <= DEAD then rx = 0
	else rx = (rx > 0 and 1 or -1) * (math.abs(rx) - DEAD) / (1 - DEAD) end
	if known then
		-- learn how fast the right stick turns the camera
		if camYaw and lastT and math.abs(rx) > 0.3 and dt > 0 then
			local rate = Wrap(known - camYaw) / dt / rx
			-- (measured, not learned: learning drifted)
		end
		camYaw = camYaw and Wrap(camYaw + Wrap(known - camYaw) * math.min(1, dt * 12)) or known
	elseif camYaw then
		-- standing still: add up the right stick's turn
		if rx ~= 0 then camYaw = Wrap(camYaw + turnRate * rx * dt) end
	else
		camYaw = facing
	end
	lastT = true
end

local function Heading()
	if not camYaw then return 0 end
	return (360 - math.deg(camYaw)) % 360
end

--------------------------------------------------------------------------------
-- The cone on the minimap: where the camera looks
--------------------------------------------------------------------------------

-- settings (Options > AddOns > CameraCompass), kept in CameraCompassDB
local DEFAULTS = {
	showBar = true,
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
	buttonAngle = 200,   -- where on the minimap's edge (degrees, 0 = right, counter-clockwise)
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
	local v = CameraCompassDB and CameraCompassDB[key]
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
local function ApplySettings()
	rotateT = GetTime()
	rotateCVar = GetCVar and GetCVar("rotateMinimap") == "1"
	bar:SetShown(Opt("showBar"))
	if not InCombatLockdown() then bar:EnableMouse(not Opt("barLocked")) end
	-- the bar's size: longer shows more degrees (the marks keep their spacing)
	local w = WIDTH * (tonumber(Opt("barLength")) or 100) / 100
	local h = tonumber(Opt("barHeight")) or HEIGHT
	if bar:GetWidth() ~= w or bar:GetHeight() ~= h then
		bar:SetSize(w, h)
		strip:SetHeight(h)
		center:SetHeight(h)
		for _, fd in ipairs(fades) do fd:SetWidth(w * 0.2) end
	end
	if mapButton then mapButton:SetShown(Opt("showButton")) PlaceMapButton() end
	under:SetShown(Opt("showBar"))
	if not cone then return end
	cone.holder:SetShown(Opt("showCone"))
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
local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function MakeOptions()
	if options then return options end
	local f = CreateFrame("Frame", "CameraCompassOptions", UIParent, "BackdropTemplate")
	f:SetSize(340, 480)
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
	local function Row(label, value, minus, plus)
		local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:SetPoint("TOPLEFT", 16, y - 4)
		text:SetText(label)
		local val = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		val:SetPoint("TOPRIGHT", -52, y - 4)
		local m = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		m:SetSize(22, 20) m:SetText("<") m:SetPoint("RIGHT", val, "LEFT", -6, 0)
		local p = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		p:SetSize(22, 20) p:SetText(">") p:SetPoint("TOPRIGHT", -16, y)
		local function Refresh() val:SetText(value()) end
		m:SetScript("OnClick", function() minus() ApplySettings() Refresh() end)
		p:SetScript("OnClick", function() plus() ApplySettings() Refresh() end)
		local hl = f:CreateTexture(nil, "BACKGROUND", nil, 1)
		hl:SetColorTexture(1, 0.82, 0, 0.18)
		hl:SetPoint("TOPLEFT", 8, y + 3)
		hl:SetPoint("TOPRIGHT", -8, y + 3)
		hl:SetHeight(26)
		hl:Hide()
		rows[#rows + 1] = { refresh = Refresh, minus = m, plus = p, hl = hl }
		y = y - 26
	end
	local function Toggle(label, key)
		local function flip() CameraCompassDB[key] = not Opt(key) end
		Row(label, function() return Opt(key) and "|cff40ff40On|r" or "|cffff5050Off|r" end, flip, flip)
	end
	local function Number(label, key, lo, hi, step, fmt)
		Row(label, function() return (fmt or "%d%%"):format(Opt(key)) end,
			function() CameraCompassDB[key] = Clamp(Opt(key) - step, lo, hi) end,
			function() CameraCompassDB[key] = Clamp(Opt(key) + step, lo, hi) end)
	end
	local function Choice(label, key, list)   -- list: { value, name }
		local function Index()
			for i, c in ipairs(list) do if c[1] == Opt(key) then return i end end
			return 1
		end
		Row(label, function() return list[Index()][2] end,
			function() CameraCompassDB[key] = list[(Index() - 2) % #list + 1][1] end,
			function() CameraCompassDB[key] = list[Index() % #list + 1][1] end)
	end
	Toggle("Compass bar", "showBar")
	Number("Bar length", "barLength", 50, 250, 10)
	Number("Bar thickness", "barHeight", 16, 60, 2, "%d")
	-- moving it with the controller: 10 pixels a press
	local function Nudge(dx, dy)
		local point, _, relPoint, x, y = bar:GetPoint()
		CameraCompassDB.pos = { point, relPoint, math.floor(x + dx + 0.5), math.floor(y + dy + 0.5) }
		Restore()
	end
	local function Pos(i) local _, _, _, x, y = bar:GetPoint() return ("%d"):format(i == 1 and x or y) end
	Row("Move bar left / right", function() return Pos(1) end, function() Nudge(-10, 0) end, function() Nudge(10, 0) end)
	Row("Move bar down / up", function() return Pos(2) end, function() Nudge(0, -10) end, function() Nudge(0, 10) end)
	Toggle("Lock bar (no mouse drag)", "barLocked")
	Toggle("Minimap cone", "showCone")
	Number("Cone border lines", "coneLines", 0, 100, 5)
	Number("Cone border thickness", "coneThick", 1, 5, 1, "%d")
	Number("Cone fill", "coneFill", 0, 100, 5)
	Number("Cone width", "coneWidth", 30, 120, 10, "%d°")
	Number("Cone length", "coneLength", 30, 100, 5)
	local colors = {}
	for _, c in ipairs(COLORS) do colors[#colors + 1] = { c[1], c[2] } end
	Choice("Cone colour", "coneColor", colors)
	Choice("Minimap shape", "mapShape", { { "auto", "Automatic" }, { "round", "Round" }, { "square", "Square" } })
	Toggle("Minimap button", "showButton")

	local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	reset:SetSize(120, 22)
	reset:SetPoint("BOTTOM", 0, 12)
	reset:SetText("Defaults")
	reset:SetScript("OnClick", function()
		for k, v in pairs(DEFAULTS) do CameraCompassDB[k] = v end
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
	hint:SetText("D-pad: choose and change   A: press   B: close")
	local catcher = CreateFrame("Frame", nil, UIParent)
	catcher:SetFrameStrata("TOOLTIP")
	catcher:SetSize(1, 1)
	catcher:SetPoint("TOPLEFT")
	catcher:Hide()
	local down = {}
	local function Propagate(on)
		if not InCombatLockdown() then catcher:SetPropagateKeyboardInput(on) end
	end
	local KEYS = { PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true, PAD1 = true, PAD2 = true }
	catcher:SetScript("OnGamePadButtonDown", function(_, key)
		local handled = f:IsShown() and KEYS[key] == true
		Propagate(not handled)
		if not handled then return end
		down[key] = true
		local r = rows[sel]
		if key == "PADDUP" then Select(sel - 1)
		elseif key == "PADDDOWN" then Select(sel + 1)
		elseif key == "PADDLEFT" then r.minus:Click()
		elseif key == "PADDRIGHT" then r.plus:Click()
		elseif key == "PAD1" then (r.press or r.plus):Click()
		elseif key == "PAD2" then f:Hide() end
	end)
	catcher:SetScript("OnGamePadButtonUp", function(_, key)
		local handled = down[key] == true
		down[key] = nil
		Propagate(not handled)
		if not f:IsShown() and next(down) == nil then catcher:Hide() end
	end)
	f:SetScript("OnShow", function()
		for _, r in ipairs(rows) do r.refresh() end
		Select(sel)
		wipe(down)
		if not InCombatLockdown() then
			catcher:Show()
			catcher:EnableGamePadButton(true)
			Propagate(true)
		end
	end)
	f:SetScript("OnHide", function()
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
			CameraCompassDB.buttonAngle = math.deg(math.atan2(my / s - cy, mx / s - cx))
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
		CameraCompassDB = CameraCompassDB or {}
		for k, v in pairs(DEFAULTS) do if CameraCompassDB[k] == nil then CameraCompassDB[k] = v end end
		Restore()
		MakeCone()
		MakeMapButton()
		ApplySettings()
		RegisterOptionsButton()
	end
end)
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
		CameraCompassDB = CameraCompassDB or {}
		CameraCompassDB.pos = nil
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
	elseif msg == "hide" then
		CameraCompassDB.showBar = false ApplySettings()
	elseif msg == "show" then
		CameraCompassDB.showBar = true ApplySettings()
	elseif msg == "" or msg == "options" or msg == "config" or msg == "settings" then
		ToggleOptions()
	else
		print("|cffffd100CameraCompass|r: /compass opens the settings. Drag the bar to move it. /compass reset, /compass hide, /compass show, /compass info")
	end
end
