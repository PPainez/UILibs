-- Jailbreak menu (XHlib base) — PPainez  | v10 (ESP respawn/stream fix)
local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHlib.lua"))()

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Lighting   = game:GetService("Lighting")
local VU         = game:GetService("VirtualUser")
local Workspace  = workspace
local lp  = Players.LocalPlayer
local cam = Workspace.CurrentCamera
local flags = library.flags

getgenv().__JBMENU_GEN = (getgenv().__JBMENU_GEN or 0) + 1
local GEN = getgenv().__JBMENU_GEN
local function alive() return GEN == getgenv().__JBMENU_GEN end

local function char() return lp.Character end
local function hum()  local c=char(); return c and c:FindFirstChildOfClass("Humanoid") end
local function root() local c=char(); return c and (c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart) end

local function findModel(name, exact)
	for _, d in ipairs(Workspace:GetDescendants()) do
		if d:IsA("Model") or d:IsA("BasePart") then
			if (exact and d.Name==name) or (not exact and d.Name:find(name)) then return d end
		end
	end
end
local function pivotOf(inst)
	if not inst then return nil end
	if inst:IsA("Model") then local ok,cf=pcall(function() return inst:GetPivot() end); if ok then return cf end end
	if inst:IsA("BasePart") then return inst.CFrame end
end
local function tpTo(cf) local r=root(); if r and cf then r.CFrame = cf + Vector3.new(0,6,0) end end
local function tpToModel(name)
	local m=findModel(name); local cf=pivotOf(m)
	if cf then tpTo(cf) elseif library.Notify then library:Notify("Not found: "..name) end
end

-- vehicle helpers (JB AlexChassis; local player network-owns the driven car)
-- JB does NOT use a Roblox Seat (Humanoid.SeatPart is nil). Driver is welded into
-- the car assembly: char attr InVehicle=true, and HRP.AssemblyRootPart == car Engine.
local function inVehicle() local c=char(); return c and c:GetAttribute("InVehicle")==true end
local function vehRoot() -- the Engine part AlexChassis drives
	local hrp=root(); if not hrp or not inVehicle() then return end
	local arp=hrp.AssemblyRootPart
	if arp and arp~=hrp then return arp end
end
local function myVehicleModel()
	local e=vehRoot(); return e and e:FindFirstAncestorWhichIsA("Model")
end
local function vehFolder()
	for _,d in ipairs(Workspace:GetDescendants()) do if d.Name=="Vehicles" and (d:IsA("Folder") or d:IsA("Model")) then return d end end
end
local function nearestVehicle()
	local r=root(); if not r then return end
	local vf=vehFolder(); if not vf then return end
	local best,bd
	for _,v in ipairs(vf:GetChildren()) do
		local cf=pivotOf(v); if cf then local d=(cf.Position-r.Position).Magnitude; if not bd or d<bd then bd=d; best=v end end
	end
	return best
end

----------------------------------------------------------------- CHARACTER MOVEMENT
RunService.Heartbeat:Connect(function()
	if not alive() then return end
	local h=hum(); if not h then return end
	if flags["ws_on"] then h.WalkSpeed = flags["ws_val"] end
	if flags["jp_on"] then if h.UseJumpPower~=nil then h.UseJumpPower=true end h.JumpPower=flags["jp_val"] end
end)
RunService.Stepped:Connect(function()
	if not alive() then return end
	local c=char(); if not c then return end
	if flags["noclip"] then
		for _,p in ipairs(c:GetDescendants()) do if p:IsA("BasePart") and p.CanCollide then p.CanCollide=false end end
	end
	if flags["vnoclip"] then
		local m=myVehicleModel()
		if m then for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.CanCollide then p.CanCollide=false end end end
	end
end)
UIS.JumpRequest:Connect(function()
	if alive() and flags["infjump"] then local h=hum(); if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end end
end)

