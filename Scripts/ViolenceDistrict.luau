-- xanhub | Violence District | Release 1.3.0
-- Anti-cheat notes (place 93978595733734, read 2026-12-11):
--  * No client scanner was found (nothing reads LogService, hooks functions or checks CoreGui), but the
--    server polices movement: characters carry AC_MovementGraceUntil / AC_StrictAllowedSpeedUntil /
--    AC_ServerAnchor and a "Speed" attribute, and FlingReport sends the killer's recent motion to the
--    server when horizontal speed passes 60 or the camera strays 100 studs. So: no noclip, teleports,
--    WalkSpeed writes or remote calls. Speed Boost is a small per-frame nudge, capped at 8%.
--  * Skill checks are decided on the client: the Skillcheck-gen / Skillcheck-player InputBegan handler
--    reads Line.Rotation against Goal.Rotation (great = goal+102..116, good = ..159) and reports it.
--    Potassium hides game connection functions, so Auto Skill Check presses your bound key with
--    keypress (an OS-level press: reaches Roblox with gameProcessed=false, creates no
--    VirtualInputManager). Only while the Roblox window is focused.
--  * An uncaught error from injected code can reach the console, so every callback is pcalled.

local libChunk = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/04482d59fda10b940c88e679921719d4fc85c934/XHlib.lua"))
local mute = function() end
setfenv(libChunk, setmetatable({print = mute, warn = mute}, {__index = getfenv(1)}))
local library = libChunk()
library:SetTitle("Violence District")
pcall(function()
	if not isfolder("XHlib") then makefolder("XHlib") end
	if not isfolder("XHlib/ViolenceDistrict") then makefolder("XHlib/ViolenceDistrict") end
	library.foldername = "XHlib/ViolenceDistrict"
end)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local LocalPlayer = Players.LocalPlayer
local flags = library.flags

