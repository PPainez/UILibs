-- Jailbreak menu (XHlib base) by PPainez | v11
local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHlib.lua"))()

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Lighting   = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local RS         = game:GetService("ReplicatedStorage")
local VU         = game:GetService("VirtualUser")
local lp    = Players.LocalPlayer
local flags = library.flags

local function notify(msg) library:SendNotification(4, msg) end
local function char() return lp.Character end
local function hum()  local c = char(); return c and c:FindFirstChildOfClass("Humanoid") end
local function root() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end

-- Jailbreak has no VehicleSeat: the driver is welded in, so the car's Engine becomes HRP.AssemblyRootPart.
local function inVehicle() local c = char(); return c ~= nil and c:GetAttribute("InVehicle") == true end
local function vehRoot()
	local r = root()
	if not r or not inVehicle() then return end
	local arp = r.AssemblyRootPart
	if arp ~= r then return arp end
end
local function vehModel() local e = vehRoot(); return e and e:FindFirstAncestorWhichIsA("Model") end

local function commas(n)
	return (tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

----------------------------------------------------------------- TELEPORT
local function tpTo(pos)
	local r = root()
	if not r then notify("You have no character right now") return end
	local from, dest = r.Position, pos + Vector3.new(0, 6, 0)
	pcall(lp.RequestStreamAroundAsync, lp, dest, 3)
	r = root()
	if not r then return end
	r.CFrame = CFrame.new(dest)
	task.delay(1.5, function()
		local now = root()
		if now and (now.Position - from).Magnitude < (now.Position - dest).Magnitude then
			notify("The server pulled you back. Jailbreak blocks this teleport.")
		end
	end)
end

----------------------------------------------------------------- CHARACTER
local savedWalk, savedJump, savedUseJP
-- Stepped, not Heartbeat: the game rewrites WalkSpeed every frame, so ours must land last before physics.
library:AddConnection(RunService.Stepped, function()
	local h = hum()
	if not h then return end
	if flags.ws_on then h.WalkSpeed = flags.ws_val end
	if flags.jp_on then h.UseJumpPower = true; h.JumpPower = flags.jp_val end
end)
local function walkToggled(on)
	local h = hum()
	if on then savedWalk = savedWalk or h and h.WalkSpeed or 16 return end
	if h and savedWalk then h.WalkSpeed = savedWalk end
	savedWalk = nil
end
local function jumpToggled(on)
	local h = hum()
	if on then
		if not savedJump then savedJump, savedUseJP = h and h.JumpPower or 50, not h or h.UseJumpPower end
		return
	end
	if h and savedJump then h.JumpPower, h.UseJumpPower = savedJump, savedUseJP end
	savedJump = nil
end

-- Remembers exactly which parts it changed, so turning off (or leaving the car) puts collisions back.
local function noclipper(flag, getModel)
	local model, changed = nil, {}
	local function restore()
		for part in pairs(changed) do part.CanCollide = true end
		table.clear(changed)
		model = nil
	end
	library:AddCleanup(restore)
	library:AddConnection(RunService.Stepped, function()
		local m = flags[flag] and getModel() or nil
		if m ~= model then restore(); model = m end
		if not m then return end
		for _, p in ipairs(m:GetDescendants()) do
			if p:IsA("BasePart") and p.CanCollide then changed[p] = true; p.CanCollide = false end
		end
	end)
end
noclipper("noclip", char)
noclipper("vnoclip", vehModel)

library:AddConnection(UIS.JumpRequest, function()
	local h = flags.infjump and hum()
	if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
end)

----------------------------------------------------------------- FLY (foot + vehicle share one loop)
local function moveDir()
	if UIS:GetFocusedTextBox() then return Vector3.zero end
	local cf, dir = workspace.CurrentCamera.CFrame, Vector3.zero
	if UIS:IsKeyDown(Enum.KeyCode.W) then dir += cf.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.S) then dir -= cf.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.D) then dir += cf.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.A) then dir -= cf.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.Space) then dir += Vector3.yAxis end
	if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir -= Vector3.yAxis end
	return dir.Magnitude > 0 and dir.Unit or Vector3.zero
