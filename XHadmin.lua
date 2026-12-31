--[[
    XHadmin - admin-menu version of XHlib
    https://github.com/PPainez/UILibs

    Same controls, flags and configs as XHlib, in a wide window with a sidebar, a command bar and a picture gallery.

        local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/main/XHadmin.lua"))()
        local section = library:AddTab("Main"):AddColumn():AddSection("Fun")
        section:AddToggle({text = "Enabled", callback = function(on) end})

        -- items: {id, name, sub, image, ...}. list = true gives rows instead of a grid.
        local gallery = section:AddGallery({height = 300, callback = function(item) end})
        gallery:SetItems(items)
        gallery:SetSelected({[id] = true})
        -- With star = function(item) end every cell gets a star button; gallery:SetStarred({[id] = true}) lights them
        -- and a Favorites button next to the search shows only those.

        -- A few picture buttons of which one is picked. items: {id, name, image or value (short text), ...}
        local tiles = section:AddTiles({columns = 4, callback = function(item) end})
        tiles:SetItems(items)
        tiles:SetSelected(id)

        -- The command bar opens with ; (rebindable in Settings), also while the menu is closed.
        library:AddCommand({name = "speed", aliases = {"ws"}, args = "<number>", desc = "Set walk speed",
            complete = function() return {"16", "50"} end, callback = function(text, words) end})

        -- A radial menu, also while the menu is closed. Pick with the mouse or the number keys.
        local wheel = library:AddWheel({slots = 7, title = "Emotes", callback = function(item, slot) end})
        wheel:SetItems({[1] = {name = "Wave", image = "rbxassetid://..."}})
        wheel:Toggle()

        library:Init()
]]

-- Pinned: this file moves XHlib's window parts around, so an XHlib change must be tested here before the pin moves.
local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/PPainez/UILibs/04482d59fda10b940c88e679921719d4fc85c934/XHlib.lua"))()

local inputService = game:GetService("UserInputService")
local PALETTE, FONT = library.palette, library.font
local HEADER, SIDEBAR = 40, 156
local BAR_ROWS = 6

library.adminVersion = "1.2.0"
library.windowWidth = 740
library.windowHeight = 480
library.commands = {}

local function corner(parent, radius)
	return library:Create("UICorner", {CornerRadius = UDim.new(0, radius or 3), Parent = parent})
end

local function stroke(parent, color)
	return library:Create("UIStroke", {Color = color or PALETTE.stroke, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent})
end

local function text(class, properties)
	properties.BackgroundTransparency = properties.BackgroundTransparency or 1
	properties.BorderSizePixel = 0
	properties.Font = properties.Font or FONT
	properties.TextSize = properties.TextSize or 15
	properties.TextColor3 = properties.TextColor3 or PALETTE.textOn
	properties.TextXAlignment = properties.TextXAlignment or Enum.TextXAlignment.Left
	return library:Create(class, properties)
end

local function hover(button, outline, restColor)
	button.MouseEnter:Connect(function()
		outline.Color = library:GetAccent()
	end)
	button.MouseLeave:Connect(function()
		outline.Color = restColor and restColor() or PALETTE.controlStroke
	end)
end

------------------------------------------------------------------- gallery
-- Only the cells in view exist, so a list of hundreds of pictures stays cheap.
local GAP = 6

