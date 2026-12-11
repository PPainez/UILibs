-- xanhub | R City | Release 1.2.1
-- Round state comes from workspace attributes, my role from the game's shared.RcRole, allies from
-- RoundRemote "Teammates" (UserIds). Aim drives the game's CamState yaw/pitch.
-- Anti-cheat kicks for any __namecall hook and for VirtualUser/VirtualInputManager; use neither.
-- XHlib is pinned to the 4.2.1 commit so later lib changes cannot alter a released build.
local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/04482d59fda10b940c88e679921719d4fc85c934/XHlib.lua"))()
library:SetTitle("R City")
-- Configs and autoload live in workspace/XHlib/RCity instead of the shared xanhub_configs folder.
pcall(function()
	if not isfolder("XHlib") then makefolder("XHlib") end
	if not isfolder("XHlib/RCity") then makefolder("XHlib/RCity") end
	library.foldername = "XHlib/RCity"
end)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer
local flags = library.flags

-- Newer builds moved CamState from ReplicatedStorage.homigrad to the root.
local CamState = require(ReplicatedStorage:FindFirstChild("CamState", true))
local RoundRemote = ReplicatedStorage:WaitForChild("RoundRemote")

-- Display names copied from the game's own RoundClient table.
local MODE_NAME = {
	Homicide = "Homicide",
	GangWars = "Gang Wars",
	FFA = "Free For All",
	HL2DM = "Team Deathmatch",
	Juggernaut = "Juggernaut",
	Fear = "Fear",
	WildWest = "Wild West",
	CriResp = "Crisis Response",
}
local MODE_BLURB = {
	Homicide = "Find the traitor",
	GangWars = "Vipers vs Ravens",
	FFA = "Last one standing",
	HL2DM = "Red vs Blue",
	Juggernaut = "Everyone vs the Juggernaut",
	Fear = "Something is here",
	WildWest = "Cowboys vs the outlaw",
	CriResp = "SWAT vs barricaded suspects",
}
-- Assumed traitor-only loadout items; anyone carrying them in Homicide is flagged as a suspect.
local TRAITOR_GEAR = {ied = true, ied_trigger = true}

local state = {
	teammates = {},
	kinds = {}, -- player -> classify() result, refreshed by the 30 Hz ESP pass for the aimbot
	target = nil, -- {player, part, pos}
	unloaded = false,
	lock = nil, -- {player, reactAt, offset, goal, nextGoal}
	action = nil, -- menu button work, run from a load-time thread
	role = nil, -- {name, traitor} from the round's Intro event
}

-- Role text is server-sent: "You are a Bystander", "You are The Killer" (Wild West, seen live).
-- The Homicide traitor's wording is not seen yet, so traitor/murderer are assumed.
local TRAITOR_WORDS = {"killer", "traitor", "murderer", "outlaw"}
local function parseRole(text, mode)
	if type(text) ~= "string" or text == "" then return nil end
	local name = text:gsub("^[Yy]ou are ", "")
	name = name:gsub("^[Aa]n? ", ""):gsub("^[Tt]he ", "")
	local lower = name:lower()
	local traitor = false
	if mode == "Homicide" or mode == "WildWest" then
		for _, word in ipairs(TRAITOR_WORDS) do
			if lower:find(word, 1, true) then traitor = true end
		end
	end
	return {name = name, traitor = traitor}
end

-- The old RoleHudClient set shared.RcRole; the current game dropped it, so fall back to the
-- Intro event, then the intro screen's Role label, which keeps its text after fading out.
local function myRole()
	local ok, s = pcall(function() return getrenv().shared end)
	if ok and s and s.RcRole then return s.RcRole end
	if state.role then return state.role end
	local label = LocalPlayer.PlayerGui:FindFirstChild("RoundGui")
	label = label and label:FindFirstChild("Intro")
	label = label and label:FindFirstChild("Role")
	return label and label:IsA("TextLabel") and parseRole(label.Text, workspace:GetAttribute("RoundMode")) or nil
end

-- Seed allies when injected mid-round: the game outlines teammates with these Highlights.
for _, d in ipairs(LocalPlayer.PlayerGui:GetDescendants()) do
	if d:IsA("Highlight") and d.Name == "TeammateOutline" and d.Adornee then
		local p = Players:GetPlayerFromCharacter(d.Adornee)
		if p then state.teammates[p.UserId] = true end
	end
end

local connections = {}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function heldItem(char)
	return char:GetAttribute("RcGunHold") or char:GetAttribute("MeleeHold")
end