end
-- Movers follow the live part each frame, so flight survives respawns and entering/leaving a car.
local function flyer(flag, speedFlag, getPart)
	local bv, bg
	local function stop()
		if bv then bv:Destroy(); bg:Destroy(); bv, bg = nil, nil end
	end
	library:AddCleanup(stop)
	library:AddConnection(RunService.RenderStepped, function()
		local part = flags[flag] and getPart() or nil
		if bv and bv.Parent ~= part then stop() end
		if not part then return end
		if not bv then
			bv = Instance.new("BodyVelocity"); bv.MaxForce = Vector3.one * 9e9
			bg = Instance.new("BodyGyro"); bg.MaxTorque = Vector3.one * 9e9; bg.P = 9e4
			bv.Parent, bg.Parent = part, part
		end
		bv.Velocity = moveDir() * flags[speedFlag]
		bg.CFrame = workspace.CurrentCamera.CFrame
	end)
end
flyer("fly", "fly_speed", function() return not inVehicle() and root() or nil end)
flyer("vfly", "vfly_speed", vehRoot)

----------------------------------------------------------------- VEHICLE BOOST
local boost
local function stopBoost() if boost then boost:Destroy(); boost = nil end end
library:AddCleanup(stopBoost)
library:AddConnection(RunService.Heartbeat, function()
	local r = flags.vboost and not flags.vfly and not UIS:GetFocusedTextBox() and vehRoot()
	local fwd  = UIS:IsKeyDown(Enum.KeyCode.W) or UIS:IsKeyDown(Enum.KeyCode.Up)
	local back = UIS:IsKeyDown(Enum.KeyCode.S) or UIS:IsKeyDown(Enum.KeyCode.Down)
	if not r or fwd == back then stopBoost() return end
	if boost and boost.Parent ~= r then stopBoost() end
	if not boost then
		-- MaxForce Y = 0 keeps gravity.
		boost = Instance.new("BodyVelocity"); boost.MaxForce = Vector3.new(1e7, 0, 1e7); boost.P = 1e4; boost.Parent = r
	end
	local flat = r.CFrame.LookVector * Vector3.new(1, 0, 1)
	boost.Velocity = (flat.Magnitude > 0 and flat.Unit or Vector3.zero) * flags.vboost_speed * (fwd and 1 or -1)
end)

----------------------------------------------------------------- FAST INTERACT
-- Every E prompt in the game is an entry in UI.CircleAction.Specs; Duration is its hold time.
local FAST = 0.01 -- not 0: the game divides by Duration
local holdTimes = setmetatable({}, {__mode = "k"})
local specsOk, specs = pcall(function() return require(RS.Module.UI).CircleAction.Specs end)
local function restoreHolds()
	for spec, d in pairs(holdTimes) do if spec.Duration == FAST then spec.Duration = d end end
	table.clear(holdTimes)
end
local function speedUpHolds()
	for _, spec in pairs(specs) do
		if spec.Timed and type(spec.Duration) == "number" and spec.Duration > FAST then
			holdTimes[spec] = spec.Duration
			spec.Duration = FAST
		end
	end
end
library:AddCleanup(restoreHolds)

----------------------------------------------------------------- AIMBOT
local function sameSide(pl)
	local a, b = lp.Team and lp.Team.Name, pl.Team and pl.Team.Name
	return (a == "Police") == (b == "Police") -- prisoners and criminals are one side
end
local function visible(part)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {char(), part.Parent, vehModel()}
	params.RespectCanCollide = true
	local origin = workspace.CurrentCamera.CFrame.Position
	return workspace:Raycast(origin, part.Position - origin, params) == nil
end
local function targetPart(pl)
	local c = pl.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then return end
	if flags.aim_team and sameSide(pl) then return end
	local part = flags.aim_head and c:FindFirstChild("Head") or c:FindFirstChild("HumanoidRootPart")
	if part and (not flags.aim_wall or visible(part)) then return part end
end
local function pickTarget()
	local cam, mouse = workspace.CurrentCamera, UIS:GetMouseLocation()
	local best, bestDist = nil, flags.aim_fov
	for _, pl in ipairs(Players:GetPlayers()) do
		local head = pl ~= lp and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if head then
			local sp, on = cam:WorldToViewportPoint(head.Position)
			local d = (Vector2.new(sp.X, sp.Y) - mouse).Magnitude
			if on and d <= bestDist and targetPart(pl) then best, bestDist = pl, d end
		end
	end
	return best