local function createGallery(option, parent)
	local cellHeight = option.list and 40 or 122
	local cells, shown = {}, {}
	local onlyStarred = false

	option.main = library:Create("Frame", {
		LayoutOrder = option.position,
		Size = UDim2.new(1, 0, 0, option.height),
		BackgroundTransparency = 1,
		Parent = parent,
	})
	local search = text("TextBox", {
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, option.star and -108 or -12, 0, 26),
		BackgroundTransparency = 0,
		BackgroundColor3 = PALETTE.control,
		PlaceholderText = "Search",
		PlaceholderColor3 = PALETTE.textOff,
		Text = "",
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		Parent = option.main,
	})
	corner(search)
	hover(search, stroke(search, PALETTE.controlStroke))
	library:Create("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = search})
	local starFilter, starFilterStroke
	if option.star then
		starFilter = text("TextButton", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -6, 0, 0),
			Size = UDim2.fromOffset(90, 26),
			BackgroundTransparency = 0,
			BackgroundColor3 = PALETTE.control,
			AutoButtonColor = false,
			Text = "★ Favorites",
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = option.main,
		})
		corner(starFilter)
		starFilterStroke = stroke(starFilter, PALETTE.controlStroke)
		hover(starFilter, starFilterStroke, function() return onlyStarred and library:GetAccent() or PALETTE.controlStroke end)
	end
	local scroll = library:Create("ScrollingFrame", {
		Position = UDim2.fromOffset(5, 33),
		Size = UDim2.new(1, -10, 1, -35),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		ScrollBarImageColor3 = PALETTE.controlStroke,
		ScrollBarThickness = 5,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = option.main,
	})
	local hint = text("TextLabel", {
		Position = UDim2.fromOffset(20, 33),
		Size = UDim2.new(1, -40, 1, -35),
		TextColor3 = PALETTE.textMuted,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Parent = option.main,
	})

	local function restColor(cell)
		return cell.item and option.selected[cell.item.id] and library:GetAccent() or PALETTE.stroke
	end

	local function makeCell()
		local button = text("TextButton", {
			ZIndex = 2,
			BackgroundTransparency = 0,
			BackgroundColor3 = PALETTE.surfaceRaised,
			AutoButtonColor = false,
			Text = "",
			Parent = scroll,
		})
		corner(button, 4)
		local cell = {button = button, outline = stroke(button)}
		local align = option.list and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
		cell.image = library:Create("ImageLabel", {
			ZIndex = 3,
			AnchorPoint = option.list and Vector2.new(0, 0.5) or Vector2.new(0.5, 0),
			Position = option.list and UDim2.new(0, 6, 0.5, 0) or UDim2.new(0.5, 0, 0, 4),
			Size = option.list and UDim2.fromOffset(30, 30) or UDim2.fromOffset(80, 80),
			BackgroundTransparency = 1,
			Parent = button,
		})
		cell.name = text("TextLabel", {ZIndex = 3, TextSize = 14, TextColor3 = PALETTE.text, TextXAlignment = align, TextTruncate = Enum.TextTruncate.AtEnd, Parent = button})
		cell.sub = text("TextLabel", {ZIndex = 3, TextSize = 13, TextColor3 = PALETTE.textMuted, TextXAlignment = align, TextTruncate = Enum.TextTruncate.AtEnd, Parent = button})
		if option.star then
			cell.star = text("TextButton", {
				ZIndex = 4,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.fromOffset(30, 30),
				Text = "★",
				TextSize = 20,
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = button,
			})
			cell.star.Activated:Connect(function()
				if cell.item then
					library:PlaySound("click")
					library:Invoke(option.star, cell.item)
				end
			end)
		end
		hover(button, cell.outline, function() return restColor(cell) end)
		button.Activated:Connect(function()
			if cell.item then
				library:PlaySound("click")
				library:Invoke(option.callback, cell.item)
			end
		end)
		return cell
	end

	local function render()
		if starFilter then
			starFilter.TextColor3 = onlyStarred and library:GetAccent() or PALETTE.text
			starFilterStroke.Color = onlyStarred and library:GetAccent() or PALETTE.controlStroke
		end
		local width, height = scroll.AbsoluteSize.X - 10, scroll.AbsoluteSize.Y
		if width <= 0 or height <= 0 then return end
		local columns = option.list and 1 or math.max(1, math.floor((width + GAP) / (option.cellWidth + GAP)))
		local cellWidth = math.floor((width - GAP * (columns - 1)) / columns)
		local step = cellHeight + GAP
		scroll.CanvasSize = UDim2.fromOffset(0, math.ceil(#shown / columns) * step)

		local first = math.max(0, math.floor(scroll.CanvasPosition.Y / step))
		local count = (math.ceil(height / step) + 1) * columns
		for slot = 1, math.max(count, #cells) do
			local index = first * columns + slot
			local item = slot <= count and shown[index] or nil
			local cell = cells[slot]
			if item and not cell then
				cell = makeCell()
				cells[slot] = cell
			end
			if cell then
				cell.item = item
				cell.button.Visible = item ~= nil
			end
			if item then
				local left = option.list and (item.image and 44 or 10) or 4
				cell.button.Position = UDim2.fromOffset(1 + (index - 1) % columns * (cellWidth + GAP), 1 + math.floor((index - 1) / columns) * step)
				cell.button.Size = UDim2.fromOffset(cellWidth, cellHeight)
				cell.name.Position = UDim2.fromOffset(left, option.list and 3 or 86)
				cell.name.Size = UDim2.new(1, -left - 4, 0, 17)
				cell.sub.Position = UDim2.fromOffset(left, option.list and 20 or 102)
				cell.sub.Size = UDim2.new(1, -left - 4, 0, 16)
				cell.name.Text = item.name
				cell.sub.Text = item.sub or ""
				cell.image.Visible = item.image ~= nil
				cell.image.Image = item.image or ""
				if cell.star then
					cell.star.TextColor3 = option.starred[item.id] and library:GetAccent() or PALETTE.textOff
				end
				cell.outline.Color = restColor(cell)
				cell.button.BackgroundColor3 = option.selected[item.id] and PALETTE.controlHover or PALETTE.surfaceRaised
			end
		end
	end

	local function filter()
		local query = search.Text:lower()
		shown = {}
		for _, item in ipairs(option.items) do
			local matches = query == "" or (item.name .. " " .. (item.sub or "")):lower():find(query, 1, true)
			if matches and (not onlyStarred or option.starred[item.id]) then
				table.insert(shown, item)
			end
		end
		search.PlaceholderText = #option.items > 0 and "Search " .. #option.items .. " " .. option.noun or "Search"
		hint.Text = #shown > 0 and ""
			or #option.items == 0 and option.placeholder
			or query == "" and "No favorites yet. Press the star on one to keep it here."
			or "Nothing matches that search"
		render()
	end
	option.render, option.filter = render, filter

	search:GetPropertyChangedSignal("Text"):Connect(function()
		scroll.CanvasPosition = Vector2.zero
		filter()
	end)
	if starFilter then
		starFilter.Activated:Connect(function()
			library:PlaySound("click")
			onlyStarred = not onlyStarred
			scroll.CanvasPosition = Vector2.zero
			filter()
		end)
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(render)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(render)
	filter()
end

local function addControl(section, option, kind, create)
	option.section, option.type, option.position = section, kind, #section.options
	option.canInit, option.Init = true, create
	table.insert(section.options, option)
	if library.hasInit and section.hasInit then
		create(option, section.content)
	elseif library.hasInit and section.column.hasInit then
		section:Init()
	end
	return option
end

local function addGallery(section, option)
	option = option or {}
	option.height = option.height or 300
	option.cellWidth = option.cellWidth or 104
	option.noun = option.noun or "items"
	option.placeholder = option.placeholder or "Nothing here yet"
	option.items = option.items or {}
	option.selected = option.selected or {}
	option.starred = option.starred or {}

	function option:SetItems(items)
		self.items = items
		if self.filter then self.filter() end
	end
	function option:SetSelected(ids)
		self.selected = ids
		if self.render then self.render() end
	end
	function option:SetStarred(ids)
		self.starred = ids
		if self.filter then self.filter() end
	end
	function option:SetPlaceholder(message)
		self.placeholder = message
		if self.filter then self.filter() end
	end

	return addControl(section, option, "gallery", createGallery)
end

--------------------------------------------------------------------- tiles
local TILE_HEIGHT = 62

local function createTiles(option, parent)
	local tiles = {}
	option.main = library:Create("Frame", {
		LayoutOrder = option.position,
		BackgroundTransparency = 1,
		Parent = parent,
	})

	local function restColor(tile)
		return tile.item and tile.item.id == option.selected and library:GetAccent() or PALETTE.stroke
	end

	local function makeTile(index)
		local column, row = (index - 1) % option.columns, math.floor((index - 1) / option.columns)
		local button = text("TextButton", {
			Position = UDim2.new(column / option.columns, 6 - column * 12 / option.columns + column * GAP / option.columns, 0, 2 + row * (TILE_HEIGHT + GAP)),
			Size = UDim2.new(1 / option.columns, -(12 + GAP * (option.columns - 1)) / option.columns, 0, TILE_HEIGHT),
			BackgroundTransparency = 0,
			BackgroundColor3 = PALETTE.surfaceRaised,
			AutoButtonColor = false,
			Text = "",
			Parent = option.main,
		})
		corner(button, 4)
		local tile = {button = button, outline = stroke(button)}
		tile.image = library:Create("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 3),
			Size = UDim2.fromOffset(40, 40),
			BackgroundTransparency = 1,
			Parent = button,
		})
		tile.value = text("TextLabel", {
			Position = UDim2.fromOffset(2, 3),
			Size = UDim2.new(1, -4, 0, 40),
			TextSize = 14,
			TextColor3 = PALETTE.textMuted,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = button,
		})
		tile.name = text("TextLabel", {
			Position = UDim2.new(0, 2, 1, -19),
			Size = UDim2.new(1, -4, 0, 17),
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = button,
		})
		hover(button, tile.outline, function() return restColor(tile) end)
		button.Activated:Connect(function()
			if tile.item then
				library:PlaySound("click")
				option:SetSelected(tile.item.id)
				library:Invoke(option.callback, tile.item)
			end
		end)
		return tile
	end

	function option.render()
		local rows = math.ceil(#option.items / option.columns)
		option.main.Size = UDim2.new(1, 0, 0, math.max(0, rows * (TILE_HEIGHT + GAP) - GAP + 4))
		for index = 1, math.max(#option.items, #tiles) do
			local item = option.items[index]
			local tile = tiles[index] or makeTile(index)
			tiles[index] = tile
			tile.item = item
			tile.button.Visible = item ~= nil
			if item then
				local picked = item.id == option.selected
				tile.image.Image = item.image or ""
				tile.value.Text = item.image and "" or item.value or ""
				tile.name.Text = item.name
				tile.name.TextColor3 = picked and library:GetAccent() or PALETTE.text
				tile.outline.Color = restColor(tile)
				tile.button.BackgroundColor3 = picked and PALETTE.controlHover or PALETTE.surfaceRaised
			end
		end
	end
	option.render()
end

local function addTiles(section, option)
	option = option or {}
	option.columns = option.columns or 4
	option.items = option.items or {}

	function option:SetItems(items)
		self.items = items
		if self.render then self.render() end
	end
	function option:SetSelected(id)
		self.selected = id
		if self.render then self.render() end
	end

	return addControl(section, option, "tiles", createTiles)
end

local addTab = library.AddTab
function library:AddTab(...)
	local tab = addTab(self, ...)
	local addColumn = tab.AddColumn
	function tab:AddColumn()
		local column = addColumn(self)
		local addSection = column.AddSection
		function column:AddSection(...)
			local section = addSection(self, ...)
			section.AddGallery, section.AddTiles = addGallery, addTiles
			return section
		end
		return column
	end
	if self.hasInit then
		self:RefreshTabBar()
	end
	return tab
end

local setAccent = library.SetAccent
function library:SetAccent(color)
	local ok = setAccent(self, color)
	for _, tab in ipairs(self.tabs) do
		for _, column in ipairs(tab.columns) do
			for _, section in ipairs(column.sections) do
				for _, option in ipairs(section.options) do
					if (option.type == "gallery" or option.type == "tiles") and option.render then option.render() end
				end
			end
		end
	end
	return ok
end

------------------------------------------------------------------ commands
local commandsGallery

local function refreshCommands()
	if not commandsGallery then return end
	local items = {}
	for _, command in ipairs(library.commands) do
		local names = table.concat({command.name, table.unpack(command.aliases)}, " / ")
		table.insert(items, {id = command.name, name = names .. (command.args and " " .. command.args or ""), sub = command.desc})
	end
	commandsGallery:SetItems(items)
end

function library:AddCommand(command)
	assert(type(command) == "table" and type(command.name) == "string" and type(command.callback) == "function", "AddCommand needs name and callback")
	command.name = command.name:lower()
	command.aliases = command.aliases or {}
	command.desc = command.desc or ""
	table.insert(self.commands, command)
	refreshCommands()
	return command
end

local function matchCommand(word, prefix)
	for _, command in ipairs(library.commands) do
		for _, name in ipairs({command.name, table.unpack(command.aliases)}) do
			if name == word or (prefix and name:sub(1, #word) == word) then
				return command
			end
		end
	end
	return nil
end

local function splitCommand(line)
	local word, rest = line:gsub("^[%s;]+", ""):match("^(%S*)%s*(.-)%s*$")
	return word:lower(), rest
end

-- An unfinished name runs the first command that starts with it.
function library:RunCommand(line)
	local word, rest = splitCommand(line)
	if word == "" then return false end
	local command = matchCommand(word) or matchCommand(word, true)
	if not command then
		self:SendNotification(3, "No command called " .. word)
		return false
	end
	return (self:Invoke(command.callback, rest, rest:split(" ")))
end

-- Rows for what is typed so far: {fill = text Tab puts in the box, left, right}.
local function suggest(line)
	local rows = {}
	local word, rest = splitCommand(line)
	if not line:gsub("^[%s;]+", ""):find("%s") then
		for _, command in ipairs(library.commands) do
			for _, name in ipairs({command.name, table.unpack(command.aliases)}) do
				if name:sub(1, #word) == word then
					table.insert(rows, {fill = command.name .. (command.args and " " or ""), left = command.name .. (command.args and " " .. command.args or ""), right = command.desc})
					break
				end
			end
			if #rows == BAR_ROWS then break end
		end
		return rows
	end
	local command = matchCommand(word)
	if not command then return rows end
	if command.complete then
		local ok, values = pcall(command.complete)
		for _, value in ipairs(ok and values or {}) do
			if value:lower():find(rest:lower(), 1, true) then
				table.insert(rows, {fill = command.name .. " " .. value, left = value, right = ""})
				if #rows == BAR_ROWS then break end
			end
		end
	end
	if #rows == 0 then
		rows[1] = {left = command.name .. (command.args and " " .. command.args or ""), right = command.desc}
	end
	return rows
end

local bar

local function buildBar()
	local frame = library:Create("Frame", {
		ZIndex = 45,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.16),
		Size = UDim2.fromOffset(460, 38),
		BackgroundColor3 = PALETTE.popup,
		BorderSizePixel = 0,
		Visible = false,
		Parent = library.base,
	})
	corner(frame, 5)
	stroke(frame, PALETTE.controlStroke)
	library:Create("UISizeConstraint", {MaxSize = Vector2.new(math.max(280, library:GetViewportSize().X - 24), 9e9), Parent = frame})
	local box = text("TextBox", {
		ZIndex = 46,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 0, 38),
		TextSize = 17,
		TextColor3 = PALETTE.text,
		PlaceholderText = "Type a command",
		PlaceholderColor3 = PALETTE.textOff,
		Text = "",
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		Parent = frame,
	})
	bar = {frame = frame, box = box, rows = {}, token = 0}

	local function fill(row)
		if row and row.fill then
			box.Text = row.fill
			box.CursorPosition = #box.Text + 1
		end
	end

	for index = 1, BAR_ROWS do
		local button = text("TextButton", {
			ZIndex = 46,
			Position = UDim2.fromOffset(4, 38 + (index - 1) * 26),
			Size = UDim2.new(1, -8, 0, 24),
			BackgroundColor3 = PALETTE.controlHover,
			AutoButtonColor = false,
			Text = "",
			Visible = false,
			Parent = frame,
		})
		corner(button)
		local row = {
			button = button,
			left = text("TextLabel", {ZIndex = 47, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0.5, -8, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = button}),
			right = text("TextLabel", {ZIndex = 47, Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0.5, -8, 1, 0), TextSize = 14, TextColor3 = PALETTE.textMuted, TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, Parent = button}),
		}
		button.MouseEnter:Connect(function() button.BackgroundTransparency = 0 end)
		button.MouseLeave:Connect(function() button.BackgroundTransparency = index == 1 and 0.4 or 1 end)
		button.Activated:Connect(function()
			bar.token += 1 -- keeps the bar open: the click took the focus
			fill(row.data)
			box:CaptureFocus()
		end)
		bar.rows[index] = row
	end

	local function refresh()
		local rows = suggest(box.Text)
		for index, row in ipairs(bar.rows) do
			local data = rows[index]
			row.data = data
			row.button.Visible = data ~= nil
			if data then
				-- The first row is what Tab picks.
				row.button.BackgroundTransparency = index == 1 and 0.4 or 1
				row.left.Text, row.right.Text = data.left, data.right
				row.left.Size = UDim2.new(data.right == "" and 1 or 0.5, -8, 1, 0)
			end
		end
		frame.Size = UDim2.fromOffset(460, 38 + (#rows > 0 and #rows * 26 + 4 or 0))
	end
	bar.refresh = refresh

	box:GetPropertyChangedSignal("Text"):Connect(function()
		local clean = box.Text:gsub("\t", ""):gsub("^;+", "")
		if clean ~= box.Text then
			box.Text = clean
			return
		end
		refresh()
	end)
	library:AddConnection(inputService.InputBegan, function(input)
		if input.KeyCode == Enum.KeyCode.Tab and box:IsFocused() then
			local row = bar.rows[1].data
			task.defer(fill, row)
		end
	end)
	box.FocusLost:Connect(function(enter)
		bar.token += 1
		local token = bar.token
		if enter then
			frame.Visible = false
			library:RunCommand(box.Text)
			return
		end
		-- A click on a row also drops the focus; give it time to land.
		task.delay(0.2, function()
			if bar.token == token and frame.Parent then
				frame.Visible = false
			end
		end)
	end)
end

function library:OpenCommandBar(prefill)
	if not self.base or self.unloaded then return end
	if not bar then buildBar() end
	bar.token += 1
	bar.frame.Visible = true
	bar.box.Text = ""
	bar.refresh()
	-- Deferred so the key that opened the bar is not typed into it.
	task.defer(function()
		bar.box:CaptureFocus()
		bar.box.Text = prefill or ""
		bar.box.CursorPosition = #bar.box.Text + 1
	end)
end

library:AddCommand({name = "menu", desc = "Open or close the menu", callback = function() library:Toggle() end})
library:AddCommand({name = "unload", desc = "Remove the menu", callback = function() library:Unload() end})

library.SettingsMenu:AddBind({text = "Command Bar", flag = "Command Bar Key", nomouse = true, key = "Semicolon", callback = function()
	library:OpenCommandBar()
end})

-------------------------------------------------------------------- wheel
-- Sizes are fractions of the wheel's diameter, so one number scales everything.
local WHEEL_SIZE = 460
local WHEEL_INNER, WHEEL_OUTER = 0.21, 0.5
local WHEEL_ACTION = "XHadminWheel"
local WHEEL_KEYS = {"One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"}
local actionService = game:GetService("ContextActionService")
local openWheel

-- The wheel needs a free mouse while the menu window is closed, and must keep it when the window closes under it.
local syncCursor = library.SyncCursor
function library:SyncCursor(open)
	-- XHlib puts back the mouse lock it found on opening. By then the camera drag or first person it came from may
	-- be over, and the mouse stays stuck. The camera locks the mouse again by itself when it needs to.
	if self.cursorSaved then self.cursorSaved.behavior = Enum.MouseBehavior.Default end
	return syncCursor(self, open or openWheel ~= nil)
end

local function wheelPoint(angle, radius)
	return UDim2.fromScale(0.5 + math.cos(angle) * radius, 0.5 + math.sin(angle) * radius)
end

-- A thick arc is a wedge. Path2D always draws opaque, so it is only used for the lit wedge.
local function setArc(path, from, to, radius)
	local pull = 4 / 3 * math.tan((to - from) / 4) * radius
	local points = {}
	for index, angle in ipairs({from, to}) do
		local x, y = -math.sin(angle) * pull, math.cos(angle) * pull
		points[index] = Path2DControlPoint.new(wheelPoint(angle, radius), UDim2.fromScale(-x, -y), UDim2.fromScale(x, y))
	end
	path:SetControlPoints(points)
end

local function createWheel(wheel)
	local step = math.pi * 2 / wheel.slots
	local shown, hovered = 0, nil
	local fades, scaledText, slots = {}, {}, {}

	local function fade(object, property)
		table.insert(fades, {object = object, property = property, rest = object[property]})
		return object
	end
	local function label(size, properties)
		properties.TextXAlignment = Enum.TextXAlignment.Center
		properties.AnchorPoint = Vector2.new(0.5, 0.5)
		local object = fade(text("TextLabel", properties), "TextTransparency")
		table.insert(scaledText, {object = object, size = size})
		return object
	end

	-- Covers the screen: frees the mouse, and keeps every click away from the game.
	local catcher = library:Create("TextButton", {
		ZIndex = 39,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Selectable = false,
		Modal = true,
		Text = "",
		Visible = false,
		Parent = library.base,
	})
	local disc = library:Create("Frame", {
		ZIndex = 40,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = PALETTE.background,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Visible = false,
		Parent = library.base,
	})
	library:Create("UICorner", {CornerRadius = UDim.new(0.5, 0), Parent = disc})
	fade(disc, "BackgroundTransparency")
	fade(stroke(disc, PALETTE.controlStroke), "Transparency")

	-- Two bands, because Path2D stops growing at 100 px thick.
	local band = (WHEEL_OUTER - WHEEL_INNER) / 2
	local fills = {}
	for index = 1, 2 do
		fills[index] = library:Create("Path2D", {ZIndex = 41, Visible = false, Parent = disc})
	end
	local rim = library:Create("Path2D", {ZIndex = 42, Visible = false, Parent = disc})

	local center = library:Create("Frame", {
		ZIndex = 42,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(WHEEL_INNER * 2, WHEEL_INNER * 2),
		BackgroundColor3 = PALETTE.surface,
		BorderSizePixel = 0,
		Parent = disc,
	})
	library:Create("UICorner", {CornerRadius = UDim.new(0.5, 0), Parent = center})
	fade(center, "BackgroundTransparency")
	fade(stroke(center, PALETTE.controlStroke), "Transparency")
	local caption = label(18, {
		ZIndex = 43,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.5),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = center,
	})

	for index = 1, wheel.slots do
		-- Slot 1 sits at the top and the rest follow clockwise.
		local middle = (index - 1) * step - math.pi / 2
		local edge = middle - step / 2
		fade(library:Create("Frame", {
			ZIndex = 42,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = wheelPoint(edge, (WHEEL_INNER + WHEEL_OUTER) / 2),
			Size = UDim2.new(WHEEL_OUTER - WHEEL_INNER, 0, 0, 1),
			Rotation = math.deg(edge),
			BackgroundColor3 = PALETTE.controlStroke,
			BorderSizePixel = 0,
			Parent = disc,
		}), "BackgroundTransparency")
		slots[index] = {
			image = fade(library:Create("ImageLabel", {
				ZIndex = 43,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = wheelPoint(middle, 0.33),
				Size = UDim2.fromScale(0.17, 0.17),
				BackgroundTransparency = 1,
				ScaleType = Enum.ScaleType.Fit,
				Parent = disc,
			}), "ImageTransparency"),
			empty = label(14, {
				ZIndex = 43,
				Position = wheelPoint(middle, 0.34),
				Size = UDim2.fromScale(0.2, 0.08),
				Text = wheel.empty,
				TextColor3 = PALETTE.textOff,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = disc,
			}),
			number = label(14, {
				ZIndex = 43,
				Position = wheelPoint(middle, 0.455),
				Size = UDim2.fromScale(0.06, 0.05),
				Text = tostring(index),
				TextColor3 = PALETTE.textMuted,
				Parent = disc,
			}),
		}
	end

	-- `position` is an input position; the angle from the middle of the screen picks the wedge.
	local function pick(position)
		local offset = library:ToGuiSpace(position) - library.base.AbsoluteSize / 2
		local radius = offset.Magnitude / disc.AbsoluteSize.X
		if radius < WHEEL_INNER or radius > WHEEL_OUTER then return nil end
		local angle = math.atan2(offset.Y, offset.X) + math.pi / 2 + step / 2
		return math.floor(angle % (math.pi * 2) / step) % wheel.slots + 1
	end

	local function setHover(index)
		hovered = index
		rim.Visible = index ~= nil
		for slot, parts in ipairs(slots) do
			parts.number.TextColor3 = slot == index and PALETTE.text or PALETTE.textMuted
			parts.empty.TextColor3 = slot == index and PALETTE.text or PALETTE.textOff
		end
		local item = index and wheel.items[index]
		caption.Text = index and (item and tostring(item.name) or wheel.empty) or wheel.title
		caption.TextColor3 = index and not item and PALETTE.textMuted or PALETTE.text
		if index then
			local middle = (index - 1) * step - math.pi / 2
			local from, to = middle - step / 2, middle + step / 2
			setArc(rim, from, to, WHEEL_OUTER - 0.008)
			rim.Color3 = library:GetAccent()
			for number, fill in ipairs(fills) do
				setArc(fill, from, to, WHEEL_INNER + band * (number - 0.5))
				fill.Color3 = PALETTE.background:Lerp(library:GetAccent(), 0.45)
			end
		end
		for _, fill in ipairs(fills) do
			fill.Visible = index ~= nil
		end
	end

	local function layout()
		local viewport = library:GetViewportSize()
		local size = math.floor(math.min(WHEEL_SIZE, math.min(viewport.X, viewport.Y) * 0.86))
		for _, entry in ipairs(scaledText) do
			entry.object.TextSize = math.max(11, math.floor(entry.size * size / WHEEL_SIZE + 0.5))
		end
		for _, fill in ipairs(fills) do
			fill.Thickness = band * size + 1 -- overlaps by a pixel, so no seam shows
		end
		rim.Thickness = 0.016 * size
		local current = size * (0.9 + 0.1 * shown)
		disc.Size = UDim2.fromOffset(current, current)
	end

	local function animate(target, onDone)
		local from = shown
		library:Animate(disc, 0.12, function(t)
			shown = from + (target - from) * t
			for _, entry in ipairs(fades) do
				entry.object[entry.property] = 1 - (1 - entry.rest) * shown
			end
			layout()
		end, onDone)
	end

	local function choose(index)
		if not wheel.open then return end
		if index then
			library:PlaySound("click")
			-- Spawned, so a callback that waits does not hold the wheel open.
			local item = wheel.items[index]
			if item then
				task.spawn(library.Invoke, library, wheel.callback, item, index)
			elseif wheel.emptyCallback then
				task.spawn(library.Invoke, library, wheel.emptyCallback, index)
			end
		end
		wheel:Close()
	end

	local function track(input)
		local kind = input.UserInputType
		if shown == 1 and wheel.open and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			local index = pick(input.Position)
			if index ~= hovered then setHover(index) end
		end
	end
	catcher.InputBegan:Connect(track)
	catcher.InputChanged:Connect(track)
	catcher.Activated:Connect(function(input)
		choose(pick(input.Position))
	end)
	catcher.MouseButton2Click:Connect(function()
		choose(nil)
	end)
	library:AddConnection(library.base:GetPropertyChangedSignal("AbsoluteSize"), function()
		if wheel.open then layout() end
	end)

	local keys, keyIndex = {}, {}
	for index = 1, math.min(wheel.slots, #WHEEL_KEYS) do
		for _, prefix in ipairs({"", "Keypad"}) do
			local key = Enum.KeyCode[prefix .. WHEEL_KEYS[index]]
			table.insert(keys, key)
			keyIndex[key] = index
		end
	end
	local function onKey(_, state, input)
		if inputService:GetFocusedTextBox() then return Enum.ContextActionResult.Pass end
		if state == Enum.UserInputState.Begin then choose(keyIndex[input.KeyCode]) end
		return Enum.ContextActionResult.Sink -- so the Backpack does not equip a tool too
	end
	library:AddCleanup(function()
		if wheel.open then actionService:UnbindAction(WHEEL_ACTION) end
	end)

	wheel.view = {
		refresh = function()
			for index, parts in ipairs(slots) do
				local item = wheel.items[index]
				parts.image.Image = item and item.image or ""
				parts.empty.Visible = item == nil
			end
			setHover(hovered)
		end,
		show = function()
			setHover(nil)
			catcher.Visible, disc.Visible = true, true
			actionService:BindActionAtPriority(WHEEL_ACTION, onKey, false, Enum.ContextActionPriority.High.Value + 1000, table.unpack(keys))
			animate(1, function()
				if wheel.open and inputService.MouseEnabled then
					-- GetMouseLocation counts from the real top of the screen, input positions from below the top bar.
					setHover(pick(inputService:GetMouseLocation() + library.base.AbsolutePosition))
				end
			end)
		end,
		hide = function()
			actionService:UnbindAction(WHEEL_ACTION)
			setHover(nil)
			catcher.Visible = false
			animate(0, function()
				disc.Visible = false
			end)
		end,
	}
	wheel.view.refresh()
end

-- A radial menu in the middle of the screen, also while the window is closed. Needs at least 3 slots.
-- items: {[slot] = {name, image, ...}}, with nil for an empty slot.
function library:AddWheel(wheel)
	wheel = wheel or {}
	wheel.slots = wheel.slots or 7
	wheel.title = wheel.title or "Wheel"
	wheel.empty = wheel.empty or "Empty"
	wheel.items = wheel.items or {}
	wheel.open = false

	function wheel:SetItems(items)
		self.items = items or {}
		if self.view then self.view.refresh() end
	end
	function wheel:Open()
		if self.open or not library.base or library.unloaded then return end
		if not self.view then createWheel(self) end
		if openWheel then openWheel:Close() end
		self.open, openWheel = true, self
		library:SyncCursor(true)
		self.view.show()
	end
	function wheel:Close()
		if not self.open then return end
		self.open, openWheel = false, nil
		self.view.hide()
		library:SyncCursor(library.open)
	end
	function wheel:Toggle()
		if self.open then self:Close() else self:Open() end
	end
	return wheel
end

-------------------------------------------------------------------- window
-- Sizes here are for the area right of the sidebar. XHlib keeps its columns 57 px down and 5 px in, so that area
-- starts 52 px above the bottom of the header and XHlib's own column maths stay right.
function library:GetRequiredWindowSize()
	local viewport = self:GetViewportSize()
	local width = math.min(self.windowWidth, math.max(420, viewport.X - 40))
	local height = math.min(self.windowHeight, math.max(260, viewport.Y - 40))
	return Vector2.new(math.floor(width - SIDEBAR), math.floor(height - HEADER + 52))
end

local updateWindowLayout = library.UpdateWindowLayout
function library:UpdateWindowLayout(tab)
	if not updateWindowLayout(self, tab) then return false end
	local area = self:GetRequiredWindowSize()
	self.main.Size = UDim2.fromOffset(area.X + SIDEBAR, area.Y + HEADER - 52)
	-- A column swallows the mouse wheel even when it has nothing to scroll, so the gallery inside it would never move.
	-- shortcut: on screens under about 520 px tall the column does scroll and still wins, fix if anyone uses a mouse there
	tab = tab or self.currentTab
	for _, column in ipairs(tab and tab.columns or {}) do
		if column.main then column.main.ScrollingEnabled = column.main.ScrollBarThickness > 0 end
	end
	return true
end

function library:RefreshTabBar()
	local y = HEADER + 10
	for _, tab in ipairs(self.tabs) do
		local button = tab.button
		if button then
			button.Visible = tab.hidden ~= true
			if button.Visible then
				button.ZIndex = 3
				button.Position = UDim2.fromOffset(8, y)
				button.Size = UDim2.fromOffset(SIDEBAR - 17, 28)
				button.TextXAlignment = Enum.TextXAlignment.Left
				button.TextTruncate = Enum.TextTruncate.AtEnd
				if not button:FindFirstChildOfClass("UIPadding") then
					self:Create("UIPadding", {PaddingLeft = UDim.new(0, 10), Parent = button})
				end
				y += 32
			end
		end
	end
	if self.currentTab then
		self:MoveTabHighlight(self.currentTab, false)
	end
end

function library:MoveTabHighlight(tab, animate)
	local highlight, button = self.tabHighlight, tab and tab.button
	if not highlight or not button then return end
	local fromY, toY = highlight.Position.Y.Offset, button.Position.Y.Offset
	highlight.Size = UDim2.fromOffset(SIDEBAR - 17, 28)
	self:Animate(highlight, animate and 0.18 or 0, function(t)
		highlight.Position = UDim2.fromOffset(8, fromY + (toY - fromY) * t)
	end)
end

local function headerButton(caption, width, right, callback)
	local button = text("TextButton", {
		ZIndex = 4,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -right, 0, 8),
		Size = UDim2.fromOffset(width, 24),
		BackgroundTransparency = 0,
		BackgroundColor3 = PALETTE.control,
		AutoButtonColor = false,
		Text = caption,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = library.main,
	})
	corner(button)
	hover(button, stroke(button, PALETTE.controlStroke))
	button.Activated:Connect(callback)
	return button
end

local function dress()
	local main = library.main
	library.top.Size = UDim2.new(1, 0, 0, HEADER)
	library.titleLabel.Position = UDim2.fromOffset(14, 9)
	library.titleLabel.Size = UDim2.new(1, -250, 0, 21)
	for _, child in ipairs(main:GetChildren()) do
		if child:IsA("Frame") and child.Position.Y.Offset == 24 then
			child.Position = UDim2.fromOffset(0, HEADER) -- the accent line under XHlib's title
		end
	end

	local area = library:Create("Frame", {
		Position = UDim2.fromOffset(SIDEBAR, HEADER - 52),
		Size = UDim2.new(1, -SIDEBAR, 1, 52 - HEADER),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = main,
	})
	library.columnHolder.Parent = area
	library:Create("Frame", {
		Position = UDim2.fromOffset(SIDEBAR - 1, HEADER + 1),
		Size = UDim2.new(0, 1, 1, -HEADER - 1),
		BackgroundColor3 = PALETTE.stroke,
		BorderSizePixel = 0,
		Parent = main,
	})
	library.tabHighlight.ZIndex = 2
	library.tabHighlight.BackgroundTransparency = 0.85
	corner(library.tabHighlight, 4)

	local player = game:GetService("Players").LocalPlayer
	local head = library:Create("ImageLabel", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -10),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = PALETTE.control,
		BorderSizePixel = 0,
		Image = "rbxthumb://type=AvatarHeadShot&id=" .. player.UserId .. "&w=48&h=48",
		Parent = main,
	})
	corner(head, 17)
	for index, name in ipairs({player.DisplayName, "@" .. player.Name}) do
		text("TextLabel", {
			Position = UDim2.new(0, 52, 1, index == 1 and -44 or -27),
			Size = UDim2.fromOffset(SIDEBAR - 58, 16),
			Text = name,
			TextSize = index == 1 and 15 or 13,
			TextColor3 = index == 1 and PALETTE.text or PALETTE.textMuted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = main,
		})
	end

	headerButton("X", 24, 8, function()
		library:SetOpen(false)
		library:SendNotification(3, "Press " .. library.options["UI Toggle"].key .. " to open the menu again")
	end)
	headerButton("Run a command", 130, 40, function()
		library:OpenCommandBar()
	end)

	library:RefreshTabBar()
	library:UpdateWindowLayout(library.currentTab)
end

-- Init calls PlayIntro once everything is built, before the window is first shown.
local playIntro = library.PlayIntro
function library:PlayIntro()
	local ok, err = pcall(dress)
	if not ok then
		warn("[xanhub] Admin layout failed: " .. tostring(err))
	end
	playIntro(self)
end

local init = library.Init
function library:Init()
	if not commandsGallery then
		commandsGallery = self:AddTab("Commands", 99):AddColumn():AddSection("Commands"):AddGallery({
			list = true,
			height = 390,
			noun = "commands",
			callback = function(item)
				library:OpenCommandBar(item.id .. " ")
			end,
		})
		refreshCommands()
	end
	return init(self)
end
library.Initialize, library.Start = library.Init, library.Init

return library
