--[[
    xanhub social - universal menu for social games
    loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/social.lua"))()

    Animations: puts any animation pack from the Roblox catalog on your character, or a different one per part.
    It swaps the animations inside your own Animate script, so other players see them too. R15 only.
    Emotes: plays any emote from the catalog. Up to 7 starred ones sit on a wheel that opens with B.
    Admin: speed, fly, noclip, go to or watch a player and more, as switches and as commands (; opens the bar).
    Friends in the same server get their face above their head. Click it to teleport to them.
    Right-click a player near you for things to do together: sync emotes, follow, sit on their head and more.
]]

local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHadmin.lua"))()
library:SetTitle("Social")

local players = game:GetService("Players")
local httpService = game:GetService("HttpService")
local avatarEditor = game:GetService("AvatarEditorService")
local contentProvider = game:GetService("ContentProvider")
local player = players.LocalPlayer

local SAVE_FILE = "xanhub_social_animations.json"
local PACK_FILE = "xanhub_social_packs.json"
-- Menu part -> the values inside Animate that hold it.
local PARTS = {
	{"Idle", {"idle", "pose"}},
	{"Walk", {"walk"}},
	{"Run", {"run"}},
	{"Jump", {"jump"}},
	{"Fall", {"fall"}},
	{"Climb", {"climb"}},
	{"Swim", {"swim", "swimidle"}},
}

local function writeJson(path, value)
	pcall(function() writefile(path, httpService:JSONEncode(value)) end)
end

local function readJson(path)
	local ok, value = pcall(function() return httpService:JSONDecode(readfile(path)) end)
	return ok and type(value) == "table" and value or {}
end

-- For the commands: the names Tab can complete, and the first item whose name holds what was typed.
local function namesOf(items)
	local names = {}
	for _, item in ipairs(items) do table.insert(names, item.name) end
	return names
end

local function runByName(items, query, noun, callback)
	query = query:lower()
	for _, item in ipairs(items) do
		if query ~= "" and item.name:lower():find(query, 1, true) then
			callback(item)
			return
		end
	end
	library:SendNotification(3, query == "" and "Type the name of an " .. noun .. " too" or "No " .. noun .. " matches " .. query)
end

-- part name -> {id = pack id, name = pack name, anims = {[value name] = {{id = animation id, weight = number}, ...}}}
local equipped = {}
local packs = {}

------------------------------------------------------------------ animate
-- Both belong to one Animate script and start over with the next character. No weak keys: Luau collects unused
-- Instance references, which would lose the originals while the character still wears a pack.
local lastAnimate
local originals = {} -- Animate value -> clones of what it held before us
local applied = {} -- Animate value -> signature of what we put in

local function digits(id)
	return tostring(id):match("%d+") or ""
end

local function signature(ids)
	table.sort(ids)
	return table.concat(ids, ",")
end

local function currentSignature(value)
	local ids = {}
	for _, child in ipairs(value:GetChildren()) do
		if child:IsA("Animation") then table.insert(ids, digits(child.AnimationId)) end
	end
	return signature(ids)
end

local function wantedSignature(anims)
	local ids = {}
	for _, anim in ipairs(anims) do table.insert(ids, digits(anim.id)) end
	return signature(ids)
end

local function clearAnimations(value)
	for _, child in ipairs(value:GetChildren()) do
		if child:IsA("Animation") then child:Destroy() end
	end
end

-- Makes the character match `equipped`. Safe to call any time: it does nothing when everything is already right.
-- Returns false and a reason when this character cannot take packs.
local function sync()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animate = character and character:FindFirstChild("Animate")
	if not humanoid or not player:HasAppearanceLoaded() then
		return false, "Your character is still loading"
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return false, "Animation packs need an R15 character. This one is R6."
	end
	if not (animate and animate:IsA("LocalScript") and animate:FindFirstChild("idle")) then
		return false, "This game uses its own animation system"
	end

	if animate ~= lastAnimate then
		lastAnimate, originals, applied = animate, {}, {}
	end

	local jobs = {}
	for _, part in ipairs(PARTS) do
		local choice = equipped[part[1]]
		for _, name in ipairs(part[2]) do
			local value = animate:FindFirstChild(name)
			local anims = choice and choice.anims[name]
			if value and anims then
				local current, wanted = currentSignature(value), wantedSignature(anims)
				if current ~= wanted then
					table.insert(jobs, function()
						-- Not ours: a new character, or the game dressed it again.
						if current ~= applied[value] then
							originals[value] = {}
							for _, child in ipairs(value:GetChildren()) do
								if child:IsA("Animation") then table.insert(originals[value], child:Clone()) end
							end
						end
						clearAnimations(value)
						for index, anim in ipairs(anims) do
							local animation = Instance.new("Animation")
							animation.Name = "Animation" .. index
							animation.AnimationId = "rbxassetid://" .. anim.id
							if anim.weight then
								local weight = Instance.new("NumberValue")
								weight.Name, weight.Value, weight.Parent = "Weight", anim.weight, animation
							end
							animation.Parent = value
						end
						applied[value] = wanted
					end)
				end
			elseif value and applied[value] then
				table.insert(jobs, function()
					if currentSignature(value) == applied[value] then
						clearAnimations(value)
						for _, animation in ipairs(originals[value]) do animation:Clone().Parent = value end
					end
					applied[value], originals[value] = nil, nil
				end)
			end
		end
	end
	if #jobs == 0 then return true end

	-- A restarted Animate would play idle in the chair. Seated, it takes the new animations when you stand up.
	if humanoid.Sit then
		for _, job in ipairs(jobs) do job() end
		return true
	end

	-- Otherwise a restart shows the new animations at once.
	local wasEnabled = animate.Enabled
	animate.Enabled = false
	local animator = humanoid:FindFirstChildOfClass("Animator")
	for _, track in ipairs(animator and animator:GetPlayingAnimationTracks() or {}) do
		if track.Priority == Enum.AnimationPriority.Core then track:Stop(0.1) end
	end
	for _, job in ipairs(jobs) do job() end
	animate.Enabled = wasEnabled
	return true
end

-------------------------------------------------------------------- packs
local loadedPacks = {}

-- Roblox builds a throwaway character wearing the pack and we read its Animate script. Loading the pack's assets
-- with GetObjects gives the same ids but freezes the game for seconds.
local function readPack(pack)
	local outfit = pack.user and players:GetHumanoidDescriptionFromUserId(pack.user) or players:GetHumanoidDescriptionFromOutfitId(pack.outfit)
	local description = Instance.new("HumanoidDescription")
	for _, part in ipairs(PARTS) do
		description[part[1] .. "Animation"] = outfit[part[1] .. "Animation"]
	end
	local model = players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	local animate = model:WaitForChild("Animate", 5)
	local anims = {}
	for _, part in ipairs(PARTS) do
		-- 0 means the pack has no such part; the model then holds Roblox's default.
		if animate and description[part[1] .. "Animation"] ~= 0 then
			for _, name in ipairs(part[2]) do
				local value, list = animate:FindFirstChild(name), {}
				for _, animation in ipairs(value and value:GetChildren() or {}) do
					if animation:IsA("Animation") then
						local weight = animation:FindFirstChild("Weight")
						table.insert(list, {id = digits(animation.AnimationId), weight = weight and weight.Value})
					end
				end
				if #list > 0 then anims[name] = list end
			end
		end
	end
	model:Destroy()
	return anims
end

local function loadPack(pack)
	if not loadedPacks[pack.id] then
		local ok, anims = pcall(readPack, pack)
		if not ok or not next(anims) then return {} end
		loadedPacks[pack.id] = anims
	end
	return loadedPacks[pack.id]
end

local function save()
	writeJson(SAVE_FILE, equipped)
end

local savedParts = readJson(SAVE_FILE)
for _, part in ipairs(PARTS) do
	local choice = savedParts[part[1]]
	if type(choice) == "table" and type(choice.anims) == "table" then equipped[part[1]] = choice end
end