local connections = {}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local speedToggle
do
	local main = library:AddTab("Main")
	local left, right = main:AddColumn(), main:AddColumn()

	local sc = left:AddSection("Skill Checks")
	sc:AddToggle({text = "Auto Skill Check", tip = "Hits generator, healing and bear trap escape skill checks for you"})
	sc:AddSlider({text = "Perfect Chance", min = 0, max = 100, value = 85, suffix = "%", tip = "How often it lands a great; the rest land a good. 100% every time stands out"})

	local pal = left:AddSection("Pallets")
	pal:AddToggle({text = "Auto Pallet", tip = "While you stand at a pallet, drops it when the killer is about to be under it"})
	pal:AddSlider({text = "Drop Lead", min = 0.1, max = 0.6, value = 0.3, float = 0.05, suffix = "s", tip = "How far ahead to predict the killer. Raise if the killer gets past before it lands"})
	pal:AddSlider({text = "Stun Margin", min = 0, max = 3, value = 1, float = 0.5, suffix = " studs", tip = "Extra room around the pallet's stun box"})

	local bt = left:AddSection("Bear Traps")
	bt:AddToggle({text = "Avoid Bear Traps", tip = "Steers you around armed bear traps while you move"})
	bt:AddSlider({text = "Trap Margin", min = 0, max = 3, value = 1, float = 0.5, suffix = " studs", tip = "Extra room kept from the trap's trigger radius"})

	local fl = right:AddSection("Flashlight")
	fl:AddToggle({text = "Flashlight Aimbot", tip = "While you hold the flashlight button, keeps the beam on the killer's face"})
	fl:AddSlider({text = "Aim Smoothing", min = 1, max = 10, value = 2, float = 0.5, tip = "1 snaps instantly; higher turns slower and looks more human"})

	local mv = right:AddSection("Movement")
	speedToggle = mv:AddToggle({text = "Speed Boost", tip = "Only during a round. Pauses during actions and turns itself off if the server pulls you back"})
	mv:AddSlider({text = "Boost", min = 1, max = 8, value = 5, suffix = "%"})

	local killerTab = library:AddTab("Killer")
	local kl = killerTab:AddColumn()
	local att = kl:AddSection("Attacks")
	att:AddToggle({text = "Swing Aim", tip = "While you hold attack, turns you onto the nearest survivor in front of you"})
	att:AddSlider({text = "Swing Aim Smoothing", min = 1, max = 10, value = 3, float = 0.5, tip = "1 snaps instantly; higher turns slower and looks more human"})
	att:AddSlider({text = "Aim Range", min = 6, max = 25, value = 14, suffix = " studs"})
	att:AddSlider({text = "Aim FOV", min = 20, max = 180, value = 90, suffix = " deg", tip = "Only survivors within this cone in front of you"})
	att:AddToggle({text = "Auto Swing", tip = "Swings when a standing survivor is in range and in front of you"})
	att:AddSlider({text = "Swing Range", min = 3, max = 12, value = 6, float = 0.5, suffix = " studs", tip = "Lower if it swings and misses; raise if it waits too long"})

	local visuals = library:AddTab("Visuals")
	local vl, vr = visuals:AddColumn(), visuals:AddColumn()
	local esp = vl:AddSection("Players")
	esp:AddToggle({text = "Player ESP"})
	esp:AddToggle({text = "Chams", state = true, tip = "Outlines players through walls"})
	esp:AddToggle({text = "Show Distance", state = true})
	esp:AddColor({text = "Killer Color", color = Color3.fromRGB(235, 50, 50)})
	esp:AddColor({text = "Survivor Color", color = Color3.fromRGB(80, 230, 120)})
	esp:AddColor({text = "Downed Color", color = Color3.fromRGB(255, 150, 40)})

	local world = vr:AddSection("Objects")
	world:AddToggle({text = "Generators"}):AddColor({text = "Generator Color", color = Color3.fromRGB(255, 230, 90)})
	world:AddToggle({text = "Hide Finished Gens", state = true})
	world:AddToggle({text = "Exit Gates"}):AddColor({text = "Exit Color", color = Color3.fromRGB(90, 200, 255)})
	world:AddToggle({text = "Hooks"}):AddColor({text = "Hook Color", color = Color3.fromRGB(200, 120, 255)})
	world:AddToggle({text = "Pallet Chams", tip = "Outlines pallets that aren't broken"}):AddColor({text = "Pallet Color", color = Color3.fromRGB(255, 170, 60)})
	world:AddToggle({text = "Bear Trap Chams", tip = "Outlines armed bear traps"}):AddColor({text = "Bear Trap Color", color = Color3.fromRGB(255, 60, 120)})
	world:AddSlider({text = "Text Size", min = 10, max = 20, value = 13})
end

local function inRound()
	local team = LocalPlayer.Team
	return team ~= nil and (team.Name == "Survivors" or team.Name == "Killer")
end

------------------------------------------------------------------ Auto Skill Check
local check = {visible = false, goal = nil, target = nil, fired = false}

-- Windows virtual-key codes for the binds the settings menu offers most; letters map to themselves.
local VK = {Space = 0x20, LeftShift = 0xA0, RightShift = 0xA1, LeftControl = 0xA2, RightControl = 0xA3, LeftAlt = 0xA4, RightAlt = 0xA5}

