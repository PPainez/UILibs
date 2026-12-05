-- xanhub | Arsenal | Release 1.32.2
-- Passive only: no namecall hooks, no remote calls, no character/hitbox edits. All client scripts
-- decompile and none watch for this; Arsenal's checks are server-side (movement, hit validation).
-- Aim writes Camera.CFrame right after the game's own aim assist (RenderPriority.Camera + 1).
-- Health lives in player.NRPBS.Health; dead players stay in workspace with Health <= 0.
-- Triggerbot uses the executor's OS-level mouse1press, never VirtualInputManager.
-- Arsenal's own Input/NewMouse modules read every click and wheel tick straight from UserInputService
-- and never check whether a GUI took it, so menu clicks fired the gun and scrolling switched weapons.
-- Listeners that exist before XHlib loads belong to the game and Roblox; they are paused (client side
-- only, nothing is sent anywhere) while the menu is open. InputEnded stays live so no button sticks down.
local gameInput = {}
pcall(function()
	local uis = game:GetService("UserInputService")
	for _, signal in ipairs({uis.InputBegan, uis.InputChanged}) do
		for _, c in ipairs(getconnections(signal)) do table.insert(gameInput, c) end
	end
end)

local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/f692e951a8b78a1f09b46a268c26bc6b1de4665a/XHlib.lua"))()
library:SetTitle("Arsenal")
-- Configs and autoload live in workspace/XHlib/Arsenal instead of the shared xanhub_configs folder.
pcall(function()
	if not isfolder("XHlib") then makefolder("XHlib") end
	if not isfolder("XHlib/Arsenal") then makefolder("XHlib/Arsenal") end
	library.foldername = "XHlib/Arsenal"
end)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local LocalPlayer = Players.LocalPlayer
local flags = library.flags

local state = {target = nil, lock = nil, rolls = {}, baseFov = 0, trigger = {since = nil, down = false, lastTap = 0}}

local connections = {}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function stat(player, name)
	local n = player:FindFirstChild("NRPBS")
	local v = n and n:FindFirstChild(name)
	return v and v.Value
end

-- Players in the menu or spectating keep an invisible character parked in the lobby with full
-- health; Status.Alive is the game's own "deployed" flag.
local function isAlive(player)
	local char = player.Character
	local status = player:FindFirstChild("Status")
	local deployed = status and status:FindFirstChild("Alive")
	return char and char.Parent == workspace and char:FindFirstChild("HumanoidRootPart") ~= nil
		and (stat(player, "Health") or 0) > 0
		and not (deployed and deployed:IsA("BoolValue") and deployed.Value == false)
end

-- The game's own rule (TeamCheck.isteam) decides, so free-for-all, Juggernaut, Battle Royale and
-- friendly-fire modes are right. In FFA every player shares one team (Status.Team), which made the old
-- team compare treat everybody as a teammate.
local okTeamCheck, TeamCheck = pcall(function() return require(ReplicatedStorage.Modules.TeamCheck) end)
local function isEnemy(player)
	if not flags["Team Check"] then return true end
	local char = player.Character
	if okTeamCheck and char then
		local ok, teammate = pcall(TeamCheck.isteam, LocalPlayer, char)
		if ok then return not teammate end
	end
	local noTeam = ReplicatedStorage:FindFirstChild("NoTeam")
	return (noTeam and noTeam.Value) or LocalPlayer.Team == nil or player.Team ~= LocalPlayer.Team
end

local espToggle
local binds = {}

-- Cosmetic catalogs from the game's own item data: thumbnail, rarity and its color, sorted best first.
-- Two "shops" share one card grid and one inspect preview: weapon skins and knives.
local skinUi = {}
local skyUi = {}
local espUi = {}

local RARITY_ORDER = {"Admin", "Mythic", "Remains of a Comet", "Legendary", "Legendary-Old", "Epic", "Rare",
	"Common", "Bundle", "Promo", "Retired", "Quest Item", "Default", "Unknown"}

local function buildCatalog(items, category, imageFolder)
	local okUtil, ItemUtil = pcall(require, ReplicatedStorage.Modules.ItemUtil)
	local quality = ReplicatedStorage.ItemData.Quality
	local list = {}
	for _, item in ipairs(items) do
		local info = okUtil and select(2, pcall(function()
			return ItemUtil.GetInfo(item.Name, category):unwrapOr(nil)
		end)) or nil
		info = type(info) == "table" and info or nil
		local img = imageFolder and imageFolder:FindFirstChild(item.Name)
		local q = img and img:FindFirstChild("Quality")
		local rarity = info and (info.DisplayRarity or info.Rarity) or (q and q:IsA("StringValue") and q.Value) or "Unknown"
		local qv = quality:FindFirstChild(rarity)
		table.insert(list, {
			name = item.Name,
			display = info and info.DisplayName or item.Name,
			rarity = rarity,
			color = qv and qv.Value or Color3.fromRGB(120, 120, 120),
			image = info and info.Image or (img and img:IsA("ValueBase") and img.Value) or "",
			rank = table.find(RARITY_ORDER, rarity) or #RARITY_ORDER + 1,
		})
	end
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		return a.display < b.display
	end)
	return list
end

-- Knives need a viewmodel rig: the game builds the first-person knife from v_<name>.
local knifeItems = {}
for _, melee in ipairs(ReplicatedStorage.Melees:GetChildren()) do
	if melee:FindFirstChild("Model") and ReplicatedStorage.Viewmodels:FindFirstChild("v_" .. melee.Name) then
		table.insert(knifeItems, melee)
	end
end

local images = ReplicatedStorage.ItemData.Images

-- Kill effects the game has pictures for; "Default" leaves the game's own effect alone.
local killItems, killSeen = {}, {None = true, ["Kill Effects"] = true, IconLoader = true, Shuffle = true}
pcall(function()
	for _, v in ipairs(images.KillEffects:GetChildren()) do
		if v:IsA("StringValue") and not killSeen[v.Name] then
			killSeen[v.Name] = true
			table.insert(killItems, v)
		end
	end
end)
local killCatalog = buildCatalog(killItems, "KillEffects", images:FindFirstChild("KillEffects"))
table.insert(killCatalog, 1, {name = "Default", display = "Default", rarity = "Default",
	color = Color3.fromRGB(120, 120, 120), image = "", rank = 0})
local shops = {
	skin = {kind = "skin", flag = "Weapon Skin",
		catalog = buildCatalog(ReplicatedStorage.Skins:GetChildren(), "WeaponSkins", images:FindFirstChild("WeaponSkins")),
		cards = {}},
	sleeve = {kind = "sleeve", flag = "Sleeves",
		catalog = buildCatalog(ReplicatedStorage.Viewmodels.Arms:GetChildren(), "Skins", images:FindFirstChild("Skins")),
		cards = {}},
	knife = {kind = "knife", flag = "Knife",
		catalog = buildCatalog(knifeItems, "Melees", images:FindFirstChild("Melees")),
		cards = {}},
	kill = {kind = "kill", flag = "Kill Effect", catalog = killCatalog, cards = {}},
}

local function rarityFilter(shop)
	local seen, list = {}, {"All"}
	for _, s in ipairs(shop.catalog) do
		if not seen[s.rarity] then seen[s.rarity] = true table.insert(list, s.rarity) end
	end
	return list
end

-- Guns with a viewmodel rig that has an inspect animation; gold guns never take skins in game.
local function rigFor(gunName)
	local gun = ReplicatedStorage.Weapons:FindFirstChild(gunName)
	local vm = gun and gun:FindFirstChild("Viewmodel")
	return ReplicatedStorage.Viewmodels:FindFirstChild("v_" .. (vm and vm.Value or gunName))
end

local function previewGuns()
	local list = {}
	for _, gun in ipairs(ReplicatedStorage.Weapons:GetChildren()) do
		local rig = rigFor(gun.Name)
		if rig and rig:FindFirstChild("inspect") and not gun.Name:find("Gold") then table.insert(list, gun.Name) end
	end
	table.sort(list)
	table.insert(list, 1, "Current Weapon")
	return list
end
do
	local combat = library:AddTab("Combat")
	local left, right = combat:AddColumn(), combat:AddColumn()

	local aim = left:AddSection("Aimbot")
	aim:AddToggle({text = "Aimbot", tip = "Turns your view toward the target"})
	table.insert(binds, aim:AddBind({text = "Aimbot Key", key = Enum.UserInputType.MouseButton2, mode = "hold",
		tip = "Side buttons need side-buttons.ahk running; they show as M4/M5"}))
	aim:AddList({text = "Activation", values = {"Hold Key", "Always"}, tip = "Always tracks whenever a target is in the circle"})
	aim:AddList({text = "Aim Part", values = {"Head", "UpperTorso", "Closest", "Mixed"}, tip = "Mixed rolls head or body once per target using Head Chance"})
	aim:AddSlider({text = "Head Chance", min = 0, max = 100, value = 60, suffix = "%", tip = "Only used by Mixed"})
	aim:AddToggle({text = "Body Fallback", state = true, tip = "If the chosen part is hidden, aim at whatever body part is visible"})
	aim:AddList({text = "Priority", values = {"Crosshair", "Distance", "Lowest Health"}, tip = "How a new target is picked inside the circle"})

	local silent = left:AddSection("Silent Aim")
	silent:AddToggle({text = "Silent Aim", tip = "Your shots fly at the target without your view moving. Replaces the normal aimbot and uses its FOV circle, Checks and Prediction. Only targets you can see"})
	silent:AddList({text = "Silent Aim Part", values = {"Head", "UpperTorso", "Closest", "Mixed"}, tip = "Mixed rolls head or body per volley using Silent Head Chance"})
	silent:AddSlider({text = "Silent Head Chance", min = 0, max = 100, value = 60, suffix = "%", tip = "Only used by Mixed"})
	silent:AddList({text = "Silent Priority", values = {"Crosshair", "Distance", "Lowest Health"}, tip = "Who gets the shot when several are inside the circle"})
	silent:AddSlider({text = "Silent Hit Chance", min = 1, max = 100, value = 85, suffix = "%", tip = "Share of shots that get redirected; the rest fly normally"})

	local checks = left:AddSection("Checks")
	checks:AddToggle({text = "Team Check", state = true, tip = "Ignore teammates (free-for-all is detected automatically)"})
	checks:AddToggle({text = "Visible Check", state = true})
	checks:AddToggle({text = "Ignore Spawn Shield", state = true, tip = "Skip players still inside their spawn force field"})
	checks:AddSlider({text = "Max Distance", flag = "Aim Max Distance", min = 25, max = 5000, value = 2000, suffix = " studs"})
	checks:AddSlider({text = "Prediction", min = 0, max = 0.3, value = 0, float = 0.01, suffix = " s",
		tip = "Arsenal counts hits where you see them; raise only for slow projectile weapons"})

	local human = right:AddSection("Humanize")
	human:AddSlider({text = "Smoothing", min = 1, max = 20, value = 5, float = 0.5, tip = "1 snaps instantly; higher eases in slower"})
	human:AddSlider({text = "Max Turn Speed", min = 30, max = 1500, value = 500, suffix = " deg/s", tip = "Caps how fast your view can swing, so no instant flicks"})
	human:AddSlider({text = "Reaction Time", min = 0, max = 500, value = 120, suffix = " ms", tip = "Pause before tracking a new target, randomized a little each time"})
	human:AddToggle({text = "Target Lock", state = true, tip = "Stay on the current target instead of switching to whoever is closest"})

	local fov = right:AddSection("FOV")
	fov:AddSlider({text = "FOV Radius", min = 20, max = 800, value = 120, suffix = " px"})
	fov:AddToggle({text = "Scale With Zoom", state = true, tip = "Shrinks the circle's world size back to normal while scoped"})
	fov:AddToggle({text = "Show FOV", state = true}):AddColor({text = "FOV Color", color = Color3.fromRGB(255, 255, 255)})
	fov:AddToggle({text = "Target Line"})
	fov:AddToggle({text = "Target Info", state = true, tip = "Name, health and distance of the current target under the circle"})

	local btSec = right:AddSection("Backtrack")
	btSec:AddToggle({text = "Backtrack", tip = "Your shots can hit where an enemy was a moment ago, not only where they are now"})
	btSec:AddSlider({text = "Backtrack Time", min = 50, max = 400, value = 200, suffix = " ms"})

	local auraSec = right:AddSection("Knife Aura")
	auraSec:AddToggle({text = "Knife Aura", tip = "With a knife out, swings at enemies in reach. Silent: your view never turns"})
	auraSec:AddSlider({text = "Aura Range", min = 4, max = 25, value = 10, suffix = " studs", tip = "Never longer than your knife's own reach"})
	auraSec:AddSlider({text = "Aura Angle", min = 180, max = 360, value = 360, suffix = " deg", tip = "180 only swings at what is in front of you; 360 swings at anyone around you"})
	auraSec:AddToggle({text = "Backstab Hitbox", tip = "Swings the instant an enemy is in reach, with their hitbox made much bigger and their body turned away from you on your screen, so the knife counts as a backstab. Enemies behind you are held in front of the knife instead"})
	auraSec:AddSlider({text = "Stab Reach", min = 6, max = 30, value = 14, suffix = " studs", tip = "How far away an enemy can be and still get stabbed; the hitbox is grown by this much"})
	auraSec:AddToggle({text = "Prefer Backstab", state = true, tip = "Picks enemies whose back is turned to you first"})

	local trig = right:AddSection("Triggerbot")
	trig:AddToggle({text = "Triggerbot", tip = "Fires when your crosshair is on an enemy"})
	trig:AddList({text = "Trigger Activation", values = {"Always", "With Aim Key"}})
	trig:AddList({text = "Fire Mode", values = {"Hold", "Tap"}, tip = "Hold suits automatics; Tap re-clicks for semi-autos"})
	trig:AddSlider({text = "Trigger Delay", min = 0, max = 300, value = 60, suffix = " ms"})

	local rage = library:AddTab("Rage")
	local rl, rr = rage:AddColumn(), rage:AddColumn()
	local rm = rl:AddSection("Master")
	rm:AddToggle({text = "Rage Mode", tip = "Master switch. Spinbot and 360 Autoshoot only run while this is on"})
	local sp = rl:AddSection("Spinbot")
	sp:AddToggle({text = "Spinbot", tip = "Turns your body on your screen and for everyone else. Your view is not affected"})
	sp:AddList({text = "Spin Mode", values = {"Spin", "Jitter", "Sway", "Backwards", "Random"},
		tip = "Spin turns all the way round; Jitter flips side to side behind you; Sway swings behind you; Backwards faces away; Random picks a new angle each tick"})
	sp:AddList({text = "Spin Direction", values = {"Clockwise", "Counter", "Alternate"}, tip = "Spin mode only"})
	sp:AddSlider({text = "Spinbot Speed", min = 30, max = 3000, value = 720, suffix = " deg/s", tip = "Spin turn rate; Sway swings at this many degrees a second"})
	sp:AddSlider({text = "Jitter Angle", min = 10, max = 180, value = 90, suffix = " deg"})
	sp:AddSlider({text = "Jitter Rate", min = 1, max = 30, value = 12, suffix = " Hz", tip = "Jitter flips and Random re-rolls this many times a second"})
	sp:AddSlider({text = "Sway Range", min = 10, max = 180, value = 60, suffix = " deg"})
	sp:AddToggle({text = "Spin While Moving", state = true})
	local af = rr:AddSection("360 Autoshoot")
	af:AddToggle({text = "360 Autoshoot", tip = "Shoots any enemy you can see in any direction, without turning your view"})
	af:AddList({text = "Rage Aim Part", values = {"Head", "UpperTorso", "Mixed"}})
	af:AddSlider({text = "Rage Head Chance", min = 0, max = 100, value = 60, suffix = "%", tip = "Only used by Mixed"})
	af:AddList({text = "Rage Priority", values = {"Distance", "Lowest Health", "Crosshair"}})
	af:AddSlider({text = "Autoshoot Range", min = 20, max = 2000, value = 500, suffix = " studs"})
	af:AddSlider({text = "Autoshoot Delay", min = 0, max = 300, value = 0, suffix = " ms", tip = "Wait after an enemy shows up before the first shot"})
	af:AddToggle({text = "Rage Visible Check", state = true, tip = "Only enemies with a clear line to them"})

	local movement = library:AddTab("Movement")
	local ml, mr = movement:AddColumn(), movement:AddColumn()
	local mg = ml:AddSection("Ground")
	mg:AddToggle({text = "Bunny Hop", tip = "Hold Space to jump on the exact frame you land, so no speed is lost to landing"})
	mg:AddSlider({text = "Bhop Gain", min = 0, max = 4, value = 1.5, float = 0.1, suffix = " studs/s", tip = "Speed added with every hop in a row, so the chain builds momentum"})
	mg:AddSlider({text = "Bhop Max Speed", min = 20, max = 44.8, value = 34, float = 0.5, suffix = " studs/s", tip = "Top speed of a chain; the game's own cap is 44.8"})
	mg:AddToggle({text = "Speed Boost", tip = "Multiplies the game's own walk speed, never past the game's own top speed"})
	mg:AddSlider({text = "Speed Multiplier", min = 1, max = 2, value = 1.2, float = 0.05, suffix = "x"})
	mg:AddToggle({text = "Jump Boost", tip = "Raises jump height; the game's own value is the floor"})
	mg:AddSlider({text = "Jump Boost Height", min = 3, max = 15, value = 5, float = 0.5, suffix = " studs"})
	local ma = mr:AddSection("Air")
	ma:AddToggle({text = "Infinite Jump", tip = "Space jumps again in the air. Very visible to others and the server"})

	local visuals = library:AddTab("Visuals")
	local vl, vr = visuals:AddColumn(), visuals:AddColumn()
	local esp = vl:AddSection("Players")
	espToggle = esp:AddToggle({text = "Enabled", flag = "ESP Enabled"})
	table.insert(binds, esp:AddBind({text = "ESP Key", mode = "toggle", callback = function()
		espToggle:SetState(not flags["ESP Enabled"])
	end}))
	esp:AddToggle({text = "Outline", state = true, tip = "See-through highlight on the whole body"})
	esp:AddToggle({text = "Boxes"})
	esp:AddToggle({text = "Health Bars", state = true})
	esp:AddToggle({text = "Tracers"})
	esp:AddToggle({text = "Offscreen Arrows", tip = "Points at players outside your view. Close ones are bigger, bolder and brighter"})
	esp:AddList({text = "Tracer Origin", values = {"Bottom", "Center", "Top"}})
	esp:AddToggle({text = "Hide Teammates", flag = "ESP Hide Team", state = true})
	esp:AddSlider({text = "Max Distance", flag = "ESP Max Distance", min = 50, max = 3000, value = 1500, suffix = " studs"})
	esp:AddSlider({text = "Fill Transparency", min = 0, max = 1, value = 0.8, float = 0.05})

	-- CS:GO-style chams: a copy of each body in a chosen material, plus a through-walls color.
	local chamsSec = vl:AddSection("Chams")
	local chamsToggle = chamsSec:AddToggle({text = "Chams", flag = "Chams Enabled", tip = "Paints enemies in a material you pick"})
	chamsToggle:AddColor({text = "Chams Color", color = Color3.fromRGB(170, 90, 255)})
	chamsSec:AddList({text = "Chams Material", values = {"Flat", "Glow", "ForceField", "Glass", "Metallic", "Pulse", "Wireframe"}})
	chamsSec:AddSlider({text = "Chams Transparency", min = 0, max = 0.9, value = 0, float = 0.05})
	chamsSec:AddToggle({text = "Rainbow Chams"})
	local xqz = chamsSec:AddToggle({text = "Through Walls", flag = "Chams XQZ", state = true, tip = "Shows enemies behind walls in the hidden color"})
	xqz:AddColor({text = "Hidden Color", color = Color3.fromRGB(255, 60, 120)})
	chamsSec:AddList({text = "Hidden Material", values = {"Flat", "Glow", "Outline", "Pulse", "Ghost"},
		tip = "Roblox can only draw through walls as a fill and outline, so these are the styles that work there"})
	chamsSec:AddToggle({text = "Chams Teammates"})

	local btChams = vl:AddSection("Backtrack Chams")
	btChams:AddToggle({text = "Backtrack Chams", tip = "A trail of playbacks of each enemy's whole body, brightest at the oldest moment and fading toward them. Hidden behind walls"})
		:AddColor({text = "Backtrack Color", color = Color3.fromRGB(110, 190, 255)})
	btChams:AddSlider({text = "Backtrack Chams Transparency", min = 0.1, max = 0.9, value = 0.45, float = 0.05})

	local hands = vl:AddSection("Hand Chams")
	local handToggle = hands:AddToggle({text = "Hand Chams", tip = "Your own arms in first person"})
	handToggle:AddColor({text = "Hand Color", color = Color3.fromRGB(80, 200, 255)})
	hands:AddList({text = "Hand Material", values = {"Flat", "Glow", "ForceField", "Glass", "Metallic", "Pulse", "Wireframe"}})
	local weaponToggle = hands:AddToggle({text = "Weapon Chams", tip = "Your gun in first person"})
	weaponToggle:AddColor({text = "Weapon Color", color = Color3.fromRGB(255, 120, 220)})
	hands:AddList({text = "Weapon Material", values = {"Flat", "Glow", "ForceField", "Glass", "Metallic", "Pulse", "Wireframe"}})

	local previewSec = vr:AddSection("Preview")
	-- replaced by the live preview after Init
	espUi.slot = previewSec:AddLabel(" ")

	local dropSec = vr:AddSection("Drops")
	dropSec:AddToggle({text = "Drop ESP", tip = "Marks the health and ammo that players drop when they die"})
	dropSec:AddToggle({text = "HP Drops", state = true}):AddColor({text = "HP Drop Color", color = Color3.fromRGB(80, 255, 120)})
	dropSec:AddToggle({text = "Ammo Drops", state = true}):AddColor({text = "Ammo Drop Color", color = Color3.fromRGB(255, 200, 70)})
	dropSec:AddSlider({text = "Drop Max Distance", min = 50, max = 1000, value = 300, suffix = " studs"})

	local camSec = vr:AddSection("Camera")
	camSec:AddToggle({text = "Custom FOV", tip = "Widens or narrows your view. Scopes still zoom in from it"})
	camSec:AddSlider({text = "Field Of View", min = 40, max = 120, value = 90, suffix = " deg"})

	local tpSec = vr:AddSection("Third Person")
	local tpToggle = tpSec:AddToggle({text = "Third Person", tip = "Over-the-shoulder camera like Fortnite or Rivals. Your shots still come out of the camera"})
	table.insert(binds, tpSec:AddBind({text = "Third Person Key", mode = "toggle", callback = function()
		tpToggle:SetState(not flags["Third Person"])
	end}))
	table.insert(binds, tpSec:AddBind({text = "Swap Shoulder Key", mode = "toggle", callback = function()
		flags["Shoulder Flip"] = not flags["Shoulder Flip"]
	end}))
	tpSec:AddSlider({text = "Camera Distance", min = 3, max = 15, value = 7, float = 0.5, suffix = " studs"})
	tpSec:AddSlider({text = "Shoulder Offset", min = 0, max = 4, value = 1.8, float = 0.1, suffix = " studs"})
	tpSec:AddSlider({text = "Camera Height", min = -1, max = 3, value = 0.6, float = 0.1, suffix = " studs"})
	tpSec:AddSlider({text = "Camera Smoothing", min = 1, max = 20, value = 10, float = 1, tip = "Higher follows faster"})
	tpSec:AddToggle({text = "Zoom In When Aiming", state = true, tip = "Pulls the camera closer while aiming down sights"})
	tpSec:AddToggle({text = "Face Aim Direction", state = true, tip = "Turns your body to where you aim"})
	tpSec:AddToggle({text = "Hide Viewmodel", state = true, tip = "Hides the first-person arms and gun"})

	local text = vr:AddSection("Text")
	text:AddToggle({text = "Names", flag = "ESP Names", state = true})
	text:AddToggle({text = "Health Text", state = true, tip = "Number beside the health bar"})
	text:AddToggle({text = "Weapon", flag = "ESP Weapon", state = true})
	text:AddToggle({text = "Distance", flag = "ESP Distance", state = true})
	text:AddSlider({text = "Text Size", min = 10, max = 20, value = 13})

	local colors = vr:AddSection("Colors")
	colors:AddColor({text = "Enemy Color", color = Color3.fromRGB(235, 60, 60)})
	colors:AddToggle({text = "Visibility Colors", state = true, tip = "Enemies in line of sight get their own color"})
	colors:AddColor({text = "Visible Color", color = Color3.fromRGB(255, 150, 40)})
	colors:AddColor({text = "Team Color", color = Color3.fromRGB(70, 160, 255)})
	colors:AddColor({text = "Target Color", color = Color3.fromRGB(255, 255, 0), tip = "Current aimbot target"})

	-- Local only: the viewmodel reads these player values on every equip; the server never sees them.
	local function names(folder, first)
		local list = {}
		for _, c in ipairs(folder:GetChildren()) do table.insert(list, c.Name) end
		table.sort(list)
		if first then table.insert(list, 1, first) end
		return list
	end
	local skins = library:AddTab("Skins")
	local sl, sr = skins:AddColumn(), skins:AddColumn()
	local inspect = sl:AddSection("Inspect")
	skinUi.view = inspect:AddViewport({text = "nil", height = 240, placeholder = "Pick a skin or knife on the right",
		tip = "Drag to turn it. Shows whichever card you clicked last"})
	inspect:AddList({text = "Preview Weapon", values = previewGuns(), tip = "Gun the skin is shown on"})
	inspect:AddList({text = "Preview Animation", values = {"Inspect", "Idle", "Equip", "Fire", "Reload"}})

	local loadout = sl:AddSection("Loadout")
	loadout:AddToggle({text = "Skin Changer", tip = "Puts the selected skin on every gun. Only you see it; switch weapons to apply"})
	shops.skin.label = loadout:AddLabel("Skin: none")
	loadout:AddList({text = "Skin Effect", values = names(ReplicatedStorage.ItemUnusuals.WeaponSkins, "None"),
		tip = "Particle effect on the muzzle (not shown in the preview)"})
	local effectColor = loadout:AddToggle({text = "Custom Effect Color", tip = "Recolors the skin effect's particles"})
	effectColor:AddColor({text = "Effect Color", color = Color3.fromRGB(255, 80, 200)})
	loadout:AddDivider()
	loadout:AddToggle({text = "Knife Changer", tip = "Swaps your knife. Only you see it; switch to your knife to apply"})
	shops.knife.label = loadout:AddLabel("Knife: none")
	loadout:AddDivider()
	loadout:AddToggle({text = "Sleeve Changer", tip = "Only you see it. Switch weapons or respawn to apply"})
	shops.sleeve.label = loadout:AddLabel("Sleeves: none")
	loadout:AddDivider()
	loadout:AddToggle({text = "Kill Effect Changer", tip = "Your kills play the effect you pick. Only you see it"})
	shops.kill.label = loadout:AddLabel("Kill Effect: none")

	-- Restyles whatever skin is on your gun and in the preview. Only you see it.
	local custom = sl:AddSection("Customization")
	local skinHue = custom:AddToggle({text = "Custom Skin Hue", tip = "Tints the skin texture on your gun and the preview"})
	skinHue:AddColor({text = "Skin Hue", color = Color3.fromRGB(120, 200, 255)})
	custom:AddToggle({text = "Rainbow Skin", tip = "Cycles the skin's tint through every color"})
	custom:AddSlider({text = "Rainbow Speed", min = 0.05, max = 2, value = 0.3, float = 0.05, suffix = " /s"})
	custom:AddSlider({text = "Skin Brightness", min = 0, max = 3, value = 1, float = 0.05, suffix = "x"})
	custom:AddSlider({text = "Pattern Scale", min = 0.25, max = 4, value = 1, float = 0.05, suffix = "x",
		tip = "Below 1 tiles the pattern smaller, above 1 stretches it"})
	custom:AddList({text = "Skin Material", values = {"Default", "Neon", "ForceField", "Glass", "Foil", "SmoothPlastic", "Metal"}})

	-- One inventory section with a category switch, sized to fit the column so only the card grid
	-- scrolls (two stacked grids inside a scrolling column fought over the mouse wheel).
	-- The placeholder row is replaced by the grids after Init; the hidden fields hold each pick so
	-- configs save and restore it like any other control.
	local browse = sr:AddSection("Inventory")
	browse:AddList({text = "Category", flag = "Inventory Category", values = {"Weapon Skins", "Knives", "Sleeves", "Kill Effects"}})
	skinUi.search = browse:AddBox({text = "Search", flag = "Inventory Search", tip = "Filters by name as you type"})
	local rarities, seen = {"All"}, {}
	for _, shop in ipairs({shops.skin, shops.knife, shops.sleeve, shops.kill}) do
		for _, r in ipairs(rarityFilter(shop)) do
			if r ~= "All" and not seen[r] then seen[r] = true table.insert(rarities, r) end
		end
	end
	browse:AddList({text = "Rarity", flag = "Inventory Rarity", values = rarities})
	shops.skin.slot = browse:AddLabel(" ")
	for _, shop in ipairs({shops.skin, shops.knife, shops.sleeve, shops.kill}) do
		shop.saved = browse:AddBox({text = shop.flag, flag = shop.flag})
	end

	local worldTab = library:AddTab("World")
	local wl, wr = worldTab:AddColumn(), worldTab:AddColumn()
	local world = wl:AddSection("Lighting")
	world:AddToggle({text = "Fullbright"})
	world:AddToggle({text = "No Fog"})
	world:AddToggle({text = "Time Of Day", tip = "Locks the clock; Day Cycle overrides it"})
	world:AddSlider({text = "Clock Time", min = 0, max = 24, value = 0, float = 0.1, suffix = " h"})
	world:AddToggle({text = "Day Cycle", tip = "Runs the sun and moon around the sky"})
	world:AddSlider({text = "Cycle Speed", min = 0.05, max = 3, value = 0.4, float = 0.05, suffix = " h/s"})

	local grade = wl:AddSection("Color Grading")
	local gradeToggle = grade:AddToggle({text = "Color Grading", tip = "Tints and grades the whole screen"})
	gradeToggle:AddColor({text = "World Tint", color = Color3.fromRGB(255, 210, 255)})
	grade:AddSlider({text = "Saturation", min = -1, max = 2, value = 0.3, float = 0.05})
	grade:AddSlider({text = "Contrast", min = -1, max = 1, value = 0.15, float = 0.05})
	grade:AddSlider({text = "Exposure", min = -1, max = 1, value = 0, float = 0.05})
	grade:AddToggle({text = "Rainbow World", tip = "Cycles the tint through every color"})
	grade:AddSlider({text = "Rainbow World Speed", min = 0.02, max = 1, value = 0.1, float = 0.02, suffix = " /s"})

	local fx = wl:AddSection("Effects")
	fx:AddToggle({text = "Bloom"})
	fx:AddSlider({text = "Bloom Intensity", min = 0, max = 3, value = 1, float = 0.05})
	fx:AddSlider({text = "Bloom Size", min = 0, max = 56, value = 24})
	fx:AddSlider({text = "Bloom Threshold", min = 0, max = 3, value = 0.9, float = 0.05, tip = "Lower makes more things glow"})
	fx:AddToggle({text = "Sun Rays"})
	fx:AddSlider({text = "Sun Rays Intensity", min = 0, max = 1, value = 0.25, float = 0.01})
	fx:AddToggle({text = "Blur"})
	fx:AddSlider({text = "Blur Size", min = 0, max = 24, value = 4})

	local skySec = wr:AddSection("Sky")
	skySec:AddToggle({text = "Sky Lighting", state = true,
		tip = "Each sky below is a preset: it brings lighting, color grading, bloom and weather that match it"})
	skySec:AddToggle({text = "Rainbow Sky", tip = "Cycles the haze color"})
	skyUi.names = {"Map Default", "Toxic", "Golden Sunset", "Clear Day", "Scary Red", "Purple Nebula", "Snow", "Night City", "Aurora Galaxy", "Dark Storm", "Pink", "Space Planet"}
	skyUi.list = skySec:AddList({text = "Sky Image", values = skyUi.names})
	-- replaced by a picture grid after Init; the list above keeps the pick for configs
	skyUi.slot = skySec:AddLabel(" ")
	skyUi.idBox = skySec:AddBox({text = "Skybox ID", tip = "A decal/texture asset id put on all six faces; overrides Sky Image. Erase it to go back to the picked sky"})
	skySec:AddToggle({text = "Spin Sky", tip = "Turns the skybox slowly"})
	skySec:AddSlider({text = "Spin Speed", min = 0.5, max = 30, value = 3, float = 0.5, suffix = " deg/s"})
	skySec:AddToggle({text = "Hide Sun & Moon"})
	skySec:AddSlider({text = "Stars", min = 0, max = 5000, value = 3000, tip = "Shown at night"})

	local amb = wr:AddSection("Ambience")
	amb:AddToggle({text = "Particles", flag = "Ambient Particles", tip = "Weather around you; only you see it"})
	amb:AddList({text = "Particle Type", values = {"Snow", "Rain", "Fireflies", "Embers", "Sakura"}})
	amb:AddSlider({text = "Particle Amount", min = 0.1, max = 3, value = 1, float = 0.1, suffix = "x"})