local flying=false
local function startFly()
	local r=root(); if not r then return end
	flying=true
	local bv=Instance.new("BodyVelocity"); bv.MaxForce=Vector3.new(1,1,1)*9e9; bv.Velocity=Vector3.zero; bv.Parent=r
	local bg=Instance.new("BodyGyro"); bg.MaxTorque=Vector3.new(1,1,1)*9e9; bg.P=9e4; bg.CFrame=r.CFrame; bg.Parent=r
	task.spawn(function()
		while alive() and flying and flags["fly"] and root()==r do
			local speed=flags["fly_speed"]; local dir=Vector3.zero
			if UIS:IsKeyDown(Enum.KeyCode.W) then dir=dir+cam.CFrame.LookVector end
			if UIS:IsKeyDown(Enum.KeyCode.S) then dir=dir-cam.CFrame.LookVector end
			if UIS:IsKeyDown(Enum.KeyCode.A) then dir=dir-cam.CFrame.RightVector end
			if UIS:IsKeyDown(Enum.KeyCode.D) then dir=dir+cam.CFrame.RightVector end
			if UIS:IsKeyDown(Enum.KeyCode.Space) then dir=dir+Vector3.yAxis end
			if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir=dir-Vector3.yAxis end
			bv.Velocity=(dir.Magnitude>0 and dir.Unit or Vector3.zero)*speed
			bg.CFrame=cam.CFrame
			RunService.RenderStepped:Wait()
		end
		flying=false; if bv then bv:Destroy() end; if bg then bg:Destroy() end
	end)
end

----------------------------------------------------------------- VEHICLE FLY
local vflying=false
local function startVehFly()
	local r=vehRoot(); if not r then if library.Notify then library:Notify("Not in a vehicle") end flags["vfly"]=false return end
	vflying=true
	local bv=Instance.new("BodyVelocity"); bv.MaxForce=Vector3.new(1,1,1)*9e9; bv.Velocity=Vector3.zero; bv.Parent=r
	local bg=Instance.new("BodyGyro"); bg.MaxTorque=Vector3.new(1,1,1)*9e9; bg.P=9e4; bg.CFrame=r.CFrame; bg.Parent=r
	task.spawn(function()
		while alive() and vflying and flags["vfly"] and vehRoot()==r do
			local speed=flags["vfly_speed"]; local dir=Vector3.zero
			if UIS:IsKeyDown(Enum.KeyCode.W) then dir=dir+cam.CFrame.LookVector end
			if UIS:IsKeyDown(Enum.KeyCode.S) then dir=dir-cam.CFrame.LookVector end
			if UIS:IsKeyDown(Enum.KeyCode.A) then dir=dir-cam.CFrame.RightVector end
			if UIS:IsKeyDown(Enum.KeyCode.D) then dir=dir+cam.CFrame.RightVector end
			if UIS:IsKeyDown(Enum.KeyCode.Space) then dir=dir+Vector3.yAxis end
			if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir=dir-Vector3.yAxis end
			bv.Velocity=(dir.Magnitude>0 and dir.Unit or Vector3.zero)*speed
			bg.CFrame=cam.CFrame
			RunService.RenderStepped:Wait()
		end
		vflying=false; if bv then bv:Destroy() end; if bg then bg:Destroy() end
	end)
end

----------------------------------------------------------------- VEHICLE SPEED BOOST (W-gated, capped)
-- BodyVelocity beats the chassis VectorForce+friction. MaxForce Y=0 keeps gravity.
local boostBV
RunService.Heartbeat:Connect(function()
	if not alive() then return end
	local on = flags["vboost"] and not flags["vfly"]
	local r = on and vehRoot()
	local fwd = UIS:IsKeyDown(Enum.KeyCode.W) or UIS:IsKeyDown(Enum.KeyCode.Up)
	local back = UIS:IsKeyDown(Enum.KeyCode.S) or UIS:IsKeyDown(Enum.KeyCode.Down)
	if r and (fwd or back) then
		if not boostBV or boostBV.Parent~=r then
			if boostBV then boostBV:Destroy() end
			boostBV=Instance.new("BodyVelocity"); boostBV.MaxForce=Vector3.new(1e7,0,1e7); boostBV.P=1e4; boostBV.Parent=r
		end
		local spd=flags["vboost_speed"]*(fwd and 1 or -1)
		local look=r.CFrame.LookVector
		local flat=Vector3.new(look.X,0,look.Z)
		boostBV.Velocity = (flat.Magnitude>0 and flat.Unit or Vector3.zero)*spd
	elseif boostBV then
		boostBV:Destroy(); boostBV=nil
	end
end)

----------------------------------------------------------------- AIMBOT (camera lock; bullets follow camera, no remote hook)
local function aimPart(c)
	local p = flags["aim_head"] and c:FindFirstChild("Head") or c:FindFirstChild("HumanoidRootPart")
	return p or c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Head")