-- Presses one of the player's binds (attribute kb_<action>, e.g. kb_skillcheck) for 30-60 ms.
local function pressBind(action)
	if isrbxactive and not isrbxactive() then return end
	local raw = tostring(LocalPlayer:GetAttribute("kb_" .. action) or "Space")
	local hold = 0.03 + math.random() * 0.03
	if raw == "MouseButton1" then
		mouse1press() task.wait(hold) mouse1release()
	elseif raw == "MouseButton2" then
		mouse2press() task.wait(hold) mouse2release()
	else
		local vk = VK[raw] or (#raw == 1 and raw:match("%w") and raw:upper():byte())
		if not vk then return end
		keypress(vk) task.wait(hold) keyrelease(vk)
	end
end

-- great zone goal+102..116 (aim near its middle); good zone from 116 to goodEnd
local function pickTarget(goal, goodEnd, perfectOnly)
	if perfectOnly or math.random(1, 100) <= flags["Perfect Chance"] then
		return goal + 107 + math.random() * 4
	end
	return goal + 120 + math.random() * (goodEnd - 124)
end

-- Degrees the needle moves between our press and the game seeing it; learnt from each press.
local lag = 6

-- Generator/heal checks use Goal (good up to +159). Bear trap escapes (TrapClient) use TrapGoal
-- (good only up to +140) or TrapPerfect (only a great counts, anything else cancels the escape).
local function checkParts()
	local gui = LocalPlayer.PlayerGui:FindFirstChild("SkillCheckPromptGui")
	local frame = gui and gui:FindFirstChild("Check")
	if not frame then return end
	local line = frame:FindFirstChild("Line")
	local trapPerfect, trapGoal = frame:FindFirstChild("TrapPerfect"), frame:FindFirstChild("TrapGoal")
	if trapPerfect and trapPerfect.Visible then return frame, line, trapPerfect, 116, true end
	if trapGoal and trapGoal.Visible then return frame, line, trapGoal, 140, false end
	return frame, line, frame:FindFirstChild("Goal"), 159, false
end

local function skillStep()
	if not flags["Auto Skill Check"] then return end
	local frame, line, goal, goodEnd, perfectOnly = checkParts()
	if not (frame and frame.Visible and line and goal) then
		check.visible = false
		return
	end
	-- a new check, King's Scourge moving the zone, or the next check of a trap escape
	if not check.visible or goal ~= check.goalPart or goal.Rotation ~= check.goal then
		check.visible, check.goalPart, check.goal, check.fired = true, goal, goal.Rotation, false
		check.target = pickTarget(goal.Rotation, goodEnd, perfectOnly)
	end
	if check.fired then return end
	local rot = line.Rotation
	if rot + lag >= check.target and rot <= goal.Rotation + goodEnd then
		check.fired, check.pressRot = true, rot
		task.spawn(pcall, pressBind, "skillcheck")
	end
end
connect(RunService.RenderStepped, function() pcall(skillStep) end)

connect(UserInputService.InputBegan, function(input)
	pcall(function()
		if not check.pressRot then return end
		local raw = tostring(LocalPlayer:GetAttribute("kb_skillcheck") or "Space")
		if input.KeyCode.Name ~= raw and input.UserInputType.Name ~= raw then return end
		local _, line = checkParts()
		local moved = line and line.Rotation - check.pressRot
		check.pressRot = nil
		if moved and moved >= 0 and moved < 30 then
			lag = math.clamp(lag * 0.6 + moved * 0.4, 0, 20)
		end
	end)
end)

------------------------------------------------------------------ Auto Pallet
-- The game shows pcprompts.Frame.PalletDropPromptGui while you can drop a pallet and drops it on your
-- kb_droppallet press. The stun itself is judged by the server; the pallet's hitbox part
-- (about 5 x 7 x 7) stands in for the stun box. We predict the killer "Drop Lead" seconds ahead and
-- press when that point (or the killer now) is inside the box.
local palletCooldown = 0
local killerVel = Vector3.zero

local function killerRoot()
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Team and p.Team.Name == "Killer" then
			local ch = p.Character
			return ch and ch:FindFirstChild("HumanoidRootPart")
		end
	end
end

-- Maps keep their objects in different places (Generators / Gens, Pallets / pallets, Hooks folder or
-- loose Hook models, Gate models or Exit1/Exit2 folders), so the whole map is indexed by model name
-- and rebuilt when the map changes, or every 10 s for things the server adds mid-round.
local index = {map = nil, at = 0}
local function mapItems(kind)
	local map = workspace:FindFirstChild("Map")
	if not map then return {} end
	if index.map ~= map or os.clock() - index.at > 10 then
		local found = {map = map, at = os.clock(), gen = {}, pallet = {}, hook = {}, exit = {}}
		for _, d in ipairs(map:GetDescendants()) do
			if d:IsA("Model") then
				local n = d.Name
				if n == "Generator" then table.insert(found.gen, d)
				elseif n == "Newpallet" then table.insert(found.pallet, d)
				elseif n == "Hook" then table.insert(found.hook, d)
				elseif n == "ExitLever" then table.insert(found.exit, d) end
			end
		end
		index = found
	end
	return index[kind]
end

local function nearestPalletBox(origin)
	local best, bestDist = nil, 12
	for _, pallet in ipairs(mapItems("pallet")) do
		local box = pallet:FindFirstChild("hitbox")
		local state = pallet:GetAttribute("PalletState")
		if box and (state == nil or state == "Upright") then
			local d = (box.Position - origin).Magnitude
			if d < bestDist then best, bestDist = box, d end
		end
	end
	return best
end

local function inBox(box, point, margin)
	local p = box.CFrame:PointToObjectSpace(point)
	local half = box.Size / 2
	-- height is generous: only the floor plan matters for a standing killer
	return math.abs(p.X) <= half.X + margin and math.abs(p.Z) <= half.Z + margin and math.abs(p.Y) <= half.Y + 4
end

local function palletStep()
	if not flags["Auto Pallet"] or os.clock() < palletCooldown then return end
	if not (LocalPlayer.Team and LocalPlayer.Team.Name == "Survivors") then return end
	local frame = LocalPlayer.PlayerGui:FindFirstChild("pcprompts")
	frame = frame and frame:FindFirstChild("Frame")
	local prompt = frame and frame:FindFirstChild("PalletDropPromptGui")
	if not (prompt and prompt.Visible) then return end
	local me = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	local killer = killerRoot()
	if not (me and killer) then return end
	local box = nearestPalletBox(me.Position)
	if not box then return end
	local ahead = killer.Position + killerVel * flags["Drop Lead"]
	local margin = flags["Stun Margin"]
	if inBox(box, killer.Position, margin) or inBox(box, ahead, margin) then
		palletCooldown = os.clock() + 1.5
		task.spawn(pcall, pressBind, "droppallet")
	end
end
-- Other players move through the game's own replication (NetMotion), so their
-- AssemblyLinearVelocity reads 0; the killer's velocity comes from position changes instead.
local lastKillerPos
connect(RunService.Heartbeat, function(dt)
	pcall(function()
		local k = killerRoot()
		if k and lastKillerPos and dt > 0 then
			local d = k.Position - lastKillerPos
			local v = Vector3.new(d.X, 0, d.Z) / dt
			-- ignore teleports; smooth out frame jitter
			killerVel = v.Magnitude > 60 and Vector3.zero or killerVel:Lerp(v, math.min(1, dt * 12))
		else
			killerVel = Vector3.zero
		end
		lastKillerPos = k and k.Position
	end)
	pcall(palletStep)
end)

------------------------------------------------------------------ Flashlight Aimbot
-- While the flashlight is on, FlashlightClient (RenderPriority.Character) turns your body to the
-- camera's look direction and tilts the arm by its pitch; the server judges the blind from that
-- replicated pose. So the camera is aimed at the killer's head from Camera+1, just before it reads it.
local function flashlightHeld()
	local char = LocalPlayer.Character
	if not (char and char:FindFirstChild("Flashlight")) then return end
	-- FlashlightClient switches the beam on KeybindsConfig "item" (kb_item, Mouse2 by default)
	local raw = tostring(LocalPlayer:GetAttribute("kb_item") or "MouseButton2")
	if raw == "MouseButton1" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) end
	if raw == "MouseButton2" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) end
	local ok, key = pcall(function() return Enum.KeyCode[raw] end)
	return ok and key and UserInputService:IsKeyDown(key)
