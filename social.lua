--[[
    xanhub social - universal menu for social games
    loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/social.lua"))()

    Animations: puts any animation pack from the Roblox catalog on your character, or mixes parts of several.
    It swaps the animations inside your own Animate script, so other players see them too. R15 only.
    Emotes: plays any emote from the catalog. Up to 7 starred ones sit on a wheel that opens with B.
]]

local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHadmin.lua"))()
library:SetTitle("Social")

local players = game:GetService("Players")
local httpService = game:GetService("HttpService")
local avatarEditor = game:GetService("AvatarEditorService")
local contentProvider = game:GetService("ContentProvider")
local player = players.LocalPlayer

local SAVE_FILE = "xanhub_social_animations.json"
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
	local outfit = players:GetHumanoidDescriptionFromOutfitId(pack.outfit)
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

local partNames = {"Whole pack"}
for _, part in ipairs(PARTS) do table.insert(partNames, part[1]) end

local section = library:AddTab("Animations"):AddColumn():AddSection("Animation packs")
local status = section:AddLabel("Wearing: your own animations")
section:AddList({text = "Put on", flag = "Animation Part", value = partNames[1], values = partNames, skipflag = true})
local gallery = section:AddGallery({height = 270, noun = "packs", placeholder = "Loading packs from the Roblox catalog..."})

local function refresh(message)
	local selected, names, order = {}, {}, {}
	for _, part in ipairs(PARTS) do
		local choice = equipped[part[1]]
		if choice then
			selected[choice.id] = true
			if not names[choice.name] then
				names[choice.name] = {}
				table.insert(order, choice.name)
			end
			table.insert(names[choice.name], part[1]:lower())
		end
	end
	for index, name in ipairs(order) do
		order[index] = #names[name] == #PARTS and name or name .. " (" .. table.concat(names[name], ", ") .. ")"
	end
	status.Text = message or "Wearing: " .. (#order > 0 and table.concat(order, ", ") or "your own animations")
	gallery:SetSelected(selected)
end

local request = 0
local function equip(pack, only)
	request += 1
	local mine = request
	refresh("Loading " .. pack.name .. "...")
	local anims = loadPack(pack)
	if mine ~= request or library.unloaded then return end

	local found = false
	for _, part in ipairs(PARTS) do
		if only == partNames[1] or only == part[1] then
			local choice = {}
			for _, name in ipairs(part[2]) do choice[name] = anims[name] end
			if next(choice) then
				found = true
				equipped[part[1]] = {id = pack.id, name = pack.name, anims = choice}
			end
		end
	end
	if not found then
		refresh()
		library:SendNotification(3, "Could not load " .. pack.name .. (only ~= partNames[1] and " (" .. only:lower() .. ")" or ""))
		return
	end
	save()
	refresh()
	local ok, reason = sync()
	library:SendNotification(3, ok and "Equipped " .. pack.name or reason)
end

local function reset()
	request += 1
	table.clear(equipped)
	save()
	refresh()
	sync()
end

gallery.callback = function(pack)
	equip(pack, library.flags["Animation Part"] or partNames[1])
end
section:AddButton({text = "Back to my own animations", callback = reset})

library:AddCommand({
	name = "anim",
	aliases = {"pack"},
	args = "<pack>",
	desc = "Put on an animation pack",
	complete = function() return namesOf(packs) end,
	callback = function(query)
		runByName(packs, query, "animation pack", function(pack) equip(pack, partNames[1]) end)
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
local emoteGallery = emoteSection:AddGallery({height = 290, noun = "emotes", placeholder = "Loading emotes from the Roblox catalog..."})

local function stopEmote()
	emoteRequest += 1
	if playing then
		playing:Stop(0.2)
		playing = nil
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
	track:Play(0.1)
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
library:AddCommand({name = "wheel", desc = "Open the emote wheel", callback = function() wheel:Open() end})

library:Init()
refresh()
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
		task.wait(0.5)
	end
end)

------------------------------------------------------------------ catalog
local function loadCatalog(gallery, list, filter, toItem)
	local seen = {}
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
		image = "rbxthumb://type=BundleThumbnail&id=" .. bundle.Id .. "&w=150&h=150",
		outfit = outfit,
	}
end)
task.spawn(loadCatalog, emoteGallery, emotes, {AssetTypes = {Enum.AvatarAssetType.EmoteAnimation}}, function(emote)
	return {id = emote.Id, name = emote.Name, sub = emote.CreatorName, image = emoteImage(emote.Id)}
end)