end

local container = Instance.new("Folder")
container.Name = "XHAsESP"
-- Potassium's gethui can throw during a reload; CoreGui is the fallback.
local okHui, hui = pcall(function() return gethui and gethui() end)
container.Parent = (okHui and hui) or game:GetService("CoreGui")

local FONT = Drawing.Fonts and Drawing.Fonts.Plex or 2

local function newDrawing(kind, props)
	local d = Drawing.new(kind)
	for k, v in pairs(props) do d[k] = v end
	return d
end

local function newText(center)
	return newDrawing("Text", {Center = center, Outline = true, Font = FONT, Visible = false})
end

-- Drawing text width; some executors lack TextBounds, so estimate from the size.
local function textWidth(t)
	local ok, b = pcall(function() return t.TextBounds end)
	return ok and b and b.X or #t.Text * t.Size * 0.5
end

local fovCircle = newDrawing("Circle", {Thickness = 1, NumSides = 64, Filled = false, Visible = false})
local targetLine = newDrawing("Line", {Thickness = 1, Visible = false})
local targetInfo = newText(true)

local esp = {}

local function makeEsp(player)
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Parent = container
	-- Drawing Transparency is opacity: 1 is solid.
	local e = {
		hl = hl,
		box = newDrawing("Square", {Thickness = 1, Filled = false, Transparency = 0.8}),
		boxOutline = newDrawing("Square", {Thickness = 3, Filled = false, Color = Color3.new(0, 0, 0), Transparency = 0.5}),
		tracer = newDrawing("Line", {Thickness = 1, Transparency = 0.5}),
		barBack = newDrawing("Square", {Filled = true, Color = Color3.new(0, 0, 0), Transparency = 0.6}),
		bar = newDrawing("Square", {Filled = true, Transparency = 0.9}),
		name = newText(true),
		info = newText(true),
		hp = newText(false),
		arrowOutline = newDrawing("Triangle", {Filled = false, Thickness = 1, Color = Color3.new(0, 0, 0)}),
		arrow = newDrawing("Triangle", {Filled = true}),
	}
	esp[player] = e
	return e
end

local DRAWINGS = {"box", "boxOutline", "tracer", "barBack", "bar", "name", "info", "hp", "arrowOutline", "arrow"}

local function hideEsp(e)
	e.active = false
	e.hl.Enabled = false
	for _, k in ipairs(DRAWINGS) do e[k].Visible = false end
end

local function dropEsp(player)
	local e = esp[player]
	if not e then return end
	e.hl:Destroy()
	for _, k in ipairs(DRAWINGS) do e[k]:Remove() end
	esp[player] = nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- Filter = 4 fixed slots + every see-through part found so far. Maps have hundreds of glass panes,
-- invisible clips and non-solid props; each is learned once on first hit and skipped after that.
local filter, passThrough, filterDirty = {}, {}, true
local FIXED = 4

local function refreshFilter()
	local base = {LocalPlayer.Character or false, workspace.CurrentCamera,
		workspace:FindFirstChild("Ray_Ignore") or false, workspace:FindFirstChild("Debris") or false}
	for i = 1, FIXED do
		if filter[i] ~= base[i] then filter[i], filterDirty = base[i], true end
	end
	-- New map: forget the old map's parts.
	if #filter > FIXED + 3000 then
		for i = #filter, FIXED + 1, -1 do filter[i] = nil end
		passThrough, filterDirty = {}, true
	end
	if filterDirty then
		local list = {}
		for i = 1, #filter do if filter[i] then table.insert(list, filter[i]) end end
		rayParams.FilterDescendantsInstances = list
		filterDirty = false
	end
end

-- Same idea as the game's own ray rules (GravityRaycastModule): only solid, opaque parts stop it.
-- Glass, invisible walls, stair clips and non-collidable props do not. Characters always block.
local function seeThrough(part)
	if passThrough[part] then return true end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then return false end
	local clear = not part.CanCollide or part.Transparency >= 0.3 or part.Name == "StairCLIP"
		or part.Material == Enum.Material.Glass or part.Material == Enum.Material.ForceField
		or part:IsDescendantOf(workspace:FindFirstChild("Destructable") or part)
	if clear then
		passThrough[part] = true
		table.insert(filter, part)
		filterDirty = true
	end
	return clear
end

-- First part that would really stop a bullet between origin and origin + dir, or nil.
local function castThrough(origin, dir)
	for _ = 1, 8 do
		refreshFilter()
		local hit = workspace:Raycast(origin, dir, rayParams)
		if not hit or not seeThrough(hit.Instance) then return hit end
	end
	return nil
end

-- Weapon models (HWRAP_*) have CanQuery off, so rays already pass through them.
local function lineOfSight(part, char)
	local origin = workspace.CurrentCamera.CFrame.Position
	local hit = castThrough(origin, part.Position - origin)
	return not hit or hit.Instance:IsDescendantOf(char)
end

local function drawPlayer(player, camera)
	local char = player.Character
	local enemy = isEnemy(player)
	local root = isAlive(player) and char.HumanoidRootPart
	local dist = root and (camera.CFrame.Position - root.Position).Magnitude
	local show = flags["ESP Enabled"] and root and dist <= flags["ESP Max Distance"]
		and not (not enemy and flags["ESP Hide Team"])
	local e = esp[player]
	if not show then
		if e then hideEsp(e) end
		return
	end
	e = e or makeEsp(player)
	local isTarget = state.target and state.target.player == player
	local seen = enemy and flags["Visibility Colors"] and not isTarget
		and lineOfSight(char:FindFirstChild("HeadHB") or root, char)
	local color = flags[isTarget and "Target Color" or seen and "Visible Color" or enemy and "Enemy Color" or "Team Color"]
	e.hl.Adornee = char
	e.hl.OutlineColor = color
	e.hl.FillColor = color
	-- with chams on this player, chams own the fill; two fills stacked into a grey mush
	local chammed = flags["Chams Enabled"] and (enemy or flags["Chams Teammates"])
	e.hl.FillTransparency = chammed and 1 or flags["Fill Transparency"]
	e.hl.Enabled = flags["Outline"] == true
	local extra = {}
	local weapon = stat(player, "EquippedTool")
	if flags["ESP Weapon"] and weapon and weapon ~= "" then table.insert(extra, weapon) end
	if flags["ESP Distance"] then table.insert(extra, string.format("%dm", dist)) end
	-- Screen geometry is placed every frame by placeDrawings; this records what to draw.
	e.nameText = flags["ESP Names"] and player.Name or ""
	e.infoText = table.concat(extra, "  ·  ")
	e.char, e.player, e.color, e.active = char, player, color, true
end

local function project(camera, pos)
	return camera:WorldToViewportPoint(pos)
end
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
			for _, point in ipairs({cf.Position + cf.UpVector * half, cf.Position - cf.UpVector * half}) do
				local p, onScreen = project(camera, point)
				-- Points behind the camera project mirrored; skip them.
				if p.Z > 0 then
					if onScreen then any = true end
					minX, minY = math.min(minX, p.X), math.min(minY, p.Y)
					maxX, maxY = math.max(maxX, p.X), math.max(maxY, p.Y)
				end
			end
		end
	end
	if not any then return nil end
	local h = maxY - minY
	local w = math.max(maxX - minX, h * 0.45) + 4
	local cx = (minX + maxX) / 2
	-- Whole pixels keep 1px box lines crisp.
	return math.floor(cx - w / 2), math.floor(minY - 2), math.floor(w), math.floor(h + 4)
end

-- Layout, all anchored to the box: name centered above, weapon · distance centered below,
-- health bar 4px left of the box, health number left of the bar at the fill line.
-- Out-of-view players get an arrow on a ring around the crosshair. Distance is the threat: far ones are
-- small and faint, close ones grow, turn opaque and brighten.
local ARROW_FAR = 250
local function placeArrow(e, camera, viewport)
	local root = e.char and e.char:FindFirstChild("HumanoidRootPart")
	if not (flags["Offscreen Arrows"] and e.active and root) then return end
	local rel = camera.CFrame:PointToObjectSpace(root.Position)
	local dir = Vector2.new(rel.X, -rel.Y)
	dir = dir.Magnitude > 1e-3 and dir.Unit or Vector2.new(0, 1)
	local near = 1 - math.clamp((camera.CFrame.Position - root.Position).Magnitude / ARROW_FAR, 0, 1)
	near = near * near * (3 - 2 * near)
	local size = 9 + 19 * near
	local pos = viewport / 2 + dir * math.min(viewport.X, viewport.Y) * 0.36
	local perp = Vector2.new(-dir.Y, dir.X)
	local base = pos - dir * size * 0.5
	local a, b, c = pos + dir * size, base + perp * size * 0.65, base - perp * size * 0.65
	local opacity = 0.25 + 0.75 * near
	e.arrow.PointA, e.arrow.PointB, e.arrow.PointC = a, b, c
	e.arrow.Color = e.color:Lerp(Color3.new(1, 1, 1), near * 0.4)
	e.arrow.Transparency = opacity
	e.arrowOutline.PointA, e.arrowOutline.PointB, e.arrowOutline.PointC = a, b, c
	e.arrowOutline.Thickness = 1 + 2 * near
	e.arrowOutline.Transparency = opacity * 0.8
	e.arrow.Visible, e.arrowOutline.Visible = true, true
end