end

local function flashlightAim(dt)
	if not flags["Flashlight Aimbot"] or library.open or not flashlightHeld() then return end
	local me = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	local killer = killerRoot()
	local head = killer and killer.Parent:FindFirstChild("Head") or killer
	if not (me and head) then return end
	-- direction from your torso (where the beam starts), applied to the camera
	local dir = (head.Position - (me.Position + Vector3.new(0, 1.5, 0))).Unit
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local want = CFrame.lookAt(cf.Position, cf.Position + dir)
	local alpha = 1 - (1 - 1 / flags["Aim Smoothing"]) ^ (dt * 60)
	camera.CFrame = cf:Lerp(want, alpha)
end
RunService:BindToRenderStep("XHVDFlashAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
	pcall(flashlightAim, dt)
end)

------------------------------------------------------------------ Killer: Swing Aim / Auto Swing
-- Hits are judged by the server (BasicAttack is fired with no target), so nothing here changes
-- reach; it only turns you onto survivors and swings at the right distance. Killer facing follows
-- the camera (Lookvectorgiver sends it to the server every 0.1 s), so aim is a Camera+1 write.
local function bindDown(action, default)
	local raw = tostring(LocalPlayer:GetAttribute("kb_" .. action) or default)
	if raw == "MouseButton1" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) end
	if raw == "MouseButton2" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) end
	local ok, key = pcall(function() return Enum.KeyCode[raw] end)
	return ok and key and UserInputService:IsKeyDown(key)