end
local function visible(part)
	local params=RaycastParams.new()
	params.FilterType=Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances={char(), part.Parent}
	local origin=cam.CFrame.Position
	local res=Workspace:Raycast(origin, part.Position-origin, params)
	return (not res) or res.Instance:IsDescendantOf(part.Parent)
end
local function pickTarget()
	local mouse=UIS:GetMouseLocation()
	local best,bestd
	for _,pl in ipairs(Players:GetPlayers()) do
		if pl~=lp and not (flags["aim_team"] and pl.Team and pl.Team==lp.Team) then
			local c=pl.Character
			local h=c and c:FindFirstChildOfClass("Humanoid")
			local part=c and h and h.Health>0 and aimPart(c)
			if part then
				local sp,on=cam:WorldToViewportPoint(part.Position)
				if on then
					local d=(Vector2.new(sp.X,sp.Y)-mouse).Magnitude
					if d<=flags["aim_fov"] and (not bestd or d<bestd) then
						if not flags["aim_wall"] or visible(part) then bestd=d; best=part end
					end
				end
			end
		end
	end
	return best
end
local lockTarget
RunService.RenderStepped:Connect(function()
	if not alive() then return end
	local aiming = flags["aimbot"] and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	if not aiming then lockTarget=nil return end
	if not lockTarget or not lockTarget.Parent then lockTarget=pickTarget() end
	if not lockTarget then return end
	local h=lockTarget.Parent:FindFirstChildOfClass("Humanoid")
	if not h or h.Health<=0 then lockTarget=nil return end
	local goal=CFrame.new(cam.CFrame.Position, lockTarget.Position)
	local s=flags["aim_smooth"]
	cam.CFrame = s<=1 and goal or cam.CFrame:Lerp(goal, 1/s)
end)

----------------------------------------------------------------- ESP (highlight + name/dist tag)
----------------------------------------------------------------- FAST INTERACT (zero CircleAction hold; game fires its own OnPressedRemote instantly)
local CS=game:GetService("CollectionService")
local fiOrig={}
task.spawn(function()
	while alive() do
		if flags["fastint"] then
			for _,t in ipairs(CS:GetTagged("CircleAction")) do
				local d=t:GetAttribute("CircleActionDuration")
				if d and d>0 then
					if fiOrig[t]==nil then fiOrig[t]=d end
					t:SetAttribute("CircleActionDuration", 0)
				end
			end
		elseif next(fiOrig) then
			for t,d in pairs(fiOrig) do if t and t.Parent then t:SetAttribute("CircleActionDuration", d) end end
			fiOrig={}
		end
		task.wait(0.15)
	end
end)

----------------------------------------------------------------- ESP (highlight + name/dist tag)
local highlights, tags = {}, {}
local HS=game:GetService("HttpService")
local bountyOf={}
local function refreshBounty()
	local bd=game:GetService("ReplicatedStorage"):FindFirstChild("BountyData")
	if not bd then return end
	local ok,data=pcall(function() return HS:JSONDecode(bd.Value) end)
	if not ok then return end
	local m={}
	for _,e in pairs(data) do if e.UserId and e.Bounty then m[e.UserId]=e.Bounty end end
	bountyOf=m
end
do
	local bd=game:GetService("ReplicatedStorage"):FindFirstChild("BountyData")
	if bd then bd:GetPropertyChangedSignal("Value"):Connect(function() if alive() then refreshBounty() end end) end
	refreshBounty()
end
local function teamColor(pl)
	local t=pl.Team and pl.Team.Name
	if t=="Police" then return Color3.fromRGB(0,120,255) end
	if t=="Criminal" then return Color3.fromRGB(255,40,40) end
	return Color3.fromRGB(255,170,0)
end
local function clearESP()
	for pl,h in pairs(highlights) do if h then h:Destroy() end highlights[pl]=nil end
	for pl,g in pairs(tags) do if g then g:Destroy() end tags[pl]=nil end