----------------------------------------------------------------------- ui
-- "Ninja Animation Package" -> "Ninja": every entry is an animation pack, and the cells are narrow.
local function shortName(name)
	local short = name:gsub("%s*[Aa]nimation [Pp]ack%a*", ""):match("^%s*(.-)%s*$")
	return short ~= "" and short or name
end

-- A style copied from a player has minus their user id, and shows their face.
local function packImage(id)
	if id < 0 then return "rbxthumb://type=AvatarHeadShot&id=" .. -id .. "&w=100&h=100" end
	return "rbxthumb://type=BundleThumbnail&id=" .. id .. "&w=150&h=150"
end

local ALL = "All"
local picked = ALL -- the tile that the next pack goes on
local starredPacks = {} -- list of packs, saved whole so they show before the catalog has loaded

local animationsTab = library:AddTab("Animations")
local looks = animationsTab:AddColumn():AddSection("Your animations")
local preview = looks:AddViewport({text = "nil", height = 180, placeholder = "Your character is still loading"})
local tiles = looks:AddTiles({selected = ALL})
looks:AddLabel("Pick All or one part, then click a pack. Click a pack you wear to take it off.")

local gallery = animationsTab:AddColumn():AddSection("Packs"):AddGallery({
	height = 394,
	cellWidth = 78,
	noun = "packs",
	placeholder = "Loading packs from the Roblox catalog...",
})

local shownModel, shownAnimation

-- Shows the character doing the picked part. Safe to call any time: it only restarts when something changed.
local function updatePreview()
	if not library.open or library.currentTab ~= animationsTab then return end
	local character = player.Character
	if not character or not player:HasAppearanceLoaded() or not preview:SetModel(character) then return end

	local name, choice = "idle", equipped.Idle
	for _, part in ipairs(PARTS) do
		if part[1] == picked then name, choice = part[2][1], equipped[part[1]] end
	end
	local id = choice and choice.anims[name] and choice.anims[name][1].id
	if not id then
		local animate = character:FindFirstChild("Animate")
		local value = animate and animate:FindFirstChild(name)
		local animation = value and value:FindFirstChildOfClass("Animation")
		id = animation and digits(animation.AnimationId)
	end
	if character ~= shownModel then
		-- The viewport's camera starts behind the model.
		local copy = preview.frame:FindFirstChildWhichIsA("Model", true)
		copy:PivotTo(copy:GetPivot() * CFrame.Angles(0, math.pi, 0))
	elseif id == shownAnimation then
		return
	end
	shownModel, shownAnimation = character, id
	if id then preview:Play("rbxassetid://" .. id) end
end

local function refresh(message)
	local selected, items = {}, {}
	local first = equipped[PARTS[1][1]]
	local same, any = true, false
	for _, part in ipairs(PARTS) do
		local choice = equipped[part[1]]
		if choice then
			any = true
			if picked == ALL or picked == part[1] then selected[choice.id] = true end
		end
		same = same and (choice and choice.id) == (first and first.id)
		table.insert(items, {id = part[1], name = part[1], image = choice and packImage(choice.id), value = "Own"})
	end
	table.insert(items, 1, {id = ALL, name = ALL, image = same and first and packImage(first.id), value = any and "Mix" or "Own"})
	tiles:SetItems(items)
	gallery:SetSelected(selected)

	local worn = equipped[picked] or picked == ALL and same and first
	preview:SetCaption(message or picked .. ": " .. (worn and worn.name or picked == ALL and any and "a mix of packs" or "your own"))
	updatePreview()
end

tiles.callback = function(tile)
	picked = tile.id
	refresh()
end

local request = 0
-- only = ALL or a part name. With toggle, a pack that is already on there comes off.
local function equip(pack, only, toggle)
	request += 1
	local mine = request
	refresh("Loading " .. pack.name .. "...")
	local anims = loadPack(pack)
	if mine ~= request or library.unloaded then return end

	local choices, worn = {}, true
	for _, part in ipairs(PARTS) do
		if only == ALL or only == part[1] then
			local choice = {}
			for _, name in ipairs(part[2]) do choice[name] = anims[name] end
			if next(choice) then
				choices[part[1]] = {id = pack.id, name = pack.name, anims = choice}
				worn = worn and equipped[part[1]] ~= nil and equipped[part[1]].id == pack.id
			end
		end
	end
	if not next(choices) then
		refresh()
		library:SendNotification(3, next(anims) and pack.name .. " has no " .. only:lower() .. " animation" or "Could not load " .. pack.name)
		return
	end
	local takeOff = toggle and worn
	for name, choice in pairs(choices) do
		equipped[name] = not takeOff and choice or nil
	end
	save()
	local ok, reason = sync()
	refresh()
	library:SendNotification(3, ok and (takeOff and "Took off " or "Equipped ") .. pack.name .. (only ~= ALL and " (" .. only:lower() .. ")" or "") or reason)
end

local function reset()
	request += 1
	table.clear(equipped)
	save()
	sync()
	refresh()
end

local function refreshStars()
	local starred = {}
	for _, pack in ipairs(starredPacks) do starred[pack.id] = true end
	gallery:SetStarred(starred)
end

for _, pack in ipairs(readJson(PACK_FILE)) do
	if type(pack) == "table" and type(pack.id) == "number" and type(pack.name) == "string" and type(pack.outfit) == "number" then
		table.insert(starredPacks, pack)
		table.insert(packs, pack)
	end
end

gallery.callback = function(pack)
	equip(pack, picked, true)
end
gallery.star = function(pack)
	local position
	for index, starred in ipairs(starredPacks) do
		if starred.id == pack.id then position = index end
	end
	if position then
		table.remove(starredPacks, position)
	else
		table.insert(starredPacks, pack)
	end
	writeJson(PACK_FILE, starredPacks)
	refreshStars()
end
looks:AddButton({text = "Back to my own animations", callback = reset})

library:AddCommand({
	name = "anim",
	aliases = {"pack"},
	args = "<pack>",
	desc = "Put on an animation pack",
	complete = function() return namesOf(packs) end,
	callback = function(query)
		runByName(packs, query, "animation pack", function(pack) equip(pack, ALL) end)
	end,
})
library:AddCommand({name = "unanim", desc = "Back to your own animations", callback = reset})

------------------------------------------------------------------ emotes
local SLOTS = 7
local EMOTE_FILE = "xanhub_social_emotes.json"

local emotes = {}
local favorites = {} -- wheel slot -> {id = catalog id, name = emote name, anim = animation id once known}
local emoteAnims = {} -- catalog id -> animation id
local playing -- the AnimationTrack of the emote that is on
local emoteRequest = 0
local emoteSpeed = 1
local matching -- while copying somebody's emotes: {player, id = animation id, track, animator, nextFix}

local function emoteImage(id)
	return "rbxthumb://type=Asset&id=" .. id .. "&w=150&h=150"
end

-- The catalog sells a wrapper; the animation that can be played is inside it.
local function loadEmote(id)
	if not emoteAnims[id] then
		local url = "rbxassetid://" .. id
		-- GetObjects freezes the game while it downloads, so download first.
		pcall(contentProvider.PreloadAsync, contentProvider, {url})
		local ok, objects = pcall(game.GetObjects, game, url)
		for _, object in ipairs(ok and objects or {}) do
			local animation = object:IsA("Animation") and object or object:FindFirstChildWhichIsA("Animation", true)
			if animation then emoteAnims[id] = digits(animation.AnimationId) end
			object:Destroy()
		end
	end
	return emoteAnims[id]
end

local emotesTab = library:AddTab("Emotes")
local emoteSection = emotesTab:AddColumn():AddSection("Emotes")
local emoteStatus = emoteSection:AddLabel("")
local emoteGallery = emoteSection:AddGallery({height = 246, noun = "emotes", placeholder = "Loading emotes from the Roblox catalog..."})

local function stopEmote()
	emoteRequest += 1
	if playing then
		playing:Stop(0.2)
		playing = nil
	end
	if matching then
		if matching.track then matching.track:Stop(0.2) end
		matching = nil
	end
	emoteGallery:SetSelected({})