end
-- Guns shoot where the MOUSE ray lands, not the screen centre. Returns the roll-free pitch/yaw that
-- turns camera-space direction l onto world direction d.
local function aimAngles(l, d)
	local a = math.sqrt(l.Y * l.Y + l.Z * l.Z)
	local pitch = math.atan2(-l.Z, l.Y) - math.acos(math.clamp(d.Y / a, -1, 1))
	local z = l.Y * math.sin(pitch) + l.Z * math.cos(pitch)
	return pitch, math.atan2(d.X, d.Z) - math.atan2(l.X, z)
end
local locked
local AIM_STEP = "JBMenuAim"
pcall(RunService.UnbindFromRenderStep, RunService, AIM_STEP)
RunService:BindToRenderStep(AIM_STEP, Enum.RenderPriority.Camera.Value + 1, function(dt)
	if not flags.aimbot or not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then locked = nil return end
	local part = locked and targetPart(locked)
	if not part then
		locked = pickTarget()
		part = locked and targetPart(locked)
		if not part then return end
	end
	local cam, mouse = workspace.CurrentCamera, UIS:GetMouseLocation()
	local cf = cam.CFrame
	local ray = cf:VectorToObjectSpace(cam:ViewportPointToRay(mouse.X, mouse.Y).Direction)
	local pitch, yaw = aimAngles(ray, (part.Position - cf.Position).Unit)
	local nowPitch, nowYaw = cf:ToOrientation()
	local s = flags.aim_smooth
	local k = s <= 1 and 1 or 1 - (1 - 1 / s) ^ (dt * 60)
	local turn = (yaw - nowYaw + math.pi) % (2 * math.pi) - math.pi
	cam.CFrame = CFrame.new(cf.Position) * CFrame.fromOrientation(nowPitch + (pitch - nowPitch) * k, nowYaw + turn * k, 0)
end)
library:AddCleanup(function() RunService:UnbindFromRenderStep(AIM_STEP) end)

----------------------------------------------------------------- ESP
-- Everything drawn lives in this one ScreenGui, so unloading can never leave ghosts behind.
local drawn = Instance.new("ScreenGui")
drawn.IgnoreGuiInset, drawn.ResetOnSpawn = true, false
drawn.Parent = gethui and gethui() or game:GetService("CoreGui")
library:AddCleanup(function() drawn:Destroy() end)

local ring = Instance.new("Frame")
ring.AnchorPoint, ring.BackgroundTransparency, ring.Visible = Vector2.new(0.5, 0.5), 1, false
ring.Parent = drawn
Instance.new("UICorner", ring).CornerRadius = UDim.new(1, 0)
local ringLine = Instance.new("UIStroke", ring)
ringLine.Color, ringLine.Transparency = Color3.new(1, 1, 1), 0.4
library:AddConnection(RunService.RenderStepped, function()
	ring.Visible = flags.aimbot == true and flags.aim_ring == true
	if not ring.Visible then return end
	local m = UIS:GetMouseLocation()
	ring.Position, ring.Size = UDim2.fromOffset(m.X, m.Y), UDim2.fromOffset(flags.aim_fov * 2, flags.aim_fov * 2)
end)

local function newTag(studsUp, linesUp)
	local gui = Instance.new("BillboardGui")
	gui.Size, gui.AlwaysOnTop = UDim2.fromOffset(240, 32), true
	gui.StudsOffsetWorldSpace, gui.SizeOffset = Vector3.new(0, studsUp, 0), Vector2.new(0, linesUp)
	gui.MaxDistance = math.huge
	local text = Instance.new("TextLabel")
	text.Size, text.BackgroundTransparency = UDim2.fromScale(1, 1), 1
	text.Font, text.TextSize, text.TextStrokeTransparency = Enum.Font.GothamBold, 13, 0.3
	text.TextYAlignment = Enum.TextYAlignment.Bottom
	text.Parent = gui
	gui.Parent = drawn
	return gui, text
end
local function distanceTo(pos)
	local r = root()
	return commas(((r and r.Position or workspace.CurrentCamera.CFrame.Position) - pos).Magnitude) .. " studs"
end

local bountyOf, bountyRaw = {}, nil
local function readBounties()
	local v = RS:FindFirstChild("BountyData")
	if not v or v.Value == bountyRaw then return end
	bountyRaw = v.Value
	local ok, list = pcall(HttpService.JSONDecode, HttpService, bountyRaw)
	if not ok then return end
	table.clear(bountyOf)
	for _, e in pairs(list) do if e.UserId then bountyOf[e.UserId] = e.Bounty end end
end