end

-- Nearest standing survivor within range and inside the view cone; returns root, distance.
local function survivorTarget(range, fovDeg)
	local me = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not me then return end
	local look = workspace.CurrentCamera.CFrame.LookVector
	look = Vector3.new(look.X, 0, look.Z).Unit
	local cosMax = math.cos(math.rad(fovDeg / 2))
	local best, bestDist
	for _, p in ipairs(Players:GetPlayers()) do
		local ch = p.Character
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if p.Team and p.Team.Name == "Survivors" and root and hum and hum.Health > 0
			and not (ch:GetAttribute("Knocked") or ch:GetAttribute("IsHooked") or ch:GetAttribute("IsCarried")) then
			local d = root.Position - me.Position
			local flat = Vector3.new(d.X, 0, d.Z)
			local dist = flat.Magnitude
			if dist <= range and (dist < 2 or flat.Unit:Dot(look) >= cosMax) and (not best or dist < bestDist) then
				best, bestDist = root, dist
			end
		end
	end
	return best, bestDist
end

local function isKiller()
	return LocalPlayer.Team ~= nil and LocalPlayer.Team.Name == "Killer"
end

local function swingAim(dt)
	if not flags["Swing Aim"] or library.open or not isKiller() or not bindDown("basicattack", "MouseButton1") then return end
	local target = survivorTarget(flags["Aim Range"], flags["Aim FOV"])
	if not target then return end
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	-- aim at the torso, keeping your current height so the view doesn't dip
	local want = CFrame.lookAt(cf.Position, Vector3.new(target.Position.X, cf.Position.Y + (target.Position.Y - cf.Position.Y) * 0.5, target.Position.Z))
	local alpha = 1 - (1 - 1 / flags["Swing Aim Smoothing"]) ^ (dt * 60)
	camera.CFrame = cf:Lerp(want, alpha)
end
RunService:BindToRenderStep("XHVDSwingAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
	pcall(swingAim, dt)
end)

local swingCooldown = 0
local function autoSwing()
	if not flags["Auto Swing"] or library.open or not isKiller() or os.clock() < swingCooldown then return end
	local char = LocalPlayer.Character
	if not char or char:GetAttribute("IsCarrying") or char:GetAttribute("IsStunned") then return end
	-- a 40 degree cone: the swing only lands on what is roughly in front of you
	if survivorTarget(flags["Swing Range"], 40) then
		swingCooldown = os.clock() + 1.2
		task.spawn(pcall, pressBind, "basicattack")
	end