end

local function playEmote(emote)
	stopEmote()
	local mine = emoteRequest
	emoteGallery:SetSelected({[emote.id] = true})
	local animId = loadEmote(emote.id)
	if mine ~= emoteRequest or library.unloaded then return end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local problem = not animId and "Could not load " .. emote.name
		or not animator and "Your character is still loading"
		or humanoid.RigType ~= Enum.HumanoidRigType.R15 and "Emotes need an R15 character. This one is R6."
	if problem then
		stopEmote()
		library:SendNotification(3, problem)
		return
	end

	local animation = Instance.new("Animation")
	animation.AnimationId = "rbxassetid://" .. animId
	local track = animator:LoadAnimation(animation)
	track.Priority = Enum.AnimationPriority.Action -- many emotes are Core, which the idle would mix into
	track:Play(0.1, 1, emoteSpeed)
	playing = track

	-- Ends like Roblox's own emotes: when you start walking or jump. Walking already when it starts does not count.
	local function moving()
		return humanoid.MoveDirection.Magnitude > 0.1 or humanoid.Jump
	end
	local wasMoving, deadline = moving(), os.clock() + 8
	while playing == track and track.IsPlaying and humanoid.Parent and humanoid.Health > 0 do
		local isMoving = moving()
		if isMoving and not wasMoving then break end
		wasMoving = isMoving
		if track.Length == 0 and os.clock() > deadline then
			library:SendNotification(3, "Roblox did not load " .. emote.name)
			break
		end
		task.wait()
	end
	if playing == track then stopEmote() end
end

local wheel = library:AddWheel({
	slots = SLOTS,
	title = "Emotes",
	empty = "Empty",
	callback = playEmote,
	emptyCallback = function()
		library:SetOpen(true)
		library:selectTab(emotesTab)
		library:SendNotification(4, "Press the star on an emote to put it on the wheel")
	end,
})

local function refreshFavorites()
	local starred, items, count = {}, {}, 0
	for slot = 1, SLOTS do
		local favorite = favorites[slot]
		if favorite then
			starred[favorite.id] = true
			items[slot] = {id = favorite.id, name = favorite.name, image = emoteImage(favorite.id)}
			count += 1
		end
	end
	emoteStatus.Text = "Click an emote to play it. Stars go on your wheel: " .. count .. " of " .. SLOTS
	emoteGallery:SetStarred(starred)
	wheel:SetItems(items)
end

local function saveFavorites()
	local saved = {}
	for slot, favorite in pairs(favorites) do
		saved[tostring(slot)] = {id = favorite.id, name = favorite.name, anim = emoteAnims[favorite.id]}
	end
	writeJson(EMOTE_FILE, saved)
end

local function toggleFavorite(emote)
	local free
	for slot = SLOTS, 1, -1 do
		local favorite = favorites[slot]
		if not favorite then
			free = slot
		elseif favorite.id == emote.id then
			favorites[slot] = nil
			refreshFavorites()
			saveFavorites()
			return
		end
	end
	if not free then
		library:SendNotification(3, "Your wheel is full. Press the star on one of its " .. SLOTS .. " emotes to take it off.")
		return
	end
	favorites[free] = {id = emote.id, name = emote.name}
	refreshFavorites()
	saveFavorites()
	-- Fetched now, so it starts at once from the wheel.
	if loadEmote(emote.id) then saveFavorites() end
end

for slot, favorite in pairs(readJson(EMOTE_FILE)) do
	slot = tonumber(slot)
	if slot and slot >= 1 and slot <= SLOTS and type(favorite) == "table" and type(favorite.id) == "number" and type(favorite.name) == "string" then
		favorites[slot] = favorite
		emoteAnims[favorite.id] = favorite.anim
	end
end

emoteGallery.callback = playEmote
emoteGallery.star = toggleFavorite
local speedSlider = emoteSection:AddSlider({text = "Emote speed", flag = "Emote Speed", min = 0.1, max = 3, value = 1, float = 0.1, suffix = "x", callback = function(value)
	emoteSpeed = value
	if playing then playing:AdjustSpeed(value) end
end})
emoteSection:AddBind({text = "Emote wheel key", flag = "Emote Wheel Key", nomouse = true, key = "B", callback = function()
	wheel:Toggle()
end})
emoteSection:AddButton({text = "Open emote wheel", callback = function() wheel:Open() end})
emoteSection:AddButton({text = "Stop emote", callback = stopEmote})

library:AddCommand({
	name = "emote",
	aliases = {"e"},
	args = "<emote>",
	desc = "Play an emote",
	complete = function() return namesOf(emotes) end,
	callback = function(query) runByName(emotes, query, "emote", playEmote) end,
})
library:AddCommand({name = "unemote", desc = "Stop the emote", callback = stopEmote})
library:AddCommand({name = "emotespeed", args = "<number>", desc = "How fast your emotes play, 0.1 to 3", callback = function(query)
	if tonumber(query) then
		speedSlider:SetValue(tonumber(query))
	else
		library:SendNotification(3, "Type a number too, such as emotespeed 0.5")
	end
end})
library:AddCommand({name = "wheel", desc = "Open the emote wheel", callback = function() wheel:Open() end})

------------------------------------------------------------------- admin
-- All of this happens on this player's own client. Nothing here can touch another player.
local runService = game:GetService("RunService")
local inputService = game:GetService("UserInputService")
local lighting = game:GetService("Lighting")
local teleportService = game:GetService("TeleportService")

local function getHumanoid()
	return player.Character and player.Character:FindFirstChildOfClass("Humanoid")
end

local function getRoot(character)
	return character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart or character:FindFirstChildWhichIsA("BasePart"))
end

-- Properties kept at our value while the game sets them back. The game's last own value returns on release.
local holds = {}

local function applyHold(held)
	local object = held.get()
	if object ~= held.object then
		held.object, held.original, held.applied = object, nil, nil
	end
	if not object then return end
	local current = object[held.property]
	if current == held.applied and current == held.value then return end
	if current ~= held.applied then held.original = current end
	object[held.property] = held.value
	held.applied = object[held.property] -- read back: Roblox rounds numbers
	held.value = held.applied
end

local function hold(get, property, value)
	local held = holds[property]
	if not held then
		held = {get = get, property = property}
		holds[property] = held
	end
	held.value = value
	applyHold(held)
end

local function release(property)
	local held = holds[property]
	holds[property] = nil
	if held and held.object and held.object.Parent and held.original ~= nil then
		held.object[property] = held.original
	end
end

local adminTab = library:AddTab("Admin")
local you = adminTab:AddColumn():AddSection("You")

-- A switch in the menu plus the commands <name> and un<name>. With an amount: a slider, and <name> takes a number.
-- set(amount or true) runs on every change, set(nil) when it goes off.
local function addFeature(feature)
	local toggle, slider
	local function update()
		feature.set(toggle.state and (slider and slider.value or true) or nil)
	end
	toggle = you:AddToggle({text = feature.text, flag = feature.text, state = feature.on == true, callback = update})
	if feature.bind then
		-- Says so on screen, because the menu is usually closed when the key is pressed.
		toggle:AddBind({flag = feature.text .. " Key", nomouse = true, tip = "Click, then press a key. Backspace clears it.", callback = function()
			toggle:SetState(not toggle.state)
			library:SendNotification(2, feature.text .. (toggle.state and " on" or " off"))
		end})
	end
	if feature.value then
		slider = toggle:AddSlider({text = "Amount", flag = feature.text .. " Amount", min = feature.min, max = feature.max, value = feature.value, callback = function()
			if toggle.state then update() end
		end})
	end
	library:AddCommand({
		name = feature.name,
		aliases = feature.aliases,
		args = slider and "<number>",
		desc = feature.desc,
		callback = function(query)
			local amount = tonumber(query)
			if slider and query ~= "" and not amount then
				library:SendNotification(3, "Type a number after " .. feature.name .. ", such as " .. feature.name .. " " .. feature.value)
				return
			end
			if slider and amount then slider:SetValue(amount) end
			toggle:SetState(true)
			library:SendNotification(2, feature.text .. (slider and " " .. slider.value or " on"))
		end,
	})
	library:AddCommand({name = "un" .. feature.name, desc = feature.text .. " off", callback = function()
		toggle:SetState(false)
		library:SendNotification(2, feature.text .. " off")
	end})