local function isAlive(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:GetAttribute("IAlive") ~= false
end

-- StreamingEnabled: a character's root can arrive after the model, so fall back to any body part.
local function rootOf(char)
	return char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
		or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Head"))
end

-- Z_otrub (unconscious) is what the game's own name tags, guns and camera check for downed.
local function isDowned(char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	return (hum and hum:GetAttribute("Z_otrub") == true) or char:GetAttribute("Z_otrub") == true
end

local function isBleeding(char)
	local bleed = char:GetAttribute("IBleed")
	return type(bleed) == "number" and bleed > 0
end

local function inventory(char)
	local inv = char:FindFirstChild("RcInventory")
	return inv and inv:GetChildren() or {}
end

local function isSuspect(player, char)
	if (player:GetAttribute("BombsPlaced") or 0) > 0 then return true end
	for _, item in ipairs(inventory(char)) do
		if TRAITOR_GEAR[item.Name] then return true end
	end
	return false
end

local function classify(player, char)
	if state.teammates[player.UserId] then return "ally" end
	local mode = workspace:GetAttribute("RoundMode")
	if mode == "FFA" or next(state.teammates) then return "enemy" end
	local role = state.roleNow
	if role and role.traitor then return "enemy" end
	if (mode == "Homicide" or mode == "WildWest") and isSuspect(player, char) then return "suspect" end
	return heldItem(char) and "armed" or "neutral"
end

local function loadoutText(char)
	local guns = {}
	for _, item in ipairs(inventory(char)) do
		if item:GetAttribute("RcGun") then
			table.insert(guns, string.format("%s %s/%s", item:GetAttribute("Title") or item.Name,
				tostring(item:GetAttribute("Clip") or "?"), tostring(item:GetAttribute("Reserve") or "?")))
		elseif TRAITOR_GEAR[item.Name] then
			table.insert(guns, string.upper(item.Name))
		end
	end
	return table.concat(guns, ", ")
end

local function wantedTarget(kind)
	local mode = flags["Target"]
	if not kind or kind == "ally" then return false end
	if mode == "Everyone But Allies" then return true end
	-- "armed" only exists when no sides are known (Homicide innocent, Fear), where "enemy" never
	-- occurs; counting it keeps Enemies useful there. Old configs saying "Enemies + Armed" land here too.
	return kind ~= "neutral"
end

local window = {
	main = library:AddTab("Round"),
	combat = library:AddTab("Combat"),
	visuals = library:AddTab("Visuals"),
	world = library:AddTab("World"),
	misc = library:AddTab("Misc"),
}

-- Round tab
local labels = {}
do
	local info = window.main:AddColumn():AddSection("Round")
	labels.mode = info:AddLabel("Mode: -")
	labels.state = info:AddLabel("State: -")
	labels.map = info:AddLabel("Map: -")
	labels.time = info:AddLabel("Time left: -")
	labels.role = info:AddLabel("Role: -")
	labels.allies = info:AddLabel("Allies: 0")
	labels.spectators = info:AddLabel("Spectating: 0")

	local threats = window.main:AddColumn():AddSection("Threats")
	labels.threats = threats:AddLabel("Nobody armed")
	labels.suspects = threats:AddLabel("No suspects")
end

-- Combat tab
do
	local left, right = window.combat:AddColumn(), window.combat:AddColumn()
	local aim = left:AddSection("Aimbot")
	aim:AddToggle({text = "Aimbot", tip = "Turns your view toward the target while the key is held"})
	aim:AddBind({text = "Aimbot Key", key = Enum.UserInputType.MouseButton2, mode = "hold"})
	aim:AddList({text = "Aim Part", values = {"UpperTorso", "Head", "HumanoidRootPart", "Closest"}})
	aim:AddList({text = "Target", values = {"Enemies", "Everyone But Allies"}, tip = "Enemies also covers armed players when nobody's side is known, like a Homicide innocent"})
	aim:AddToggle({text = "Only With Gun", state = true, tip = "Aim only while a gun is in your hands"})
	aim:AddToggle({text = "Ignore Downed", state = true, tip = "Never aim at unconscious players"})
	aim:AddToggle({text = "Visible Check", state = true})
	aim:AddSlider({text = "Prediction", min = 0, max = 0.3, value = 0.05, float = 0.01, suffix = " s"})
	aim:AddSlider({text = "Aim Max Distance", min = 25, max = 2000, value = 600, suffix = " studs"})

	local human = right:AddSection("Humanize")
	human:AddSlider({text = "Smoothing", min = 1, max = 20, value = 6, float = 0.5, tip = "1 snaps instantly; higher eases in slower"})
	human:AddSlider({text = "Max Turn Speed", min = 30, max = 1000, value = 360, suffix = " deg/s", tip = "Caps how fast your view can swing, so no instant flicks"})
	human:AddSlider({text = "Reaction Time", min = 0, max = 500, value = 140, suffix = " ms", tip = "Pause before tracking a new target, randomized a little each time"})
	human:AddSlider({text = "Aim Jitter", min = 0, max = 1, value = 0.35, float = 0.05, tip = "Aim point drifts around the body part instead of locking one pixel"})
	human:AddToggle({text = "Target Lock", state = true, tip = "Stay on the current target instead of switching to whoever is closest"})

	local fov = right:AddSection("FOV")
	fov:AddSlider({text = "FOV Radius", min = 20, max = 800, value = 150, suffix = " px"})
	fov:AddToggle({text = "Show FOV", state = true}):AddColor({text = "FOV Color", color = Color3.fromRGB(255, 255, 255)})
	fov:AddToggle({text = "Show Target Line"})
end

-- Visuals tab
do
	local left, right = window.visuals:AddColumn(), window.visuals:AddColumn()
	local esp = left:AddSection("Players")
	-- Short labels inside the section; flags keep the ESP prefix so they stay unique.
	esp:AddToggle({text = "Enabled", flag = "ESP Enabled", tip = "Outline players, colored by what they are to you this round"})
	esp:AddToggle({text = "Boxes"})
	esp:AddToggle({text = "Tracers"})
	esp:AddToggle({text = "Health Bars", state = true, tip = "Lower of health and blood; bleeding drains it before health drops"})
	esp:AddToggle({text = "Names", flag = "ESP Names", state = true})
	esp:AddList({text = "Label Info", flag = "ESP Info", multiselect = true, values = {"Weapon", "Loadout", "Distance", "Profession", "Blood"},
		value = {Weapon = true}})
	esp:AddToggle({text = "Hide Allies", flag = "ESP Hide Allies"})
	esp:AddToggle({text = "Hide Neutrals", flag = "ESP Hide Neutrals"})
	esp:AddSlider({text = "Max Distance", flag = "ESP Max Distance", min = 50, max = 3000, value = 1500, suffix = " studs"})
	esp:AddSlider({text = "Label Distance", flag = "Label Max Distance", min = 25, max = 1000, value = 150, suffix = " studs", tip = "Past this, players keep their outline but lose the text"})
	esp:AddSlider({text = "Fill Transparency", min = 0, max = 1, value = 0.9, float = 0.05})

	local colors = right:AddSection("Colors")
	colors:AddColor({text = "Ally Color", color = Color3.fromRGB(70, 220, 110)})
	colors:AddColor({text = "Enemy Color", color = Color3.fromRGB(235, 60, 60)})
	colors:AddColor({text = "Suspect Color", color = Color3.fromRGB(200, 70, 255), tip = "Carrying traitor gear or has placed bombs"})
	colors:AddColor({text = "Armed Color", color = Color3.fromRGB(255, 170, 40), tip = "No known sides: player is holding a weapon"})
	colors:AddColor({text = "Neutral Color", color = Color3.fromRGB(220, 220, 220)})
	colors:AddColor({text = "Target Color", color = Color3.fromRGB(255, 255, 0), tip = "Current aimbot target"})
	colors:AddColor({text = "Downed Color", color = Color3.fromRGB(120, 120, 130), tip = "Unconscious players"})

	local items = right:AddSection("Items")
	items:AddToggle({text = "Dropped Weapons"}):AddColor({text = "Dropped Color", color = Color3.fromRGB(120, 200, 255)})
	items:AddToggle({text = "Loot Crates"}):AddColor({text = "Crate Color", color = Color3.fromRGB(190, 160, 110)})
	items:AddSlider({text = "Max Distance", flag = "Item Max Distance", min = 10, max = 500, value = 60, suffix = " studs"})
end

-- World tab
do
	local light = window.world:AddColumn():AddSection("Lighting")
	light:AddToggle({text = "Fullbright"})
	light:AddToggle({text = "No Fog"})
	light:AddToggle({text = "Custom Time"})
	light:AddSlider({text = "Clock Time", min = 0, max = 24, value = 12, float = 0.5})

	local cam = window.world:AddColumn():AddSection("Camera")
	cam:AddToggle({text = "Custom FOV"})
	cam:AddSlider({text = "Field Of View", min = 50, max = 120, value = 90})
	cam:AddToggle({text = "No Screen Effects", tip = "Hides blood, pain and blackout overlays"})
end

-- Misc tab
do
	local left, right = window.misc:AddColumn(), window.misc:AddColumn()
	local alerts = left:AddSection("Alerts")
	alerts:AddToggle({text = "Round Alerts", state = true, tip = "Notify the mode and your role when a round starts"})
	alerts:AddToggle({text = "Gun Draw Alerts", tip = "Notify when someone near you pulls out a gun"})
	alerts:AddSlider({text = "Alert Range", min = 10, max = 300, value = 80, suffix = " studs"})

	local loot = left:AddSection("Loot")
	loot:AddToggle({text = "Loot Preview", state = true, tip = "Lists everything in a crate or body the moment you open it, with each item's search time"})
	loot:AddToggle({text = "Auto Search", tip = "Searches every item back to back at the fastest time the server allows; you still click to take"})

	local server = right:AddSection("Server")
	-- Menu callbacks run with reduced capabilities, so buttons only queue the work.
	server:AddButton({text = "Rejoin", tip = "Reconnect to this same server", callback = function()
		state.action = "rejoin"
	end})
	server:AddButton({text = "Server Hop", tip = "Join a different public server that has room", callback = function()
		state.action = "hop"
	end})
end

local function findOtherServer()
	local ok, data = pcall(function()
		return HttpService:JSONDecode(game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?limit=100"):format(game.PlaceId)))
	end)
	for _, s in ipairs(ok and type(data) == "table" and data.data or {}) do
		if s.id ~= game.JobId and s.playing < s.maxPlayers then return s.id end
	end
end

local function runAction(action)
	if action == "rejoin" then
		library:SendNotification(3, "Rejoining this server")
		TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
	elseif action == "hop" then
		library:SendNotification(3, "Looking for another server")
		local id = findOtherServer()
		if id then
			TeleportService:TeleportToPlaceInstance(game.PlaceId, id, LocalPlayer)
		else
			library:SendNotification(4, "No other server with room right now")
		end
	end
end

local COLOR_FLAG = {ally = "Ally Color", enemy = "Enemy Color", suspect = "Suspect Color", armed = "Armed Color", neutral = "Neutral Color"}

local container = Instance.new("Folder")
container.Name = "RCityESP"
container.Parent = (gethui and gethui()) or game:GetService("CoreGui")

local function newDrawing(kind, props)
	local d = Drawing.new(kind)
	for k, v in pairs(props) do d[k] = v end
	return d
end

local fovCircle = newDrawing("Circle", {Thickness = 1, NumSides = 64, Filled = false, Visible = false})
local targetLine = newDrawing("Line", {Thickness = 1, Visible = false})

local esp = {}

local function makeEsp(player)
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Parent = container

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(260, 60)
	bb.StudsOffset = Vector3.new(0, 3.6, 0)
	bb.AlwaysOnTop = true
	bb.Parent = container
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamMedium
	text.TextSize = 11
	text.TextYAlignment = Enum.TextYAlignment.Bottom
	text.TextStrokeTransparency = 0.55
	text.Parent = bb

	-- Drawing Transparency is opacity: 1 is solid.
	local e = {
		hl = hl, bb = bb, text = text,
		box = newDrawing("Square", {Thickness = 1, Filled = false, Transparency = 0.6}),
		tracer = newDrawing("Line", {Thickness = 1, Transparency = 0.35}),
		barBack = newDrawing("Square", {Filled = true, Color = Color3.new(0, 0, 0), Transparency = 0.5}),
		bar = newDrawing("Square", {Filled = true, Transparency = 0.85}),
	}
	esp[player] = e
	return e
end

local function hideEsp(e)
	e.hl.Enabled = false
	e.bb.Enabled = false
	e.box.Visible = false
	e.tracer.Visible = false
	e.barBack.Visible = false
	e.bar.Visible = false
end

local function dropEsp(player)
	local e = esp[player]
	if not e then return end
	e.hl:Destroy()
	e.bb:Destroy()
	for _, d in ipairs({e.box, e.tracer, e.barBack, e.bar}) do d:Remove() end
	esp[player] = nil
end

local function infoText(player, char, root, dist)
	local info = flags["ESP Info"] or {}
	local lines = {player.Name}
	local item = heldItem(char)
	if info.Weapon and item then lines[1] ..= " · " .. item end
	if isDowned(char) then
		lines[1] ..= " · DOWNED"
	elseif isBleeding(char) then
		lines[1] ..= " · BLEEDING"
	end
	if info.Loadout then
		local l = loadoutText(char)
		if l ~= "" then table.insert(lines, l) end
	end
	local extra = {}
	if info.Distance then table.insert(extra, string.format("%dm", dist)) end
	if info.Profession then table.insert(extra, tostring(player:GetAttribute("Profession") or "?")) end
	if info.Blood then table.insert(extra, string.format("%d%% blood", (char:GetAttribute("IBlood") or 5000) / 50)) end
	if #extra > 0 then table.insert(lines, table.concat(extra, " | ")) end
	return table.concat(lines, "\n")
end

local function drawPlayer(player, camera)
	local char = player.Character
	local root = rootOf(char)
	local kind = root and isAlive(char) and classify(player, char)
	state.kinds[player] = kind or nil
	local dist = root and (camera.CFrame.Position - root.Position).Magnitude
	local show = flags["ESP Enabled"] and kind and dist <= flags["ESP Max Distance"]
		and not (kind == "ally" and flags["ESP Hide Allies"])
		and not (kind == "neutral" and flags["ESP Hide Neutrals"])
	local e = esp[player]
	if show then
		e = e or makeEsp(player)
		local isTarget = state.target and state.target.player == player
		local downed = isDowned(char)
		local color = flags[isTarget and "Target Color" or downed and "Downed Color" or COLOR_FLAG[kind]]
		-- Neutrals and downed players get a faint outline only, so threats stand out.
		local faint = (kind == "neutral" or downed) and not isTarget
		e.hl.Adornee = char
		e.hl.OutlineColor = color
		e.hl.OutlineTransparency = faint and 0.6 or 0
		e.hl.FillColor = color
		e.hl.FillTransparency = faint and 1 or flags["Fill Transparency"]
		e.hl.Enabled = true
		e.bb.Adornee = root
		-- Drawing and GUI properties reject nil, so every visibility below is coerced to a boolean.
		e.bb.Enabled = flags["ESP Names"] == true and (isTarget == true or dist <= flags["Label Max Distance"])
		e.text.TextColor3 = color
		local text = infoText(player, char, root, dist)
		if e.text.Text ~= text then e.text.Text = text end

		-- Screen geometry is placed every frame by placeDrawings; this just records what to draw.
		e.char, e.color, e.faint, e.active = char, color, faint, true
		e.box.Color = color
		e.tracer.Color = color
	elseif e then
		e.active = false
		hideEsp(e)
	end
end

-- Body parts only (accessories would inflate the box). Each part adds its top and bottom.
local BODY_PARTS = {"Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
	"RightUpperLeg", "RightLowerLeg", "RightFoot"}

local function screenBounds(camera, char)
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	local any = false
	for _, name in ipairs(BODY_PARTS) do
		local part = char:FindFirstChild(name)
		if part then
			local cf, half = part.CFrame, part.Size.Y / 2
			for sign = -1, 1, 2 do
				local p, onScreen = camera:WorldToViewportPoint(cf.Position + cf.UpVector * (half * sign))
				-- Points behind the camera project mirrored; skip them, which matters up close.
				if p.Z > 0 then
					if onScreen then any = true end
					minX, minY = math.min(minX, p.X), math.min(minY, p.Y)
					maxX, maxY = math.max(maxX, p.X), math.max(maxY, p.Y)
				end
			end
		end
	end
	if not any then return nil end
	-- Pad sideways so arms/shoulders sit inside, and keep a sane minimum width.
	local h = maxY - minY
	local w = math.max(maxX - minX, h * 0.45) + 4
	local cx = (minX + maxX) / 2
	return cx - w / 2, minY - 2, w, h + 4
end

-- Runs after the game's final camera update, so 2D drawings never lag a frame behind the body.
local function placeDrawings()
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	for _, e in pairs(esp) do
		local x, y, w, h
		if e.active and e.char and e.char.Parent then
			x, y, w, h = screenBounds(camera, e.char)
		end
		local shown = x ~= nil
		e.box.Visible = shown and flags["Boxes"] == true
		e.tracer.Visible = shown and flags["Tracers"] == true and not e.faint
		local showBar = shown and flags["Health Bars"] == true
		e.barBack.Visible = showBar
		e.bar.Visible = showBar
		if shown then
			e.box.Position = Vector2.new(x, y)
			e.box.Size = Vector2.new(w, h)
			e.tracer.From = Vector2.new(viewport.X / 2, viewport.Y)
			e.tracer.To = Vector2.new(x + w / 2, y + h)
			-- Humanoid health stays full until death here; blood (5000 max) is what actually drains.
			local hum = e.char:FindFirstChildOfClass("Humanoid")
			local health = hum and hum.Health / math.max(hum.MaxHealth, 1) or 0
			local blood = (e.char:GetAttribute("IBlood") or 5000) / 5000
			local frac = math.clamp(math.min(health, blood), 0, 1)
			e.barBack.Position = Vector2.new(x - 6, y - 1)
			e.barBack.Size = Vector2.new(4, h + 2)
			e.bar.Color = Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(60, 255, 90), frac)
			e.bar.Position = Vector2.new(x - 5, y + h * (1 - frac))
			e.bar.Size = Vector2.new(2, h * frac)
		end
	end
end

local function updateEsp()
	local camera = workspace.CurrentCamera
	state.roleNow = myRole() -- once per pass; classify() reads it for every player
	for _, player in ipairs(Players:GetPlayers()) do
		-- Isolated per player: one half-streamed character must not blank everyone else.
		if player ~= LocalPlayer and not pcall(drawPlayer, player, camera) and esp[player] then
			hideEsp(esp[player])
		end
	end
end

-- Item ESP keeps one billboard per tracked instance and drops it when the instance leaves.
local itemTags = {}
local function itemTag(inst, label, color, root, camPos)
	local tag = itemTags[inst]
	if not tag then
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(140, 20)
		bb.AlwaysOnTop = true
		bb.Parent = container
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Font = Enum.Font.Gotham
		text.TextSize = 10
		text.TextTransparency = 0.25
		text.TextStrokeTransparency = 0.7
		text.Parent = bb
		tag = {bb = bb, text = text}
		itemTags[inst] = tag
	end
	local dist = (camPos - root.Position).Magnitude
	tag.bb.Adornee = root
	tag.bb.Enabled = dist <= flags["Item Max Distance"]
	tag.text.TextColor3 = color
	tag.text.Text = label
	tag.seen = true
end

local function updateItems()
	for _, tag in pairs(itemTags) do tag.seen = false end
	local camPos = workspace.CurrentCamera.CFrame.Position
	local dropped = workspace:FindFirstChild("RcDropped")
	if flags["Dropped Weapons"] and dropped then
		for _, m in ipairs(dropped:GetChildren()) do
			local root = m:IsA("BasePart") and m or m:FindFirstChildWhichIsA("BasePart", true)
			if root then itemTag(m, m.Name, flags["Dropped Color"], root, camPos) end
		end
	end
	local loot = workspace:FindFirstChild("LootAble")
	if flags["Loot Crates"] and loot then
		for _, c in ipairs(loot:GetChildren()) do
			if c:IsA("BasePart") then itemTag(c, c.Name, flags["Crate Color"], c, camPos) end
		end
	end
	for inst, tag in pairs(itemTags) do
		if not tag.seen then
			tag.bb:Destroy()
			itemTags[inst] = nil
		end
	end
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function visible(part, char)
	if not flags["Visible Check"] then return true end
	local camera = workspace.CurrentCamera
	rayParams.FilterDescendantsInstances = {LocalPlayer.Character, camera, workspace:FindFirstChild("GunFX")}
	local origin = camera.CFrame.Position
	local hit = workspace:Raycast(origin, part.Position - origin, rayParams)
	return not hit or hit.Instance:IsDescendantOf(char)
end

local AIM_PARTS = {"Head", "UpperTorso", "HumanoidRootPart"}

-- Best visible part of one player and its screen distance from the crosshair, or nil.
local function aimPoint(player, maxScreen)
	local camera = workspace.CurrentCamera
	local char = player.Character
	local root = rootOf(char)
	if player == LocalPlayer or not root or not isAlive(char) or not wantedTarget(state.kinds[player])
		or (flags["Ignore Downed"] and isDowned(char))
		or (camera.CFrame.Position - root.Position).Magnitude > flags["Aim Max Distance"] then
		return nil
	end
	local mouse = UserInputService:GetMouseLocation()
	local best, bestScore = nil, maxScreen
	for _, name in ipairs(flags["Aim Part"] == "Closest" and AIM_PARTS or {flags["Aim Part"]}) do
		local part = char:FindFirstChild(name)
		if part then
			local screen, onScreen = camera:WorldToViewportPoint(part.Position)
			local score = (Vector2.new(screen.X, screen.Y) - mouse).Magnitude
			if onScreen and score < bestScore and visible(part, char) then
				best, bestScore = part, score
			end
		end
	end
	return best and {player = player, part = best, root = root}, bestScore
end

local function findTarget()
	local now = os.clock()
	local lock = state.lock
	local found
	-- A locked target survives until it leaves 1.5x the FOV, dies or goes out of sight.
	if lock and flags["Target Lock"] then
		found = aimPoint(lock.player, flags["FOV Radius"] * 1.5)
	end
	if not found then
		local bestScore = flags["FOV Radius"]
		for _, player in ipairs(Players:GetPlayers()) do
			local t, score = aimPoint(player, bestScore)
			if t then found, bestScore = t, score end
		end
	end
	if not found then
		state.lock = nil
		return nil
	end
	if not lock or lock.player ~= found.player then
		lock = {
			player = found.player,
			reactAt = now + flags["Reaction Time"] / 1000 * (0.75 + math.random() * 0.5),
			offset = Vector3.zero,
			goal = Vector3.zero,
			nextGoal = 0,
		}
		state.lock = lock
	end
	-- Aim point wanders inside the part; a new spot every 0.25-0.6 s, eased toward.
	local size = found.part.Size * 0.5 * flags["Aim Jitter"]
	if now >= lock.nextGoal then
		lock.goal = Vector3.new((math.random() * 2 - 1) * size.X, (math.random() * 2 - 1) * size.Y, (math.random() * 2 - 1) * size.Z)
		lock.nextGoal = now + 0.25 + math.random() * 0.35
	end
	lock.offset = lock.offset:Lerp(lock.goal, 0.08)
	found.reactAt = lock.reactAt
	found.pos = found.part.CFrame:PointToWorldSpace(lock.offset) + found.root.AssemblyLinearVelocity * flags["Prediction"]
	return found
end

local function applyAimbot(dt)
	local t = state.target
	local char = LocalPlayer.Character
	if not (flags["Aimbot"] and flags["Aimbot Key"] and t and char) then return end
	if flags["Only With Gun"] and not char:GetAttribute("RcGunHold") then return end
	if os.clock() < t.reactAt then return end
	local pitch, yaw = CamState.DirectionToAngles(t.pos - workspace.CurrentCamera.CFrame.Position)
	-- Downed/ragdolled, the view follows the head and the gun aims along shared.MouseLook, which the
	-- camera steers only by inYaw/inPitch deltas; measure from that and feed those deltas too.
	local curPitch, curYaw = CamState.pitch, CamState.yaw
	if char:GetAttribute("Ragdolled") == true or isDowned(char) then
		local ok, look = pcall(function() return getrenv().shared.MouseLook end)
		if ok and typeof(look) == "Vector3" then curPitch, curYaw = CamState.DirectionToAngles(look) end
	end
	local dYaw = CamState.AngleDifference(yaw, curYaw)
	local dPitch = pitch - curPitch
	-- Frame-rate independent ease; the step is then capped so big swings take time.
	local s = math.max(flags["Smoothing"], 1)
	local alpha = s <= 1 and 1 or 1 - (1 - 1 / s) ^ (dt * 60)
	local stepYaw, stepPitch = dYaw * alpha, dPitch * alpha
	local maxStep = flags["Max Turn Speed"] * dt
	local len = math.sqrt(stepYaw * stepYaw + stepPitch * stepPitch)
	if len > maxStep then
		stepYaw, stepPitch = stepYaw / len * maxStep, stepPitch / len * maxStep
	end
	-- Same four fields the game's mouse handler moves.
	CamState.yaw = CamState.NormalizeAngle(CamState.yaw + stepYaw)
	CamState.pitch = math.clamp(CamState.pitch + stepPitch, -89, 89)
	CamState.inYaw = (CamState.inYaw or 0) + stepYaw
	CamState.inPitch = (CamState.inPitch or 0) + stepPitch
end

local function drawFov()
	local mouse = UserInputService:GetMouseLocation()
	-- Drawing properties reject nil, so coerce every Visible to a boolean.
	local active = flags["Aimbot"] == true
	fovCircle.Visible = active and flags["Show FOV"] == true
	fovCircle.Position = mouse
	fovCircle.Radius = flags["FOV Radius"]
	fovCircle.Color = flags["FOV Color"]
	local t = state.target
	local screen, onScreen
	if t then screen, onScreen = workspace.CurrentCamera:WorldToViewportPoint(t.pos) end
	targetLine.Visible = flags["Show Target Line"] == true and t ~= nil and onScreen == true
	if targetLine.Visible then
		targetLine.From = mouse
		targetLine.To = Vector2.new(screen.X, screen.Y)
		targetLine.Color = flags["Target Color"]
	end
end

local function on(flag)
	return not state.unloaded and flags[flag] == true
end

-- World settings restore to what the game had when they were turned on.
local saved = {}
local function override(key, inst, prop, active, value)
	if active then
		if saved[key] == nil then saved[key] = {inst, inst[prop]} end
		if inst[prop] ~= value then inst[prop] = value end
	elseif saved[key] ~= nil then
		pcall(function() inst[prop] = saved[key][2] end)
		saved[key] = nil
	end
end

local SCREEN_GUIS = {"ScreenFX", "BrainFlashes", "RcBlackout", "UnderFire"}
local function updateWorld()
	local full = on("Fullbright")
	override("Ambient", Lighting, "Ambient", full, Color3.new(1, 1, 1))
	override("OutdoorAmbient", Lighting, "OutdoorAmbient", full, Color3.new(1, 1, 1))
	override("Brightness", Lighting, "Brightness", full, 2)
	override("GlobalShadows", Lighting, "GlobalShadows", full, false)
	override("ClockTime", Lighting, "ClockTime", on("Custom Time"), flags["Clock Time"])
	override("FogEnd", Lighting, "FogEnd", on("No Fog"), 1e6)
	override("FogStart", Lighting, "FogStart", on("No Fog"), 1e6)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then override("Density", atmosphere, "Density", on("No Fog"), 0) end
	for _, name in ipairs(SCREEN_GUIS) do
		local gui = LocalPlayer.PlayerGui:FindFirstChild(name)
		if gui then override("gui" .. name, gui, "Enabled", on("No Screen Effects"), false) end
	end
	for _, effect in ipairs(Lighting:GetChildren()) do
		if effect:IsA("BlurEffect") or effect:IsA("ColorCorrectionEffect") then
			override("fx" .. effect:GetDebugId(), effect, "Enabled", on("No Screen Effects"), false)
		end
	end
end

local gunSeen = {}
local function gunAlerts()
	local myRoot = rootOf(LocalPlayer.Character)
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local gun = player ~= LocalPlayer and char and char:GetAttribute("RcGunHold")
		local root = rootOf(char)
		if flags["Gun Draw Alerts"] and gun and gunSeen[player] ~= gun and myRoot and root and isAlive(char)
			and (root.Position - myRoot.Position).Magnitude <= flags["Alert Range"] then
			library:SendNotification(3, string.format("%s drew a %s (%dm)", player.Name, gun, (root.Position - myRoot.Position).Magnitude))
		end
		gunSeen[player] = gun
	end
end

-- XHlib re-measures a label on every Text write, so skip writes that change nothing.
local function setLabel(label, text)
	if label.main and label.main.Text ~= text then label.Text = text end
end

local function updateInfo()
	local mode = workspace:GetAttribute("RoundMode")
	setLabel(labels.mode, "Mode: " .. (mode and ((MODE_NAME[mode] or mode) .. (MODE_BLURB[mode] and (" (" .. MODE_BLURB[mode] .. ")") or "")) or "-"))
	setLabel(labels.state, "State: " .. tostring(workspace:GetAttribute("RoundState") or "-"))
	setLabel(labels.map, "Map: " .. tostring(workspace:GetAttribute("MapName") or "-"))
	local endsAt = workspace:GetAttribute("RoundEndsAt")
	local left = endsAt and math.max(0, endsAt - workspace:GetServerTimeNow())
	setLabel(labels.time, "Time left: " .. (left and string.format("%d:%02d", left // 60, left % 60) or "-"))
	local role = myRole()
	setLabel(labels.role, "Role: " .. (role and role.name ~= "" and role.name or "-") .. " / " .. tostring(LocalPlayer:GetAttribute("Profession") or "-"))
	local allies, spectating = 0, 0
	for _ in pairs(state.teammates) do allies += 1 end
	local armed, suspects = {}, {}
	local myRoot = rootOf(LocalPlayer.Character)
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("Spectating") then spectating += 1 end
		local char = player.Character
		local root = rootOf(char)
		if player ~= LocalPlayer and root and isAlive(char) then
			local d = myRoot and (root.Position - myRoot.Position).Magnitude or 0
			local l = loadoutText(char)
			if l ~= "" then table.insert(armed, {d = d, text = string.format("%s (%dm): %s", player.Name, d, l)}) end
			if isSuspect(player, char) then table.insert(suspects, player.Name) end
		end
	end
	table.sort(armed, function(a, b) return a.d < b.d end)
	local lines = {}
	for i = 1, math.min(#armed, 8) do lines[i] = armed[i].text end
	setLabel(labels.allies, "Allies: " .. allies)
	setLabel(labels.spectators, "Spectating: " .. spectating)
	setLabel(labels.threats, #lines > 0 and table.concat(lines, "\n") or "Nobody armed")
	setLabel(labels.suspects, #suspects > 0 and ("Suspects: " .. table.concat(suspects, ", ")) or "No suspects")
end

-- Everything below runs from load-time connections: menu callbacks run with reduced capabilities.

-- The server sends every item up front as {id, name, model, searched (0 = yes), size, searchTime}.
-- It rejects a Search sent before that item's time has passed (measured live), so Auto Search
-- holds the game's own slots one at a time and lets ItemClient send Search itself.
local LootAction = ReplicatedStorage:WaitForChild("LootAction")

-- Each real slot has a RenderStepped closure in ItemClient whose upvalues hold the item tuple, the
-- hold table {over, down, lock} and the "searched" boolean (its only boolean upvalue). Decoys have none.
local getUpvalues, getUpvalue = debug.getupvalues or getupvalues, debug.getupvalue or getupvalue
local function lootSlots()
	local slots = {}
	for _, c in ipairs(getconnections(RunService.RenderStepped)) do
		local f = c.Function
		if f and (debug.info(f, "s") or ""):find("ItemClient", 1, true) then
			local item, hold, boolIndex
			for i, u in pairs(getUpvalues(f)) do
				if type(u) == "table" and u.over ~= nil and u.down ~= nil and u.lock ~= nil then hold = u
				elseif type(u) == "table" and type(u[1]) == "number" and type(u[2]) == "string" then item = u
				elseif type(u) == "boolean" then boolIndex = i end
			end
			if item and hold and boolIndex then
				table.insert(slots, {fn = f, item = item, hold = hold, boolIndex = boolIndex})
			end
		end
	end
	return slots
end

local searchRun = 0
local function autoSearch(container)
	searchRun += 1
	local run = searchRun
	task.wait(0.1) -- let ItemClient build the board first
	-- ItemClient sets LootMenuOpen on the game's shared table; the executor's shared is a different one.
	local ok, gameShared = pcall(function() return getrenv().shared end)
	gameShared = ok and gameShared or shared
	local function alive() return run == searchRun and not state.unloaded and gameShared.LootMenuOpen and flags["Auto Search"] end
	while alive() do
		local slot
		for _, s in ipairs(lootSlots()) do
			if not getUpvalue(s.fn, s.boolIndex) then slot = s break end
		end
		if not slot then return end
		local started = os.clock()
		while alive() and not getUpvalue(slot.fn, slot.boolIndex) and os.clock() - started < 6 do
			slot.hold.over, slot.hold.down = true, true
			RunService.RenderStepped:Wait()
		end
		-- ItemClient sets lock so the release click is not a Take; clear it so the next click takes.
		slot.hold.over, slot.hold.down, slot.hold.lock, slot.hold.start = false, false, false, nil
		task.wait(0.05)
	end
end

connect(LootAction.OnClientEvent, function(kind, container, items)
	if kind ~= "Contents" or type(items) ~= "table" then return end
	if flags["Auto Search"] then task.spawn(function() pcall(autoSearch, container) end) end
	if not flags["Loot Preview"] then return end
	local names = {}
	for _, item in ipairs(items) do
		local searched = item[4] == 0
		table.insert(names, string.format("%s (%s)", tostring(item[2]), searched and "searched" or string.format("%.1fs", tonumber(item[6]) or 0)))
	end
	library:SendNotification(6, #names > 0 and ("Inside: " .. table.concat(names, ", ")) or "Nothing inside")
end)

connect(RoundRemote.OnClientEvent, function(kind, data)
	if kind == "Teammates" then
		state.teammates = {}
		for _, id in ipairs(type(data) == "table" and data or {}) do state.teammates[id] = true end
	elseif kind == "Cleanup" or kind == "End" then
		state.teammates = {}
		state.role = nil
	elseif kind == "Intro" and type(data) == "table" then
		state.role = parseRole(data.role, data.mode)
		if flags["Round Alerts"] then
			library:SendNotification(6, string.format("%s: %s", MODE_NAME[data.mode] or tostring(data.mode or "Round"), tostring(data.role or "role unknown")))
		end
	end
end)

connect(Players.PlayerRemoving, function(player)
	dropEsp(player)
	state.kinds[player] = nil
	gunSeen[player] = nil
end)

-- Labels get their Text setter in Init; writing Text earlier would shadow it.
library:Init()

-- Before the game's camera reads CamState this frame.
RunService:BindToRenderStep("RCityAim", Enum.RenderPriority.Camera.Value - 5, function(dt)
	local aiming = flags["Aimbot"] and flags["Aimbot Key"]
	state.target = (aiming or flags["Show Target Line"]) and findTarget() or nil
	applyAimbot(dt)
	drawFov()
end)

RunService:BindToRenderStep("RCityFov", Enum.RenderPriority.Last.Value, function()
	if flags["Custom FOV"] then workspace.CurrentCamera.FieldOfView = flags["Field Of View"] end
end)

-- After every camera bind (shake, recoil, FOV), so projections match the rendered frame.
RunService:BindToRenderStep("RCityDraw", Enum.RenderPriority.Last.Value + 2, placeDrawings)

local espAcc, slowAcc = 0, 0
connect(RunService.RenderStepped, function(dt)
	espAcc += dt
	slowAcc += dt
	if espAcc >= 1 / 30 then
		espAcc = 0
		updateEsp()
	end
	if state.action then
		local action = state.action
		state.action = nil
		task.spawn(runAction, action)
	end
	if slowAcc >= 0.25 then
		slowAcc = 0
		updateItems()
		updateInfo()
		updateWorld()
		gunAlerts()
	end
end)

library:AddCleanup(function()
	state.unloaded = true
	for _, c in ipairs(connections) do c:Disconnect() end
	RunService:UnbindFromRenderStep("RCityAim")
	RunService:UnbindFromRenderStep("RCityFov")
	RunService:UnbindFromRenderStep("RCityDraw")
	updateWorld()
	for player in pairs(esp) do dropEsp(player) end
	fovCircle:Remove()
	targetLine:Remove()
	container:Destroy()
end)