local TEAM_COLORS = {Police = Color3.fromRGB(70, 150, 255), Criminal = Color3.fromRGB(255, 70, 70)}
local entries = {} -- [player] = {hl, gui, text, anchor}
local function dropEntry(pl)
	local e = entries[pl]
	if not e then return end
	entries[pl] = nil
	e.hl:Destroy(); e.gui:Destroy()
	if e.anchor then e.anchor:Destroy() end
end
local function drawPlayer(pl)
	local c = pl.Character
	if not c or not c.Parent then dropEntry(pl) return end
	local e = entries[pl]
	if not e then
		local hl = Instance.new("Highlight")
		hl.FillTransparency, hl.DepthMode = 0.6, Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = drawn
		local gui, text = newTag(3, 0.5)
		e = {hl = hl, gui = gui, text = text}
		entries[pl] = e
	end
	local part = c:FindFirstChild("HumanoidRootPart")
	local pos = part and part.Position or c:GetPivot().Position
	if not part then
		-- Body not streamed in: pin the tag to the last position the game gave us.
		if not e.anchor then e.anchor = Instance.new("Attachment"); e.anchor.Parent = workspace.Terrain end
		e.anchor.WorldPosition = pos
	end
	e.gui.Adornee, e.hl.Adornee = part or e.anchor, c
	local team = pl.Team and pl.Team.Name or "No team"
	local color = flags.esp_team and (TEAM_COLORS[team] or Color3.fromRGB(255, 170, 0)) or flags.esp_color
	e.hl.FillColor, e.hl.OutlineColor, e.text.TextColor3 = color, color, color
	local bounty = team ~= "Police" and bountyOf[pl.UserId]
	e.text.Text = pl.Name .. "\n" .. (bounty and "$" .. commas(bounty) .. "  " or "") .. distanceTo(pos)
end

-- Index = robbery id in ReplicatedStorage.RobberyState; marker = part in workspace RobberyMarkers.
local ROBBERIES = {
	{1, "Bank", "Bank"}, {2, "Jewelry Store", "Jewelry"}, {3, "Museum", "Museum"}, {4, "Power Plant", "PowerPlant"},
	{14, "Tomb", "Tomb"}, {15, "Casino", "Casino"}, {16, "Mansion", "Mansion"}, {17, "Oil Rig", "OilRig"},
	{18, "Dealership", "Dealership"}, {9, "Gas Station", "Gas"}, {10, "Donut Store", "Donut"}, {11, "Grocery Store", "Grocery"},
	{5, "Passenger Train", "TrainPassenger"}, {6, "Cargo Train", "TrainCargo"}, {7, "Cargo Ship", "CargoShip"},
	{8, "Cargo Plane", "CargoPlane"}, {12, "Money Truck", "MoneyTruck"},
}
local STATUS = {"OPEN", "BEING ROBBED", "closed"}
local markers
local function robberyMarker(name)
	if not markers or not markers.Parent then markers = workspace:FindFirstChild("RobberyMarkers", true) end
	return markers and markers:FindFirstChild(name)
end
local robTags, robButtons = {}, {}
local function drawRobbery(r)
	local id, name, markerName = r[1], r[2], r[3]
	local state = RS:FindFirstChild("RobberyState")
	local v = state and state:FindFirstChild(tostring(id))
	local status = v and STATUS[v.Value] or "unknown"
	local label = name .. "  [" .. status .. "]"
	if robButtons[id].title.Text ~= label then robButtons[id].title.Text = label end

	local marker = flags.rob_esp and v and v.Value < 3 and robberyMarker(markerName)
	local tag = robTags[id]
	if not marker then
		if tag then tag.gui:Destroy(); robTags[id] = nil end
		return
	end
	if not tag then
		local gui, text = newTag(0, 1.1) -- sits above the game's own robbery icon
		text.TextColor3 = Color3.fromRGB(90, 255, 140)
		tag = {gui = gui, text = text}
		robTags[id] = tag
	end
	tag.gui.Adornee = marker
	tag.text.Text = label .. "\n" .. distanceTo(marker.Position)
end

----------------------------------------------------------------- WORLD
local LIT = {Brightness = 2, ClockTime = 14, Ambient = Color3.fromRGB(180, 180, 180), OutdoorAmbient = Color3.fromRGB(180, 180, 180)}
local CLEAR = {FogStart = 1e6, FogEnd = 1e6}
local saved = {}
local function lightToggled(props, on)
	for prop in pairs(props) do
		if on then if saved[prop] == nil then saved[prop] = Lighting[prop] end
		elseif saved[prop] ~= nil then Lighting[prop] = saved[prop]; saved[prop] = nil end
	end