end

addFeature({name = "speed", bind = true, aliases = {"ws"}, text = "Speed", desc = "Walk faster", min = 1, max = 300, value = 50, set = function(amount)
	if amount then hold(getHumanoid, "WalkSpeed", amount) else release("WalkSpeed") end
end})

addFeature({name = "jump", bind = true, aliases = {"jp"}, text = "Jump power", desc = "Jump higher", min = 1, max = 500, value = 100, set = function(amount)
	if amount then
		hold(getHumanoid, "UseJumpPower", true)
		hold(getHumanoid, "JumpPower", amount)
	else
		release("JumpPower")
		release("UseJumpPower")
	end
end})

local freecam -- while on: {speed, position, velocity, pitch, yaw, looking, cameraType}
local flySpeed
local flight -- {root, humanoid, velocity, turn, attachment}

local function stopFlight()
	if not flight then return end
	flight.attachment:Destroy()
	flight.velocity:Destroy()
	flight.turn:Destroy()
	if flight.humanoid.Parent then flight.humanoid.PlatformStand = false end
	flight = nil
end

local function updateFlight(elapsed)
	local humanoid = getHumanoid()
	local root = humanoid and humanoid.RootPart
	if flight and (flight.root ~= root or not flight.velocity.Parent) then stopFlight() end
	if not flySpeed or not root or humanoid.Health <= 0 then return stopFlight() end
	if not flight then
		humanoid.Sit = false
		local attachment = Instance.new("Attachment")
		attachment.Parent = root
		local velocity = Instance.new("LinearVelocity")
		velocity.Attachment0, velocity.MaxForce, velocity.Parent = attachment, math.huge, root
		local turn = Instance.new("AlignOrientation")
		turn.Mode, turn.Attachment0 = Enum.OrientationAlignmentMode.OneAttachment, attachment
		turn.MaxTorque, turn.Responsiveness, turn.Parent = math.huge, 20, root
		velocity.VectorVelocity = root.AssemblyLinearVelocity
		flight = {root = root, humanoid = humanoid, velocity = velocity, turn = turn, attachment = attachment}
	end
	humanoid.PlatformStand = true

	-- MoveDirection is flat and also filled by thumbsticks. Turned back into forward and right, it can follow the camera.
	local camera = workspace.CurrentCamera.CFrame
	local flatRight = Vector3.new(camera.RightVector.X, 0, camera.RightVector.Z).Unit
	local flatForward = Vector3.yAxis:Cross(flatRight)
	local move = humanoid.MoveDirection
	local direction = camera.LookVector * move:Dot(flatForward) + camera.RightVector * move:Dot(flatRight)
	if not freecam and not inputService:GetFocusedTextBox() then
		if inputService:IsKeyDown(Enum.KeyCode.Space) then direction += Vector3.yAxis end
		if inputService:IsKeyDown(Enum.KeyCode.LeftControl) then direction -= Vector3.yAxis end
	end
	local wanted = direction.Magnitude > 0.05 and direction.Unit * flySpeed or Vector3.zero
	-- Closes most of the gap in about a third of a second, the same at any frame rate.
	flight.velocity.VectorVelocity = flight.velocity.VectorVelocity:Lerp(wanted, 1 - math.exp(-7 * elapsed))
	if not freecam then flight.turn.CFrame = camera.Rotation end
end

addFeature({name = "fly", bind = true, text = "Fly", desc = "Fly. Space goes up, Left Ctrl goes down", min = 5, max = 400, value = 60, set = function(amount)
	flySpeed = amount
	updateFlight(0)
end})

addFeature({name = "gravity", bind = true, aliases = {"grav"}, text = "Gravity", desc = "Change your gravity (normal is 196)", min = 0, max = 400, value = 60, set = function(amount)
	if amount then hold(function() return workspace end, "Gravity", amount) else release("Gravity") end
end})

local FREECAM_STEP = "XanSocialFreecam"
local FREECAM_KEYS = {
	W = Vector3.new(0, 0, -1), Up = Vector3.new(0, 0, -1), S = Vector3.new(0, 0, 1), Down = Vector3.new(0, 0, 1),
	A = Vector3.new(-1, 0, 0), Left = Vector3.new(-1, 0, 0), D = Vector3.new(1, 0, 0), Right = Vector3.new(1, 0, 0),
	E = Vector3.new(0, 1, 0), Space = Vector3.new(0, 1, 0), Q = Vector3.new(0, -1, 0), LeftControl = Vector3.new(0, -1, 0),
}
local actionService = game:GetService("ContextActionService")

local function updateFreecam(elapsed)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable -- some games set it back every frame
	local typing = inputService:GetFocusedTextBox() ~= nil
	local looking = not typing and not library.open and not library.contextMenu and inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	if looking then
		inputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		local delta = inputService:GetMouseDelta()
		freecam.yaw -= delta.X * 0.004
		freecam.pitch = math.clamp(freecam.pitch - delta.Y * 0.004, -1.5, 1.5)
	elseif freecam.looking then
		inputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	freecam.looking = looking

	local direction = Vector3.zero
	for key, step in pairs(typing and {} or FREECAM_KEYS) do
		if inputService:IsKeyDown(Enum.KeyCode[key]) then direction += step end
	end
	if direction.Magnitude > 0 then
		direction = direction.Unit * freecam.speed * (inputService:IsKeyDown(Enum.KeyCode.LeftShift) and 3 or 1)
	end
	local rotation = CFrame.fromOrientation(freecam.pitch, freecam.yaw, 0)
	freecam.velocity = freecam.velocity:Lerp(rotation * direction, 1 - math.exp(-8 * elapsed))
	freecam.position += freecam.velocity * elapsed
	camera.CFrame = rotation + freecam.position
	camera.Focus = camera.CFrame * CFrame.new(0, 0, -10)
end

addFeature({name = "freecam", aliases = {"fc"}, bind = true, text = "Free cam", desc = "Fly the camera around while your character stays put", min = 5, max = 300, value = 40, set = function(amount)
	if amount and not freecam then
		local camera = workspace.CurrentCamera
		local pitch, yaw = camera.CFrame:ToOrientation()
		freecam = {position = camera.CFrame.Position, velocity = Vector3.zero, pitch = pitch, yaw = yaw, cameraType = camera.CameraType}
		-- Keeps the keys away from your character.
		local keys = {Enum.KeyCode.LeftShift}
		for key in pairs(FREECAM_KEYS) do table.insert(keys, Enum.KeyCode[key]) end
		actionService:BindActionAtPriority(FREECAM_STEP, function()
			return inputService:GetFocusedTextBox() and Enum.ContextActionResult.Pass or Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 1000, table.unpack(keys))
		runService:BindToRenderStep(FREECAM_STEP, Enum.RenderPriority.Camera.Value + 1, updateFreecam)
		library:SetOpen(false)
		library:SendNotification(7, "Free cam: WASD to move, E up, Q down, Shift faster, hold right click to look. Type unfreecam to stop.")
	elseif not amount and freecam then
		runService:UnbindFromRenderStep(FREECAM_STEP)
		actionService:UnbindAction(FREECAM_STEP)
		if freecam.looking then inputService.MouseBehavior = Enum.MouseBehavior.Default end
		workspace.CurrentCamera.CameraType = freecam.cameraType
		freecam = nil
	end
	if freecam then freecam.speed = amount end
end})

local joined -- what you are doing with another player: {player, mode, humanoid, rides, angle, stuck}
local noclip = false
local passable = {} -- parts that we made walk-through