local function placeOne(e, camera, viewport)
	local x, y, w, h
	if e.active and e.char and e.char.Parent then
		x, y, w, h = screenBounds(camera, e.char)
	end
	e.arrow.Visible, e.arrowOutline.Visible = false, false
	if not x then
		for _, k in ipairs(DRAWINGS) do e[k].Visible = false end
		placeArrow(e, camera, viewport)
		return
	end
	local size = flags["Text Size"]
	local color = e.color

	e.box.Visible = flags["Boxes"] == true
	e.boxOutline.Visible = e.box.Visible
	e.box.Position, e.box.Size, e.box.Color = Vector2.new(x, y), Vector2.new(w, h), color
	e.boxOutline.Position, e.boxOutline.Size = e.box.Position, e.box.Size

	e.name.Visible = e.nameText ~= ""
	e.name.Text, e.name.Size, e.name.Color = e.nameText, size, color
	e.name.Position = Vector2.new(x + w / 2, y - size - 3)

	e.info.Visible = e.infoText ~= ""
	e.info.Text, e.info.Size, e.info.Color = e.infoText, size - 1, Color3.fromRGB(230, 230, 230)
	e.info.Position = Vector2.new(x + w / 2, y + h + 3)

	local frac = math.clamp((stat(e.player, "Health") or 0) / math.max(stat(e.player, "MaxHealth") or 100, 1), 0, 1)
	local hpColor = Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(60, 255, 90), frac)
	local showBar = flags["Health Bars"] == true
	e.barBack.Visible, e.bar.Visible = showBar, showBar
	e.barBack.Position, e.barBack.Size = Vector2.new(x - 6, y - 1), Vector2.new(4, h + 2)
	e.bar.Color = hpColor
	e.bar.Position, e.bar.Size = Vector2.new(x - 5, y + math.floor(h * (1 - frac))), Vector2.new(2, math.ceil(h * frac))

	-- Hidden at full health so the column stays clean; follows the fill line otherwise.
	e.hp.Visible = flags["Health Text"] == true and frac < 1
	e.hp.Text, e.hp.Size, e.hp.Color = tostring(math.floor(frac * 100 + 0.5)), size - 2, hpColor
	local hpX = (showBar and x - 8 or x - 2) - textWidth(e.hp)
	e.hp.Position = Vector2.new(hpX, math.clamp(y + h * (1 - frac) - (size - 2) / 2, y - 2, y + h - size + 2))

	local origin = flags["Tracer Origin"]
	e.tracer.Visible = flags["Tracers"] == true
	e.tracer.Color = color
	e.tracer.From = origin == "Center" and viewport / 2 or origin == "Top" and Vector2.new(viewport.X / 2, 0)
		or Vector2.new(viewport.X / 2, viewport.Y)
	e.tracer.To = Vector2.new(x + w / 2, origin == "Top" and y or y + h)
end

-- Runs after every camera bind, so 2D drawings never lag a frame behind the body.
local function placeDrawings()
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	for _, e in pairs(esp) do
		if not pcall(placeOne, e, camera, viewport) then
			for _, k in ipairs(DRAWINGS) do e[k].Visible = false end
		end
	end
end

local function updateEsp()
	local camera = workspace.CurrentCamera
	for _, player in ipairs(Players:GetPlayers()) do
		-- Isolated per player: one half-loaded character must not blank everyone else.
		if player ~= LocalPlayer and not pcall(drawPlayer, player, camera) and esp[player] then
			hideEsp(esp[player])
		end
	end
end

-- Scoping lowers the camera FOV; the circle shrinks with it so it covers the same world area.
local function fovRadius()
	local camera = workspace.CurrentCamera
	state.baseFov = math.max(state.baseFov, camera.FieldOfView)
	local r = flags["FOV Radius"]
	if flags["Scale With Zoom"] and camera.FieldOfView < state.baseFov then
		r *= math.tan(math.rad(state.baseFov / 2)) / math.tan(math.rad(camera.FieldOfView / 2))
	end
	return r
end

-- The visible Head is transparent; HeadHB is the hitbox the game scores headshots on.
local HEAD = {"HeadHB", "Head"}
local BODY = {"UpperTorso", "LowerTorso", "HumanoidRootPart"}

local function partsFor(mode, wantHead)
	if mode == "Head" or (mode == "Mixed" and wantHead) then return HEAD, BODY end
	if mode == "Closest" then return {"HeadHB", "UpperTorso", "LowerTorso"}, nil end
	return BODY, HEAD
end

-- Best part of one player and its screen distance from the crosshair, or nil.
local function canTarget(player)
	local char = player.Character
	return player ~= LocalPlayer and isAlive(player) and isEnemy(player)
		and not (flags["Ignore Spawn Shield"] and char:FindFirstChildOfClass("ForceField"))
		and (workspace.CurrentCamera.CFrame.Position - char.HumanoidRootPart.Position).Magnitude <= flags["Aim Max Distance"]
end

local function aimPoint(player, maxScreen, wantHead, partMode, forceVisible)
	local camera = workspace.CurrentCamera
	local char = player.Character
	if not canTarget(player) then return nil end
	local mouse = UserInputService:GetMouseLocation()
	partMode = partMode or flags["Aim Part"]
	local primary, fallback = partsFor(partMode, wantHead)
	local function scan(names)
		local best, bestScore = nil, maxScreen
		for _, name in ipairs(names) do
			local part = char:FindFirstChild(name)
			if part then
				local screen, onScreen = project(camera, part.Position)
				local score = (Vector2.new(screen.X, screen.Y) - mouse).Magnitude
				if onScreen and score < bestScore and (not (flags["Visible Check"] or forceVisible) or lineOfSight(part, char)) then
					best, bestScore = part, score
					-- Head/body groups are one spot each; the first visible part is enough.
					if names ~= primary or partMode ~= "Closest" then break end
				end
			end
		end
		return best, bestScore
	end
	local best, score = scan(primary)
	if not best and fallback and flags["Body Fallback"] then best, score = scan(fallback) end
	return best and {player = player, part = best, root = char.HumanoidRootPart}, score
end

local function priorityScore(t, screenScore, mode)
	mode = mode or flags["Priority"]
	if mode == "Distance" then
		return (workspace.CurrentCamera.CFrame.Position - t.root.Position).Magnitude
	elseif mode == "Lowest Health" then
		return stat(t.player, "Health") or 100
	end
	return screenScore
end

local function findTarget(radius)
	local lock = state.lock
	local found
	-- A locked target survives until it leaves 1.5x the FOV, dies or goes out of sight.
	if lock and flags["Target Lock"] then
		found = aimPoint(lock.player, radius * 1.5, lock.wantHead)
	end
	if not found then
		local best = math.huge
		for _, player in ipairs(Players:GetPlayers()) do
			-- Mixed rolls head/body once per player and keeps it until the lock is lost.
			if state.rolls[player] == nil then state.rolls[player] = math.random(100) <= flags["Head Chance"] end
			local t, screenScore = aimPoint(player, radius, state.rolls[player])
			if t then
				local s = priorityScore(t, screenScore)
				if s < best then found, best = t, s end
			end
		end
	end
	if not found then
		state.lock = nil
		state.rolls = {}
		return nil
	end
	if not lock or lock.player ~= found.player then
		lock = {
			player = found.player,
			wantHead = state.rolls[found.player],
			reactAt = os.clock() + flags["Reaction Time"] / 1000 * (0.75 + math.random() * 0.5),
		}
		state.lock = lock
	end
	found.reactAt = lock.reactAt
	found.pos = found.part.Position + found.root.AssemblyLinearVelocity * flags["Prediction"]
	return found
end

local function aimActive()
	return flags["Aimbot"] and not flags["Silent Aim"] and (flags["Activation"] == "Always" or flags["Aimbot Key"])
end

local function applyAimbot(dt)
	local t = state.target
	if not (aimActive() and t and isAlive(LocalPlayer)) or library.open then return end
	if os.clock() < t.reactAt then return end
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local want = (t.pos - cf.Position).Unit
	local look = cf.LookVector
	local angle = math.deg(math.acos(math.clamp(look:Dot(want), -1, 1)))
	-- Deadzone: already on target, leave the view alone instead of micro-correcting.
	if angle < 0.05 then return end
	-- Frame-rate independent ease, then capped so big swings take time.
	local s = math.max(flags["Smoothing"], 1)
	local alpha = s <= 1 and 1 or 1 - (1 - 1 / s) ^ (dt * 60)
	local step = math.min(angle * alpha, flags["Max Turn Speed"] * dt)
	local dir = look:Lerp(want, step / angle).Unit
	camera.CFrame = CFrame.lookAt(cf.Position, cf.Position + dir)
end

local function releaseTrigger()
	local tr = state.trigger
	if tr.down then
		tr.down = false
		pcall(mouse1release)
	end
	tr.since = nil
end

-- Crosshair ray from the camera center; fires only for living enemies the aim checks allow.
local function updateTrigger()
	local tr = state.trigger
	local active = flags["Triggerbot"] and not library.open and isAlive(LocalPlayer)
		and (flags["Trigger Activation"] == "Always" or flags["Aimbot Key"])
		and (not isrbxactive or isrbxactive())
	local onEnemy = false
	if active then
		local cf = workspace.CurrentCamera.CFrame
		local hit = castThrough(cf.Position, cf.LookVector * 2000)
		local model = hit and hit.Instance:FindFirstAncestorOfClass("Model")
		local player = model and Players:GetPlayerFromCharacter(model)
		onEnemy = player ~= nil and player ~= LocalPlayer and isAlive(player) and isEnemy(player)
			and not (flags["Ignore Spawn Shield"] and model:FindFirstChildOfClass("ForceField"))
	end
	if not onEnemy then
		releaseTrigger()
		return
	end
	local now = os.clock()
	tr.since = tr.since or now
	if now - tr.since < flags["Trigger Delay"] / 1000 then return end
	if flags["Fire Mode"] == "Tap" then
		if tr.down then
			tr.down = false
			mouse1release()
		elseif now - tr.lastTap >= 0.12 then
			tr.down, tr.lastTap = true, now
			mouse1press()
		end
	elseif not tr.down then
		tr.down = true
		mouse1press()
	end
end

local function drawFov(radius)
	local mouse = UserInputService:GetMouseLocation()
	-- Drawing properties reject nil, so coerce every Visible to a boolean.
	local on = flags["Aimbot"] == true or flags["Silent Aim"] == true
	fovCircle.Visible = on and flags["Show FOV"] == true
	fovCircle.Position = mouse
	fovCircle.Radius = radius
	fovCircle.Color = flags["FOV Color"]
	local t = state.target
	local screen, onScreen
	if t then screen, onScreen = project(workspace.CurrentCamera, t.pos) end
	targetLine.Visible = on and flags["Target Line"] == true and onScreen == true
	if targetLine.Visible then
		targetLine.From = mouse
		targetLine.To = Vector2.new(screen.X, screen.Y)
		targetLine.Color = flags["Target Color"]
	end
	targetInfo.Visible = on and flags["Target Info"] == true and t ~= nil
	if targetInfo.Visible then
		local dist = (workspace.CurrentCamera.CFrame.Position - t.root.Position).Magnitude
		targetInfo.Text = string.format("%s  ·  %d hp  ·  %dm", t.player.Name, math.floor(stat(t.player, "Health") or 0), dist)
		targetInfo.Size = flags["Text Size"]
		targetInfo.Color = flags["Target Color"]
		targetInfo.Position = mouse + Vector2.new(0, radius + 6)
	end
end

-- World settings restore to what the game had when they were turned on.
local saved = {}
local function override(key, inst, prop, active, value)
	if active then
		if saved[key] == nil then saved[key] = {inst, inst[prop]} end
		inst[prop] = value
	elseif saved[key] ~= nil then
		pcall(function() inst[prop] = saved[key][2] end)
		saved[key] = nil
	end
end

local unloaded = false
local function updateWorld()
	local full = not unloaded and flags["Fullbright"] == true
	local noFog = not unloaded and flags["No Fog"] == true
	override("Ambient", Lighting, "Ambient", full, Color3.new(1, 1, 1))
	override("OutdoorAmbient", Lighting, "OutdoorAmbient", full, Color3.new(1, 1, 1))
	override("Brightness", Lighting, "Brightness", full, 2)
	override("GlobalShadows", Lighting, "GlobalShadows", full, false)
	override("FogEnd", Lighting, "FogEnd", noFog, 1e6)
	override("FogStart", Lighting, "FogStart", noFog, 1e6)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then override("Density", atmosphere, "Density", noFog, 0) end
end

-- World vibes: our own Lighting effects (made while on, destroyed when off), skybox/atmosphere/clock
-- overrides through override() so the map's values come back, and a weather emitter over the camera.
-- Skybox images from popular public Toolbox skies (faces Bk, Dn, Ft, Lf, Rt, Up), checked in game.
local SKY_IMAGES = {
	["Golden Sunset"] = {"rbxassetid://541743453", "rbxassetid://541743443", "rbxassetid://541743446", "rbxassetid://541743436", "rbxassetid://541743435", "rbxassetid://541743441"},
	["Pink"] = {"http://www.roblox.com/asset/?id=151165214", "http://www.roblox.com/asset/?id=151165197", "http://www.roblox.com/asset/?id=151165224", "http://www.roblox.com/asset/?id=151165191", "http://www.roblox.com/asset/?id=151165206", "http://www.roblox.com/asset/?id=151165227"},
	["Aurora Galaxy"] = {"rbxassetid://116533337330584", "rbxassetid://80054106187171", "rbxassetid://94459139270943", "rbxassetid://116368999680791", "rbxassetid://125758104196312", "rbxassetid://107060226443967"},
	["Purple Nebula"] = {"rbxassetid://129876530632297", "rbxassetid://108406529909981", "rbxassetid://104400530594543", "rbxassetid://73372229972523", "rbxassetid://87408857415924", "rbxassetid://137817405681365"},
	["Snow"] = {"http://www.roblox.com/asset/?id=155657655", "http://www.roblox.com/asset/?id=155674246", "http://www.roblox.com/asset/?id=155657609", "http://www.roblox.com/asset/?id=155657671", "http://www.roblox.com/asset/?id=155657619", "http://www.roblox.com/asset/?id=155674931"},
	["Clear Day"] = {"rbxassetid://8416699004", "rbxassetid://8416698655", "rbxassetid://8416699234", "rbxassetid://8416699545", "rbxassetid://8416699883", "rbxassetid://8416700741"},
	["Dark Storm"] = {"http://www.roblox.com/asset/?id=150283828", "http://www.roblox.com/asset/?id=150283728", "http://www.roblox.com/asset/?id=150283781", "http://www.roblox.com/asset/?id=150283702", "http://www.roblox.com/asset/?id=150283748", "http://www.roblox.com/asset/?id=150283877"},
	["Night City"] = {"rbxassetid://8773003048", "rbxassetid://8773048741", "rbxassetid://8772999470", "rbxassetid://8773005696", "rbxassetid://8773001251", "rbxassetid://8777332629"},
	["Scary Red"] = {"rbxassetid://108929045660200", "rbxassetid://78646480540009", "rbxassetid://90546017435179", "rbxassetid://109838453114563", "rbxassetid://94190734796082", "rbxassetid://126944775797063"},
	["Space Planet"] = {"rbxassetid://15753305495", "rbxassetid://15753362674", "rbxassetid://15753305823", "rbxassetid://15753310707", "rbxassetid://15753304774", "rbxassetid://15753304473"},
	["Toxic"] = {"rbxassetid://566611187", "rbxassetid://566613198", "rbxassetid://566611142", "rbxassetid://566611266", "rbxassetid://566611300", "rbxassetid://566611218"},
}
-- Each skybox is its own preset. Its tone, brightness and saturation were measured from the sky's side
-- faces; the lighting below is built from them so the world matches the picture.
local SKY_TONES = {
	["Golden Sunset"] = {Color3.fromRGB(255, 138, 33), 0.78, 0.87, "Embers"},
	["Pink"] = {Color3.fromRGB(235, 130, 255), 0.85, 0.95, "Sakura"},
	["Aurora Galaxy"] = {Color3.fromRGB(50, 240, 190), 0.50, 0.85, "Fireflies"},
	["Purple Nebula"] = {Color3.fromRGB(165, 80, 255), 0.45, 0.85, "Fireflies"},
	["Snow"] = {Color3.fromRGB(150, 205, 255), 0.88, 0.60, "Snow"},
	["Clear Day"] = {Color3.fromRGB(74, 167, 255), 0.89, 0.63},
	["Dark Storm"] = {Color3.fromRGB(95, 130, 175), 0.35, 0.60, "Rain"},
	["Night City"] = {Color3.fromRGB(198, 75, 255), 0.40, 0.50, "Fireflies"},
	["Scary Red"] = {Color3.fromRGB(255, 44, 44), 0.34, 0.81, "Embers"},
	["Space Planet"] = {Color3.fromRGB(80, 125, 255), 0.45, 0.80},
	["Toxic"] = {Color3.fromRGB(110, 255, 70), 0.38, 0.90, "Spores"},
}
local skyLooks = {}
local function skyLook(name)
	local t = SKY_TONES[name]
	if not t then return nil end
	if skyLooks[name] then return skyLooks[name] end
	local tone, v, sat = t[1], t[2], t[3]
	local white, black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local dark = v < 0.3
	local look = {
		weather = t[4],
		color = tone, decay = tone:Lerp(black, 0.55),
		-- vibey fog: tinted, thick over distant geometry, Offset 1 keeps the skybox visible through it
		density = 0.42, haze = 1.4, glare = 0, offset = 1,
		-- shade light takes the sky's color, dimmer under dark skies
		ambient = black:Lerp(tone, 0.4 + 0.4 * math.max(v, 0.4)),
		-- sunlit surfaces take the sky's color, more for colorful skies
		shift = white:Lerp(tone, 0.5 + 0.45 * sat),
		grade = {white:Lerp(tone, 0.4 + 0.4 * sat), math.clamp((sat - 0.2) * 0.7, -0.3, 0.35),
			0.05 + (1 - v) * 0.2, dark and 0 or (v - 0.6) * 0.1},
		bloom = dark and {1, 30, 1} or {0.55, 26, 1.3},
		indoor = black:Lerp(tone, 0.22 + 0.2 * v),
		bounce = black:Lerp(tone, 0.45),
		dof = 0.18,
		rays = (v > 0.6 and sat > 0.3) and 0.25 or nil,
	}
	skyLooks[name] = look
	return look
end
-- haze settings for Rainbow Sky when no sky look is active
local RAINBOW_ATMO = {density = 0.3, haze = 2, glare = 0.4, offset = 0.1}
-- Textures (image ids behind Toolbox decals 242109932 and 98467848507036): a soft glow orb and a sakura petal.
local GLOW, PETAL = "rbxassetid://242109931", "rbxassetid://72927888503162"
local FLICKER = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.1, 0.15),
	NumberSequenceKeypoint.new(0.3, 0.7), NumberSequenceKeypoint.new(0.45, 0.1), NumberSequenceKeypoint.new(0.65, 0.75),
	NumberSequenceKeypoint.new(0.8, 0.15), NumberSequenceKeypoint.new(1, 1)})
local SOFT = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.1),
	NumberSequenceKeypoint.new(0.85, 0.25), NumberSequenceKeypoint.new(1, 1)})
local PARTICLES = {
	Snow = {color = Color3.fromRGB(255, 255, 255), color2 = Color3.fromRGB(190, 220, 255), size = 0.12, speed = NumberRange.new(4, 8), rate = 400, life = 10, spread = 35, light = 0.4, tex = GLOW, sway = 3},
	Rain = {color = Color3.fromRGB(190, 215, 255), color2 = Color3.fromRGB(120, 160, 230), size = 0.05, speed = NumberRange.new(70, 90), rate = 900, life = 1.3, spread = 4, light = 0.3, squash = 4},
	Fireflies = {color = Color3.fromRGB(210, 255, 100), size = 0.16, speed = NumberRange.new(0.5, 2), rate = 160, life = 7, spread = 180, light = 1, low = true, tex = GLOW, flicker = true, sway = 2, tint = true},
	Embers = {color = Color3.fromRGB(255, 190, 70), color2 = Color3.fromRGB(255, 60, 20), size = 0.1, speed = NumberRange.new(1, 3), rate = 260, life = 5, spread = 60, light = 1, low = true, rise = 5, tex = GLOW, flicker = true, sway = 2, tint = true},
	Sakura = {color = Color3.fromRGB(255, 190, 220), color2 = Color3.fromRGB(255, 150, 190), size = 0.22, speed = NumberRange.new(3, 6), rate = 160, life = 10, spread = 50, light = 0.1, spin = true, tex = PETAL, sway = 6},
	Spores = {color = Color3.fromRGB(150, 255, 90), color2 = Color3.fromRGB(60, 200, 120), size = 0.14, speed = NumberRange.new(0.5, 2), rate = 220, life = 8, spread = 180, light = 1, low = true, rise = 1.2, tex = GLOW, flicker = true, sway = 3, tint = true},
}
-- Two layers (near, bigger and brighter; far, smaller and fainter) give the weather depth.
local function styleEmitter(em, kind, tint, far)
	local c1, c2 = kind.color, kind.color2 or kind.color
	if kind.tint and tint then c1, c2 = c1:Lerp(tint, 0.55), c2:Lerp(tint, 0.55) end
	local size = kind.size * (far and 0.55 or 1)
	em.Texture = kind.tex or ""
	em.Color = ColorSequence.new(c1, c2)
	em.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 0.6)})
	em.Transparency = kind.flicker and FLICKER or SOFT
	em.Speed = far and NumberRange.new(kind.speed.Min * 0.6, kind.speed.Max * 0.6) or kind.speed
	em.Lifetime = NumberRange.new(kind.life * 0.7, kind.life)
	em.SpreadAngle = Vector2.new(kind.spread, kind.spread)
	em.LightEmission, em.LightInfluence = kind.light, 1 - kind.light
	em.EmissionDirection = kind.rise and Enum.NormalId.Top or Enum.NormalId.Bottom
	-- sideways drift makes snow and petals sway instead of falling straight
	em.Acceleration = Vector3.new(kind.sway or 0, kind.rise or 0, (kind.sway or 0) * 0.6)
	em.Rotation = NumberRange.new(0, 360)
	em.RotSpeed = kind.spin and NumberRange.new(-90, 90) or NumberRange.new(0, 0)
	em.Orientation = kind.squash and Enum.ParticleOrientation.VelocityParallel or Enum.ParticleOrientation.FacingCamera
	pcall(function() em.Squash = NumberSequence.new(kind.squash or 0) end)
	em.Brightness = far and 1 or 2