end
local function fogToggled(on)
	lightToggled(CLEAR, on)
	local air = Lighting:FindFirstChildOfClass("Atmosphere")
	if not air then return end
	if on then saved.Density = saved.Density or air.Density
	elseif saved.Density then air.Density = saved.Density; saved.Density = nil end
end
library:AddConnection(RunService.Heartbeat, function()
	if flags.fullbright then for prop, v in pairs(LIT) do Lighting[prop] = v end end
	if flags.nofog then
		for prop, v in pairs(CLEAR) do Lighting[prop] = v end
		local air = Lighting:FindFirstChildOfClass("Atmosphere")
		if air then air.Density = 0 end
	end
end)
library:AddConnection(lp.Idled, function()
	if flags.antiafk then VU:CaptureController(); VU:ClickButton2(Vector2.new()) end
end)

----------------------------------------------------------------- UI
-- `when` keeps a key free for the game: in cars F is the siren and G is taken too.
local function keybind(toggle, key, when)
	toggle:AddBind({text = toggle.text .. " Key", flag = toggle.flag .. "_key", key = key, callback = function()
		if not when or when() then toggle:SetState(not toggle.state) end
	end})
	return toggle
end

local main = library:AddTab("Main")
local c1, c2 = main:AddColumn(), main:AddColumn()

local move = c1:AddSection("Movement")
move:AddToggle({text = "WalkSpeed", flag = "ws_on", callback = walkToggled}):AddSlider({text = "Speed", flag = "ws_val", min = 16, max = 150, value = 16})
move:AddToggle({text = "JumpPower", flag = "jp_on", callback = jumpToggled}):AddSlider({text = "Power", flag = "jp_val", min = 50, max = 350, value = 50})
keybind(move:AddToggle({text = "Noclip", flag = "noclip"}), "N")
move:AddToggle({text = "Infinite Jump", flag = "infjump"})
keybind(move:AddToggle({text = "Fly", flag = "fly", tip = "On foot. WASD, Space up, Left Ctrl down"}), "F", function() return not inVehicle() end)
	:AddSlider({text = "Fly Speed", flag = "fly_speed", min = 20, max = 400, value = 90})

local vis = c1:AddSection("Visuals")
vis:AddToggle({text = "Player ESP", flag = "esp", tip = "Name, bounty and distance"})
vis:AddToggle({text = "Team Colors", flag = "esp_team", state = true})
vis:AddColor({text = "Custom Color", flag = "esp_color", color = Color3.fromRGB(0, 170, 255)})
vis:AddToggle({text = "Robbery ESP", flag = "rob_esp", tip = "Marks robberies that are open or being robbed"})
vis:AddToggle({text = "Fullbright", flag = "fullbright", callback = function(on) lightToggled(LIT, on) end})
vis:AddToggle({text = "No Fog", flag = "nofog", callback = fogToggled})

local misc = c1:AddSection("Misc")
misc:AddToggle({text = "Anti-AFK", flag = "antiafk", state = true})
misc:AddToggle({text = "Fast Interact (instant E)", flag = "fastint", callback = function(on)
	if not on then restoreHolds() elseif not specsOk then notify("Fast Interact can't read this game version's prompts") end
end})

local veh = c2:AddSection("Vehicle")
keybind(veh:AddToggle({text = "Vehicle Fly", flag = "vfly", tip = "While driving. WASD, Space up, Left Ctrl down"}), "B", inVehicle)
	:AddSlider({text = "V-Fly Speed", flag = "vfly_speed", min = 40, max = 600, value = 140})
veh:AddToggle({text = "Vehicle Noclip", flag = "vnoclip"})
veh:AddToggle({text = "Speed Boost (hold W)", flag = "vboost"}):AddSlider({text = "Boost Speed", flag = "vboost_speed", min = 60, max = 400, value = 160})
veh:AddButton({text = "TP to nearest vehicle", callback = function()
	local r, folder = root(), workspace:FindFirstChild("Vehicles", true)
	if inVehicle() then notify("You are already in a vehicle") return end
	local best, bestDist
	for _, v in ipairs(r and folder and folder:GetChildren() or {}) do
		if v:IsA("Model") then
			local pos = v:GetPivot().Position
			local d = (pos - r.Position).Magnitude
			if not bestDist or d < bestDist then best, bestDist = pos, d end
		end
	end
	if best then tpTo(best) else notify("No vehicle found") end
end})