local function updateCollisions()
	if noclip or joined and joined.rides then
		for _, part in ipairs(player.Character and player.Character:GetDescendants() or {}) do
			if part:IsA("BasePart") and part.CanCollide then
				passable[part] = true
				part.CanCollide = false
			end
		end
	elseif next(passable) then
		for part in pairs(passable) do
			if part.Parent then part.CanCollide = true end
		end
		table.clear(passable)
	end
end

addFeature({name = "noclip", bind = true, aliases = {"nc"}, text = "Noclip", desc = "Walk through walls", set = function(on)
	noclip = on == true
	updateCollisions()
end})

local endlessJump = false
addFeature({name = "infjump", bind = true, aliases = {"ij"}, text = "Infinite jump", desc = "Jump again in the air", set = function(on)
	endlessJump = on == true
end})

local BRIGHT = {Ambient = Color3.new(1, 1, 1), OutdoorAmbient = Color3.new(1, 1, 1), Brightness = 2, ClockTime = 14, FogEnd = 100000, GlobalShadows = false}
addFeature({name = "fullbright", aliases = {"fb"}, text = "Full bright", desc = "See in the dark", set = function(on)
	for property, value in pairs(BRIGHT) do
		if on then hold(function() return lighting end, property, value) else release(property) end
	end
end})

local marks -- while on: player -> {highlight, tag, label}
local markFolder

local function removeMark(other)
	if marks and marks[other] then
		marks[other].highlight:Destroy()
		marks[other].tag:Destroy()
		marks[other] = nil
	end
end

-- Run on a timer, so joining, respawning and parts that load in later need no events of their own.
local function updateMarks()
	if not marks then return end
	for other in pairs(marks) do
		if other.Parent ~= players then removeMark(other) end
	end
	local camera = workspace.CurrentCamera.CFrame.Position
	for _, other in ipairs(players:GetPlayers()) do
		local character = other.Character
		local anchor = character and (character:FindFirstChild("Head") or getRoot(character))
		if other == player or not anchor then
			removeMark(other)
		else
			local mark = marks[other]
			if not mark then
				local highlight = Instance.new("Highlight")
				highlight.FillTransparency = 0.8
				highlight.Parent = markFolder
				local tag = Instance.new("BillboardGui")
				tag.AlwaysOnTop, tag.Size, tag.StudsOffsetWorldSpace = true, UDim2.fromOffset(200, 20), Vector3.new(0, 2, 0)
				tag.Parent = markFolder
				local label = Instance.new("TextLabel")
				label.BackgroundTransparency, label.Size = 1, UDim2.fromScale(1, 1)
				label.Font, label.TextSize, label.TextStrokeTransparency = library.font, 14, 0.4
				label.Parent = tag
				mark = {highlight = highlight, tag = tag, label = label}
				marks[other] = mark
			end
			local color = other.Team and other.TeamColor.Color or library:GetAccent()
			mark.highlight.Adornee, mark.tag.Adornee = character, anchor
			mark.highlight.FillColor, mark.highlight.OutlineColor, mark.label.TextColor3 = color, color, color
			mark.label.Text = other.DisplayName .. "  " .. math.floor((anchor.Position - camera).Magnitude) .. " studs"
		end
	end
end

addFeature({name = "esp", text = "See players", desc = "See players and their names through walls", set = function(on)
	if on and not marks then
		marks = {}
		markFolder = Instance.new("Folder")
		markFolder.Parent = library.base.Parent
		updateMarks()
	elseif not on and marks then
		markFolder:Destroy()
		marks, markFolder = nil, nil
	end
end})

local others = adminTab:AddColumn():AddSection("Players")
local playerList = others:AddGallery({height = 270, faces = true, cellWidth = 64, noun = "players", placeholder = "Nobody else is here"})
local chosen, watching, lastPlace

local function refreshPlayers()
	local items = {}
	for _, other in ipairs(players:GetPlayers()) do
		if other ~= player then
			table.insert(items, {id = other.UserId, name = other.DisplayName, sub = "@" .. other.Name, image = "rbxthumb://type=AvatarHeadShot&id=" .. other.UserId .. "&w=100&h=100", player = other})
		end
	end
	table.sort(items, function(a, b) return a.name:lower() < b.name:lower() end)
	playerList:SetItems(items)
end

-- Things you do with one other player at a time. Only your own character moves.
local MODES = {
	{id = "follow", text = "Follow", desc = "Walk behind a player", stop = "Walk or jump to stop."},
	{id = "beside", text = "Walk beside", desc = "Walk next to a player", stop = "Walk or jump to stop."},
	{id = "headsit", text = "Sit on head", desc = "Sit on a player's head", stop = "Jump to get off.", rides = true},
	{id = "piggyback", text = "Piggyback", desc = "Ride on a player's back", stop = "Jump to get off.", rides = true},
	{id = "orbit", text = "Orbit", desc = "Float in circles around a player", stop = "Jump to stop.", rides = true},
	{id = "face", text = "Face them", desc = "Keep looking at a player", stop = "Type stop to end it."},
}
local WALK_KEYS = {"W", "A", "S", "D", "Up", "Down", "Left", "Right"}
local FLAT = Vector3.new(1, 0, 1)

local function upright(part)
	local _, yaw = part.CFrame:ToOrientation()
	return CFrame.new(part.Position) * CFrame.Angles(0, yaw, 0)
end

local function leave()
	if not joined then return end
	local last = joined
	joined = nil
	release("AutoRotate")
	local root, target = last.humanoid.RootPart, getRoot(last.player.Character)
	if last.rides and root and last.humanoid.Health > 0 then
		last.humanoid.Sit = false
		-- Off to their back, because solid again on top of them would push them around.
		if target then root.CFrame = upright(target) * CFrame.new(0, 0.5, 4) end
		root.AssemblyLinearVelocity = Vector3.zero
	elseif root then
		player:Move(Vector3.zero)
	end
	updateCollisions()
end

local function join(other, mode)
	leave()
	local humanoid = getHumanoid()
	if not getRoot(other.Character) or not humanoid or not humanoid.RootPart or humanoid.Health <= 0 then
		library:SendNotification(4, getRoot(other.Character) and "Your character is still loading" or other.DisplayName .. " is too far away. This game only loads players near you.")
		return
	end
	if mode.rides then
		library.options.Fly:SetState(false)
		if humanoid.Sit then
			humanoid.Sit = false
			task.wait(0.1) -- the seat lets go a moment later, and would come along
		end
		lastPlace = player.Character:GetPivot()
	elseif mode.id == "face" then
		hold(getHumanoid, "AutoRotate", false)
	end
	joined = {player = other, mode = mode.id, humanoid = humanoid, rides = mode.rides, angle = 0, stuck = 0}
	library:SendNotification(4, mode.text .. ": " .. other.DisplayName .. ". " .. mode.stop)
end

-- After physics, so you sit exactly where they are on screen.
local function updateJoined(elapsed)
	if not joined then return end
	local humanoid, root = joined.humanoid, joined.humanoid.RootPart
	if joined.player.Parent ~= players then
		library:SendNotification(3, joined.player.DisplayName .. " left")
		return leave()
	end
	if not root or humanoid.Health <= 0 or humanoid ~= getHumanoid() then return leave() end
	local character = joined.player.Character
	local target = getRoot(character)
	if not target then return end -- respawning: go on when they are back

	if joined.mode == "face" then
		local gap = (target.Position - root.Position) * FLAT
		if gap.Magnitude > 0.1 then root.CFrame = CFrame.lookAt(root.Position, root.Position + gap) end
	elseif joined.rides then
		local place
		if joined.mode == "headsit" then
			local head = character:FindFirstChild("Head") or target
			place = upright(target).Rotation + head.Position + Vector3.new(0, (head.Size.Y + root.Size.Y) / 2, 0)
		elseif joined.mode == "piggyback" then
			place = upright(target) * CFrame.new(0, 0.6, 1.2)
		else
			joined.angle += elapsed * 1.5
			place = CFrame.lookAt(target.Position + Vector3.new(math.cos(joined.angle) * 7, 1, math.sin(joined.angle) * 7), target.Position)
		end
		if joined.mode ~= "orbit" and not humanoid.Sit then humanoid.Sit = true end
		root.CFrame = place
		root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = target.AssemblyLinearVelocity, Vector3.zero
	end