end
connect(RunService.Heartbeat, function() pcall(autoSwing) end)

------------------------------------------------------------------ Anti Bear Trap
-- TrapClient catches you when your horizontal distance to an armed trap's hitbox is within
-- (max(X, Z) / 2 + 1) studs, x1.2 while sprinting, and |dy| <= 5.
local function armedTraps()
	local out = {}
	for _, trap in ipairs(CollectionService:GetTagged("BearTrap")) do
		local box = trap:GetAttribute("Armed") and not trap:GetAttribute("Triggered") and (trap:FindFirstChild("hitbox") or trap.PrimaryPart)
		if box and box:IsA("BasePart") then table.insert(out, {trap = trap, box = box}) end
	end
	return out
end

-- Runs after the control script's Move each frame and removes the part of your movement that heads
-- into a trap, so you slide around it instead of over it.
local function trapAvoid()
	if not flags["Avoid Bear Traps"] or not (LocalPlayer.Team and LocalPlayer.Team.Name == "Survivors") then return end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and root) or hum.Health <= 0 or char:GetAttribute("Rooted") or char:GetAttribute("Knocked") then return end
	local wanted = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z)
	if wanted.Magnitude < 0.1 then return end
	local dir, changed = wanted.Unit, false
	for _, t in ipairs(armedTraps()) do
		local off = root.Position - t.box.Position
		local flat = Vector3.new(off.X, 0, off.Z)
		local d = flat.Magnitude
		local r = (math.max(t.box.Size.X, t.box.Size.Z) / 2 + 1) * 1.2 + flags["Trap Margin"]
		if math.abs(off.Y) <= 6 and d < r + 2.5 and d > 0.01 then
			local away = flat.Unit
			local inward = -dir:Dot(away)
			if inward > 0 then
				local slide = dir + away * inward
				if slide.Magnitude < 0.3 then
					-- head-on: go round on the side you were already leaning to
					local side = Vector3.new(-away.Z, 0, away.X)
					slide = side:Dot(wanted) >= 0 and side or -side
				end
				if d < r + 0.5 then slide += away * 0.5 end
				dir, changed = slide.Unit, true
			end
		end
	end
	if changed then hum:Move(dir, false) end
end
RunService:BindToRenderStep("XHVDTrapAvoid", Enum.RenderPriority.Character.Value + 1, function() pcall(trapAvoid) end)

------------------------------------------------------------------ Speed Boost
-- Character attributes that mean the game is moving you, or you are in an action.
local PAUSE = {"Knocked", "IsCarried", "IsCarrying", "IsHooked", "isvaulting", "issliding", "AC_ServerAnchor", "IsStunned", "Immobile"}
local lastPos, lastNudge
local lastStrict, strictPause = nil, 0

local function speedOff(reason)
	lastPos, lastNudge = nil, nil
	if speedToggle and flags["Speed Boost"] then
		pcall(speedToggle.SetState, speedToggle, false)
		pcall(library.SendNotification, library, 5, reason)
	end
end

local function speedStep(dt)
	if not flags["Speed Boost"] or not inRound() then lastPos = nil return end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and root) or hum.Health <= 0 then lastPos = nil return end

	-- Rubberband check: the server snapping us back shows as a jump against our last nudge.
	if lastPos and lastNudge then
		local moved = root.Position - lastPos
		moved = Vector3.new(moved.X, 0, moved.Z)
		if moved.Magnitude > 4 and moved:Dot(lastNudge) < 0 then
			speedOff("Speed Boost off: the server pulled you back. Try a lower boost.")
			return
		end
	end
	lastPos, lastNudge = nil, nil

	if root.Anchored or hum.WalkSpeed <= 0 or hum.FloorMaterial == Enum.Material.Air then return end
	local dir = hum.MoveDirection
	if dir.Magnitude < 0.1 then return end
	for _, name in ipairs(PAUSE) do
		if char:GetAttribute(name) == true then return end
	end
	-- The server re-stamps AC_StrictAllowedSpeedUntil when it opens a strict speed window, on a clock
	-- the client can't read. shortcut: pauses 3 s per new stamp; measure real window lengths if rubberbands show up.
	local strict = char:GetAttribute("AC_StrictAllowedSpeedUntil")
	if strict ~= lastStrict then
		lastStrict, strictPause = strict, os.clock() + 3
	end
	if os.clock() < strictPause then return end

	local nudge = Vector3.new(dir.X, 0, dir.Z).Unit * hum.WalkSpeed * (flags["Boost"] / 100) * dt
	root.CFrame += nudge
	lastPos, lastNudge = root.Position, nudge