end
local owned = {}
local function own(class, name, parent, active)
	local inst = owned[name]
	if active then
		if not (inst and inst.Parent) then
			inst = Instance.new(class)
			inst.Name = name
			inst.Parent = parent
			owned[name] = inst
		end
		return inst
	elseif inst then
		inst:Destroy()
		owned[name] = nil
	end
end
-- leftovers from an older copy of this script that didn't clean up after itself
for _, holder in ipairs({Lighting, workspace.CurrentCamera}) do
	for _, c in ipairs(holder:GetChildren()) do
		if c.Name:match("^XH") and (c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") or c.Name == "XHAmbience" or c.Name == "XHChams") then
			pcall(c.Destroy, c)
		end
	end
end

local vibe = {spin = 0, clock = nil, particle = nil}
local function updateVibes(dt)
	local on = function(flag) return not unloaded and flags[flag] == true end
	local hue = os.clock()

	-- color grading
	-- the picked sky is a whole look (grading, bloom, rays, light, haze, weather); your own toggles win
	local preset = on("Sky Lighting") and skyLook(flags["Sky Image"])
	local pGrade = not on("Color Grading") and preset and preset.grade
	local cc = own("ColorCorrectionEffect", "XHGrade", Lighting, on("Color Grading") or on("Rainbow World") or (pGrade and true or false))
	if cc then
		cc.TintColor = on("Rainbow World") and Color3.fromHSV((hue * (flags["Rainbow World Speed"] or 0.1)) % 1, 0.35, 1)
			or (pGrade and pGrade[1]) or (on("Color Grading") and flags["World Tint"]) or Color3.new(1, 1, 1)
		cc.Saturation = pGrade and pGrade[2] or flags["Saturation"] or 0
		cc.Contrast = pGrade and pGrade[3] or flags["Contrast"] or 0
		cc.Brightness = pGrade and pGrade[4] or flags["Exposure"] or 0
	end
	local pBloom = not on("Bloom") and preset and preset.bloom
	local bloom = own("BloomEffect", "XHBloom", Lighting, on("Bloom") or (pBloom and true or false))
	if bloom then
		if pBloom then
			bloom.Intensity, bloom.Size, bloom.Threshold = pBloom[1], pBloom[2], pBloom[3]
		else
			bloom.Intensity, bloom.Size, bloom.Threshold = flags["Bloom Intensity"] or 1, flags["Bloom Size"] or 24, flags["Bloom Threshold"] or 0.9
		end
	end
	-- the map's own bloom stacks with ours and blows the screen out: pause it while ours runs
	vibe.mapBloom = vibe.mapBloom or {}
	if bloom then
		for _, holder in ipairs({Lighting, workspace.CurrentCamera}) do
			for _, fx in ipairs(holder:GetChildren()) do
				if fx:IsA("BloomEffect") and fx ~= bloom then
					if vibe.mapBloom[fx] == nil then vibe.mapBloom[fx] = fx.Enabled end
					fx.Enabled = false
				end
			end
		end
	else
		for fx, was in pairs(vibe.mapBloom) do
			pcall(function() fx.Enabled = was end)
			vibe.mapBloom[fx] = nil
		end
	end
	local pRays = not on("Sun Rays") and preset and preset.rays
	local rays = own("SunRaysEffect", "XHRays", Lighting, on("Sun Rays") or (pRays and true or false))
	if rays then rays.Intensity, rays.Spread = pRays or flags["Sun Rays Intensity"] or 0.25, 1 end
	-- soft distance blur for a cinematic look
	local dof = own("DepthOfFieldEffect", "XHDof", Lighting, (preset and preset.dof) and true or false)
	if dof then dof.FarIntensity, dof.NearIntensity, dof.FocusDistance, dof.InFocusRadius = preset.dof, 0, 35, 60 end
	local blur = own("BlurEffect", "XHBlur", Lighting, on("Blur"))
	if blur then blur.Size = flags["Blur Size"] or 4 end

	-- sky preset: our Atmosphere when the map has none, else the map's own one overridden
	-- With a sky image showing, the haze only tints the horizon (thick haze hid the image completely).
	local showImage = not unloaded and (tostring(flags["Skybox ID"] or ""):match("%d+") ~= nil
		or SKY_IMAGES[flags["Sky Image"]] ~= nil)
	local skyColored = preset or on("Rainbow Sky")
	local mapAtmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if mapAtmo == owned.XHAtmo then mapAtmo = nil end
	local atmo = mapAtmo or own("Atmosphere", "XHAtmo", Lighting, skyColored)
	if not skyColored then own("Atmosphere", "XHAtmo", Lighting, false) end
	if atmo then
		local base = preset or RAINBOW_ATMO
		local color = on("Rainbow Sky") and Color3.fromHSV((hue * 0.08) % 1, 0.75, 1) or base.color or Color3.new(1, 1, 1)
		local decay = on("Rainbow Sky") and Color3.fromHSV((hue * 0.08 + 0.15) % 1, 0.8, 0.6) or base.decay or Color3.new(1, 1, 1)
		local haze = showImage and math.min(base.haze, 0.8) or base.haze
		local glare = showImage and 0 or base.glare
		local density = base.density
		for prop, value in pairs({Color = color, Decay = decay, Density = density, Haze = haze, Glare = glare, Offset = base.offset}) do
			override("Atmo" .. prop, atmo, prop, skyColored and true or false, value)
		end
	else
		-- our Atmosphere is gone with its values; forget them so the next one saves fresh originals
		for _, prop in ipairs({"Color", "Decay", "Density", "Haze", "Glare", "Offset"}) do saved["Atmo" .. prop] = nil end
	end
	override("SkyAmbient", Lighting, "OutdoorAmbient", preset and not on("Fullbright"), preset and preset.ambient)
	override("SkyShift", Lighting, "ColorShift_Top", preset and preset.shift ~= nil, preset and preset.shift)
	override("SkyBounce", Lighting, "ColorShift_Bottom", preset and not on("Fullbright"), preset and preset.bounce)
	override("SkyIndoor", Lighting, "Ambient", preset and not on("Fullbright"), preset and preset.indoor)

	-- clock: day cycle, else fixed time, else the preset's time
	local clock
	if on("Day Cycle") then
		vibe.clock = ((vibe.clock or Lighting.ClockTime) + dt * (flags["Cycle Speed"] or 0.4)) % 24
		clock = vibe.clock
	else
		vibe.clock = nil
		-- Roblox darkens skyboxes at night (some maps are set to midnight), so a sky image brings daytime
		clock = on("Time Of Day") and (flags["Clock Time"] or 0) or (showImage and 14) or nil
	end
	override("ClockTime", Lighting, "ClockTime", clock ~= nil, clock)

	-- skybox: custom texture, spin, stars, celestial bodies
	local id = not unloaded and tostring(flags["Skybox ID"] or ""):match("%d+")
	local image = not unloaded and SKY_IMAGES[flags["Sky Image"]]
	local faces = id and table.create(6, "rbxassetid://" .. id) or image or nil
	local wantSky = faces or on("Spin Sky") or on("Hide Sun & Moon") or skyColored
	-- Every Sky in Lighting gets it: maps add or swap their own sky between rounds, and with two skies
	-- there it is up to Roblox which one draws. Each sky keeps its own originals; one the game takes
	-- out of Lighting is put back the way it was.
	local SKY_PROPS = {"SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp",
		"SkyboxOrientation", "CelestialBodiesShown", "StarCount"}
	vibe.skySaved = vibe.skySaved or {}
	for sky, orig in pairs(vibe.skySaved) do
		if sky.Parent ~= Lighting then
			for _, prop in ipairs(SKY_PROPS) do pcall(function() sky[prop] = orig[prop] end) end
			vibe.skySaved[sky] = nil
		end
	end
	local skies = {}
	for _, c in ipairs(Lighting:GetChildren()) do
		if c:IsA("Sky") and c ~= owned.XHSky then table.insert(skies, c) end
	end
	local mine = own("Sky", "XHSky", Lighting, (wantSky and #skies == 0) and true or false)
	if mine then table.insert(skies, mine) end
	if on("Spin Sky") then vibe.spin = (vibe.spin + dt * (flags["Spin Speed"] or 3)) % 360 end
	for _, sky in ipairs(skies) do
		local orig = vibe.skySaved[sky]
		if wantSky then
			if not orig then
				orig = {}
				for _, prop in ipairs(SKY_PROPS) do orig[prop] = sky[prop] end
				vibe.skySaved[sky] = orig
			end
			for i, face in ipairs(SKY_PROPS) do
				if i > 6 then break end
				local want = faces and faces[i] or orig[face]
				if sky[face] ~= want then sky[face] = want end
			end
			pcall(function() sky.SkyboxOrientation = on("Spin Sky") and Vector3.new(0, vibe.spin, 0) or orig.SkyboxOrientation end)
			sky.CelestialBodiesShown = (not on("Hide Sun & Moon")) and orig.CelestialBodiesShown
			sky.StarCount = skyColored and (flags["Stars"] or 3000) or orig.StarCount
		elseif orig then
			for _, prop in ipairs(SKY_PROPS) do pcall(function() sky[prop] = orig[prop] end) end
			vibe.skySaved[sky] = nil
		end
	end

	-- weather: an invisible, unqueryable part over (or around) the camera
	local kindName = on("Ambient Particles") and flags["Particle Type"] or (preset and preset.weather)
	local kind = kindName and PARTICLES[kindName]
	local part = own("Part", "XHAmbience", workspace.CurrentCamera, kind and true or false)
	if part then
		local emitter, far = part:FindFirstChild("Emitter"), part:FindFirstChild("Far")
		if not emitter then
			part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
			part.Transparency, part.Size = 1, Vector3.new(90, 1, 90)
			emitter = Instance.new("ParticleEmitter")
			emitter.Name = "Emitter"
			emitter.Parent = part
			far = Instance.new("ParticleEmitter")
			far.Name = "Far"
			far.Parent = part
		end
		local tint = preset and preset.color
		local key = tostring(kindName) .. tostring(tint)
		if vibe.particle ~= key then
			vibe.particle = key
			styleEmitter(emitter, kind, tint, false)
			styleEmitter(far, kind, tint, true)
		end
		-- Emit() in bursts instead of Rate: spawns are spread over the whole area every frame, which
		-- reads as even, natural weather. Frame time is capped so a hitch doesn't dump a flood.
		emitter.Rate, far.Rate = 0, 0
		vibe.emit = (vibe.emit or 0) + math.min(dt, 0.1) * kind.rate * (flags["Particle Amount"] or 1)
		local n = math.floor(vibe.emit)
		if n > 0 then
			vibe.emit -= n
			emitter:Emit(math.ceil(n * 0.45))
			far:Emit(math.ceil(n * 0.55))
		end
		local cam = workspace.CurrentCamera.CFrame.Position
		part.CFrame = CFrame.new(cam + Vector3.new(0, kind.low and -2 or 30, 0))
	else
		vibe.particle = nil
	end
end

-- Holds a player value at the chosen cosmetic while its toggle is on (the server rewrites these on
-- respawn and loadout changes), and puts back what the server had once it is off.
local originals = {}
local function hold(key, inst, want)
	if want then
		if originals[key] == nil then originals[key] = inst.Value end
		if inst.Value ~= want then inst.Value = want end
	elseif originals[key] ~= nil then
		inst.Value = originals[key]
		originals[key] = nil
	end
end

local function picked(shop)
	local name = flags[shop.flag]
	return type(name) == "string" and name ~= "" and name or nil
end

-- The knife name before any swap: what the server gave this account (Shuffle has no fixed model).
local function realKnife()
	local data = LocalPlayer:FindFirstChild("Data")
	local name = originals.melee or (data and data:FindFirstChild("Melee") and data.Melee.Value)
	return name and string.split(name, "_")[1]
end

-- Before each swing the game compares the knife model's size with HWRAP_<you>.Gun (the third-person
-- weapon part) and cancels the swing on a mismatch. Resizing that part on this client only keeps swings
-- working; hits use the base Knife weapon, so nothing about the swap reaches the server.
local resizedTo = nil
local function near(a, b) return (a - b).Magnitude < 0.01 end
local function fixKnifePart()
	local wrap = workspace:FindFirstChild("HWRAP_" .. LocalPlayer.Name)
	local part = wrap and wrap:FindFirstChild("Gun")
	local real = ReplicatedStorage.Melees:FindFirstChild(realKnife() or "")
	if not (part and real and real:FindFirstChild("Model")) then return end
	local realSize = real.Model.Size
	local want = not unloaded and flags["Knife Changer"] and picked(shops.knife)
	local target = want and ReplicatedStorage.Melees:FindFirstChild(want)
	if target and target:FindFirstChild("Model") then
		-- Only the real knife's part is touched; a gun part never has the knife's exact size.
		if near(part.Size, realSize) and not near(realSize, target.Model.Size) then
			part.Size = target.Model.Size
			resizedTo = target.Model.Size
		end
	elseif resizedTo and near(part.Size, resizedTo) then
		part.Size = realSize
		resizedTo = nil
	end
end

local function updateSkins()
	local data = LocalPlayer:FindFirstChild("Data")
	local equipped = LocalPlayer:FindFirstChild("Equipped")
	local skin = picked(shops.skin)
	if equipped and (skin or originals.skin ~= nil) then
		local effect = flags["Skin Effect"]
		hold("skin", equipped, not unloaded and flags["Skin Changer"] and skin
			and skin .. ((effect and effect ~= "None") and ("_" .. effect) or ""))
	end
	-- Shuffle accounts get a random knife per life; there is no fixed model to resize from.
	local knife = picked(shops.knife)
	if data and data:FindFirstChild("Melee") and (knife or originals.melee ~= nil) then
		local shuffle = (originals.melee or data.Melee.Value) == "Shuffle"
		hold("melee", data.Melee, not unloaded and not shuffle and flags["Knife Changer"] and knife)
	end
	local sleeve = picked(shops.sleeve)
	if data and data:FindFirstChild("Skin") and (sleeve or originals.sleeve ~= nil) then
		hold("sleeve", data.Skin, not unloaded and flags["Sleeve Changer"] and sleeve)
	end
end

-- Recolors the skin effect particles on the first-person gun (the game puts them in an "Unusual"
-- attachment under Flash). Original colors come back when the toggle is off.
local effectOriginals = {}
local function updateEffectColor()
	local arms = workspace.CurrentCamera:FindFirstChild("Arms")
	local on = not unloaded and flags["Custom Effect Color"]
	local color = flags["Effect Color"]
	for emitter, original in pairs(effectOriginals) do
		if not on then
			pcall(function() emitter.Color = original end)
			effectOriginals[emitter] = nil
		end
	end
	for emitter in pairs(effectOriginals) do
		if not emitter:IsDescendantOf(game) then effectOriginals[emitter] = nil end
	end
	if not (on and arms and color) then return end
	for _, d in ipairs(arms:GetDescendants()) do
		if d:IsA("ParticleEmitter") and d:FindFirstAncestor("Unusual") then
			if effectOriginals[d] == nil then effectOriginals[d] = d.Color end
			d.Color = ColorSequence.new(color)
		end
	end
end

-- Preview skinning mirrors the game's mapSkin: the same part names get a skin Texture on all six faces,
-- with its Shade/Multiplier tint, Neon/Colored/Material overrides and scroll speed for animated skins.
local SKIN_PARTS = {["Handle."] = true, Handle2 = true, ["2Handle"] = true, Handle1 = true, Handle = true, Part = true, Model = true}
local FACES = {"Top", "Bottom", "Right", "Left", "Front", "Back"}

-- The game's team color: your team's color, or your design color in FFA / Juggernaut (colorarm).
local function teamColor()
	local wkspc = ReplicatedStorage:FindFirstChild("wkspc")
	local design = LocalPlayer:FindFirstChild("DesignColor")
	if wkspc and design and ((wkspc:FindFirstChild("FFA") and wkspc.FFA.Value) or (wkspc:FindFirstChild("gametype") and wkspc.gametype.Value == "Juggernaut")) then
		return design.Value.Color
	end
	return LocalPlayer.TeamColor.Color
end

local function applySkin(model, skin)
	local scale = tonumber(skin.Scale.Value) or 1
	local mult = skin:FindFirstChild("Multiplier") and (skin.Multiplier.Value or 1) or 1
	-- mapSkin: while you have a character, skins without "No" take your team (or torso) color.
	local char = LocalPlayer.Character
	local shade = skin.Shade.Value
	if not skin:FindFirstChild("No") and char and (char:GetAttribute("TeamColor") or char:FindFirstChild("Body Colors")) then
		shade = char:GetAttribute("TeamColor") and char:GetAttribute("TeamColor").Color or char["Body Colors"].TorsoColor3
	end
	local template = ReplicatedStorage:FindFirstChild("Common") and ReplicatedStorage.Common:FindFirstChild("Skin")
	local animated = skin:FindFirstChild("Animated")
	local speed = animated and (animated:FindFirstChild("Speed") and animated.Speed.Value or 0.01)
	for _, part in ipairs(model:GetDescendants()) do
		local name = part.Name
		if part:IsA("BasePart") and part.Transparency <= 0 and part.Material ~= Enum.Material.Wood
			and (SKIN_PARTS[name] or (name:lower():find("barrel") and name ~= "Barrel")) then
			for _, face in ipairs(FACES) do
				local t = template and template:Clone() or Instance.new("Texture")
				t.Texture = skin.Value
				t.Color3 = Color3.new(shade.R * mult, shade.G * mult, shade.B * mult)
				t.StudsPerTileU, t.StudsPerTileV = scale, scale
				t.Face = Enum.NormalId[face]
				t.OffsetStudsV = -(part.Size.Y + (part.Position.Y - part.Size.Y / 2) % scale)
				t.OffsetStudsU = part.Position.Z - part.Size.Z / 2 % scale
				if speed then
					t:SetAttribute("XHSpeed", speed)
					t:SetAttribute("XHHorz", animated:FindFirstChild("Horz") ~= nil)
				end
				t.Parent = part
			end
			local neon = skin:FindFirstChild("Neon")
			if neon then
				part.Material = Enum.Material.Neon
				if neon:IsA("BrickColorValue") then part.BrickColor = neon.Value else part.Color = neon.Value end
			end
			if skin:FindFirstChild("Colored") then part.BrickColor = skin.Colored.Value end
			if skin:FindFirstChild("Material") then part.Material = skin.Material.Value end
		end
	end
end

local previewHolder = Instance.new("Folder")
previewHolder.Name = "Preview"
previewHolder.Parent = container
local preview = {key = nil, model = nil, textures = {}, focus = shops.skin}

local function previewGunName()
	local name = flags["Preview Weapon"]
	if name == "Current Weapon" or not name then name = stat(LocalPlayer, "EquippedTool") end
	local rig = name and rigFor(name)
	if rig and rig:FindFirstChild("inspect") then return name, rig end
	return "G36", rigFor("G36")
end

-- Tints skin textures (any Texture showing a skin image from RS.Skins) on the first-person gun and the
-- preview. Original colors come back when the toggle is off.
local skinImages = {}
for _, skin in ipairs(ReplicatedStorage.Skins:GetChildren()) do
	if skin:IsA("StringValue") then skinImages[skin.Value] = true end
end
-- Every property this changes keeps its original value here and gets it back once no option wants it.
-- Not weak-keyed: Roblox can collect an Instance key's wrapper while the part lives, losing the original.
local custOriginals = {}
local function original(inst, prop)
	local saved = custOriginals[inst]
	if saved and saved[prop] ~= nil then return saved[prop] end
	return inst[prop]
end
local function setProp(inst, prop, value)
	local saved = custOriginals[inst]
	if not saved then saved = {} custOriginals[inst] = saved end
	if saved[prop] == nil then saved[prop] = inst[prop] end
	if inst[prop] ~= value then inst[prop] = value end
end
local function resetProp(inst, prop)
	local saved = custOriginals[inst]
	if saved and saved[prop] ~= nil then
		inst[prop] = saved[prop]
		saved[prop] = nil
	end
end

local function styleSkin(root, tint, brightness, scale, material)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("Texture") and skinImages[d.Texture] then
			if tint or brightness ~= 1 then
				local c = tint or original(d, "Color3")
				setProp(d, "Color3", Color3.new(c.R * brightness, c.G * brightness, c.B * brightness))
			else
				resetProp(d, "Color3")
			end
			for _, prop in ipairs({"StudsPerTileU", "StudsPerTileV"}) do
				if scale ~= 1 then setProp(d, prop, original(d, prop) * scale) else resetProp(d, prop) end
			end
			local part = d.Parent
			if part:IsA("BasePart") then
				if material then setProp(part, "Material", material) else resetProp(part, "Material") end
			end
		end
	end
end

local function updateSkinHue()
	local tint
	if not unloaded and flags["Rainbow Skin"] then
		tint = Color3.fromHSV((os.clock() * (flags["Rainbow Speed"] or 0.3)) % 1, 0.8, 1)
	elseif not unloaded and flags["Custom Skin Hue"] then
		tint = flags["Skin Hue"]
	end
	local brightness = unloaded and 1 or flags["Skin Brightness"] or 1
	local scale = unloaded and 1 or flags["Pattern Scale"] or 1
	local materialName = not unloaded and flags["Skin Material"]
	local material = materialName and materialName ~= "Default" and Enum.Material[materialName] or nil
	for inst in pairs(custOriginals) do
		if not inst:IsDescendantOf(game) then custOriginals[inst] = nil end
	end
	local arms = workspace.CurrentCamera:FindFirstChild("Arms")
	if arms then styleSkin(arms, tint, brightness, scale, material) end
	if skinUi.view then styleSkin(skinUi.view.frame, tint, brightness, scale, material) end
	if unloaded then
		for inst, saved in pairs(custOriginals) do
			for prop, value in pairs(saved) do pcall(function() inst[prop] = value end) end
			custOriginals[inst] = nil
		end
	end
end

-- Chams. Player copies live in the camera (local, CanQuery off, so no shot or raycast ever hits them)
-- and follow each body part every frame. Hand/weapon chams restyle your own viewmodel and put the
-- original look back when turned off.
local CHAM_LOOK = {
	Flat = {material = Enum.Material.SmoothPlastic},
	Glow = {material = Enum.Material.Neon},
	ForceField = {material = Enum.Material.ForceField},
	Glass = {material = Enum.Material.Glass, transparency = 0.35},
	Metallic = {material = Enum.Material.Foil, reflectance = 0.6},
	Pulse = {material = Enum.Material.Neon, pulse = true},
	Wireframe = {material = Enum.Material.ForceField, transparency = 0.5},
}
local function chamColor(base, rainbow, offset)
	if rainbow then return Color3.fromHSV((os.clock() * 0.25 + (offset or 0)) % 1, 0.85, 1) end
	return base
end
local function chamTransparency(look, base)
	local t = math.max(base or 0, look.transparency or 0)
	if look.pulse then t = math.clamp(t + (math.sin(os.clock() * 5) + 1) * 0.3, 0, 0.95) end
	return t
end

local chams = {}
local function dropChams(player)
	local entry = chams[player]
	if entry then
		if entry.conn then entry.conn:Disconnect() end
		entry.model:Destroy()
		chams[player] = nil
	end
end

-- Heads and accessories use SpecialMesh, which ignores Material (they stayed flat). Their copies are
-- rebuilt as MeshParts (AssetService.CreateMeshPartAsync, cached per mesh) or basic shapes instead.
local AssetService = game:GetService("AssetService")
local meshCache = {}
local function meshTemplate(id, onReady)
	local cached = meshCache[id]
	if cached ~= nil then return cached end
	meshCache[id] = false
	task.spawn(function()
		local ok, part = pcall(function() return AssetService:CreateMeshPartAsync(id) end)
		meshCache[id] = ok and part or "failed"
		pcall(onReady)
	end)
	return false
end

local function chamCopy(part, player)
	local mesh = part:FindFirstChildWhichIsA("SpecialMesh")
	if mesh then
		local offset = CFrame.new(mesh.Offset)
		if mesh.MeshType == Enum.MeshType.FileMesh then
			if mesh.MeshId == "" then return nil end
			local template = meshTemplate(mesh.MeshId, function()
				if chams[player] then chams[player].dirty = true end
			end)
			if typeof(template) ~= "Instance" then return nil end
			local copy = template:Clone()
			copy.Size = template.Size * mesh.Scale * 1.04
			return copy, offset
		end
		local copy = Instance.new("Part")
		local size = part.Size * mesh.Scale * 1.04
		if mesh.MeshType == Enum.MeshType.Sphere then
			copy.Shape = Enum.PartType.Ball
			copy.Size = Vector3.one * math.min(size.X, size.Y, size.Z)
		elseif mesh.MeshType == Enum.MeshType.Head or mesh.MeshType == Enum.MeshType.Cylinder then
			-- a Roblox head is a rounded upright cylinder; cylinders run along X, so stand it up
			copy.Shape = Enum.PartType.Cylinder
			copy.Size = Vector3.new(size.Y, math.max(size.X, size.Z), math.max(size.X, size.Z))
			offset *= CFrame.Angles(0, 0, math.rad(90))
		else
			copy.Size = size
		end
		return copy, offset
	end
	local ok, copy = pcall(function()
		part.Archivable = true
		return part:Clone()
	end)
	if not (ok and copy) then return nil end
	for _, child in ipairs(copy:GetChildren()) do
		if not child:IsA("DataModelMesh") then child:Destroy() end
	end
	if copy:IsA("MeshPart") then copy.TextureID = "" end
	copy.Size = part.Size * 1.04
	return copy, nil
end

local function buildChams(player, char)
	dropChams(player)
	local model = Instance.new("Model")
	model.Name = "XHChams"
	local pairsList = {}
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") and part.Transparency < 0.9 and part.Name ~= "HumanoidRootPart" then
			local copy, offset = chamCopy(part, player)
			if copy then
				copy.Anchored, copy.CanCollide, copy.CanQuery, copy.CanTouch, copy.Massless = true, false, false, false, true
				copy.CastShadow = false
				copy.Parent = model
				table.insert(pairsList, {part, copy, offset})
			end
		end
	end
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.OutlineTransparency = 1
	hl.Adornee = model
	hl.Parent = model
	model.Parent = workspace.CurrentCamera
	local entry = {model = model, char = char, pairs = pairsList, hl = hl, dirty = false, seenAt = 0, visible = false}
	-- accessories and hats arrive after spawn; rebuild once they do
	entry.conn = char.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then entry.dirty = true end
	end)
	chams[player] = entry
	return entry
end

local function updateChams()
	local on = not unloaded and flags["Chams Enabled"] == true
	local look = CHAM_LOOK[flags["Chams Material"]] or CHAM_LOOK.Flat
	local parts, cframes = {}, {}
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local want = on and player ~= LocalPlayer and isAlive(player)
			and (flags["Chams Teammates"] or isEnemy(player))
			and (workspace.CurrentCamera.CFrame.Position - char.HumanoidRootPart.Position).Magnitude <= (flags["ESP Max Distance"] or 1500)
		if not want then
			dropChams(player)
		else
			local entry = chams[player]
			if not entry or entry.char ~= char or not entry.model.Parent or entry.dirty then entry = buildChams(player, char) end
			local color = chamColor(flags["Chams Color"], flags["Rainbow Chams"], player.UserId % 7 / 7)
			local transparency = chamTransparency(look, flags["Chams Transparency"])
			for _, pair in ipairs(entry.pairs) do
				local src, copy = pair[1], pair[2]
				if src.Parent then
					table.insert(parts, copy)
					table.insert(cframes, pair[3] and src.CFrame * pair[3] or src.CFrame)
					if copy.Material ~= look.material then copy.Material = look.material end
					copy.Color = color
					copy.Transparency = src.Transparency >= 0.9 and 1 or transparency
					copy.Reflectance = look.reflectance or 0
				else
					copy.Transparency = 1
				end
			end
			-- The through-walls fill draws over everything, so it is only on while the player is hidden
			-- (checked ten times a second on head and torso).
			if os.clock() - entry.seenAt > 0.1 then
				entry.seenAt = os.clock()
				entry.visible = false
				for _, name in ipairs({"HeadHB", "Head", "UpperTorso"}) do
					local part = char:FindFirstChild(name)
					if part and lineOfSight(part, char) then entry.visible = true break end
				end
			end
			entry.hl.Enabled = flags["Chams XQZ"] == true and not entry.visible
			local hidden = chamColor(flags["Hidden Color"], flags["Rainbow Chams"], player.UserId % 7 / 7 + 0.5)
			local style = flags["Hidden Material"] or "Flat"
			local hl = entry.hl
			hl.FillColor, hl.OutlineColor = hidden, hidden:Lerp(Color3.new(1, 1, 1), 0.5)
			if style == "Glow" then
				hl.FillTransparency, hl.OutlineTransparency = 0.3, 0
			elseif style == "Outline" then
				hl.FillTransparency, hl.OutlineTransparency = 1, 0
			elseif style == "Pulse" then
				hl.FillTransparency, hl.OutlineTransparency = 0.15 + (math.sin(os.clock() * 5) + 1) * 0.3, 0.4
			elseif style == "Ghost" then
				hl.FillTransparency, hl.OutlineTransparency = 0.7, 1
			else
				hl.FillTransparency, hl.OutlineTransparency = 0.2, 1
			end
		end
	end
	-- players who left are no longer in GetPlayers; their copies froze where they stood (ghost bodies)
	for player in pairs(chams) do
		if player.Parent ~= Players then dropChams(player) end
	end
	if #parts > 0 then workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged) end
end

-- Hand / weapon chams: arms are the parts named like arms or inside CSSArms; everything else is the gun.
local viewOriginals = {}
local function styleView(part, look, color)
	local saved = viewOriginals[part]
	if not saved then
		saved = {Material = part.Material, Color = part.Color, Transparency = part.Transparency, Reflectance = part.Reflectance}
		if part:IsA("MeshPart") then saved.TextureID = part.TextureID end
		viewOriginals[part] = saved
	end
	part.Material, part.Color = look.material, color
	part.Reflectance = look.reflectance or 0
	part.Transparency = chamTransparency(look, saved.Transparency)
	if part:IsA("MeshPart") and part.TextureID ~= "" then part.TextureID = "" end
	-- skin textures/decals/surface looks sit on top of the material; hide them while chammed
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("Decal") or child:IsA("SurfaceAppearance") then
			if not viewOriginals[child] then
				viewOriginals[child] = child:IsA("Decal") and {Transparency = child.Transparency} or {Parent = part}
			end
			if child:IsA("Decal") then child.Transparency = 1 else child.Parent = nil end
		end
	end
end
local function updateViewChams()
	local arms = workspace.CurrentCamera:FindFirstChild("Arms")
	-- third person hides the first-person arms and gun, so their chams would only float in the view
	local hidden = state.tpHide == true
	local handOn = not unloaded and not hidden and flags["Hand Chams"] == true
	local gunOn = not unloaded and not hidden and flags["Weapon Chams"] == true
	for part, saved in pairs(viewOriginals) do
		local owner = (part:IsA("Decal") and part.Parent) or (part:IsA("SurfaceAppearance") and saved.Parent) or part
		local isArm = owner and (owner.Name:find("Arm") ~= nil or owner:FindFirstAncestor("CSSArms") ~= nil)
		if part:IsA("SurfaceAppearance") then
			if not (saved.Parent and saved.Parent:IsDescendantOf(game)) then
				viewOriginals[part] = nil
			elseif (isArm and not handOn) or (not isArm and not gunOn) then
				part.Parent = saved.Parent
				viewOriginals[part] = nil
			end
		elseif not part:IsDescendantOf(game) then
			viewOriginals[part] = nil
		elseif (isArm and not handOn) or (not isArm and not gunOn) then
			for prop, value in pairs(saved) do pcall(function() part[prop] = value end) end
			viewOriginals[part] = nil
		end
	end
	if not (arms and (handOn or gunOn)) then return end
	local handLook = CHAM_LOOK[flags["Hand Material"]] or CHAM_LOOK.Flat
	local gunLook = CHAM_LOOK[flags["Weapon Material"]] or CHAM_LOOK.Flat
	for _, part in ipairs(arms:GetDescendants()) do
		if part:IsA("BasePart") and (part.Transparency < 0.95 or viewOriginals[part]) then
			local isArm = part.Name:find("Arm") ~= nil or part:FindFirstAncestor("CSSArms") ~= nil
			if isArm and handOn then
				styleView(part, handLook, chamColor(flags["Hand Color"], flags["Rainbow Chams"], 0))
			elseif not isArm and gunOn then
				styleView(part, gunLook, chamColor(flags["Weapon Color"], flags["Rainbow Chams"], 0.33))
			end
		end
	end
end

-- makearms/colorarm: regular (not thin) arms get your skin tone, team-colorable parts your team color.
local function colorSleeves(arms, thin)
	local body = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("Body Colors")
	if not thin and not arms:FindFirstChild("IgnoreColorPass") and body then
		for _, side in ipairs({"Right Arm", "Left Arm"}) do
			if arms:FindFirstChild(side) then arms[side].Color = body.HeadColor3 end
		end
	end
	for _, d in ipairs(arms:GetDescendants()) do
		if d:IsA("BasePart") and (d:FindFirstChild("Colorable") or d.BrickColor == BrickColor.new("Hot pink")
			or d.BrickColor == BrickColor.new("Bright red")) and not d:FindFirstChild("NoColor") then
			d.Color = teamColor()
		elseif d.Name == "teamoverlay" and d:IsA("Decal") then
			d.Color3 = teamColor()
		end
	end
end

-- Card picture for a sleeve: the arm model itself in a small 3D view, seen side-on along its length.
local function sleeveThumb(holder, name)
	local source = ReplicatedStorage.Viewmodels.Arms:FindFirstChild(name)
	if not source then return end
	local view = Instance.new("ViewportFrame")
	view.Name = "Thumb"
	view.BackgroundTransparency = 1
	view.Size = UDim2.fromScale(1, 1)
	view.Ambient = Color3.fromRGB(170, 170, 180)
	view.LightColor = Color3.fromRGB(255, 255, 255)
	view.LightDirection = Vector3.new(-1, -1, -1)
	local model = source:Clone()
	local right = model:FindFirstChild("Right Arm")
	colorSleeves(model, right and right.Size.X < 1 and right.Size.Y < 1 and right.Size.Z > 4)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") then d:Destroy() end
	end
	model.Parent = view
	local box, size = model:GetBoundingBox()
	local cam = Instance.new("Camera")
	cam.FieldOfView = 35
	-- look across the longest side so the whole sleeve fits
	local across = size.Z >= size.X and box.RightVector or box.LookVector
	local reach = math.max(size.X, size.Y, size.Z)
	local dist = reach / (2 * math.tan(math.rad(cam.FieldOfView / 2))) * 0.9 + reach * 0.4
	cam.CFrame = CFrame.lookAt(box.Position + (across + box.UpVector * 0.35).Unit * dist, box.Position)
	cam.Parent = view
	view.CurrentCamera = cam
	view.Parent = holder
	return view
end

-- Puts a sleeve model on a viewmodel rig's arms, the way the game's makearms does: thin long arm models
-- get a -90 X turn, regular ones -90 Y / 90 Z, welded at the game's default offsets.
local function attachSleeves(rig, sleeveName)
	local source = ReplicatedStorage.Viewmodels.Arms:FindFirstChild(sleeveName)
	if not (source and rig:FindFirstChild("Right Arm")) then return end
	local arms = source:Clone()
	local right, left = arms:FindFirstChild("Right Arm"), arms:FindFirstChild("Left Arm")
	if not right then arms:Destroy() return end
	local thin = right.Size.X < 1 and right.Size.Y < 1 and right.Size.Z > 4
	local turn = thin and CFrame.Angles(math.rad(-90), 0, 0) or CFrame.Angles(0, math.rad(-90), math.rad(90))
	right.Anchored = false
	local weld = Instance.new("Weld")
	weld.Part0, weld.Part1 = rig["Right Arm"], right
	weld.C0 = CFrame.new(-0.1, 0.25, -0.05) * turn
	if right:FindFirstChild("OffsetC1") then weld.C1 = CFrame.new(right.OffsetC1.Value) end
	weld.Parent = right
	local suffix = rig:FindFirstChild("Left Arm_Grip") and "_Grip" or rig:FindFirstChild("Left Arm_GL") and "_GL"
		or rig:FindFirstChild("Left Arm 2") and " 2" or ""
	local rigLeft = rig:FindFirstChild("Left Arm" .. suffix)
	if left and rigLeft then
		left.Anchored = false
		local weld2 = Instance.new("Weld")
		weld2.Part0, weld2.Part1 = rigLeft, left
		weld2.C0 = CFrame.new(0.1, 0.1, -0.05) * turn
		weld2.Parent = left
		rigLeft.Transparency = 1
	elseif left then
		left:Destroy()
	end
	colorSleeves(arms, thin)
	-- the viewmodel hides its own right arm once the sleeves are on
	rig["Right Arm"].Transparency = 1
	arms.Name = "CSSArms"
	arms.Parent = rig
end

-- Sleeves shown on the preview: the picked ones, else what the account wears.
local function previewSleeves()
	local data = LocalPlayer:FindFirstChild("Data")
	local skinValue = data and data:FindFirstChild("Skin")
	local current = skinValue and string.split(originals.sleeve or skinValue.Value, "_")[1]
	if current == "Shuffle" and skinValue:FindFirstChild("Sleeve") then current = skinValue.Sleeve.Value end
	return picked(shops.sleeve) or current or "Delinquent"
end

-- Shows the last clicked card: a skin on the preview gun, a knife on its own rig, or sleeves on the
-- preview gun's arms. Every preview wears the selected sleeves.
local function refreshPreview()
	local view = skinUi.view
	local shop = preview.focus
	local entry = shop and shop.selected
	-- kill effects have no model to show; the preview keeps what it had
	if not (view and entry) or shop.kind == "kill" then return end
	local rig, subject
	if shop.kind == "knife" then
		rig, subject = ReplicatedStorage.Viewmodels:FindFirstChild("v_" .. entry.name), "Knife"
	else
		subject, rig = previewGunName()
	end
	local sleeves = previewSleeves()
	local skin = shop.kind == "skin" and entry.name or (shop.kind == "sleeve" and picked(shops.skin))
	local animName = (flags["Preview Animation"] or "Inspect"):lower()
	local key = table.concat({shop.kind, subject, entry.name, animName, sleeves, tostring(skin)}, "|")
	if key == preview.key or not rig then return end
	preview.key = key
	local copy = rig:Clone()
	if skin and ReplicatedStorage.Skins:FindFirstChild(skin) then applySkin(copy, ReplicatedStorage.Skins[skin]) end
	pcall(attachSleeves, copy, sleeves)
	for _, child in ipairs(copy:GetChildren()) do
		if child:IsA("BasePart") and (child.Name == "TeamColor" or child:FindFirstChild("ColorMe")) then child.Color = teamColor() end
	end
	copy.Parent = previewHolder
	view:SetModel(copy)
	if preview.model then preview.model:Destroy() end
	preview.model = copy
	local anim = rig:FindFirstChild(animName) or rig:FindFirstChild("inspect") or rig:FindFirstChild("idle")
	if anim then view:Play(anim.AnimationId) end
	view:SetCaption(string.format("%s  ·  %s  ·  %s", entry.display, entry.rarity, subject))
	-- The viewport shows its own clone; animate that clone's textures.
	preview.textures = {}
	local world = view.frame:FindFirstChildOfClass("WorldModel")
	for _, t in ipairs(world and world:GetDescendants() or {}) do
		if t:IsA("Texture") and t:GetAttribute("XHSpeed") then table.insert(preview.textures, t) end
	end
end

local function animatePreview(dt)
	for _, t in ipairs(preview.textures) do
		local step = t:GetAttribute("XHSpeed") * dt * 60
		t.OffsetStudsU -= step
		if not t:GetAttribute("XHHorz") then t.OffsetStudsV += step end
	end
end

-- CS:GO-style card grid: thumbnail, name, rarity bar. Clicks only record the choice; the render loop does the work.
local CARD_BG, CARD_HOVER, CARD_STROKE = Color3.fromRGB(30, 35, 46), Color3.fromRGB(43, 49, 64), Color3.fromRGB(90, 99, 120)

local function selectCard(shop, entry)
	shop.selected = entry
	if shop.saved and shop.saved.SetValue and flags[shop.flag] ~= entry.name then
		pcall(shop.saved.SetValue, shop.saved, entry.name)
	end
	flags[shop.flag] = entry.name
	for e, card in pairs(shop.cards) do
		local on = e == entry
		card.stroke.Color = on and library:GetAccent() or CARD_STROKE
		card.stroke.Thickness = on and 2 or 1
	end
	if shop.label then
		local noun = ({skin = "Skin", knife = "Knife", sleeve = "Sleeves", kill = "Kill Effect"})[shop.kind]
		shop.label.Text = string.format("%s: %s (%s)", noun, entry.display, entry.rarity)
	end
end

local function smoothScroll(grid)
	-- The engine's wheel scrolling doesn't reach this grid inside the menu, so wheel ticks set a target one
	-- card row away and the grid glides there (ease-out); ticks during a glide stack. With no glide
	-- running the position is left alone, so dragging the scrollbar still works.
	local glide
	connect(UserInputService.InputChanged, function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseWheel or not (grid.Visible and library.open) then return end
		local screen = grid:FindFirstAncestorWhichIsA("ScreenGui")
		local mouse = UserInputService:GetMouseLocation()
		if screen and not screen.IgnoreGuiInset then mouse -= game:GetService("GuiService"):GetGuiInset() end
		local pos, size = grid.AbsolutePosition, grid.AbsoluteSize
		if mouse.X < pos.X or mouse.X > pos.X + size.X or mouse.Y < pos.Y or mouse.Y > pos.Y + size.Y then return end
		local maxY = math.max(0, grid.CanvasSize.Y.Offset - size.Y)
		glide = math.clamp((glide or grid.CanvasPosition.Y) - input.Position.Z * 108, 0, maxY)
	end)
	local outer, locked
	connect(RunService.RenderStepped, function(dt)
		outer = outer or (grid.Parent and grid.Parent:FindFirstAncestorWhichIsA("ScrollingFrame"))
		if outer then
			local screen = grid:FindFirstAncestorWhichIsA("ScreenGui")
			local mouse = UserInputService:GetMouseLocation()
			if screen and not screen.IgnoreGuiInset then mouse -= game:GetService("GuiService"):GetGuiInset() end
			local pos, size = grid.AbsolutePosition, grid.AbsoluteSize
			local over = grid.Visible and library.open and mouse.X >= pos.X and mouse.X <= pos.X + size.X
				and mouse.Y >= pos.Y and mouse.Y <= pos.Y + size.Y
			if over ~= locked then
				locked = over
				outer.ScrollingEnabled = not over
			end
		end
		if not glide then return end
		local y = grid.CanvasPosition.Y
		local nextY = y + (glide - y) * (1 - 0.0005 ^ dt)
		if math.abs(glide - nextY) < 0.5 then nextY, glide = glide, nil end
		grid.CanvasPosition = Vector2.new(0, nextY)
	end)
end

local function buildGrid(shop, height, current)
	local slot = shops.skin.slot and shops.skin.slot.main
	if not slot or not slot.Parent then return end
	local grid = Instance.new("ScrollingFrame")
	grid.Name = ({skin = "SkinGrid", knife = "KnifeGrid", sleeve = "SleeveGrid", kill = "KillGrid"})[shop.kind]
	grid.LayoutOrder = slot.LayoutOrder
	grid.Size = UDim2.new(1, -12, 0, height)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.ScrollBarImageColor3 = CARD_STROKE
	grid.ScrollingDirection = Enum.ScrollingDirection.Y
	grid.ElasticBehavior = Enum.ElasticBehavior.Never
	grid.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -4, 0, 104)
	layout.CellPadding = UDim2.fromOffset(4, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	-- Explicit canvas: AutomaticCanvasSize under-measures grid layouts, which cut off the last rows.
	local function fitCanvas()
		grid.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 8)
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitCanvas)

	smoothScroll(grid)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 2), UDim.new(0, 2), UDim.new(0, 6)
	pad.Parent = grid

	for i, entry in ipairs(shop.catalog) do
		local card = Instance.new("TextButton")
		card.Name = entry.name
		card.LayoutOrder = i
		card.AutoButtonColor = false
		card.Text = ""
		card.BackgroundColor3 = CARD_BG
		card.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = CARD_STROKE
		stroke.Parent = card
		-- Faint rarity glow from the bottom, like the CS:GO inventory.
		local glow = Instance.new("UIGradient")
		glow.Rotation = 90
		glow.Color = ColorSequence.new(CARD_BG, CARD_BG:Lerp(entry.color, 0.35))
		glow.Parent = card
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Position = UDim2.fromOffset(4, 4)
		img.Size = UDim2.new(1, -8, 0, 68)
		img.ScaleType = Enum.ScaleType.Fit
		img.Image = shop.kind == "sleeve" and "" or entry.image
		img.Parent = card
		local name = Instance.new("TextLabel")
		name.BackgroundTransparency = 1
		name.Position = UDim2.new(0, 4, 0, 76)
		name.Size = UDim2.new(1, -8, 0, 20)
		name.Font = Enum.Font.Code
		name.TextSize = 12
		name.TextColor3 = Color3.fromRGB(245, 247, 255)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		name.Text = entry.display
		name.Parent = card
		local bar = Instance.new("Frame")
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = entry.color
		bar.Position = UDim2.new(0, 0, 1, -3)
		bar.Size = UDim2.new(1, 0, 0, 3)
		bar.Parent = card
		card.MouseEnter:Connect(function() card.BackgroundColor3 = CARD_HOVER end)
		card.MouseLeave:Connect(function() card.BackgroundColor3 = CARD_BG end)
		card.MouseButton1Click:Connect(function()
			shop.pending, shop.clicked = entry, true
			pcall(library.PlaySound, library, "click")
		end)
		card.Parent = grid
		shop.cards[entry] = {card = card, stroke = stroke, img = img}
	end
	-- 3D thumbs are made for cards within a screen of the visible rows and dropped further out,
	-- so a few dozen viewports exist at once instead of 500.
	if shop.kind == "sleeve" then
		local acc = 0
		connect(RunService.RenderStepped, function(dt)
			acc += dt
			if acc < 0.1 or not (grid.Visible and library.open) then return end
			acc = 0
			local top, bottom = grid.AbsolutePosition.Y, grid.AbsolutePosition.Y + grid.AbsoluteSize.Y
			local built = 0
			for entry, info in pairs(shop.cards) do
				local y = info.card.AbsolutePosition.Y
				local near = info.card.Visible and y > top - grid.AbsoluteSize.Y and y < bottom + grid.AbsoluteSize.Y
				local thumb = info.img:FindFirstChild("Thumb")
				if near and not thumb and built < 6 then
					built += 1
					pcall(sleeveThumb, info.img, entry.name)
				elseif not near and thumb then
					thumb:Destroy()
				end
			end
		end)
	end
	grid.Visible = shop.kind == "skin"
	grid.Parent = slot.Parent
	fitCanvas()
	slot.Visible = false
	if shop.saved and shop.saved.main then shop.saved.main.Visible = false end
	shop.grid = grid

	-- Start on the autoloaded config's pick, else what the account already has.
	local want = picked(shop) or current
	for _, entry in ipairs(shop.catalog) do
		if entry.name == want then shop.pending = entry break end
	end
	shop.pending = shop.pending or shop.catalog[1]