end

-- Right after Roblox's own controls, which would otherwise tell the character to stand still.
local function updateWalk(elapsed)
	if not joined or joined.mode ~= "follow" and joined.mode ~= "beside" then return end
	if not freecam and not inputService:GetFocusedTextBox() then
		for _, key in ipairs(WALK_KEYS) do
			if inputService:IsKeyDown(Enum.KeyCode[key]) then return leave() end
		end
	end
	local root, target = joined.humanoid.RootPart, getRoot(joined.player.Character)
	if not root or not target then return end
	local beside = joined.mode == "beside"
	local goal = beside and (upright(target) * CFrame.new(3, 0, 0)).Position or target.Position
	local gap = (goal - root.Position) * FLAT
	local away = gap.Magnitude - (beside and 0.5 or 5)
	if away <= 0 then
		joined.stuck = 0
		player:Move(Vector3.zero)
		return
	end
	player:Move(gap.Unit * math.min(1, away / 2))
	-- Hops when something is in the way.
	local blocked = away > 2 and (root.AssemblyLinearVelocity * FLAT).Magnitude < 1
	joined.stuck = blocked and joined.stuck + elapsed or 0
	if joined.stuck > 0.4 then
		joined.stuck = 0
		joined.humanoid.Jump = true
	end
end

-- Their track that is not walking, standing or holding a tool. The one we already copy wins, so two at once do not flicker.
local function emoteOf(other, current)
	local character = other.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then return nil end
	local basic = {}
	local animate = character:FindFirstChild("Animate")
	local function addBasic(name)
		local value = animate and animate:FindFirstChild(name)
		for _, animation in ipairs(value and value:GetChildren() or {}) do
			if animation:IsA("Animation") then basic[digits(animation.AnimationId)] = true end
		end
	end
	for _, part in ipairs(PARTS) do
		for _, name in ipairs(part[2]) do addBasic(name) end
	end
	for _, name in ipairs({"sit", "toolnone", "toolslash", "toollunge"}) do addBasic(name) end

	local best, bestId
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local id = track.Animation and digits(track.Animation.AnimationId) or ""
		if id ~= "" and track.IsPlaying and not basic[id] then
			if id == current then return track, id end
			if not best or track.WeightCurrent > best.WeightCurrent then best, bestId = track, id end
		end
	end
	return best, bestId
end

local function matchEmotes(other)
	stopEmote()
	local mine, theirs = getHumanoid(), other.Character and other.Character:FindFirstChildOfClass("Humanoid")
	if mine and theirs and mine.RigType ~= theirs.RigType then
		library:SendNotification(4, "Emotes only sync between two R15 or two R6 characters")
		return
	end
	matching = {player = other, nextFix = 0}
	library:SendNotification(4, emoteOf(other) and "In sync with " .. other.DisplayName or "Starts when " .. other.DisplayName .. " does an emote")
end

local function updateMatching()
	if not matching then return end
	if matching.player.Parent ~= players then
		library:SendNotification(3, matching.player.DisplayName .. " left")
		return stopEmote()
	end
	local humanoid = getHumanoid()
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then return end
	local theirs, id = emoteOf(matching.player, matching.id)
	if id ~= matching.id or animator ~= matching.animator then
		if matching.track then matching.track:Stop(0.2) end
		matching.id, matching.animator, matching.track, matching.nextFix = id, animator, nil, 0
		if theirs then
			local animation = Instance.new("Animation")
			animation.AnimationId = "rbxassetid://" .. id
			local track = animator:LoadAnimation(animation)
			track.Priority, track.Looped = Enum.AnimationPriority.Action, theirs.Looped
			track:Play(0.1, 1, theirs.Speed)
			matching.track = track
		end
	end
	local mine = matching.track
	if theirs and mine and mine.Length > 0 and os.clock() > matching.nextFix then
		matching.nextFix = os.clock() + 0.5
		if math.abs(mine.Speed - theirs.Speed) > 0.01 then mine:AdjustSpeed(theirs.Speed) end
		local drift = math.abs(mine.TimePosition - theirs.TimePosition)
		if math.min(drift, mine.Length - drift) > 0.1 then mine.TimePosition = theirs.TimePosition end
	end
end

local function goTo(other)
	leave()
	local character, target = player.Character, getRoot(other.Character)
	local humanoid = getHumanoid()
	if not target or not humanoid or not humanoid.RootPart then
		library:SendNotification(4, target and "Your character is still loading" or other.DisplayName .. " is too far away. This game only loads players near you.")
		return
	end
	if humanoid.Sit then
		humanoid.Sit = false
		task.wait(0.1) -- the seat lets go a moment later, and would come along
	end
	lastPlace = character:GetPivot()
	character:PivotTo(target.CFrame * CFrame.new(0, 0, 4))
end

local friendIcons -- while on: player -> {gui, button, ring, hidden = 0 to 1}
local iconFolder

local function addFriendIcon(other)
	local icon = Instance.new("BillboardGui")
	-- Its bottom edge sits above the name tags; the empty strip under the button leaves room for them.
	icon.Size, icon.SizeOffset, icon.StudsOffsetWorldSpace = UDim2.fromOffset(56, 70), Vector2.new(0, 0.5), Vector3.new(0, 2, 0)
	icon.AlwaysOnTop, icon.Active = true, true
	icon.Parent = iconFolder
	local button = Instance.new("ImageButton")
	button.Position, button.Size = UDim2.fromOffset(4, 4), UDim2.fromOffset(48, 48)
	button.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
	button.Image = "rbxthumb://type=AvatarHeadShot&id=" .. other.UserId .. "&w=100&h=100"
	button.Parent = icon
	local round = Instance.new("UICorner")
	round.CornerRadius, round.Parent = UDim.new(0.5, 0), button
	local ring = Instance.new("UIStroke")
	ring.Thickness, ring.ApplyStrokeMode, ring.Parent = 3, Enum.ApplyStrokeMode.Border, button
	button.MouseEnter:Connect(function() ring.Color = Color3.new(1, 1, 1) end)
	button.MouseLeave:Connect(function() ring.Color = library:GetAccent() end)
	button.Activated:Connect(function() goTo(other) end)
	ring.Color = library:GetAccent()
	friendIcons[other] = {gui = icon, button = button, ring = ring, hidden = 1}
	return friendIcons[other]
end

-- On the same timer as the marks. GetFriendStatus is live, so somebody you befriend here gets an icon too.
local function updateFriendIcons()
	if not friendIcons then return end
	for other, icon in pairs(friendIcons) do
		if other.Parent ~= players or player:GetFriendStatus(other) ~= Enum.FriendStatus.Friend then
			icon.gui:Destroy()
			friendIcons[other] = nil
		end
	end
	for _, other in ipairs(players:GetPlayers()) do
		if other ~= player and player:GetFriendStatus(other) == Enum.FriendStatus.Friend then
			local icon = friendIcons[other] or addFriendIcon(other)
			icon.gui.Adornee = other.Character and (other.Character:FindFirstChild("Head") or getRoot(other.Character))
		end
	end
end

-- Every frame: fully there from 45 studs away, gone within 20. Eased, so a teleport fades it too.
local function fadeFriendIcons(elapsed)
	local mine = getRoot(player.Character)
	for _, icon in pairs(friendIcons or {}) do
		local anchor = icon.gui.Adornee
		local distance = anchor and mine and (anchor.Position - mine.Position).Magnitude or math.huge
		local target = anchor and math.clamp((45 - distance) / 25, 0, 1) or 1
		icon.hidden += (target - icon.hidden) * math.min(1, elapsed * 10)
		icon.button.ImageTransparency, icon.button.BackgroundTransparency, icon.ring.Transparency = icon.hidden, icon.hidden, icon.hidden
		icon.gui.Enabled = icon.hidden < 0.95 -- off, so an icon nobody sees takes no clicks
	end