end
connect(RunService.Heartbeat, function(dt) pcall(speedStep, dt) end)

------------------------------------------------------------------ ESP
local FONT = Drawing.Fonts and Drawing.Fonts.Plex or 2
local function newText()
	local t = Drawing.new("Text")
	t.Center, t.Outline, t.Font, t.Visible = true, true, FONT, false
	return t
end

local hlParent
pcall(function() hlParent = gethui() end)

local pool, poolUsed = {}, 0
local function label(pos, text, color)
	local camera = workspace.CurrentCamera
	local s, on = camera:WorldToViewportPoint(pos)
	if not on then return end
	poolUsed += 1
	local t = pool[poolUsed] or newText()
	pool[poolUsed] = t
	t.Text, t.Color, t.Size = text, color, flags["Text Size"]
	t.Position, t.Visible = Vector2.new(s.X, s.Y), true
end

local chams = {}
local function setCham(char, color)
	local h = chams[char]
	if not (h and h.Parent) then
		if not hlParent then return end
		h = Instance.new("Highlight")
		h.Archivable = false
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.FillTransparency, h.OutlineTransparency = 0.75, 0
		h.Adornee = char
		h.Parent = hlParent
		chams[char] = h
	end
	h.FillColor, h.OutlineColor, h.Enabled = color, color, true
end

-- MorphedKiller is the internal id ("Killer", "Stalker"); the in-game name ("The Killer") is on the
-- killer's select card, a TextLabel named "Name" somewhere under ReplicatedStorage.Killers[id].Frame.
local function killerName(id)
	id = tostring(id or "Killer")
	local folder = game:GetService("ReplicatedStorage"):FindFirstChild("Killers")
	local card = folder and folder:FindFirstChild(id)
	card = card and card:FindFirstChild("Frame")
	local name = card and card:FindFirstChild("Name", true)
	return name and name:IsA("TextLabel") and name.Text ~= "" and name.Text or id
end

local function playerState(char, hum)
	if char:GetAttribute("IsHooked") then return "hooked", true end
	if char:GetAttribute("IsCarried") then return "carried", true end
	if char:GetAttribute("Knocked") then return "down", true end
	if hum.Health < hum.MaxHealth then return "injured", false end
	return nil, false
end

local objects = {}
local scanAcc = 0
local function scanObjects()
	table.clear(objects)
	local map = workspace:FindFirstChild("Map")
	if not map then return end
	local function add(part, kind, gen)
		if part then table.insert(objects, {part = part, kind = kind, gen = gen}) end
	end
	if flags["Generators"] then
		for _, gen in ipairs(mapItems("gen")) do
			add(gen:FindFirstChild("RootPart") or gen:FindFirstChild("HitBox"), "gen", gen)
		end
	end
	if flags["Hooks"] then
		for _, hook in ipairs(mapItems("hook")) do
			add(hook:FindFirstChild("HookPoint") or hook:FindFirstChildWhichIsA("BasePart"), "hook")
		end
	end
	if flags["Pallet Chams"] then
		for _, pallet in ipairs(mapItems("pallet")) do
			local box = pallet:FindFirstChild("hitbox")
			-- Intact is the standing/dropped mesh; the Broken pieces sit beside it
			if box then table.insert(objects, {part = box, kind = "pallet", model = pallet:FindFirstChild("Intact") or pallet, pallet = pallet}) end
		end
	end
	if flags["Exit Gates"] then
		for _, lever in ipairs(mapItems("exit")) do
			add(lever:FindFirstChild("Main") or lever:FindFirstChildWhichIsA("BasePart"), "exit")
		end
	end