local rob = c2:AddSection("Robbery TP")
for _, r in ipairs(ROBBERIES) do
	robButtons[r[1]] = rob:AddButton({text = r[2], callback = function()
		local marker = robberyMarker(r[3])
		if marker then tpTo(marker.Position) else notify(r[2] .. " is not on the map right now") end
	end})
end

local aim = library:AddTab("Aim"):AddColumn():AddSection("Aimbot (hold Right-Click)")
aim:AddToggle({text = "Aimbot", flag = "aimbot"})
aim:AddToggle({text = "Target Head", flag = "aim_head", state = true})
aim:AddToggle({text = "Team Check", flag = "aim_team", state = true, tip = "Prisoners and criminals count as one side"})
aim:AddToggle({text = "Wall Check", flag = "aim_wall"})
aim:AddToggle({text = "Show FOV Circle", flag = "aim_ring", state = true})
aim:AddSlider({text = "FOV", flag = "aim_fov", min = 20, max = 600, value = 140, suffix = " px"})
aim:AddSlider({text = "Smoothness", flag = "aim_smooth", min = 1, max = 20, value = 5})
aim:AddLabel("1 = instant snap, higher = smoother")

local psec = library:AddTab("Players"):AddColumn():AddSection("Teleport to player")
local plist = psec:AddList({text = "Player", flag = "tp_target", values = {}, max = 8})
psec:AddButton({text = "Teleport", callback = function()
	local target = Players:FindFirstChild(flags.tp_target or "")
	local c = target and target.Character
	if c then tpTo(c:GetPivot().Position) else notify("Pick a player who has a character") end
end})

library:Init()

-- Remembers settings between runs in its own config, so shared configs like "def" are never overwritten.
local AUTOSAVE = "jailbreak"
library:LoadConfig(AUTOSAVE)
for _, flag in ipairs({"noclip", "fly", "vfly", "vnoclip"}) do library.options[flag]:SetState(false) end
local function settingsNow()
	local out = {}
	for flag, o in pairs(library.options) do
		if not o.skipflag then
			table.insert(out, table.concat({tostring(flag), tostring(o.state), tostring(o.value), tostring(o.color), tostring(o.key)}, "|"))
		end
	end
	table.sort(out)
	return table.concat(out, "\n")
end
local lastSaved
local function autosave()
	local now = settingsNow()
	if now == lastSaved then return end
	lastSaved = now
	local selected = library.flags["Config List"]
	library:SaveConfig(AUTOSAVE)
	library:RefreshConfigList(selected) -- saving selects our config in Settings; put the user's pick back
end

----------------------------------------------------------------- LOOPS (after Init: they touch live UI)
local function refreshPlayers()
	for _, name in ipairs(table.clone(plist.values)) do
		if not Players:FindFirstChild(name) then plist:RemoveValue(name) end
	end
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= lp and not plist.labels[pl.Name] then plist:AddValue(pl.Name) end
	end
end
refreshPlayers()
library:AddConnection(Players.PlayerAdded, refreshPlayers)
library:AddConnection(Players.PlayerRemoving, function(pl)
	dropEntry(pl)
	task.defer(refreshPlayers)
end)

-- One player or robbery failing must not freeze the rest, so each draw is isolated.
local warned = {}
local function try(fn, arg)
	local ok, err = pcall(fn, arg)
	if not ok and not warned[err] then warned[err] = true; warn("[JBMENU] " .. tostring(err)) end
end
task.spawn(function()
	while not library.unloaded do
		if flags.esp then
			try(readBounties)
			for _, pl in ipairs(Players:GetPlayers()) do if pl ~= lp then try(drawPlayer, pl) end end
			for pl in pairs(entries) do if not pl.Parent then dropEntry(pl) end end
		else
			for pl in pairs(entries) do dropEntry(pl) end
		end
		for _, r in ipairs(ROBBERIES) do try(drawRobbery, r) end
		if flags.fastint and specsOk then try(speedUpHolds) end
		task.wait(0.1)
	end
end)
library:AddCleanup(function() for pl in pairs(entries) do dropEntry(pl) end end)
task.spawn(function()
	while not library.unloaded do
		try(autosave)
		task.wait(2)
	end
end)

notify("Jailbreak v11 loaded")
print("[JBMENU] v11 loaded")