end

addFeature({name = "friends", text = "Friend icons", desc = "Show friends' faces above their heads. Click one to teleport", on = true, set = function(on)
	if on and not friendIcons then
		friendIcons = {}
		iconFolder = Instance.new("Folder")
		iconFolder.Parent = library.base.Parent
		updateFriendIcons()
	elseif not on and friendIcons then
		iconFolder:Destroy()
		friendIcons, iconFolder = nil, nil
	end
end})

local function stopWatching()
	if not watching then return end
	watching = nil
	workspace.CurrentCamera.CameraSubject = getHumanoid()
end

local function updateWatching()
	if not watching then return end
	local humanoid = watching.Character and watching.Character:FindFirstChildOfClass("Humanoid")
	if watching.Parent ~= players then
		library:SendNotification(3, watching.DisplayName .. " left")
		stopWatching()
	elseif humanoid and workspace.CurrentCamera.CameraSubject ~= humanoid then
		workspace.CurrentCamera.CameraSubject = humanoid
	end
end

local function watch(other)
	if not getRoot(other.Character) then
		library:SendNotification(4, other.DisplayName .. " is too far away. This game only loads players near you.")
		return
	end
	watching = other
	updateWatching()
	library:SendNotification(3, "Watching " .. other.DisplayName .. ". Type unwatch to stop.")
end

local function goBack()
	if not lastPlace or not player.Character then
		library:SendNotification(3, "Nowhere to go back to yet")
		return
	end
	leave()
	local place = lastPlace
	lastPlace = player.Character:GetPivot()
	player.Character:PivotTo(place)
end

local PLAYER_MENU_RANGE = 80 -- studs from your character
local TAP = 0.35 -- seconds; a longer right click is for turning the camera
local glow, hovered, hoveredAt, glowStrength
local press -- right button went down on a player: {player, time, look}

-- True when something solid to the eye is between the camera and a point on a character.
local function behindWall(origin, point, characters)
	local params = RaycastParams.new()
	params.FilterType, params.IgnoreWater = Enum.RaycastFilterType.Exclude, true
	params.FilterDescendantsInstances = {player.Character, table.unpack(characters)}
	for _ = 1, 20 do
		local hit = workspace:Raycast(origin, point - origin, params)
		if not hit then return false end
		-- Glass and invisible walls do not count: look on behind them.
		local part = hit.Instance
		if part:IsA("Terrain") or math.max(part.Transparency, part.LocalTransparencyModifier) < 0.3 then return true end
		params:AddToFilter(part)
	end
	return true
end

local function playerUnderMouse()
	local mine, mouse = getRoot(player.Character), inputService:GetMouseLocation()
	if not mine or not inputService.MouseEnabled then return nil end
	local window = library.contextMenu and library.contextMenu.panel or library.open and library.main
	if window then
		-- GetMouseLocation counts from the real top of the screen, AbsolutePosition from below the top bar.
		local inside = mouse + library.base.AbsolutePosition - window.AbsolutePosition
		local size = window.AbsoluteSize
		if inside.X >= 0 and inside.Y >= 0 and inside.X <= size.X and inside.Y <= size.Y then return nil end
	end
	local characters = {}
	for _, other in ipairs(players:GetPlayers()) do
		if other ~= player and other.Character then table.insert(characters, other.Character) end
	end
	-- Finds a character first and checks for walls after, because many games have invisible walls that would stop it.
	local params = RaycastParams.new()
	params.FilterType, params.FilterDescendantsInstances = Enum.RaycastFilterType.Include, characters
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local hit = workspace:Spherecast(ray.Origin, 0.4, ray.Direction * 500, params)
	if not hit or behindWall(ray.Origin, hit.Position, characters) then return nil end
	local model = hit.Instance:FindFirstAncestorOfClass("Model")
	while model and not players:GetPlayerFromCharacter(model) do
		model = model:FindFirstAncestorOfClass("Model")
	end
	local root = getRoot(model)
	return root and (root.Position - mine.Position).Magnitude <= PLAYER_MENU_RANGE and players:GetPlayerFromCharacter(model) or nil
end

local function updateGlow(elapsed)
	if not glow then return end
	local menu = library.contextMenu
	if menu and menu.player.Parent ~= players then
		library:CloseContextMenu()
		menu = nil
	end
	local found = not menu and playerUnderMouse() or nil
	-- Stays a moment, because swinging arms and legs keep slipping out from under the mouse.
	if found then
		hovered, hoveredAt = found, os.clock()
	elseif menu or hovered and os.clock() - hoveredAt > 0.15 then
		hovered = nil
	end
	-- No glow while the camera turns, or for whoever is mid-screen in first person and shift lock.
	local turning = inputService.MouseBehavior ~= Enum.MouseBehavior.Default and not (press and os.clock() - press.time < TAP)
	local target = menu and menu.player or not turning and hovered or nil
	local character = target and target.Character
	if character and glow.Adornee ~= character then glow.Adornee, glowStrength = character, 0 end
	glowStrength += ((character and 1 or 0) - glowStrength) * math.min(1, elapsed * 9)
	glow.OutlineColor = library:GetAccent():Lerp(Color3.new(1, 1, 1), 0.6)
	glow.OutlineTransparency = 1 - 0.35 * glowStrength
	glow.Enabled = glowStrength > 0.02
end

local function openPlayerMenu(other)
	local items = {{text = "Sync emote", line = true, on = matching ~= nil and matching.player == other, callback = function()
		if matching and matching.player == other then stopEmote() else matchEmotes(other) end
	end}}
	for _, mode in ipairs(MODES) do
		local on = joined ~= nil and joined.player == other and joined.mode == mode.id
		table.insert(items, {text = mode.text, on = on, callback = function()
			if on then leave() else join(other, mode) end
		end})
	end
	table.insert(items, {text = "Go to", line = true, callback = function() goTo(other) end})
	table.insert(items, {text = "Watch", on = watching == other, callback = function()
		if watching == other then stopWatching() else watch(other) end
	end})
	table.insert(items, {text = "Copy walk style", callback = function()
		equip({id = -other.UserId, name = other.DisplayName .. "'s style", user = other.UserId}, ALL)
	end})
	if player:GetFriendStatus(other) ~= Enum.FriendStatus.Friend then
		table.insert(items, {text = "Add friend", callback = function()
			game:GetService("StarterGui"):SetCore("PromptSendFriendRequest", other)
		end})
	end
	library:OpenContextMenu({
		player = other,
		title = other.DisplayName,
		sub = "@" .. other.Name,
		image = "rbxthumb://type=AvatarHeadShot&id=" .. other.UserId .. "&w=100&h=100",
		items = items,
	})
end

addFeature({name = "playermenu", aliases = {"pm"}, text = "Right-click menu", desc = "Right-click a player near you for things to do together", on = true, set = function(on)
	if on and not glow then
		glow, glowStrength = Instance.new("Highlight"), 0
		glow.Enabled = false
		glow.FillTransparency = 1
		glow.DepthMode = Enum.HighlightDepthMode.Occluded
		glow.Parent = library.base.Parent
	elseif not on and glow then
		glow:Destroy()
		glow, hovered, press = nil, nil, nil
		library:CloseContextMenu()
	end
end})

library:AddConnection(inputService.InputBegan, function(input, processed)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		local over = hovered
		if library.contextMenu then
			over = playerUnderMouse() -- straight on to the next player, without a click to close first
		elseif processed then
			over = nil
		end
		press = over and {player = over, time = os.clock(), look = workspace.CurrentCamera.CFrame.LookVector} or nil
	end
end)
library:AddConnection(inputService.InputEnded, function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton2 or not press then return end
	local last = press
	press = nil
	-- Held longer, or the view turned: that was moving the camera.
	local turned = workspace.CurrentCamera.CFrame.LookVector:Dot(last.look) < 0.998
	if os.clock() - last.time < TAP and not turned and last.player.Parent == players then openPlayerMenu(last.player) end
end)