end
RunService.Heartbeat:Connect(function()
	if not alive() then return end
	if not flags["esp"] then clearESP(); return end
	local myR=root()
	for _,pl in ipairs(Players:GetPlayers()) do
		if pl~=lp then
			local c=pl.Character
			local hrp=c and (c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart or c:FindFirstChildWhichIsA("BasePart"))
			if hrp then
				local col=flags["esp_team"] and teamColor(pl) or flags["esp_color"]
				local hl=highlights[pl]
				if hl and hl.Parent~=c then hl:Destroy(); hl=nil end
				if not hl then
					hl=Instance.new("Highlight"); hl.FillTransparency=0.55; hl.OutlineTransparency=0
					hl.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop; hl.Parent=c; highlights[pl]=hl
				end
				hl.Adornee=c; hl.FillColor=col; hl.OutlineColor=col
				local g=tags[pl]
				if g and g.Parent~=c then g:Destroy(); g=nil end
				if not g then
					g=Instance.new("BillboardGui"); g.Size=UDim2.fromOffset(200,20); g.StudsOffset=Vector3.new(0,3.2,0)
					g.AlwaysOnTop=true; g.Adornee=hrp; g.Parent=c
					local t=Instance.new("TextLabel"); t.BackgroundTransparency=1; t.Size=UDim2.fromScale(1,1)
					t.Font=Enum.Font.GothamBold; t.TextSize=14; t.TextStrokeTransparency=0.4; t.Name="L"; t.Parent=g
					tags[pl]=g
				end
				g.Adornee=hrp
				local lab=g:FindFirstChild("L")
				if lab then
					local dist=myR and math.floor((hrp.Position-myR.Position).Magnitude) or 0
					local bount=(pl.Team and pl.Team.Name=="Criminal") and bountyOf[pl.UserId]
					local btxt=bount and (" $"..tostring(bount)) or ""
					lab.Text=("%s [%s] %dm%s"):format(pl.Name, pl.Team and pl.Team.Name:sub(1,4) or "?", dist, btxt)
					lab.TextColor3=col
				end
			else
				if highlights[pl] then highlights[pl]:Destroy(); highlights[pl]=nil end
				if tags[pl] then tags[pl]:Destroy(); tags[pl]=nil end
			end
		end
	end
end)
Players.PlayerRemoving:Connect(function(pl)
	if highlights[pl] then highlights[pl]:Destroy(); highlights[pl]=nil end
	if tags[pl] then tags[pl]:Destroy(); tags[pl]=nil end
end)

----------------------------------------------------------------- WORLD + ANTI-AFK
local savedLight={b=Lighting.Brightness,ct=Lighting.ClockTime,fe=Lighting.FogEnd,amb=Lighting.Ambient,oamb=Lighting.OutdoorAmbient}
RunService.Heartbeat:Connect(function()
	if not alive() then return end
	if flags["fullbright"] then
		Lighting.Brightness=2; Lighting.ClockTime=14
		Lighting.Ambient=Color3.fromRGB(180,180,180); Lighting.OutdoorAmbient=Color3.fromRGB(180,180,180)
	end
	if flags["nofog"] then Lighting.FogEnd=1e6; Lighting.FogStart=1e6 end
end)
lp.Idled:Connect(function()
	if alive() and flags["antiafk"] then pcall(function() VU:CaptureController(); VU:ClickButton2(Vector2.new()) end) end
end)

----------------------------------------------------------------- UI
local refreshPlayers -- forward decl; defined after Init (needs live list methods)
local main=library:AddTab("Main")
local c1=main:AddColumn(); local c2=main:AddColumn()
local move=c1:AddSection("Movement")
move:AddToggle({text="WalkSpeed", flag="ws_on"}):AddSlider({text="Speed", flag="ws_val", min=16, max=150, value=16})
move:AddToggle({text="JumpPower", flag="jp_on"}):AddSlider({text="Power", flag="jp_val", min=50, max=350, value=50})
move:AddToggle({text="Noclip", flag="noclip", key="N"})
move:AddToggle({text="Infinite Jump", flag="infjump"})
move:AddToggle({text="Fly", flag="fly", key="F", callback=function(on) if on then startFly() else flying=false end end}):AddSlider({text="Fly Speed", flag="fly_speed", min=20, max=400, value=90})
local vis=c1:AddSection("Visuals")
vis:AddToggle({text="Player ESP", flag="esp"})
vis:AddToggle({text="Team Colors", flag="esp_team", state=true})
vis:AddColor({text="Custom Color", flag="esp_color", color=Color3.fromRGB(0,170,255)})
vis:AddToggle({text="Fullbright", flag="fullbright", callback=function(on)
	if not on then Lighting.Brightness=savedLight.b; Lighting.ClockTime=savedLight.ct; Lighting.Ambient=savedLight.amb; Lighting.OutdoorAmbient=savedLight.oamb end
end})
vis:AddToggle({text="No Fog", flag="nofog", callback=function(on) if not on then Lighting.FogEnd=savedLight.fe end end})
local misc=c1:AddSection("Misc")
misc:AddToggle({text="Anti-AFK", flag="antiafk", state=true})
misc:AddToggle({text="Fast Interact (instant E)", flag="fastint"})