end

local function buildGrids()
	local equipped = LocalPlayer:FindFirstChild("Equipped")
	buildGrid(shops.skin, 350, equipped and string.split(equipped.Value, "_")[1])
	buildGrid(shops.knife, 350, realKnife())
	buildGrid(shops.sleeve, 350, previewSleeves())
	buildGrid(shops.kill, 350, "Default")
end

local function filterGrid()
	local category = ({Knives = shops.knife, Sleeves = shops.sleeve, ["Kill Effects"] = shops.kill})[flags["Inventory Category"]] or shops.skin
	for _, shop in pairs(shops) do
		if shop.grid then
			shop.grid.Visible = shop == category
			if shop == category and shop.shownBefore ~= true then
				-- Switching category also switches the preview to that category's pick.
				for _, other in pairs(shops) do other.shownBefore = false end
				shop.shownBefore = true
				preview.focus = shop
			end
			local search = tostring(flags["Inventory Search"] or ""):lower()
			local rarity = flags["Inventory Rarity"] or "All"
			local key = search .. "|" .. rarity
			if key ~= shop.filterKey then
				shop.filterKey = key
				for entry, card in pairs(shop.cards) do
					card.card.Visible = (rarity == "All" or entry.rarity == rarity)
						and (search == "" or entry.display:lower():find(search, 1, true) ~= nil)
				end
			end
		end
	end