playerList.callback = function(item)
	chosen = item.player
	playerList:SetSelected({[item.id] = true})
end

local function withChosen(action)
	return function()
		if chosen and chosen.Parent == players then
			action(chosen)
		else
			library:SendNotification(3, "Click a player in the list first")
		end
	end
end

others:AddButton({text = "Go to player", callback = withChosen(goTo)})
others:AddButton({text = "Go back", callback = goBack})
others:AddButton({text = "Watch player", callback = withChosen(watch)})
others:AddButton({text = "Stop watching", callback = stopWatching})

-- "bob" finds a name that starts with bob before one that only holds it.
local function runOnPlayer(action)
	return function(query)
		query = query:lower():gsub("^@", "")
		local found
		for _, other in ipairs(players:GetPlayers()) do
			for _, name in ipairs(other ~= player and query ~= "" and {other.Name:lower(), other.DisplayName:lower()} or {}) do
				local start = name:find(query, 1, true)
				if start == 1 then return action(other) end
				if start then found = found or other end
			end
		end
		if found then return action(found) end
		library:SendNotification(3, query == "" and "Type a player's name too" or "Nobody here is called " .. query)
	end
end

local function playerNames()
	local names = {}
	for _, other in ipairs(players:GetPlayers()) do
		if other ~= player then table.insert(names, other.Name) end
	end
	return names
end

local function teleport(...)
	library:SendNotification(5, "Joining...")
	local ok, problem = pcall(...)
	if not ok then library:SendNotification(5, "Could not join: " .. tostring(problem)) end
end

local function findServer()
	local url = "https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&excludeFullGames=true&limit=100"
	local open = {}
	for _, server in ipairs(httpService:JSONDecode(game:HttpGet(url)).data) do
		if server.id ~= game.JobId and server.playing and server.playing < server.maxPlayers then table.insert(open, server.id) end
	end
	return open[1] and open[math.random(#open)]
end

library:AddCommand({name = "goto", aliases = {"to"}, args = "<player>", desc = "Teleport to a player", complete = playerNames, callback = runOnPlayer(goTo)})
library:AddCommand({name = "back", desc = "Go back to where you were before goto", callback = goBack})
library:AddCommand({name = "watch", aliases = {"view", "spectate"}, args = "<player>", desc = "Look through a player's camera", complete = playerNames, callback = runOnPlayer(watch)})
library:AddCommand({name = "unwatch", aliases = {"unview"}, desc = "Look at yourself again", callback = stopWatching})
library:AddCommand({name = "sync", args = "<player>", desc = "Do the same emotes as a player, in time", complete = playerNames, callback = runOnPlayer(matchEmotes)})
for _, mode in ipairs(MODES) do
	library:AddCommand({name = mode.id, args = "<player>", desc = mode.desc, complete = playerNames, callback = runOnPlayer(function(other) join(other, mode) end)})
end
library:AddCommand({name = "stop", desc = "Stop following, riding and emotes", callback = function()
	leave()
	stopEmote()
end})
library:AddCommand({name = "sit", desc = "Sit down", callback = function()
	if getHumanoid() then getHumanoid().Sit = true end
end})
library:AddCommand({name = "reset", aliases = {"re"}, desc = "Reset your character", callback = function()
	if getHumanoid() then getHumanoid().Health = 0 end
end})
library:AddCommand({name = "rejoin", aliases = {"rj"}, desc = "Join this server again", callback = function()
	teleport(teleportService.TeleportToPlaceInstance, teleportService, game.PlaceId, game.JobId, player)
end})
library:AddCommand({name = "serverhop", aliases = {"hop"}, desc = "Join another server", callback = function()
	local ok, server = pcall(findServer)
	if not ok or not server then
		library:SendNotification(4, ok and "Roblox lists no other open server for this game" or "Could not get the server list")
		return
	end
	teleport(teleportService.TeleportToPlaceInstance, teleportService, game.PlaceId, server, player)
end})

library:AddConnection(teleportService.TeleportInitFailed, function(who, _, problem)
	if who == player then library:SendNotification(5, "Could not join: " .. tostring(problem)) end
end)
library:AddConnection(players.PlayerAdded, refreshPlayers)
library:AddConnection(players.PlayerRemoving, function()
	task.defer(refreshPlayers)
end)
library:AddConnection(inputService.JumpRequest, function()
	if joined and joined.mode ~= "face" then return leave() end
	local humanoid = endlessJump and not flight and getHumanoid()
	if humanoid then humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end
end)
library:AddConnection(runService.Heartbeat, function(elapsed)
	for _, held in pairs(holds) do applyHold(held) end
	fadeFriendIcons(elapsed)
	updateJoined(elapsed)
	updateMatching()
	updateGlow(elapsed)
end)
library:AddConnection(runService.Stepped, function(_, elapsed)
	updateFlight(elapsed) -- after the camera and before physics, so flying never trails the view by a frame
	updateCollisions()
end)
-- Right before Roblox moves the camera, because some games point it back at you every frame.
runService:BindToRenderStep("XanSocialWatch", Enum.RenderPriority.Camera.Value - 1, updateWatching)
runService:BindToRenderStep("XanSocialWalk", Enum.RenderPriority.Input.Value + 1, updateWalk)
library:AddCleanup(function()
	runService:UnbindFromRenderStep("XanSocialWatch")
	runService:UnbindFromRenderStep("XanSocialWalk")
	leave()
	stopWatching()
end)

library:Init()
gallery:SetItems(packs)
refreshPlayers()
refresh()
refreshStars()
refreshFavorites()

library:AddCleanup(function()
	stopEmote()
	table.clear(equipped)
	pcall(sync)
end)

-- Respawns, avatar changes and games that dress you again all end up here.
task.spawn(function()
	while not library.unloaded do
		pcall(sync)
		pcall(updatePreview)
		pcall(updateMarks)
		pcall(updateFriendIcons)
		task.wait(0.5)
	end
end)

------------------------------------------------------------------ catalog
local function loadCatalog(gallery, list, filter, toItem)
	local seen = {} -- favorites are in the list before the catalog
	for _, item in ipairs(list) do seen[item.id] = true end
	local function try(fn, ...)
		for attempt = 1, 4 do
			local ok, result = pcall(fn, ...)
			if ok then return result end
			task.wait(attempt * 2)
		end
		return nil
	end

	local params = CatalogSearchParams.new()
	for property, value in pairs(filter) do params[property] = value end
	params.SortType = Enum.CatalogSortType.MostFavorited
	params.Limit = 120
	local pages = try(avatarEditor.SearchCatalog, avatarEditor, params)
	while pages and not library.unloaded do
		local new = 0
		for _, entry in ipairs(pages:GetCurrentPage()) do
			if not seen[entry.Id] then
				seen[entry.Id] = true
				new += 1
				table.insert(list, toItem(entry))
			end
		end
		gallery:SetItems(list)
		-- The catalog starts repeating itself at the end instead of finishing.
		if new == 0 or pages.IsFinished or not try(function() pages:AdvanceToNextPageAsync() return true end) then break end
	end
	if #list == 0 then
		gallery:SetPlaceholder("Could not load the catalog. Run the script again in a minute.")
	end
end

task.spawn(loadCatalog, gallery, packs, {BundleTypes = {Enum.BundleType.Animations}}, function(bundle)
	local outfit
	for _, item in ipairs(bundle.BundledItems) do
		if item.Type == "UserOutfit" then outfit = item.Id end
	end
	return {
		id = bundle.Id,
		name = shortName(bundle.Name),
		sub = bundle.CreatorName,
		image = packImage(bundle.Id),
		outfit = outfit,
	}
end)
task.spawn(loadCatalog, emoteGallery, emotes, {AssetTypes = {Enum.AvatarAssetType.EmoteAnimation}}, function(emote)
	return {id = emote.Id, name = emote.Name, sub = emote.CreatorName, image = emoteImage(emote.Id)}
end)