local vehS=c2:AddSection("Vehicle")
vehS:AddToggle({text="Vehicle Fly", flag="vfly", key="G", callback=function(on) if on then startVehFly() else vflying=false end end}):AddSlider({text="V-Fly Speed", flag="vfly_speed", min=40, max=600, value=140})
vehS:AddToggle({text="Vehicle Noclip", flag="vnoclip"})
vehS:AddToggle({text="Speed Boost (hold W)", flag="vboost"}):AddSlider({text="Boost Speed", flag="vboost_speed", min=60, max=400, value=160})
vehS:AddButton({text="TP to nearest vehicle", callback=function()
	local v=nearestVehicle(); local cf=pivotOf(v)
	if cf then tpTo(cf) elseif library.Notify then library:Notify("No vehicle found") end
end})

local rob=c2:AddSection("Robbery TP")
for _,r in ipairs({
	{"Bank","Banks"},{"Jewelry","Jewelry"},{"Museum","Museum"},{"Power Plant","PowerPlant"},
	{"Oil Rig","OilRig"},{"Cargo Plane","CargoPlaneDropRegion"},{"Cargo Ship","PathCargoShip"},
	{"Train","Trains"},{"Tomb","RobberyTomb"},{"Donut Shop","DonutShop"},
	{"Gas Station","GasStations"},{"Pet Store","PetStore"},{"1M Store","1MStore"},{"2M Store","2MStore"},
}) do rob:AddButton({text=r[1], callback=function() tpToModel(r[2]) end}) end

local aimTab=library:AddTab("Aim")
local acol=aimTab:AddColumn(); local asec=acol:AddSection("Aimbot (hold Right-Click)")
asec:AddToggle({text="Aimbot", flag="aimbot"})
asec:AddToggle({text="Target Head", flag="aim_head", state=true})
asec:AddToggle({text="Team Check", flag="aim_team", state=true})
asec:AddToggle({text="Wall Check", flag="aim_wall"})
asec:AddSlider({text="FOV (px)", flag="aim_fov", min=20, max=600, value=140})
asec:AddSlider({text="Smoothness", flag="aim_smooth", min=1, max=20, value=5})
asec:AddLabel("1 = instant snap, higher = smoother")

local plt=library:AddTab("Players")
local pcol=plt:AddColumn(); local psec=pcol:AddSection("Teleport to player")
local plist=psec:AddList({text="Player", flag="tp_target", values={}, max=8})
psec:AddButton({text="Teleport", callback=function()
	local name=flags["tp_target"]; local target=name and name~="" and Players:FindFirstChild(name)
	local tc=target and target.Character and pivotOf(target.Character)
	if tc then tpTo(tc) elseif library.Notify then library:Notify("No character: "..tostring(name)) end
end})
psec:AddButton({text="Refresh list", callback=function() if refreshPlayers then refreshPlayers() end end})

local settings=library:AddTab("Settings")
local scol=settings:AddColumn(); local sinf=scol:AddSection("Info")
sinf:AddLabel("Game: Jailbreak")
sinf:AddLabel("Team: "..tostring(lp.Team and lp.Team.Name))
sinf:AddLabel("AC: Hawkeye (client=locale only)")
sinf:AddLabel("Base: XHlib v10")

library:Init()

-- player list uses LIVE AddValue/RemoveValue; must run AFTER Init
function refreshPlayers()
	if not alive() then return end
	local want={}
	for _,pl in ipairs(Players:GetPlayers()) do if pl~=lp then want[pl.Name]=true end end
	for _,name in ipairs({table.unpack(plist.values)}) do
		if not want[name] then plist:RemoveValue(name) end
	end
	for name in pairs(want) do
		if not plist.labels[name] then plist:AddValue(name) end
	end
end
refreshPlayers()
Players.PlayerAdded:Connect(function() if alive() then task.defer(refreshPlayers) end end)
Players.PlayerRemoving:Connect(function() if alive() then task.defer(refreshPlayers) end end)

if library.Notify then library:Notify("XHlib - Jailbreak v10 loaded") end
print("[JBMENU] v10 loaded ok | players="..#Players:GetPlayers())