end

local inputBlocked = false
local function blockGameInput(on)
	if on == inputBlocked then return end
	inputBlocked = on
	for _, c in ipairs(gameInput) do
		pcall(on and c.Disable or c.Enable, c)
	end
end

local function updateSkinMenu(dt)
	blockGameInput(library.open == true and not unloaded)
	if flags["Rainbow Skin"] then pcall(updateSkinHue) end
	for _, shop in pairs(shops) do
		-- A loaded config wrote a different pick into the hidden field: select its card.
		local want = picked(shop)
		if not shop.pending and shop.selected and want and want ~= shop.selected.name then
			for _, entry in ipairs(shop.catalog) do
				if entry.name == want then shop.pending = entry break end
			end
		end
		if shop.pending then
			local entry = shop.pending
			shop.pending = nil
			selectCard(shop, entry)
			if shop.clicked then
				shop.clicked = false
				preview.focus = shop
			end
		end
	end
	refreshPreview()
	animatePreview(dt)
	if flags["Knife Changer"] or resizedTo then fixKnifePart() end
end

connect(Players.PlayerRemoving, function(player)
	dropEsp(player)
	pcall(dropChams, player)
	if state.lock and state.lock.player == player then state.lock = nil end
end)

library:Init()
pcall(buildGrids)

-- XHlib boxes ignore an empty value (the old text comes back), so a search could never be cleared.
-- These boxes write their text straight to the flag: the search on every keystroke, the skybox id
-- once it is erased.
local function clearableBox(box, live)
	local input = box and box.input
	if not input then return end
	input:GetPropertyChangedSignal("Text"):Connect(function()
		if live or input.Text == "" then
			box.value = input.Text
			flags[box.flag] = input.Text
		end
	end)
end
pcall(clearableBox, skinUi.search, true)
pcall(clearableBox, skyUi.idBox, false)

-- Skybox picker in the same card style: each card shows the sky's front face.
-- Card grid of pictures that drives a (hidden) list, like the skin shop. o: slot, list, names,
-- image(name), flag, default, height, search (flag of a search box, optional).
local function buildPicGrid(o)
	local slot = o.slot and o.slot.main
	if not slot or not slot.Parent then return end
	local grid = Instance.new("ScrollingFrame")
	grid.Name = o.name
	grid.LayoutOrder = slot.LayoutOrder
	grid.Size = UDim2.new(1, -12, 0, o.height)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.ScrollBarImageColor3 = CARD_STROKE
	grid.ScrollingDirection = Enum.ScrollingDirection.Y
	grid.ElasticBehavior = Enum.ElasticBehavior.Never
	grid.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -4, 0, 86)
	layout.CellPadding = UDim2.fromOffset(4, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		grid.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 8)
	end)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 2), UDim.new(0, 2), UDim.new(0, 6)
	pad.Parent = grid
	smoothScroll(grid)
	local strokes, cards = {}, {}
	for i, name in ipairs(o.names) do
		local card = Instance.new("TextButton")
		card.Name = name
		card.LayoutOrder = i
		card.AutoButtonColor = false
		card.Text = ""
		card.BackgroundColor3 = CARD_BG
		card.BorderSizePixel = 0
		card.ClipsDescendants = true
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = CARD_STROKE
		stroke.Parent = card
		strokes[name], cards[name] = stroke, card
		local img = Instance.new("ImageLabel")
		img.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
		img.BorderSizePixel = 0
		img.Size = UDim2.new(1, 0, 1, -20)
		img.ScaleType = o.fit and Enum.ScaleType.Fit or Enum.ScaleType.Crop
		img.Image = o.image(name) or ""
		img.Parent = card
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.new(0, 4, 1, -20)
		label.Size = UDim2.new(1, -8, 0, 20)
		label.Font = Enum.Font.Code
		label.TextSize = 12
		label.TextColor3 = Color3.fromRGB(245, 247, 255)
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Text = name
		label.Parent = card
		card.MouseEnter:Connect(function() card.BackgroundColor3 = CARD_HOVER end)
		card.MouseLeave:Connect(function() card.BackgroundColor3 = CARD_BG end)
		card.MouseButton1Click:Connect(function()
			pcall(function() o.list:SetValue(name) end)
			pcall(library.PlaySound, library, "click")
		end)
		card.Parent = grid
	end
	grid.Parent = slot.Parent
	slot.Visible = false
	pcall(function() o.list.main.Visible = false end)
	-- outline the pick (also follows config loads) and apply the search filter
	local shown, query
	connect(RunService.RenderStepped, function()
		local pick = flags[o.flag] or o.default
		if pick ~= shown then
			shown = pick
			for name, stroke in pairs(strokes) do
				stroke.Color = name == pick and library:GetAccent() or CARD_STROKE
				stroke.Thickness = name == pick and 2 or 1
			end
		end
		local q = o.search and string.lower(tostring(flags[o.search] or "")) or ""
		if q ~= query then
			query = q
			for name, card in pairs(cards) do
				card.Visible = q == "" or string.lower(name):find(q, 1, true) ~= nil
			end
		end
	end)
end

pcall(buildPicGrid, {
	name = "SkyGrid", slot = skyUi.slot, list = skyUi.list, names = skyUi.names, flag = "Sky Image",
	default = "Map Default", height = 270,
	image = function(name)
		local faces = SKY_IMAGES[name]
		local mapSky = Lighting:FindFirstChildOfClass("Sky")
		local mapFt
		for _, orig in pairs(vibe.skySaved or {}) do mapFt = orig.SkyboxFt end
		return faces and faces[3] or mapFt or (mapSky and mapSky.SkyboxFt)
	end,
})

-- Kill effect changer. The server tells every client about a kill through CreateRagdoll
-- (arg 11 = killer name, arg 12 = effect name) and the client plays the effect by that name.
-- The game's handler is paused and called through ours with your pick swapped in for your own
-- kills; the original handler comes back on unload. No remote is fired.
-- Silent aim: the game builds every bullet as camera look * Spread.calcspread(...), a rotation. Handing
-- back the rotation toward the target sends the bullet there while the camera never turns. No namecall
-- hook and no remote touched; the module table field is put back on unload.
local Spread = require(ReplicatedStorage.Modules.Spread)
local origSpread = Spread.calcspread
local silent = {at = 0, aim = nil}

-- Backtrack: a short position history per enemy. When a shot goes out and nothing is under the crosshair
-- now but an old position is, that body is put back there for the one synchronous cast and returned at
-- the end of the frame. The chams are translucent copies of those old positions.
-- the whole avatar: every body part plus the head (round, like the real one), not just the hitboxes
local GHOST_PARTS = {"Head", table.unpack(BODY_PARTS)}
local BT_PARTS = {"HeadHB", "HumanoidRootPart", table.unpack(GHOST_PARTS)}
local history, ghosts, ghostFolder = {}, {}, nil
local btMoved = false

local function destroyGhosts()
	if ghostFolder then pcall(function() ghostFolder:Destroy() end) end
	ghostFolder, ghosts = nil, {}
end

-- A trail of playbacks from the oldest allowed moment up to the enemy: the oldest is the brightest and
-- each newer one fades, so the trail dissolves into the real body.
local GHOST_STEPS = 12
local function updateGhosts(now)
	if not flags["Backtrack Chams"] then
		if ghostFolder then destroyGhosts() end
		return
	end
	if not (ghostFolder and ghostFolder.Parent) then
		ghostFolder = Instance.new("Folder")
		ghostFolder.Name = "XHBacktrack"
		ghostFolder.Parent = workspace.CurrentCamera
		ghosts = {}
	end
	local window = (flags["Backtrack Time"] or 0) / 1000
	local bright = flags["Backtrack Chams Transparency"]
	for player, steps in pairs(ghosts) do
		if not history[player] or player.Parent == nil then
			for _, set in ipairs(steps) do
				for _, part in pairs(set) do part:Destroy() end
			end
			ghosts[player] = nil
		end
	end
	for player, list in pairs(history) do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local steps = ghosts[player]
		if not steps then
			steps = {}
			ghosts[player] = steps
			for i = 1, GHOST_STEPS do
				local set = {}
				for _, name in ipairs(GHOST_PARTS) do
					local ghost = Instance.new("Part")
					ghost.Anchored, ghost.CanCollide, ghost.CanQuery, ghost.CanTouch = true, false, false, false
					ghost.CastShadow, ghost.Material, ghost.Transparency = false, Enum.Material.Neon, 1
					if name == "Head" then ghost.Shape = Enum.PartType.Ball end
					ghost.Parent = ghostFolder
					set[name] = ghost
				end
				steps[i] = set
			end
		end
		for i, set in ipairs(steps) do
			-- step 1 is the oldest moment, the last step is the most recent
			local age = window * (1 - (i - 1) / GHOST_STEPS)
			local sample
			for _, candidate in ipairs(list) do
				if now - candidate.t <= age then sample = candidate break end
			end
			local show = sample and sample.HumanoidRootPart and root
				and (sample.HumanoidRootPart.Position - root.Position).Magnitude > 1.5
			local fade = bright + (0.97 - bright) * (i - 1) / (GHOST_STEPS - 1)
			for name, ghost in pairs(set) do
				local real = char and char:FindFirstChild(name)
				local cf = show and real and sample[name]
				ghost.Transparency = cf and fade or 1
				if cf then
					local size = real.Size
					ghost.CFrame = cf
					ghost.Size = name == "Head" and Vector3.one * math.max(size.X, size.Y, size.Z) or size
					ghost.Color = flags["Backtrack Color"]
				end
			end
		end
	end
end

connect(RunService.Heartbeat, function()
	if not (flags["Backtrack"] or flags["Backtrack Chams"]) then
		if next(history) then history = {} end
		if ghostFolder then destroyGhosts() end
		return
	end
	pcall(function()
		local now = os.clock()
		for player in pairs(history) do
			if player.Parent == nil then history[player] = nil end
		end
		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			if player == LocalPlayer or not char or not isAlive(player) or not isEnemy(player) then
				history[player] = nil
			else
				local list = history[player]
				if not list then list = {} history[player] = list end
				local sample = {t = now}
				for _, name in ipairs(BT_PARTS) do
					local part = char:FindFirstChild(name)
					if part then sample[name] = part.CFrame end
				end
				table.insert(list, sample)
				while list[1] and now - list[1].t > 0.45 do table.remove(list, 1) end
			end
		end
		updateGhosts(now)
	end)
end)

local function applyBacktrack(player, sample)
	local char = player.Character
	if not char then return end
	local saved = {}
	for name, cf in pairs(sample) do
		local part = name ~= "t" and char:FindFirstChild(name)
		if part then saved[part] = part.CFrame part.CFrame = cf end
	end
	btMoved = true
	task.defer(function()
		for part, cf in pairs(saved) do
			if part.Parent then part.CFrame = cf end
		end
		btMoved = false
	end)
end

-- Distance along the ray at which it enters a box, or nil. Used so any part of any tick can be hit.
local function rayBox(origin, dir, cf, size)
	local o, d = cf:PointToObjectSpace(origin), cf:VectorToObjectSpace(dir)
	local tmin, tmax = 0, math.huge
	for _, axis in ipairs({{o.X, d.X, size.X}, {o.Y, d.Y, size.Y}, {o.Z, d.Z, size.Z}}) do
		local oa, da, half = axis[1], axis[2], axis[3] / 2 + 0.25
		if math.abs(da) < 1e-6 then
			if math.abs(oa) > half then return nil end
		else
			local t1, t2 = (-half - oa) / da, (half - oa) / da
			if t1 > t2 then t1, t2 = t2, t1 end
			tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
			if tmin > tmax then return nil end
		end
	end
	return tmin
end

-- Called with the rotation the bullet is about to use. If the line misses every enemy body now but passes
-- through the body of any recorded tick, that enemy is moved to that tick for the cast.
local function backtrackShot(rot)
	if btMoved or not flags["Backtrack"] then return end
	local cf = workspace.CurrentCamera.CFrame
	local origin = cf.Position
	local dir = (CFrame.new(origin, origin + cf.LookVector * 999) * rot).LookVector
	local now, window = os.clock(), (flags["Backtrack Time"] or 0) / 1000
	local bestPlayer, bestSample, bestT = nil, nil, math.huge
	for player, list in pairs(history) do
		local char = player.Character
		if player.Parent and char and canTarget(player) then
			local sizes = {}
			for _, name in ipairs(BT_PARTS) do
				local part = char:FindFirstChild(name)
				if part then
					sizes[name] = part.Size
					if rayBox(origin, dir, part.CFrame, part.Size) then return end -- already a real hit
				end
			end
			for i = #list, 1, -1 do
				local sample = list[i]
				if now - sample.t > window then break end
				for name, size in pairs(sizes) do
					local old = sample[name]
					local t = old and rayBox(origin, dir, old, size)
					if t and t < bestT then bestPlayer, bestSample, bestT = player, sample, t end
				end
			end
		end
	end
	if bestPlayer then applyBacktrack(bestPlayer, bestSample) end
end

local function silentAim()
	if os.clock() - silent.at < 0.03 then return silent.aim end -- one pick per volley
	silent.at, silent.aim = os.clock(), nil
	if math.random(100) > flags["Silent Hit Chance"] then return nil end
	local wantHead = math.random(100) <= flags["Silent Head Chance"]
	local best, bestScore
	for _, player in ipairs(Players:GetPlayers()) do
		local t, score = aimPoint(player, fovRadius(), wantHead, flags["Silent Aim Part"], true)
		if t then
			score = priorityScore(t, score, flags["Silent Priority"])
			if not bestScore or score < bestScore then best, bestScore = t, score end
		end
	end
	if best then silent.aim = best.part.Position + best.root.AssemblyLinearVelocity * flags["Prediction"] end
	return silent.aim
end
-- 360 autoshoot target: anyone alive and visible in any direction, picked once per volley.
local rageCache = {at = 0, target = nil}
local function ragePick()
	if os.clock() - rageCache.at < 0.03 then return rageCache.target end
	rageCache.at, rageCache.target = os.clock(), nil
	local cf = workspace.CurrentCamera.CFrame
	local mode = flags["Rage Aim Part"]
	local wantHead = math.random(100) <= flags["Rage Head Chance"]
	local best, bestScore
	for _, player in ipairs(Players:GetPlayers()) do
		if canTarget(player) then
			local char = player.Character
			local part = char:FindFirstChild((mode == "Head" or (mode == "Mixed" and wantHead)) and "HeadHB" or "UpperTorso")
				or char.HumanoidRootPart
			local offset = part.Position - cf.Position
			if offset.Magnitude <= flags["Autoshoot Range"] and (not flags["Rage Visible Check"] or lineOfSight(part, char)) then
				local priority = flags["Rage Priority"]
				local score = priority == "Lowest Health" and (stat(player, "Health") or 100)
					or priority == "Crosshair" and math.acos(math.clamp(cf.LookVector:Dot(offset.Unit), -1, 1))
					or offset.Magnitude
				if not bestScore or score < bestScore then
					best, bestScore = char.HumanoidRootPart, score
					rageCache.target = part.Position + char.HumanoidRootPart.AssemblyLinearVelocity * flags["Prediction"]
				end
			end
		end
	end
	if not best then rageCache.target = nil end
	return rageCache.target
end