end

local function drawEsp(dt)
	poolUsed = 0
	local camera = workspace.CurrentCamera
	local origin = camera.CFrame.Position
	local seen = {}

	if flags["Player ESP"] then
		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			local team = player.Team and player.Team.Name
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			-- killer morphs can lack a Head, so fall back to the root
			local head = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
			if player ~= LocalPlayer and hum and head and (team == "Killer" or team == "Survivors") then
				local killer = team == "Killer"
				local state, downed = playerState(char, hum)
				local color = killer and flags["Killer Color"] or downed and flags["Downed Color"] or flags["Survivor Color"]
				local text = player.DisplayName
				if killer then text = killerName(char:GetAttribute("MorphedKiller")) end
				if state then text ..= " (" .. state .. ")" end
				if flags["Show Distance"] then text ..= string.format(" %dm", (head.Position - origin).Magnitude) end
				label(head.Position + Vector3.new(0, head.Name == "Head" and 2 or 4, 0), text, color)
				if flags["Chams"] then
					setCham(char, color)
					seen[char] = true
				end
			end
		end
	end

	scanAcc += dt
	if scanAcc >= 0.5 then
		scanAcc = 0
		scanObjects()
	end
	for _, o in ipairs(objects) do
		if o.part.Parent then
			local dist = (o.part.Position - origin).Magnitude
			if o.kind == "gen" then
				local progress = tonumber(o.gen:GetAttribute("RepairProgress")) or 0
				local done = progress >= 100
				if not (done and flags["Hide Finished Gens"]) then
					local color = done and Color3.fromRGB(120, 255, 120) or flags["Generator Color"]
					local text = done and string.format("Gen done %dm", dist) or string.format("Gen %d%% %dm", math.floor(progress), dist)
					label(o.part.Position + Vector3.new(0, 3, 0), text, color)
				end
			elseif o.kind == "hook" then
				label(o.part.Position, string.format("Hook %dm", dist), flags["Hook Color"])
			elseif o.kind == "exit" then
				label(o.part.Position + Vector3.new(0, 2, 0), string.format("Exit %dm", dist), flags["Exit Color"])
			elseif o.kind == "pallet" and o.pallet:GetAttribute("PalletState") ~= "Broken" then
				setCham(o.model, flags["Pallet Color"])
				seen[o.model] = true
			end
		end
	end
	if flags["Bear Trap Chams"] then
		for _, t in ipairs(armedTraps()) do
			setCham(t.trap, flags["Bear Trap Color"])
			seen[t.trap] = true
		end
	end
	for key, h in pairs(chams) do
		if not seen[key] then
			if key.Parent == nil or not h.Parent then
				h:Destroy()
				chams[key] = nil
			else
				h.Enabled = false
			end
		end
	end
	for i = poolUsed + 1, #pool do pool[i].Visible = false end
end
connect(RunService.RenderStepped, function(dt) pcall(drawEsp, dt) end)

library:Init()

library:AddCleanup(function()
	for _, c in ipairs(connections) do pcall(c.Disconnect, c) end
	pcall(RunService.UnbindFromRenderStep, RunService, "XHVDFlashAim")
	pcall(RunService.UnbindFromRenderStep, RunService, "XHVDSwingAim")
	pcall(RunService.UnbindFromRenderStep, RunService, "XHVDTrapAvoid")
	for _, t in ipairs(pool) do pcall(t.Remove, t) end
	for _, h in pairs(chams) do pcall(h.Destroy, h) end
end)
