--[[
    xanhub social - universal menu for social games
    loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/social.lua"))()

    Animations: puts any animation pack from the Roblox catalog on your character, or mixes parts of several.
    It swaps the animations inside your own Animate script, so other players see them too. R15 only.
]]

local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHadmin.lua"))()
library:SetTitle("Social")

local players = game:GetService("Players")
local httpService = game:GetService("HttpService")
local avatarEditor = game:GetService("AvatarEditorService")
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
	pcall(function() writefile(SAVE_FILE, httpService:JSONEncode(equipped)) end)
end

pcall(function()
	if isfile(SAVE_FILE) then
		local saved = httpService:JSONDecode(readfile(SAVE_FILE))
		for _, part in ipairs(PARTS) do
			local choice = saved[part[1]]
			if type(choice) == "table" and type(choice.anims) == "table" then equipped[part[1]] = choice end
		end
	end
end)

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
	complete = function()
		local names = {}
		for _, pack in ipairs(packs) do table.insert(names, pack.name) end
		return names
	end,
	callback = function(query)
		query = query:lower()
		for _, pack in ipairs(packs) do
			if query ~= "" and pack.name:lower():find(query, 1, true) then
				equip(pack, partNames[1])
				return
			end
		end
		library:SendNotification(3, query == "" and "Type a pack name, like anim ninja" or "No pack matches " .. query)
	end,
})
library:AddCommand({name = "unanim", desc = "Back to your own animations", callback = reset})

library:Init()
refresh()

library:AddCleanup(function()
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

task.spawn(function()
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
	params.BundleTypes = {Enum.BundleType.Animations}
	params.SortType = Enum.CatalogSortType.MostFavorited
	params.Limit = 120
	local pages = try(avatarEditor.SearchCatalog, avatarEditor, params)
	while pages and not library.unloaded do
		local new = 0
		for _, bundle in ipairs(pages:GetCurrentPage()) do
			if not seen[bundle.Id] then
				seen[bundle.Id] = true
				new += 1
				local outfit
				for _, item in ipairs(bundle.BundledItems) do
					if item.Type == "UserOutfit" then outfit = item.Id end
				end
				table.insert(packs, {
					id = bundle.Id,
					name = shortName(bundle.Name),
					sub = bundle.CreatorName,
					image = "rbxthumb://type=BundleThumbnail&id=" .. bundle.Id .. "&w=150&h=150",
					outfit = outfit,
				})
			end
		end
		gallery:SetItems(packs)
		-- The catalog starts repeating itself at the end instead of finishing.
		if new == 0 or pages.IsFinished or not try(function() pages:AdvanceToNextPageAsync() return true end) then break end
	end
	if #packs == 0 then
		gallery:SetPlaceholder("Could not load the catalog. Run the script again in a minute.")
	end
end)