Spread.calcspread = function(...)
	local base = origSpread(...)
	local char = select(5, ...)
	if unloaded or char ~= LocalPlayer.Character or not isAlive(LocalPlayer) then return base end
	local rot = base
	if flags["Rage Mode"] and flags["360 Autoshoot"] then
		local ok, aimed = pcall(function()
			local aim = ragePick()
			if not aim then return nil end
			local cf = workspace.CurrentCamera.CFrame
			local look = CFrame.new(cf.Position, cf.Position + cf.LookVector * 999)
			return look:ToObjectSpace(CFrame.new(cf.Position, aim))
		end)
		rot = ok and aimed or base
	elseif flags["Silent Aim"] then
		local ok, aimed = pcall(function()
			local aim = silentAim()
			if not aim then return nil end
			local cf = workspace.CurrentCamera.CFrame
			local look = CFrame.new(cf.Position, cf.Position + cf.LookVector * 999)
			return look:ToObjectSpace(CFrame.new(cf.Position, aim))
		end)
		rot = ok and aimed or base
	end
	pcall(backtrackShot, rot)
	return rot
end

local killHooks = {}
pcall(function()
	local ev = ReplicatedStorage:FindFirstChild("Events") and ReplicatedStorage.Events:FindFirstChild("CreateRagdoll")
	if not (ev and getconnections) then return end
	for _, conn in ipairs(getconnections(ev.OnClientEvent)) do
		local fn = conn.Function
		if type(fn) == "function" then
			conn:Disable()
			table.insert(killHooks, conn)
			connect(ev.OnClientEvent, function(...)
				local args = table.pack(...)
				local pick = flags["Kill Effect"]
				local victim = args[3]
				if not unloaded and flags["Kill Effect Changer"] and pick and pick ~= "Default"
					and args[11] == LocalPlayer.Name and not (typeof(victim) == "Instance" and victim.Name == LocalPlayer.Name) then
					args[12] = pick
				end
				pcall(fn, table.unpack(args, 1, args.n))
			end)
		end
	end
end)

-- ESP preview: a dummy drawn the way your settings draw enemies. Drag across it: left of the
-- line is an enemy in sight, right is one behind a wall. Highlights don't render in viewports,
-- so fills/outlines are flat-lit copies (outline = a slightly bigger copy behind the fill).
local function buildEspPreview()
	local slot = espUi.slot and espUi.slot.main
	if not slot or not slot.Parent then return end
	local desc = Instance.new("HumanoidDescription")
	local skin = Color3.fromRGB(234, 184, 146)
	desc.HeadColor, desc.LeftArmColor, desc.RightArmColor = skin, skin, skin
	desc.TorsoColor = Color3.fromRGB(60, 110, 200)
	desc.LeftLegColor, desc.RightLegColor = Color3.fromRGB(40, 45, 60), Color3.fromRGB(40, 45, 60)
	local ok, rig = pcall(function() return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15) end)
	if not (ok and rig) then
		local char = LocalPlayer.Character
		if not char then return end
		char.Archivable = true
		rig = char:Clone()
	end
	local rootPart = rig:FindFirstChild("HumanoidRootPart")
	local base = rootPart and rootPart.CFrame or rig:GetPivot()
	local parts = {}
	for _, name in ipairs(BODY_PARTS) do
		local part = rig:FindFirstChild(name)
		if part and part:IsA("BasePart") then table.insert(parts, {part, base:ToObjectSpace(part.CFrame)}) end
	end
	rig:Destroy()
	if #parts == 0 then return end

	local box = Instance.new("TextButton")
	box.Name = "EspPreview"
	box.Text, box.AutoButtonColor = "", false
	box.LayoutOrder = slot.LayoutOrder
	box.Size = UDim2.new(1, -12, 0, 270)
	box.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
	box.BorderSizePixel = 0
	box.ClipsDescendants = true
	local outline = Instance.new("UIStroke")
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outline.Color = CARD_STROKE
	outline.Parent = box

	local cams = {}
	local function layer(parent, z, lit, grow, keepLook)
		local vp = Instance.new("ViewportFrame")
		vp.BackgroundTransparency = 1
		vp.Size = UDim2.fromScale(1, 1)
		vp.ZIndex = z
		if lit then
			vp.Ambient, vp.LightColor, vp.LightDirection = Color3.fromRGB(150, 150, 160), Color3.new(1, 1, 1), Vector3.new(-1, -1, 1)
		else
			vp.Ambient, vp.LightColor = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
		end
		local cam = Instance.new("Camera")
		cam.FieldOfView = 34
		cam.Parent = vp
		vp.CurrentCamera = cam
		table.insert(cams, cam)
		local list = {}
		for _, info in ipairs(parts) do
			local c = info[1]:Clone()
			for _, child in ipairs(c:GetChildren()) do
				if not (child:IsA("DataModelMesh") or (keepLook and child:IsA("Decal"))) then child:Destroy() end
			end
			local mesh = c:FindFirstChildWhichIsA("SpecialMesh")
			if not keepLook then
				if c:IsA("MeshPart") then c.TextureID = "" end
				if mesh then mesh.TextureId = "" end
			end
			if grow then
				if mesh and mesh.MeshType == Enum.MeshType.FileMesh then mesh.Scale *= grow else c.Size *= grow end
			end
			c.Anchored = true
			c.CFrame = info[2]
			c.Parent = vp
			table.insert(list, {part = c, Material = c.Material, Color = c.Color, Transparency = c.Transparency})
		end
		vp.Parent = parent
		return {vp = vp, parts = list}
	end
	local function paint(l, color)
		for _, p in ipairs(l.parts) do p.part.Color = color end
	end

	local function overlay(parent)
		local o = Instance.new("Frame")
		o.BackgroundTransparency = 1
		o.Size = UDim2.fromScale(1, 1)
		o.ZIndex = 6
		o.Parent = parent
		local function frame(z)
			local f = Instance.new("Frame")
			f.BorderSizePixel = 0
			f.ZIndex = z
			f.Parent = o
			return f
		end
		local function label(align)
			local t = Instance.new("TextLabel")
			t.BackgroundTransparency = 1
			t.Font = Enum.Font.Code
			t.TextStrokeTransparency = 0.4
			t.TextXAlignment = align
			t.ZIndex = 8
			t.Parent = o
			return t
		end
		local e = {root = o}
		e.boxOutline = frame(6)
		e.boxOutline.BackgroundTransparency = 1
		local s1 = Instance.new("UIStroke")
		s1.Thickness, s1.Color, s1.Transparency = 3, Color3.new(0, 0, 0), 0.5
		s1.Parent = e.boxOutline
		e.box = frame(7)
		e.box.BackgroundTransparency = 1
		e.boxStroke = Instance.new("UIStroke")
		e.boxStroke.Thickness, e.boxStroke.Transparency = 1, 0.2
		e.boxStroke.Parent = e.box
		e.barBack = frame(6)
		e.barBack.BackgroundColor3 = Color3.new(0, 0, 0)
		e.barBack.BackgroundTransparency = 0.3
		e.bar = frame(7)
		e.tracer = frame(5)
		e.tracer.AnchorPoint = Vector2.new(0.5, 0.5)
		e.tracer.BackgroundTransparency = 0.5
		e.name = label(Enum.TextXAlignment.Center)
		e.info = label(Enum.TextXAlignment.Center)
		e.hp = label(Enum.TextXAlignment.Right)
		return e
	end

	local function side()
		local clip = Instance.new("Frame")
		clip.BackgroundTransparency = 1
		clip.BorderSizePixel = 0
		clip.ClipsDescendants = true
		clip.Parent = box
		local inner = Instance.new("Frame")
		inner.BackgroundTransparency = 1
		inner.Parent = clip
		return clip, inner
	end
	local leftClip, leftInner = side()
	local rightClip, rightInner = side()

	-- visible side: real-lit body (or chams), ESP highlight outline behind and fill on top
	local vis = {
		outline = layer(leftInner, 2, false, 1.1),
		body = layer(leftInner, 3, true, nil, true),
		fill = layer(leftInner, 4, false),
		esp = overlay(leftInner),
	}
	-- hidden side: a wall, then whatever draws through it
	local wallVp = Instance.new("ViewportFrame")
	wallVp.BackgroundTransparency = 1
	wallVp.Size = UDim2.fromScale(1, 1)
	wallVp.ZIndex = 1
	wallVp.Ambient, wallVp.LightColor = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local wallCam = Instance.new("Camera")
	wallCam.Parent = wallVp
	wallVp.CurrentCamera = wallCam
	local WALL = Color3.fromRGB(70, 74, 86)
	local wall = Instance.new("Part")
	wall.Anchored, wall.Size, wall.Color, wall.Material = true, Vector3.new(60, 60, 0.2), WALL, Enum.Material.SmoothPlastic
	wall.Parent = wallVp
	wallVp.Parent = rightInner
	local hid = {
		outline = layer(rightInner, 2, false, 1.1),
		fill = layer(rightInner, 3, false),
		esp = overlay(rightInner),
	}

	local divider = Instance.new("Frame")
	divider.BorderSizePixel = 0
	divider.BackgroundColor3 = Color3.new(1, 1, 1)
	divider.Size = UDim2.new(0, 2, 1, 0)
	divider.ZIndex = 10
	divider.Parent = box
	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.fromScale(0.5, 0.5)
	knob.Size = UDim2.fromOffset(14, 26)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.ZIndex = 11
	knob.Parent = divider
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = knob
	local function tag(text, align)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.Code
		t.TextSize = 11
		t.TextColor3 = Color3.fromRGB(200, 205, 220)
		t.TextXAlignment = align
		t.Position = UDim2.new(0, 6, 0, 4)
		t.Size = UDim2.new(1, -12, 0, 14)
		t.ZIndex = 12
		t.Text = text
		t.Parent = box
	end
	tag("VISIBLE", Enum.TextXAlignment.Left)
	tag("BEHIND WALL", Enum.TextXAlignment.Right)

	slot.Visible = false
	box.Parent = slot.Parent

	local split, dragging = 0.5, false
	box.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = true end
	end)
	connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
	end)

	local center = Vector3.new(0, -0.4, 0)
	local function project(cf, point, w, h)
		local rel = cf:PointToObjectSpace(point)
		local depth = -rel.Z
		if depth <= 0 then return nil end
		local t = math.tan(math.rad(34) / 2)
		return Vector2.new((rel.X / (depth * t * (w / h)) + 1) / 2 * w, (1 - rel.Y / (depth * t)) / 2 * h)
	end
	local function placeOverlay(e, cf, w, h, color)
		local on = flags["ESP Enabled"] == true
		e.root.Visible = on
		if not on then return end
		local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
		for _, p in ipairs(vis.body.parts) do
			local pcf, half = p.part.CFrame, p.part.Size.Y / 2
			for _, point in ipairs({pcf.Position + pcf.UpVector * half, pcf.Position - pcf.UpVector * half}) do
				local v = project(cf, point, w, h)
				if v then
					minX, minY, maxX, maxY = math.min(minX, v.X), math.min(minY, v.Y), math.max(maxX, v.X), math.max(maxY, v.Y)
				end
			end
		end
		local bh = maxY - minY + 4
		local bw = math.max(maxX - minX, bh * 0.45) + 4
		local x, y = math.floor((minX + maxX) / 2 - bw / 2), math.floor(minY - 2)
		local size = flags["Text Size"] or 13
		e.box.Visible = flags["Boxes"] == true
		e.boxOutline.Visible = e.box.Visible
		e.box.Position, e.box.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(bw, bh)
		e.boxOutline.Position, e.boxOutline.Size = e.box.Position, e.box.Size
		e.boxStroke.Color = color
		e.name.Visible = flags["ESP Names"] == true
		e.name.Text, e.name.TextSize, e.name.TextColor3 = "Enemy", size, color
		e.name.Position, e.name.Size = UDim2.fromOffset(x - 40, y - size - 3), UDim2.fromOffset(bw + 80, size)
		local extra = {}
		if flags["ESP Weapon"] then table.insert(extra, "AK-47") end
		if flags["ESP Distance"] then table.insert(extra, "24m") end
		e.info.Visible = #extra > 0
		e.info.Text, e.info.TextSize, e.info.TextColor3 = table.concat(extra, "  ·  "), size - 1, Color3.fromRGB(230, 230, 230)
		e.info.Position, e.info.Size = UDim2.fromOffset(x - 40, y + bh + 3), UDim2.fromOffset(bw + 80, size)
		local frac = 0.72
		local hpColor = Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(60, 255, 90), frac)
		local showBar = flags["Health Bars"] == true
		e.barBack.Visible, e.bar.Visible = showBar, showBar
		e.barBack.Position, e.barBack.Size = UDim2.fromOffset(x - 6, y - 1), UDim2.fromOffset(4, bh + 2)
		e.bar.BackgroundColor3 = hpColor
		e.bar.Position, e.bar.Size = UDim2.fromOffset(x - 5, y + math.floor(bh * (1 - frac))), UDim2.fromOffset(2, math.ceil(bh * frac))
		e.hp.Visible = flags["Health Text"] == true
		e.hp.Text, e.hp.TextSize, e.hp.TextColor3 = "72", size - 2, hpColor
		e.hp.Position = UDim2.fromOffset((showBar and x - 8 or x - 2) - 40, y + bh * (1 - frac) - (size - 2) / 2)
		e.hp.Size = UDim2.fromOffset(40, size - 2)
		e.tracer.Visible = flags["Tracers"] == true
		local origin = flags["Tracer Origin"]
		local from = origin == "Center" and Vector2.new(w / 2, h / 2) or origin == "Top" and Vector2.new(w / 2, 0) or Vector2.new(w / 2, h)
		local to = Vector2.new(x + bw / 2, origin == "Top" and y or y + bh)
		local d = to - from
		e.tracer.BackgroundColor3 = color
		e.tracer.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
		e.tracer.Size = UDim2.fromOffset(math.max(d.Magnitude, 1), 1)
		e.tracer.Rotation = math.deg(math.atan2(d.Y, d.X))
	end

	connect(RunService.RenderStepped, function()
		if unloaded or not (library.open and box.Parent and box.AbsoluteSize.X > 0) then return end
		local w, h = box.AbsoluteSize.X, box.AbsoluteSize.Y
		if dragging then
			local screen = box:FindFirstAncestorWhichIsA("ScreenGui")
			local mouse = UserInputService:GetMouseLocation()
			if screen and not screen.IgnoreGuiInset then mouse -= game:GetService("GuiService"):GetGuiInset() end
			split = math.clamp((mouse.X - box.AbsolutePosition.X) / w, 0.03, 0.97)
		end
		leftClip.Size = UDim2.fromScale(split, 1)
		rightClip.Position, rightClip.Size = UDim2.fromScale(split, 0), UDim2.fromScale(1 - split, 1)
		leftInner.Size, rightInner.Size = UDim2.fromOffset(w, h), UDim2.fromOffset(w, h)
		rightInner.Position = UDim2.fromOffset(-math.floor(split * w), 0)
		divider.Position = UDim2.new(split, -1, 0, 0)

		-- slow turn so materials catch the light
		local angle = math.sin(os.clock() * 0.6) * 0.7
		local camPos = center + CFrame.Angles(0, angle, 0) * Vector3.new(0, 0.6, -14)
		local cf = CFrame.lookAt(camPos, center)
		for _, cam in ipairs(cams) do cam.CFrame = cf end
		wallCam.CFrame = cf
		wall.CFrame = CFrame.lookAt(camPos:Lerp(center, 0.6), center)

		local espOn = flags["ESP Enabled"] == true and flags["Outline"] == true
		local fillT = flags["Fill Transparency"] or 0.8
		local seenColor = flags[flags["Visibility Colors"] and "Visible Color" or "Enemy Color"] or Color3.new(1, 0, 0)
		local enemyColor = flags["Enemy Color"] or Color3.new(1, 0, 0)

		-- visible: chams look or the plain body
		local chamsOn = flags["Chams Enabled"] == true
		local look = CHAM_LOOK[flags["Chams Material"]] or CHAM_LOOK.Flat
		local chamCol = chamColor(flags["Chams Color"], flags["Rainbow Chams"], 0)
		local chamT = chamTransparency(look, flags["Chams Transparency"])
		for _, p in ipairs(vis.body.parts) do
			if chamsOn then
				p.part.Material, p.part.Color, p.part.Transparency = look.material, chamCol, chamT
				p.part.Reflectance = look.reflectance or 0
			else
				p.part.Material, p.part.Color, p.part.Transparency, p.part.Reflectance = p.Material, p.Color, p.Transparency, 0
			end
		end
		vis.outline.vp.Visible, vis.fill.vp.Visible = espOn, espOn and fillT < 1
		paint(vis.outline, seenColor)
		paint(vis.fill, seenColor)
		vis.fill.vp.ImageTransparency = fillT

		-- hidden: through-walls chams fill/outline, then the ESP highlight on top of it
		local fill, outlineCol, anything = WALL, nil, false
		if chamsOn and flags["Chams XQZ"] then
			local hidden = chamColor(flags["Hidden Color"], flags["Rainbow Chams"], 0.5)
			local style = flags["Hidden Material"] or "Flat"
			local ft, ot = 0.2, 1
			if style == "Glow" then ft, ot = 0.3, 0
			elseif style == "Outline" then ft, ot = 1, 0
			elseif style == "Pulse" then ft, ot = 0.15 + (math.sin(os.clock() * 5) + 1) * 0.3, 0.4
			elseif style == "Ghost" then ft, ot = 0.7, 1 end
			fill = fill:Lerp(hidden, 1 - ft)
			if ot < 1 then outlineCol = WALL:Lerp(hidden:Lerp(Color3.new(1, 1, 1), 0.5), 1 - ot) end
			anything = true
		end
		if espOn then
			fill = fill:Lerp(enemyColor, 1 - fillT)
			outlineCol = enemyColor
			anything = true
		end
		hid.fill.vp.Visible = anything
		hid.outline.vp.Visible = outlineCol ~= nil
		paint(hid.fill, fill)
		if outlineCol then paint(hid.outline, outlineCol) end

		placeOverlay(vis.esp, cf, w, h, seenColor)
		placeOverlay(hid.esp, cf, w, h, enemyColor)
	end)
end
task.spawn(function() pcall(buildEspPreview) end)

-- Roblox never sees mouse buttons 4/5; side-buttons.ahk sends F13/F14 for them while Roblox is
-- focused. Init defines SetKey, so the label swap wraps it afterwards.
local SIDE_LABEL = {F13 = "[M4]", F14 = "[M5]"}
for _, bind in ipairs(binds) do
	local setKey = bind.SetKey
	function bind:SetKey(key)
		setKey(self, key)
		if SIDE_LABEL[self.key] and self.bindinput then self.bindinput.Text = SIDE_LABEL[self.key] end
	end
	bind:SetKey()
end

-- Every frame callback is pcall'd: an uncaught error from injected code must never surface.
-- Right after the game's own aim-assist apply step (Camera + 1).
RunService:BindToRenderStep("XHAsAim", Enum.RenderPriority.Camera.Value + 2, function(dt)
	pcall(function()
		local radius = fovRadius()
		state.target = flags["Aimbot"] and findTarget(radius) or nil
		applyAimbot(dt)
		drawFov(radius)
	end)
	if not pcall(updateTrigger) then releaseTrigger() end
end)

RunService:BindToRenderStep("XHAsDraw", Enum.RenderPriority.Last.Value + 2, function()
	pcall(placeDrawings)
end)

-- The game applies State.defaultfov to the camera itself (and scopes zoom from it), so the slider drives
-- that instead of fighting the camera each frame; the ESP then projects with the same FOV the screen uses.
local okState, State = pcall(function() return require(game:GetService("ReplicatedFirst").Client.Utility.State) end)
local fovRest
local function applyFov()
	if not okState then return end
	if unloaded or not flags["Custom FOV"] then
		if fovRest then State.defaultfov, fovRest = fovRest, nil end
		return
	end
	local want = flags["Field Of View"] or 90
	if State.defaultfov ~= want then
		fovRest = fovRest or State.defaultfov
		State.defaultfov = want
	end
end
connect(RunService.Heartbeat, function() pcall(applyFov) end)

-- Knife aura: with the knife equipped, the nearest enemy inside reach and the chosen angle gets a swing.
-- The view turns onto them for the length of the swing (the game casts the knife from the camera), then
-- the game takes the camera back. Clicks are the executor's OS-level press, like the triggerbot.
-- Spinbot: the body is turned by setting the root part's rotation every physics step, which the server
-- and other players receive as your facing. The camera is separate, so your view stays put.
local spin = {yaw = 0, sign = 1, nextAt = 0, active = false}
local function updateSpin(dt)
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local on = not unloaded and flags["Rage Mode"] and flags["Spinbot"] and hrp and isAlive(LocalPlayer)
		and not (okState and (State.taunting or State.died))
	if not on then
		if spin.active and hum then hum.AutoRotate = true end
		spin.active = false
		return
	end
	if not flags["Spin While Moving"] and hum and hum.MoveDirection.Magnitude > 0.1 then return end
	spin.active = true
	if hum then hum.AutoRotate = false end
	local now = os.clock()
	local look = workspace.CurrentCamera.CFrame.LookVector
	local behind = math.atan2(-look.X, -look.Z) + math.pi
	local mode = flags["Spin Mode"]
	local interval = 1 / math.max(flags["Jitter Rate"], 1)
	local yaw
	if mode == "Spin" then
		local direction = flags["Spin Direction"]
		local sign = direction == "Counter" and -1 or (direction == "Alternate" and math.floor(now * 0.5) % 2 == 1 and -1 or 1)
		spin.yaw = (spin.yaw + math.rad(flags["Spinbot Speed"]) * dt * sign) % (math.pi * 2)
		yaw = spin.yaw
	elseif mode == "Jitter" then
		if now >= spin.nextAt then spin.nextAt, spin.sign = now + interval, -spin.sign end
		yaw = behind + spin.sign * math.rad(flags["Jitter Angle"])
	elseif mode == "Sway" then
		yaw = behind + math.sin(now * flags["Spinbot Speed"] / 360 * math.pi * 2) * math.rad(flags["Sway Range"])
	elseif mode == "Random" then
		if now >= spin.nextAt then spin.nextAt, spin.yaw = now + interval, math.random() * math.pi * 2 end
		yaw = spin.yaw
	else
		yaw = behind
	end
	hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, yaw, 0)
	hrp.AssemblyAngularVelocity = Vector3.zero
end
connect(RunService.Stepped, function(_, dt) pcall(updateSpin, dt) end)

-- 360 autoshoot: taps the fire button while ragePick finds someone; the bullet itself is redirected in
-- Spread.calcspread, so the view never turns.
local rageFire = {down = false, since = nil, lastTap = 0}
local function updateRageFire()
	local now = os.clock()
	local on = not unloaded and flags["Rage Mode"] and flags["360 Autoshoot"] and okState and isAlive(LocalPlayer)
		and not library.open and State.equipped ~= "melee" and State.equipped ~= "none"
		and (not isrbxactive or isrbxactive())
	local target = on and ragePick()
	if not target then
		rageFire.since = nil
		if rageFire.down then rageFire.down = false pcall(mouse1release) end
		return
	end
	rageFire.since = rageFire.since or now
	if now - rageFire.since < flags["Autoshoot Delay"] / 1000 then return end
	-- automatic guns keep the button held; semi-auto ones are clicked every other frame, so only the gun's
	-- own fire rate limits the speed
	if State.mode == "automatic" then
		if not rageFire.down then
			rageFire.down = true
			mouse1press()
		end
	elseif rageFire.down then
		rageFire.down = false
		mouse1release()
	else
		rageFire.down = true
		mouse1press()
	end
end
RunService:BindToRenderStep("XHRage", Enum.RenderPriority.Camera.Value + 3, function() pcall(updateRageFire) end)

-- Third person: the game stays in first person (so aiming, firing and animations are untouched); after it
-- places the camera, this pushes it back and to the side of the head, over the shoulder, with a ray so walls
-- don't clip, and shows the body the game hides. Bullets still leave from the camera, as in the game's own
-- third-person spots.
do
local tp = {dist = 0, side = 0, saved = {}}
local TP_SKIP = {HumanoidRootPart = true, Hitbox = true, HeadHB = true, ["Particle Area"] = true}
local tpParams = RaycastParams.new()
tpParams.FilterType = Enum.RaycastFilterType.Exclude
tpParams.IgnoreWater = true

local function setLocal(root, value)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") and not TP_SKIP[d.Name] then d.LocalTransparencyModifier = value end
	end
end

-- The first-person arms: local transparency alone didn't hide the textured gun, so their own transparency
-- is forced to 1 as well and put back afterwards.
local armSaved = {}
local ARM_GUI = {"Beam", "Trail", "ParticleEmitter", "SurfaceGui", "BillboardGui", "Highlight", "PointLight", "SpotLight", "SurfaceLight"}
local function hideArms(arms, on)
	if on then
		for _, d in ipairs(arms:GetDescendants()) do
			if d:IsA("BasePart") or d:IsA("Decal") or d:IsA("Texture") then
				if armSaved[d] == nil then armSaved[d] = {"Transparency", d.Transparency} end
				d.Transparency = 1
				if d:IsA("BasePart") then d.LocalTransparencyModifier = 1 end
			else
				for _, class in ipairs(ARM_GUI) do
					if d:IsA(class) then
						if armSaved[d] == nil then armSaved[d] = {"Enabled", d.Enabled} end
						d.Enabled = false
						break
					end
				end
			end
		end
	else
		for d, saved in pairs(armSaved) do
			if d.Parent then
				pcall(function() d[saved[1]] = saved[2] end)
				if d:IsA("BasePart") then d.LocalTransparencyModifier = 0 end
			end
			armSaved[d] = nil
		end
	end
end

local function updateThirdPerson(dt)
	local camera = workspace.CurrentCamera
	local char = LocalPlayer.Character
	local scoped = okState and State.ads and State.gun and State.gun:FindFirstChild("Scoped")
	local on = not unloaded and flags["Third Person"] and char and isAlive(LocalPlayer) and not scoped
		and camera.CameraType ~= Enum.CameraType.Scriptable
		and not (okState and (State.taunting or State.died or State.thirdperson))
	if not on then
		state.tpHide = false
		if tp.active then
			tp.active = false
			if char then setLocal(char, 0) end
			pcall(hideArms, camera, false)
		end
		tp.dist = 0
		return
	end
	tp.active = true
	state.tpHide = flags["Hide Viewmodel"] == true
	local cf = camera.CFrame
	local aiming = flags["Zoom In When Aiming"] and okState and State.ads
	local scale = aiming and 0.55 or 1
	local wantDist = flags["Camera Distance"] * scale
	local wantSide = flags["Shoulder Offset"] * scale * (flags["Shoulder Flip"] and -1 or 1)
	local alpha = 1 - math.exp(-flags["Camera Smoothing"] * dt)
	tp.side += (wantSide - tp.side) * alpha
	-- ray from the head to the wanted spot; a wall in between pulls the camera in front of it
	local head = cf.Position
	local back = -cf.LookVector * wantDist + cf.RightVector * tp.side + cf.UpVector * flags["Camera Height"]
	tpParams.FilterDescendantsInstances = {char, camera}
	local hit = workspace:Raycast(head, back, tpParams)
	local limit = hit and math.max((hit.Position - head).Magnitude - 0.4, 0.5) or back.Magnitude
	local want = math.min(back.Magnitude, limit)
	-- coming in from a wall is instant so it never clips; going back out eases
	tp.dist = tp.dist == 0 and want or (want < tp.dist and want or tp.dist + (want - tp.dist) * alpha)
	camera.CFrame = CFrame.new(head + back.Unit * tp.dist) * (cf - cf.Position)
	local arms = camera:FindFirstChild("Arms")
	if flags["Hide Viewmodel"] and arms then
		hideArms(arms, true)
	else
		hideArms(camera, false)
	end
	setLocal(char, 0)
	local wrap = workspace:FindFirstChild("HWRAP_" .. LocalPlayer.Name)
	if wrap then setLocal(wrap, 0) end
end
RunService:BindToRenderStep("XHThird", Enum.RenderPriority.Camera.Value + 4, function(dt) pcall(updateThirdPerson, dt) end)

-- the game's own gun scripts run after the camera step, so the viewmodel is hidden again as the last thing drawn
RunService:BindToRenderStep("XHThirdArms", Enum.RenderPriority.Last.Value, function()
	pcall(function()
		local arms = workspace.CurrentCamera:FindFirstChild("Arms")
		if tp.active and arms and flags["Hide Viewmodel"] then hideArms(arms, true) end
	end)
end)

-- the body follows your aim, so the back you see is where you are shooting
connect(RunService.Stepped, function()
	pcall(function()
		if not (tp.active and flags["Face Aim Direction"]) then return end
		if flags["Rage Mode"] and flags["Spinbot"] then return end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local look = workspace.CurrentCamera.CFrame.LookVector
		hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, math.atan2(-look.X, -look.Z), 0)
	end)
end)
state.updateThird = updateThirdPerson
end

-- Movement. Everything here acts on the local character the way the player would: jump input, walk speed
-- and velocity. Speed is rebased whenever the game rewrites WalkSpeed (it does so every frame) so it never
-- compounds, and is capped at the game's own top speed (44.8).
do
local move = {setSpeed = nil, jumpHeld = false}
local function keyboardFree()
	return not library.open and UserInputService:GetFocusedTextBox() == nil
end

local function updateMove(dt, off)
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local alive = not off and not unloaded and hum and hrp and isAlive(LocalPlayer)
		and not (okState and (State.taunting or State.died))

	-- speed
	if alive and flags["Speed Boost"] then
		local base = hum.WalkSpeed
		if move.setSpeed and math.abs(base - move.setSpeed) < 1e-3 then base = move.base end
		move.base = base
		move.setSpeed = math.min(base * flags["Speed Multiplier"], math.max(base, 44.8))
		hum.WalkSpeed = move.setSpeed
	elseif move.setSpeed then
		if hum and move.base and math.abs(hum.WalkSpeed - move.setSpeed) < 1e-3 then hum.WalkSpeed = move.base end
		move.setSpeed = nil
	end

	-- bunny hop / infinite jump: ordinary jump requests
	local spaceDown = alive and keyboardFree() and UserInputService:IsKeyDown(Enum.KeyCode.Space)
	if spaceDown and flags["Infinite Jump"] and not move.jumpHeld and hum.FloorMaterial == Enum.Material.Air then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end
	move.jumpHeld = spaceDown or false

	if alive and flags["Jump Boost"] and hum.JumpHeight < flags["Jump Boost Height"] and hum.JumpHeight > 0 then
		hum.JumpHeight = flags["Jump Boost Height"]
	end

end
connect(RunService.Stepped, function(_, dt) pcall(updateMove, dt) end)
state.updateMove = updateMove

-- Bunny hop runs right after physics, so the jump goes out in the same frame the feet touch down, before
-- the game's own RenderStepped landing code (which zeroes the vertical speed, flags a 25% slower "landing"
-- and recharges the double jump) ever sees that you landed.
local hop = {speed = 0, airAt = 0}
connect(RunService.Heartbeat, function()
	pcall(function()
		local char = LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local on = not unloaded and flags["Bunny Hop"] and hum and hrp and keyboardFree()
			and UserInputService:IsKeyDown(Enum.KeyCode.Space) and isAlive(LocalPlayer)
			and not (okState and (State.taunting or State.died))
		if not on then hop.speed = 0 return end
		local vel = hrp.AssemblyLinearVelocity
		local flat = Vector3.new(vel.X, 0, vel.Z)
		local steer = hum.MoveDirection
		local now = os.clock()
		if hum.FloorMaterial ~= Enum.Material.Air then
			-- Each hop starts the frame you land, so the game's landing slowdown never happens, and the speed
			-- carried so far gets a little more added: that is what builds momentum along the chain.
			hop.speed = math.min(math.max(hop.speed, flat.Magnitude) + flags["Bhop Gain"], flags["Bhop Max Speed"])
			local dir = steer.Magnitude > 0.1 and steer.Unit or (flat.Magnitude > 1 and flat.Unit) or nil
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
			if dir then hrp.AssemblyLinearVelocity = Vector3.new(dir.X * hop.speed, vel.Y, dir.Z * hop.speed) end
			hop.airAt = now
		elseif hop.speed > 0 then
			if now - hop.airAt > 1.5 then hop.speed = 0 return end
			-- in the air the carried speed stays and only the heading follows your keys
			local heading = flat.Magnitude > 1 and flat.Unit or steer
			if steer.Magnitude > 0.1 then heading = heading:Lerp(steer.Unit, 0.1) end
			if heading.Magnitude > 0.01 then
				heading = heading.Unit
				hrp.AssemblyLinearVelocity = Vector3.new(heading.X * hop.speed, vel.Y, heading.Z * hop.speed)
			end
		end
	end)
end)
end -- the movement locals stay in this block: the file is near Luau's 200-local limit

local aura = {down = false, releaseAt = 0, lastSwing = 0, untilAt = 0, target = nil}
local function auraPick(range, angle, preferBack, backOnly)
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local best, bestScore
	for _, player in ipairs(Players:GetPlayers()) do
		if canTarget(player) then
			local char = player.Character
			local root, part = char.HumanoidRootPart, char:FindFirstChild("UpperTorso") or char.HumanoidRootPart
			local offset = part.Position - cf.Position
			local dist = offset.Magnitude
			if dist <= range and math.deg(math.acos(math.clamp(cf.LookVector:Dot(offset.Unit), -1, 1))) <= angle / 2
				and lineOfSight(part, char) then
				-- we are behind them when their facing points away from us
				local behind = root.CFrame.LookVector:Dot(-offset.Unit) < 0
				if backOnly and not behind then continue end
				local score = dist - ((preferBack and behind) and 100 or 0)
				if not bestScore or score < bestScore then best, bestScore = {player = player, part = part}, score end
			end
		end
	end
	return best
end

-- Silent stab: the game casts the knife straight out of the camera and ignores any spread, so instead of
-- turning the view the target's body is held in front of the knife, back to us, for the swing, then handed
-- back. Held on every step so the game's own cast sees it whichever step it runs in.
local pull
local function holdPull()
	if not pull then return end
	local rootPart = pull.char:FindFirstChild("HumanoidRootPart")
	if os.clock() >= pull.untilAt or not pull.char.Parent or not rootPart then
		if pull.inPlace and rootPart then
			-- put the body back facing its real way, wherever it has got to
			local back = CFrame.new(rootPart.Position) * (pull.old - pull.old.Position)
			for part, rel in pairs(pull.rel) do
				if part.Parent then part.CFrame = back * rel end
			end
		else
			for part, cf in pairs(pull.saved) do
				if part.Parent then part.CFrame = cf end
			end
		end
		if pull.hitbox and pull.hitbox.Parent then pull.hitbox.Size = pull.size end
		pull = nil
		return
	end
	local root
	if pull.inPlace then
		-- stays where it is, turned to face directly away from us
		local away = rootPart.Position - workspace.CurrentCamera.CFrame.Position
		away = Vector3.new(away.X, 0, away.Z)
		away = away.Magnitude > 1e-3 and away.Unit or Vector3.new(0, 0, -1)
		root = CFrame.lookAt(rootPart.Position, rootPart.Position + away)
		if pull.hitbox then pull.hitbox.Size = pull.size + Vector3.new(1, 1, 1) * pull.grow end
	else
		local cf = workspace.CurrentCamera.CFrame
		local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
		flat = flat.Magnitude > 1e-3 and flat.Unit or Vector3.new(0, 0, -1)
		local at = cf.Position + flat * 2.5 + Vector3.new(0, -1.2, 0)
		root = CFrame.lookAt(at, at + flat)
	end
	for part, rel in pairs(pull.rel) do
		if part.Parent then part.CFrame = root * rel end
	end
end
local function startPull(target, now, grow)
	local char = target.player.Character
	local rootPart = char and char:FindFirstChild("HumanoidRootPart")
	if not rootPart then return end
	local old = rootPart.CFrame
	local hitbox = grow and char:FindFirstChild("Hitbox")
	pull = {char = char, untilAt = now + (grow and 0.4 or 0.35), saved = {}, rel = {}, inPlace = grow ~= nil, grow = grow,
		old = old, hitbox = hitbox, size = hitbox and hitbox.Size}
	for _, part in ipairs(char:GetChildren()) do
		if part:IsA("BasePart") then
			pull.saved[part] = part.CFrame
			pull.rel[part] = old:ToObjectSpace(part.CFrame)
		end
	end
end
connect(RunService.Stepped, function() pcall(holdPull) end)
connect(RunService.Heartbeat, function() pcall(holdPull) end)

local function updateAura()
	local now = os.clock()
	pcall(holdPull)
	if aura.down and now >= aura.releaseAt then
		aura.down = false
		pcall(mouse1release)
	end
	local on = not unloaded and flags["Knife Aura"] and okState and State.equipped == "melee"
		and isAlive(LocalPlayer) and not library.open and (not isrbxactive or isrbxactive())
	if not on then
		aura.target = nil
		return
	end
	local dbg = getgenv().xh_auralog
	local camera = workspace.CurrentCamera
	if now < aura.untilAt and aura.target and aura.target.part.Parent then
		return
	end
	aura.target = nil
	if now - aura.lastSwing < 0.4 then return end
	local reach = State.gun and State.gun:FindFirstChild("Range") and State.gun.Range.Value + 1 or 8
	local stab = flags["Backstab Hitbox"]
	local target = stab and auraPick(flags["Stab Reach"], 360, false)
		or auraPick(math.min(flags["Aura Range"], reach), flags["Aura Angle"], flags["Prefer Backstab"])
	if not target then
		if dbg and now - (aura.lastDbg or 0) > 1 then aura.lastDbg = now dbg("no target; stab=" .. tostring(stab) .. " reach=" .. reach) end
		return
	end
	aura.target, aura.lastSwing, aura.untilAt = target, now, now + 0.3
	-- Silent: the view never turns. The game aims the knife at whatever touches the zone in front of the
	-- camera, so a target in front only needs its hitbox grown (and its back turned to us for the stab); one
	-- behind us has its body held in front of the knife for the swing instead.
	local cf = camera.CFrame
	local front = cf.LookVector:Dot((target.part.Position - cf.Position).Unit) > 0.1
	if front then
		-- the touch zone is a narrow box straight ahead of the camera, so an enemy beside the crosshair is
		-- only touched once their hitbox is grown
		startPull(target, now, stab and flags["Stab Reach"] or math.max(flags["Aura Range"], 8))
		pcall(holdPull)
	elseif not front then
		startPull(target, now)
		pcall(holdPull)
	end
	if dbg then dbg("swing " .. target.player.Name .. " front=" .. tostring(front) .. " stab=" .. tostring(stab) .. " dist=" .. (target.part.Position - cf.Position).Magnitude) end
	aura.down, aura.releaseAt = true, now + 0.06
	pcall(mouse1press)
end
RunService:BindToRenderStep("XHAura", Enum.RenderPriority.Camera.Value + 3, function() pcall(updateAura) end)

-- Drop ESP: dead players leave DeadHP / DeadAmmo meshes in workspace.Debris. Drawn as a dot and a label
-- (no Highlights, so the 31-highlight limit that chams use is untouched).
do
	local drops = {}
	local function freeDrop(part)
		local d = drops[part]
		if d then d.text:Remove() d.mark:Remove() drops[part] = nil end
	end
	local KIND = {DeadHP = "HP", DeadAmmo = "Ammo"}
	function state.updateDrops()
		local camera = workspace.CurrentCamera
		local folder = workspace:FindFirstChild("Debris")
		local seen = {}
		if not unloaded and flags["Drop ESP"] and folder then
			for _, part in ipairs(folder:GetChildren()) do
				local kind = KIND[part.Name]
				if kind and part:IsA("BasePart") and flags[kind .. " Drops"] then
					local dist = (part.Position - camera.CFrame.Position).Magnitude
					local pos, onScreen = camera:WorldToViewportPoint(part.Position)
					if dist <= flags["Drop Max Distance"] and onScreen then
						seen[part] = true
						local d = drops[part]
						if not d then
							d = {text = newText(true), mark = newDrawing("Circle", {Filled = true, Radius = 4, NumSides = 16})}
							drops[part] = d
						end
						local color = flags[kind .. " Drop Color"]
						d.mark.Position, d.mark.Color, d.mark.Visible = Vector2.new(pos.X, pos.Y), color, true
						d.text.Text = kind .. "  " .. math.floor(dist) .. "m"
						d.text.Size, d.text.Color = 13, color
						d.text.Position, d.text.Visible = Vector2.new(pos.X, pos.Y - 20), true
					end
				end
			end
		end
		for part, d in pairs(drops) do
			if not seen[part] then
				if part.Parent and not unloaded then
					d.text.Visible, d.mark.Visible = false, false
				else
					freeDrop(part)
				end
			end
		end
	end
	function state.dropsOff()
		for part in pairs(drops) do freeDrop(part) end
	end
end

-- Watermark: always on, top right.
do
	local mark = newText(false)
	mark.Text, mark.Size, mark.Color = "xanhub | Arsenal | 1.32.2", 14, Color3.fromRGB(0, 170, 255)
	function state.updateMark()
		local view = workspace.CurrentCamera.ViewportSize
		mark.Position = Vector2.new(view.X - textWidth(mark) - 12, 8)
		mark.Visible = not unloaded
	end
	function state.markOff() mark:Remove() end
end

local espAcc, slowAcc = 0, 0
connect(RunService.RenderStepped, function(dt)
	espAcc += dt
	pcall(updateSkinMenu, dt)
	pcall(updateVibes, dt)
	pcall(updateChams)
	pcall(updateViewChams)
	pcall(state.updateDrops)
	pcall(state.updateMark)
	slowAcc += dt
	if espAcc >= 1 / 30 then
		espAcc = 0
		pcall(updateEsp)
	end
	if slowAcc >= 0.25 then
		slowAcc = 0
		pcall(updateWorld)
		pcall(updateSkins)
		pcall(filterGrid)
		pcall(updateEffectColor)
		pcall(updateSkinHue)
	end
end)

library:AddCleanup(function()
	unloaded = true
	for _, conn in ipairs(killHooks) do pcall(function() conn:Enable() end) end
	pcall(blockGameInput, false)
	for _, c in ipairs(connections) do c:Disconnect() end
	RunService:UnbindFromRenderStep("XHAsAim")
	RunService:UnbindFromRenderStep("XHAsDraw")
	RunService:UnbindFromRenderStep("XHAura")
	RunService:UnbindFromRenderStep("XHRage")
	RunService:UnbindFromRenderStep("XHThird")
	RunService:UnbindFromRenderStep("XHThirdArms")
	pcall(state.updateThird, 0)
	pcall(state.updateMove, 0, true)
	pcall(state.dropsOff)
	pcall(state.markOff)
	if rageFire.down then pcall(mouse1release) end
	pcall(updateSpin, 0)
	if aura.down then pcall(mouse1release) end
	if pull then pull.untilAt = 0 pcall(holdPull) end
	Spread.calcspread = origSpread
	pcall(destroyGhosts)
	pcall(applyFov)
	pcall(releaseTrigger)
	pcall(updateWorld)
	pcall(updateVibes, 0)
	pcall(updateChams)
	pcall(updateViewChams)
	pcall(updateSkins)
	pcall(fixKnifePart)
	pcall(updateEffectColor)
	pcall(updateSkinHue)
	for player in pairs(esp) do dropEsp(player) end
	fovCircle:Remove()
	targetLine:Remove()
	targetInfo:Remove()
	container:Destroy()
end)
