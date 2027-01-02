-- xanhub | Balthazar | Release 1.1.0
-- Menu base: SHA256 ED9226D6F0E37346DD58D9D046C4FE6C97BBB1BFC403F94A01D293A569F96E28 (unchanged)
-- Loading the menu base unloads the previous instance, which switches every
-- toggle off and saves that. Snapshot the settings first so a re-run keeps them.
if getgenv and type(getgenv().BalthazarSaved) == "table" then getgenv().BalthazarSavedBeforeLoad = table.clone(getgenv().BalthazarSaved) end
local library = (function()
--[[
    xanhub UI Library
    Rebuilt from the legacy uwuware 2.x interface.

    Module index (for maintainers):
      Services/env setup ............... lines ~15-95
      Core library table + theme ....... lines ~52-380
      SafeTween + Create helpers ....... lines ~117-600
      Tab/column/section builders ...... lines ~600-1200
      Control types (toggle/slider/...)  lines ~1200-2800
      Settings tab + config I/O ........ lines ~2800-3400
      Init/Unload + notifications ...... lines ~3400-3745

    Goals:
    - executor-compatible GUI parenting
    - no legacy GuiObject tween errors
    - safe callback and connection handling
    - complete unload support
    - optional filesystem/config support
    - dark theme with electric-blue accents
]]

--LIBRARY START
	-- Services and executor environment
	local env = (type(getgenv) == "function" and getgenv()) or _G
	local runService = game:GetService("RunService")
	local textService = game:GetService("TextService")
	local inputService = game:GetService("UserInputService")
	local tweenService = game:GetService("TweenService")
	local playersService = game:GetService("Players")
	local httpService = game:GetService("HttpService")

	-- Keep the old service globals for compatibility with older scripts.
	env.runService = runService
	env.textService = textService
	env.inputService = inputService
	env.tweenService = tweenService

	local previousLibrary = env.xanhub
	if type(previousLibrary) ~= "table" and type(env.library) == "table" and env.library.__xanhub then
		previousLibrary = env.library
	end
	if type(previousLibrary) == "table" and type(previousLibrary.Unload) == "function" then
		pcall(function()
			previousLibrary:Unload()
		end)
	end

	local DEFAULT_ACCENT = Color3.fromRGB(0, 170, 255)
	local PALETTE = {
		accent = DEFAULT_ACCENT,
		background = Color3.fromRGB(10, 12, 17),
		surface = Color3.fromRGB(15, 18, 25),
		surfaceRaised = Color3.fromRGB(21, 25, 34),
		control = Color3.fromRGB(35, 40, 52),
		controlHover = Color3.fromRGB(43, 49, 64),
		text = Color3.fromRGB(245, 247, 255),
		textMuted = Color3.fromRGB(170, 180, 198),
		border = Color3.fromRGB(4, 6, 10),
	}
	local library = {
		__xanhub = true,
		brand = "xanhub",
		version = "3.2.1",
		design = "xanhub",
		tabs = {},
		draggable = true,
		flags = {},
		title = "xanhub",
		open = false,
		mousestate = inputService.MouseIconEnabled,
		popup = nil,
		instances = {},
		connections = {},
		options = {},
		notifications = {},
		cleaners = {},
		tabSize = 0,
		theme = {},
		brandLabels = {},
		foldername = "xanhub_configs",
		fileext = ".xan",
		defaultAccent = DEFAULT_ACCENT,
		palette = PALETTE,
		windowHeight = 600,
		minimumWindowWidth = 494,
		minimumColumnWidth = 220,
		preferredColumnWidth = 285,
		columnGap = 8,
		userScale = 1,
		autoScale = 1,
	}

	-- Seed theme flags before any controls initialize. Older versions left the
	-- accent nil until the Settings tab loaded, which could create white or
	-- partially styled controls on the first frame.
	library.flags["Menu Accent Color"] = DEFAULT_ACCENT
	library.flags["UI Background"] = "None"
	library.flags["Menu Background Color"] = Color3.new(0, 0, 0)
	library.flags["Menu Background Color Transparency"] = 1

	env.xanhub = library
	env.library = library
	env.uwuware = nil

	library.capabilities = {
		filesystem = type(isfolder) == "function" and type(makefolder) == "function" and type(listfiles) == "function" and type(readfile) == "function" and type(writefile) == "function",
		deletefile = type(isfile) == "function" and type(delfile) == "function",
		gethui = type(gethui) == "function" or type(get_hidden_gui) == "function" or type(gethiddengui) == "function",
	}

	--Locals
	local dragging, dragInput, dragStart, startPos, dragObject

	local blacklistedKeys = { --add or remove keys if you find the need to
		Enum.KeyCode.Unknown,Enum.KeyCode.W,Enum.KeyCode.A,Enum.KeyCode.S,Enum.KeyCode.D,Enum.KeyCode.Slash,Enum.KeyCode.Tab,Enum.KeyCode.Escape
	}
	local whitelistedMouseinputs = { --add or remove mouse inputs if you find the need to
		Enum.UserInputType.MouseButton1,Enum.UserInputType.MouseButton2,Enum.UserInputType.MouseButton3
	}

	--Functions
	-- Some executors incorrectly reject GUI tweens. Direct property updates are
	-- therefore the safe default; callers can opt into tweens when supported.
	library.enableTweens = false
	function library:SafeTween(object, tweenInfo, properties)
		if not object or type(properties) ~= "table" then
			return nil
		end

		if self.enableTweens and typeof(object) == "Instance" and object.Parent then
			local success, tween = pcall(function()
				return tweenService:Create(object, tweenInfo or TweenInfo.new(0), properties)
			end)
			if success and tween then
				local played = pcall(function()
					tween:Play()
				end)
				if played then
					return tween
				end
			end
		end

		for property, value in next, properties do
			pcall(function()
				object[property] = value
			end)
		end
		return nil
	end

	function library.round(num, bracket)
		if typeof(num) == "Vector2" then
			return Vector2.new(library.round(num.X), library.round(num.Y))
		elseif typeof(num) == "Vector3" then
			return Vector3.new(library.round(num.X), library.round(num.Y), library.round(num.Z))
		elseif typeof(num) == "Color3" then
			return library.round(num.R * 255), library.round(num.G * 255), library.round(num.B * 255)
		end

		num = tonumber(num) or 0
		bracket = tonumber(bracket) or 1
		if bracket == 0 then
			return num
		end
		return math.floor((num / bracket) + 0.5) * bracket
	end

	local function escapeRichText(value)
		return tostring(value or "")
			:gsub("&", "&amp;")
			:gsub("<", "&lt;")
			:gsub(">", "&gt;")
			:gsub('"', "&quot;")
			:gsub("'", "&apos;")
	end

	function library:FormatBrand(value)
		local textValue = tostring(value or self.title or self.brand)
		local lowerValue = string.lower(textValue)
		local first, last = string.find(lowerValue, "xanhub", 1, true)
		if not first then
			return escapeRichText(textValue)
		end

		local accent = self.flags["Menu Accent Color"] or self.defaultAccent or DEFAULT_ACCENT
		local r, g, b = self.round(accent)
		local before = escapeRichText(string.sub(textValue, 1, first - 1))
		local after = escapeRichText(string.sub(textValue, last + 1))
		return before
			.. string.format('<font color="rgb(%d,%d,%d)">xan</font>', r, g, b)
			.. '<font color="rgb(255,255,255)">hub</font>'
			.. after
	end

	function library:FormatTitle(value)
		local titleValue = tostring(value or self.title or self.brand)
		if titleValue == "" then
			titleValue = self.brand
		end
		if not string.find(string.lower(titleValue), "xanhub", 1, true) then
			titleValue = self.brand .. "  |  " .. titleValue
		end
		return self:FormatBrand(titleValue)
	end

	function library:RegisterBrandLabel(label, value, formatAsTitle)
		if typeof(label) ~= "Instance" then
			return label
		end
		table.insert(self.brandLabels, {
			label = label,
			value = tostring(value or self.brand),
			formatAsTitle = formatAsTitle == true,
		})
		pcall(function()
			label.RichText = true
			label.Text = formatAsTitle and self:FormatTitle(value) or self:FormatBrand(value)
		end)
		return label
	end

	function library:RefreshBranding()
		for index = #self.brandLabels, 1, -1 do
			local entry = self.brandLabels[index]
			local label = entry and entry.label
			if typeof(label) ~= "Instance" or label.Parent == nil then
				table.remove(self.brandLabels, index)
			else
				pcall(function()
					label.Text = entry.formatAsTitle and self:FormatTitle(entry.value) or self:FormatBrand(entry.value)
				end)
			end
		end
	end

	function library:AddThemeObject(object)
		if typeof(object) == "Instance" then
			table.insert(self.theme, object)
		end
		return object
	end

	function library:SetAccent(color)
		if typeof(color) ~= "Color3" then
			return false
		end
		self.flags["Menu Accent Color"] = color
		if self.currentTab and self.currentTab.button then
			pcall(function()
				self.currentTab.button.TextColor3 = color
			end)
		end
		for index = #self.theme, 1, -1 do
			local object = self.theme[index]
			if typeof(object) ~= "Instance" or object.Parent == nil then
				table.remove(self.theme, index)
			else
				pcall(function()
					if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
						object.TextColor3 = color
					elseif object:IsA("ImageLabel") or object:IsA("ImageButton") then
						object.ImageColor3 = color
					else
						object.BackgroundColor3 = color
					end
				end)
			end
		end
		self:RefreshBranding()
		return true
	end

	function library:SetTitle(value)
		self.title = tostring(value or self.brand)
		if self.titleLabel then
			for _, entry in ipairs(self.brandLabels) do
				if entry.label == self.titleLabel then
					entry.value = self.title
					break
				end
			end
			pcall(function()
				self.titleLabel.Text = self:FormatTitle(self.title)
			end)
		end
		return self.title
	end

	function library:Invoke(callback, ...)
		if type(callback) ~= "function" then
			return false, "callback is not a function"
		end
		local arguments = table.pack(...)
		local ok, result = pcall(function()
			return callback(table.unpack(arguments, 1, arguments.n))
		end)
		if not ok then
			warn("[xanhub] Callback error: " .. tostring(result))
		end
		return ok, result
	end

	function library:Create(class, properties)
		properties = properties or {}
		if not class or self.unloaded then
			return nil
		end

		local isDrawing = class == "Square" or class == "Line" or class == "Text" or class == "Quad" or class == "Circle" or class == "Triangle"
		if isDrawing and (typeof(Drawing) ~= "table" or type(Drawing.new) ~= "function") then
			return nil
		end

		local success, inst = pcall(function()
			return (isDrawing and Drawing or Instance).new(class)
		end)
		if not success or not inst then
			warn("[xanhub] Unable to create " .. tostring(class) .. ": " .. tostring(inst))
			return nil
		end

		local parent = properties.Parent
		for property, value in next, properties do
			if property ~= "Parent" then
				local propertySuccess, propertyError = pcall(function()
					inst[property] = value
				end)
				if not propertySuccess then
					warn("[xanhub] Skipped unsupported property " .. tostring(property) .. " on " .. tostring(class) .. ": " .. tostring(propertyError))
				end
			end
		end
		if parent ~= nil then
			local parentSuccess, parentError = pcall(function()
				inst.Parent = parent
			end)
			if not parentSuccess then
				warn("[xanhub] Failed to parent " .. tostring(class) .. ": " .. tostring(parentError))
			end
		end

		table.insert(self.instances, {object = inst, method = isDrawing})
		return inst
	end

	function library:AddConnection(signal, name, callback)
		callback = type(name) == "function" and name or callback
		if not signal or type(callback) ~= "function" then
			return nil
		end

		local success, connection = pcall(function()
			return signal:Connect(callback)
		end)
		if not success then
			warn("[xanhub] Failed to connect signal: " .. tostring(connection))
			return nil
		end

		if type(name) == "string" then
			if self.connections[name] then
				pcall(function() self.connections[name]:Disconnect() end)
			end
			self.connections[name] = connection
		else
			table.insert(self.connections, connection)
		end
		return connection
	end

	function library:AddCleanup(callback)
		if type(callback) ~= "function" then
			return nil
		end
		table.insert(self.cleaners, callback)
		return callback
	end

	function library:RemoveCleanup(callback)
		local index = table.find(self.cleaners, callback)
		if index then
			table.remove(self.cleaners, index)
			return true
		end
		return false
	end

	function library:SetTweening(enabled)
		self.enableTweens = enabled == true
		return self.enableTweens
	end

	function library:GetAccent()
		return self.flags["Menu Accent Color"] or self.defaultAccent
	end

	function library:Unload()
		if self.unloaded then
			return false
		end
		self.unloaded = true
		self.open = false
		dragging = false
		dragInput = nil
		dragObject = nil

		pcall(function()
			inputService.MouseIconEnabled = self.mousestate
		end)

		-- Give enabled features a chance to clean themselves up.
		for _, option in next, self.options do
			if option.type == "toggle" and option.state and option.SetState then
				pcall(function()
					option:SetState(false)
				end)
			end
		end

		-- Run custom cleanup handlers in reverse registration order. Menu code can
		-- register feature cleanup with library:AddCleanup(function() ... end).
		for index = #self.cleaners, 1, -1 do
			local cleaner = self.cleaners[index]
			self.cleaners[index] = nil
			if type(cleaner) == "function" then
				local ok, err = pcall(cleaner)
				if not ok then
					warn("[xanhub] Cleanup error: " .. tostring(err))
				end
			end
		end

		for key, connection in next, self.connections do
			pcall(function()
				connection:Disconnect()
			end)
			self.connections[key] = nil
		end

		for index = #self.instances, 1, -1 do
			local item = self.instances[index]
			if item and item.object then
				pcall(function()
					if item.method then
						item.object:Remove()
					else
						item.object:Destroy()
					end
				end)
			end
			self.instances[index] = nil
		end

		self.notifications = {}
		self.brandLabels = {}
		self.popup = nil
		self.slider = nil
		self.warning = nil

		if self.base then
			pcall(function()
				self.base:Destroy()
			end)
		end
		self.base = nil
		self.main = nil
		self.uiScale = nil
		self.top = nil
		self.currentTab = nil
		self.initialized = false
		self.hasInit = false
		self.ready = false

		if env.xanhub == self then
			env.xanhub = nil
		end
		if env.library == self then
			env.library = nil
		end
		if env.uwuware == self then
			env.uwuware = nil
		end
		return true
	end

	library.Destroy = library.Unload

	function library:GetConfigs()
		if not self.capabilities.filesystem then
			return {}
		end

		local ok, result = pcall(function()
			if not isfolder(self.foldername) then
				makefolder(self.foldername)
			end
			local files = {}
			for _, path in next, listfiles(self.foldername) do
				if path:sub(-#self.fileext) == self.fileext then
					local name = path:gsub("\\", "/"):match("([^/]+)$") or path
					name = name:sub(1, #name - #self.fileext)
					if name ~= "" and name ~= "autoload" then
						table.insert(files, name)
					end
				end
			end
			table.sort(files)
			return files
		end)
		return ok and result or {}
	end

	function library:NormalizeConfigName(name)
		return tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[^%w%-%_ ]", ""):sub(1, 64)
	end

	function library:ResolveConfigName(name)
		name = self:NormalizeConfigName(name)
		if name ~= "" then
			return name
		end

		local listOption = self.options["Config List"]
		if listOption and type(listOption.value) == "string" and listOption.value ~= "" then
			return self:NormalizeConfigName(listOption.value)
		end

		local flagged = self.flags["Config List"]
		if type(flagged) == "string" and flagged ~= "" then
			return self:NormalizeConfigName(flagged)
		end

		local typed = self.flags["Config Name"]
		if type(typed) == "string" and typed ~= "" then
			return self:NormalizeConfigName(typed)
		end

		local configs = self:GetConfigs()
		return configs[1] or ""
	end

	function library:RefreshConfigList(selectName)
		local configOption = self.options["Config List"]
		if not configOption then
			return self:GetConfigs()
		end

		local configs = self:GetConfigs()
		for _, config in ipairs(configs) do
			if not table.find(configOption.values, config) then
				configOption:AddValue(config)
			end
		end
		for index = #configOption.values, 1, -1 do
			local existing = configOption.values[index]
			if not table.find(configs, existing) then
				configOption:RemoveValue(existing)
			end
		end

		selectName = self:NormalizeConfigName(selectName)
		if selectName ~= "" and table.find(configs, selectName) then
			configOption:SetValue(selectName, true)
		elseif type(configOption.value) == "string" and configOption.value ~= "" and table.find(configs, configOption.value) then
			configOption:SetValue(configOption.value, true)
		elseif configs[1] then
			configOption:SetValue(configs[1], true)
		end

		return configs
	end

	-- Place-scoped autoload: only applies when PlaceId matches the saved game.
	function library:GetAutoloadPath(placeId)
		placeId = tonumber(placeId) or game.PlaceId
		return self.foldername .. "/autoload_" .. tostring(placeId) .. ".txt"
	end

	function library:GetAutoloadConfig(placeId)
		if not self.capabilities.filesystem then
			return nil
		end

		placeId = tonumber(placeId) or game.PlaceId
		local path = self:GetAutoloadPath(placeId)
		local ok, name = pcall(function()
			if not isfile(path) then
				return nil
			end
			local contents = tostring(readfile(path))
			local trimmed = contents:match("^%s*(.-)%s*$") or ""
			trimmed = self:NormalizeConfigName(trimmed)
			return trimmed ~= "" and trimmed or nil
		end)
		return ok and name or nil
	end

	function library:SetAutoloadConfig(config, placeId)
		if not self.capabilities.filesystem then
			return false, "filesystem unavailable"
		end

		config = self:NormalizeConfigName(config)
		if config == "" then
			return false, "invalid config name"
		end
		if not table.find(self:GetConfigs(), config) then
			return false, "config does not exist"
		end

		placeId = tonumber(placeId) or game.PlaceId
		local path = self:GetAutoloadPath(placeId)
		local ok, err = pcall(function()
			if not isfolder(self.foldername) then
				makefolder(self.foldername)
			end
			-- Store name only; path already encodes PlaceId so other games never load it.
			writefile(path, config)
		end)
		if ok then
			self:UpdateAutoloadLabel()
		end
		return ok, err
	end

	function library:ClearAutoloadConfig(placeId)
		if not self.capabilities.filesystem then
			return false
		end

		placeId = tonumber(placeId) or game.PlaceId
		local path = self:GetAutoloadPath(placeId)
		local ok = pcall(function()
			if isfile(path) then
				if self.capabilities.deletefile and type(delfile) == "function" then
					delfile(path)
				else
					writefile(path, "")
				end
			end
		end)
		if ok then
			self:UpdateAutoloadLabel()
		end
		return ok
	end

	function library:UpdateAutoloadLabel()
		if not self.autoloadStatus then
			return
		end

		local name = self:GetAutoloadConfig()
		local place = tostring(game.PlaceId)
		if name then
			self.autoloadStatus.Text = "Auto load (place " .. place .. "): " .. name
		else
			self.autoloadStatus.Text = "Auto load: none for this place"
		end
	end

	function library:TryAutoloadConfig()
		if not self.capabilities.filesystem then
			return false, "filesystem unavailable"
		end
		local name = self:GetAutoloadConfig()
		if not name then
			return false, "no autoload for this place"
		end
		local ok, result = self:LoadConfig(name)
		if ok then
			self:RefreshConfigList(name)
			pcall(function()
				self:SendNotification(2, "Autoloaded '" .. name .. "' for place " .. tostring(game.PlaceId))
			end)
		end
		return ok, result
	end

	local function configToggleEnabled(saved)
		if saved == nil then
			return nil
		end
		if saved == true or saved == 1 or saved == "1" then
			return true
		end
		if saved == false or saved == 0 or saved == "0" then
			return false
		end
		return nil
	end

	function library:ApplyConfigData(configData)
		if type(configData) ~= "table" then
			return false, "invalid config data"
		end

		local applied = 0
		for _, option in pairs(self.options) do
			if option.hasInit and option.type ~= "button" and option.flag and not option.skipflag then
				local saved = configData[option.flag]
				local ok = pcall(function()
					if option.type == "toggle" then
						local enabled = configToggleEnabled(saved)
						if enabled ~= nil then
							option:SetState(enabled)
							applied += 1
						end
					elseif option.type == "color" and saved ~= nil then
						option:SetColor(saved)
						local transparency = configData[option.flag .. " Transparency"]
						if option.trans and transparency ~= nil then
							option:SetTrans(transparency)
						end
						applied += 1
					elseif option.type == "bind" and saved ~= nil then
						option:SetKey(saved)
						applied += 1
					elseif saved ~= nil and option.SetValue then
						option:SetValue(saved)
						applied += 1
					elseif saved ~= nil then
						self.flags[option.flag] = saved
						applied += 1
					end
				end)
				if not ok then
					self.flags[option.flag] = saved
				end
			end
		end

		return applied > 0, applied
	end

	function library:CreateConfig(config)
		if not self.capabilities.filesystem then return false, "filesystem unavailable" end
		config = self:NormalizeConfigName(config)
		if config == "" then return false, "invalid config name" end
		local ok, err = pcall(function()
			if not isfolder(self.foldername) then makefolder(self.foldername) end
			writefile(self.foldername .. "/" .. config .. self.fileext, "{}")
		end)
		if ok then
			self:RefreshConfigList(config)
		end
		return ok, err
	end

	function library:DeleteConfig(config)
		if not self.capabilities.deletefile then return false, "deletefile unavailable" end
		config = self:NormalizeConfigName(config)
		if config == "" then return false, "invalid config name" end
		local path = self.foldername .. "/" .. config .. self.fileext
		local ok, err = pcall(function()
			if isfile(path) then delfile(path) end
		end)
		if ok then
			local autoload = self:GetAutoloadConfig()
			if autoload == config then
				self:ClearAutoloadConfig()
				self:UpdateAutoloadLabel()
			end
			self:RefreshConfigList()
		end
		return ok, err
	end

	function library:LoadConfig(config)
		if not self.capabilities.filesystem then
			return false, "filesystem unavailable"
		end

		config = self:ResolveConfigName(config)
		if config == "" then
			return false, "no config selected"
		end
		if not table.find(self:GetConfigs(), config) then
			return false, "config not found"
		end

		local ok, configData = pcall(function()
			return httpService:JSONDecode(readfile(self.foldername .. "/" .. config .. self.fileext))
		end)
		if not ok or type(configData) ~= "table" then
			return false, "config file is invalid"
		end

		local applied, count = self:ApplyConfigData(configData)
		if not applied then
			return false, "config is empty or incompatible"
		end

		self:RefreshConfigList(config)
		return true, count
	end

	function library:SaveConfig(config)
		if not self.capabilities.filesystem then return false, "filesystem unavailable" end
		config = self:ResolveConfigName(config)
		if config == "" then return false, "no config selected" end

		local Config = {}
		for _, option in pairs(self.options) do
			if option.type ~= "button" and option.flag and not option.skipflag then
				if option.type == "toggle" then
					Config[option.flag] = option.state and 1 or 0
				elseif option.type == "color" then
					Config[option.flag] = {option.color.r, option.color.g, option.color.b}
					if option.trans then Config[option.flag .. " Transparency"] = option.trans end
				elseif option.type == "bind" then
					if option.key ~= "none" then Config[option.flag] = option.key end
				else
					Config[option.flag] = option.value
				end
			end
		end

		local ok, err = pcall(function()
			if not isfolder(self.foldername) then makefolder(self.foldername) end
			writefile(self.foldername .. "/" .. config .. self.fileext, httpService:JSONEncode(Config))
		end)
		if ok then
			self:RefreshConfigList(config)
		end
		return ok, err
	end

	library.createLabel = function(option, parent)
		option.main = library:Create("TextLabel", {
			LayoutOrder = option.position,
			Position = UDim2.new(0, 6, 0, 0),
			Size = UDim2.new(1, -12, 0, 24),
			BackgroundTransparency = 1,
			TextSize = 15,
			Font = Enum.Font.Code,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			Parent = parent
		})

		local function reflow()
			if not option.main or not option.main.Parent then return end
			local width = math.max(80, option.main.AbsoluteSize.X)
			local bounds = textService:GetTextSize(option.main.Text, 15, Enum.Font.Code, Vector2.new(width, 9e9))
			option.main.Size = UDim2.new(1, -12, 0, math.max(20, bounds.Y + 6))
		end

		setmetatable(option, {__newindex = function(t, i, v)
			if i == "Text" then
				option.main.Text = tostring(v)
				task.defer(reflow)
			else
				rawset(t, i, v)
			end
		end})

		library:AddConnection(option.main:GetPropertyChangedSignal("AbsoluteSize"), function()
			task.defer(reflow)
		end)
		option.Text = option.text
		task.defer(reflow)
	end

	library.createDivider = function(option, parent)
		option.main = library:Create("Frame", {
			LayoutOrder = option.position,
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			Parent = parent
		})

		library:Create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			Size = UDim2.new(1, -24, 0, 1),
			BackgroundColor3 = Color3.fromRGB(44, 50, 65),
			BorderColor3 = Color3.new(),
			Parent = option.main
		})

		option.title = library:Create("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			BackgroundColor3 = Color3.fromRGB(18, 21, 28),
			BorderSizePixel = 0,
			TextColor3 =  Color3.new(1, 1, 1),
			TextSize = 15,
			Font = Enum.Font.Code,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = option.main
		})

		setmetatable(option, {__newindex = function(t, i, v)
			if i == "Text" then
				if v then
					option.title.Text = tostring(v)
					option.title.Size = UDim2.new(0, textService:GetTextSize(option.title.Text, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X + 12, 0, 20)
					option.main.Size = UDim2.new(1, 0, 0, 18)
				else
					option.title.Text = ""
					option.title.Size = UDim2.new()
					option.main.Size = UDim2.new(1, 0, 0, 6)
				end
			end
		end})
		option.Text = option.text
	end

	library.createToggle = function(option, parent)
		option.hasInit = true

		option.main = library:Create("Frame", {
			LayoutOrder = option.position,
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			Parent = parent
		})

		local tickbox
		local tickboxOverlay
		if option.style then
			tickbox = library:Create("ImageLabel", {
				Position = UDim2.new(0, 6, 0, 4),
				Size = UDim2.new(0, 12, 0, 12),
				BackgroundTransparency = 1,
				Image = "rbxassetid://3570695787",
				ImageColor3 = Color3.new(),
				Parent = option.main
			})

			library:Create("ImageLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(1, -2, 1, -2),
				BackgroundTransparency = 1,
				Image = "rbxassetid://3570695787",
				ImageColor3 = Color3.fromRGB(44, 50, 65),
				Parent = tickbox
			})

			library:Create("ImageLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(1, -6, 1, -6),
				BackgroundTransparency = 1,
				Image = "rbxassetid://3570695787",
				ImageColor3 = Color3.fromRGB(24, 28, 37),
				Parent = tickbox
			})

			tickboxOverlay = library:Create("ImageLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(1, -6, 1, -6),
				BackgroundTransparency = 1,
				Image = "rbxassetid://3570695787",
				ImageColor3 = library.flags["Menu Accent Color"],
				Visible = option.state,
				Parent = tickbox
			})

			library:Create("ImageLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://5941353943",
				ImageTransparency = 0.6,
				Parent = tickbox
			})

			library:AddThemeObject(tickboxOverlay)
		else
			tickbox = library:Create("Frame", {
				Position = UDim2.new(0, 6, 0, 4),
				Size = UDim2.new(0, 12, 0, 12),
				BackgroundColor3 = library.flags["Menu Accent Color"],
				BorderColor3 = Color3.new(),
				Parent = option.main
			})

			tickboxOverlay = library:Create("ImageLabel", {
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = option.state and 1 or 0,
				BackgroundColor3 = Color3.fromRGB(30, 35, 46),
				BorderColor3 = Color3.new(),
				Image = "rbxassetid://4155801252",
				ImageTransparency = 0.6,
				ImageColor3 = Color3.new(),
				Parent = tickbox
			})

			library:Create("ImageLabel", {
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2592362371",
				ImageColor3 = Color3.fromRGB(44, 50, 65),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(2, 2, 62, 62),
				Parent = tickbox
			})

			library:Create("ImageLabel", {
				Size = UDim2.new(1, -2, 1, -2),
				Position = UDim2.new(0, 1, 0, 1),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2592362371",
				ImageColor3 = Color3.new(),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(2, 2, 62, 62),
				Parent = tickbox
			})

			library:AddThemeObject(tickbox)
		end

		option.interest = library:Create("Frame", {
			Position = UDim2.new(0, 0, 0, 0),
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			Parent = option.main
		})

		option.title = library:Create("TextLabel", {
			Position = UDim2.new(0, 24, 0, 0),
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = option.text,
			TextColor3 =  option.state and Color3.fromRGB(210, 210, 210) or Color3.fromRGB(180, 180, 180),
			TextSize = 15,
			Font = Enum.Font.Code,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = option.interest
		})

		option.interest.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				option:SetState(not option.state)
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					if option.style then
						tickbox.ImageColor3 = library.flags["Menu Accent Color"]
					else
						tickbox.BorderColor3 = library.flags["Menu Accent Color"]
						tickboxOverlay.BorderColor3 = library.flags["Menu Accent Color"]
					end
				end
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
		end)

		option.interest.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		option.interest.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.style then
					tickbox.ImageColor3 = Color3.new()
				else
					tickbox.BorderColor3 = Color3.new()
					tickboxOverlay.BorderColor3 = Color3.new()
				end
				library.tooltip.Position = UDim2.new(2)
			end
		end)

		function option:SetState(state, nocallback)
			state = typeof(state) == "boolean" and state
			state = state or false
			library.flags[self.flag] = state
			self.state = state
			option.title.TextColor3 = state and Color3.fromRGB(210, 210, 210) or Color3.fromRGB(160, 160, 160)
			if option.style then
				tickboxOverlay.Visible = state
			else
				tickboxOverlay.BackgroundTransparency = state and 1 or 0
			end
			if not nocallback then
				library:Invoke(self.callback, state)
			end
		end

		if option.state ~= nil then
			task.defer(function()
				if library and not library.unloaded then
					library:Invoke(option.callback, option.state)
				end
			end)
		end

		setmetatable(option, {__newindex = function(t, i, v)
			if i == "Text" then
				option.title.Text = tostring(v)
			end
		end})
	end

	library.createButton = function(option, parent)
		option.hasInit = true

		option.main = library:Create("Frame", {
			LayoutOrder = option.position,
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundTransparency = 1,
			Parent = parent
		})

		option.title = library:Create("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -5),
			Size = UDim2.new(1, -12, 0, 20),
			BackgroundColor3 = Color3.fromRGB(30, 35, 46),
			BorderColor3 = Color3.new(),
			Text = option.text,
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 15,
			Font = Enum.Font.Code,
			Parent = option.main
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.title
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.title
		})

		library:Create("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(180, 180, 180)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(253, 253, 253)),
			}),
			Rotation = -90,
			Parent = option.title
		})

		option.title.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				library:Invoke(option.callback)
				if library and not library.unloaded then
					library.flags[option.flag] = true
				end
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					option.title.BorderColor3 = library.flags["Menu Accent Color"]
				end
			end
		end)

		option.title.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		option.title.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				option.title.BorderColor3 = Color3.new()
				library.tooltip.Position = UDim2.new(2)
			end
		end)
	end

	library.createBind = function(option, parent)
		option.hasInit = true

		local binding
		local holding
		local Loop

		if option.sub then
			option.main = option:getMain()
		else
			option.main = option.main or library:Create("Frame", {
				LayoutOrder = option.position,
				Size = UDim2.new(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Parent = parent
			})

			library:Create("TextLabel", {
				Position = UDim2.new(0, 6, 0, 0),
				Size = UDim2.new(1, -12, 1, 0),
				BackgroundTransparency = 1,
				Text = option.text,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextColor3 = Color3.fromRGB(210, 210, 210),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = option.main
			})
		end

		local bindinput = library:Create(option.sub and "TextButton" or "TextLabel", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -6 - (option.subpos or 0), 0, option.sub and 2 or 3),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = Color3.fromRGB(18, 21, 28),
			BorderSizePixel = 0,
			TextSize = 15,
			Font = Enum.Font.Code,
			TextColor3 = Color3.fromRGB(160, 160, 160),
			TextXAlignment = Enum.TextXAlignment.Right,
			Parent = option.main
		})

		if option.sub then
			bindinput.AutoButtonColor = false
		end

		local interest = option.sub and bindinput or option.main
		local inContact
		interest.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				binding = true
				bindinput.Text = "[...]"
				bindinput.Size = UDim2.new(0, textService:GetTextSize(bindinput.Text, 16, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 16)
				bindinput.TextColor3 = library.flags["Menu Accent Color"]
			end
		end)

		library:AddConnection(inputService.InputBegan, function(input)
			if inputService:GetFocusedTextBox() then return end
			if binding then
				local key = (table.find(whitelistedMouseinputs, input.UserInputType) and not option.nomouse) and input.UserInputType
				option:SetKey(key or (not table.find(blacklistedKeys, input.KeyCode)) and input.KeyCode)
			else
				if (input.KeyCode.Name == option.key or input.UserInputType.Name == option.key) and not binding then
					if option.mode == "toggle" then
						library.flags[option.flag] = not library.flags[option.flag]
						library:Invoke(option.callback, library.flags[option.flag], 0)
					else
						library.flags[option.flag] = true
						if Loop then
							Loop:Disconnect()
							Loop = nil
						end
						library:Invoke(option.callback, true, 0)
						Loop = library:AddConnection(runService.RenderStepped, function(step)
							if not inputService:GetFocusedTextBox() then
								library:Invoke(option.callback, nil, step)
							end
						end)
					end
				end
			end
		end)

		library:AddConnection(inputService.InputEnded, function(input)
			if option.key ~= "none" then
				if input.KeyCode.Name == option.key or input.UserInputType.Name == option.key then
					if Loop then
						Loop:Disconnect()
						Loop = nil
						library.flags[option.flag] = false
						library:Invoke(option.callback, false, 0)
					end
				end
			end
		end)

		function option:SetKey(key)
			binding = false
			bindinput.TextColor3 = Color3.fromRGB(160, 160, 160)
			if Loop then
				Loop:Disconnect()
				Loop = nil
				library.flags[option.flag] = false
				library:Invoke(option.callback, false, 0)
			end
			self.key = (key and key.Name) or key or self.key
			if self.key == "Backspace" then
				self.key = "none"
				bindinput.Text = "[NONE]"
			else
				local a = self.key
				if self.key:match"Mouse" then
					a = self.key:gsub("Button", ""):gsub("Mouse", "M")
				elseif self.key:match"Shift" or self.key:match"Alt" or self.key:match"Control" then
					a = self.key:gsub("Left", "L"):gsub("Right", "R")
				end
				bindinput.Text = "[" .. a:gsub("Control", "CTRL"):upper() .. "]"
			end
			bindinput.Size = UDim2.new(0, textService:GetTextSize(bindinput.Text, 16, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 16)
		end
		option:SetKey()
	end

	local function setSliderFill(option, value)
		local minimum = tonumber(option.min) or 0
		local maximum = tonumber(option.max) or minimum + 1
		if maximum <= minimum then
			maximum = minimum + 1
		end
		local range = maximum - minimum
		local valueAlpha = math.clamp((value - minimum) / range, 0, 1)
		local zeroAlpha
		if minimum >= 0 then
			zeroAlpha = 0
		elseif maximum <= 0 then
			zeroAlpha = 1
		else
			zeroAlpha = math.clamp((0 - minimum) / range, 0, 1)
		end
		local left = math.min(valueAlpha, zeroAlpha)
		local width = math.abs(valueAlpha - zeroAlpha)
		library:SafeTween(option.fill, TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.new(left, 0, 0, 0),
			Size = UDim2.new(width, 0, 1, 0),
		})
	end

	library.createSlider = function(option, parent)
		option.hasInit = true

		if option.sub then
			option.main = option:getMain()
			option.main.Size = UDim2.new(1, 0, 0, 42)
		else
			option.main = library:Create("Frame", {
				LayoutOrder = option.position,
				Size = UDim2.new(1, 0, 0, option.textpos and 24 or 40),
				BackgroundTransparency = 1,
				Parent = parent
			})
		end

		option.slider = library:Create("Frame", {
			Position = UDim2.new(0, 6, 0, (option.sub and 22 or option.textpos and 4 or 20)),
			Size = UDim2.new(1, -12, 0, 16),
			BackgroundColor3 = Color3.fromRGB(30, 35, 46),
			BorderColor3 = Color3.new(),
			Parent = option.main
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2454009026",
			ImageColor3 = Color3.new(),
			ImageTransparency = 0.8,
			Parent = option.slider
		})

		option.fill = library:Create("Frame", {
			BackgroundColor3 = library.flags["Menu Accent Color"],
			BorderSizePixel = 0,
			Parent = option.slider
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.slider
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.slider
		})

		option.title = library:Create("TextBox", {
			Position = UDim2.new(0, (option.sub or option.textpos) and 0 or 6, 0, 0),
			Size = UDim2.new(1, (option.sub or option.textpos) and 0 or -12, 0, (option.sub or option.textpos) and 14 or 18),
			BackgroundTransparency = 1,
			Text = (option.text == "nil" and "" or option.text .. ": ") .. option.value .. option.suffix,
			TextSize = (option.sub or option.textpos) and 14 or 15,
			Font = Enum.Font.Code,
			TextColor3 = Color3.fromRGB(210, 210, 210),
			TextXAlignment = Enum.TextXAlignment[(option.sub or option.textpos) and "Center" or "Left"],
			Parent = (option.sub or option.textpos) and option.slider or option.main
		})
		library:AddThemeObject(option.fill)

		library:Create("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(115, 115, 115)),
				ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
			}),
			Rotation = -90,
			Parent = option.fill
		})

		setSliderFill(option, option.value)

		local manualInput
		option.title.Focused:Connect(function()
			if manualInput then
				option.title.Text = tostring(option.value)
				option.title.CursorPosition = #option.title.Text + 1
			else
				option.title:ReleaseFocus()
				option.title.Text = (option.text == "nil" and "" or option.text .. ": ") .. option.value .. option.suffix
			end
		end)

		option.title.FocusLost:Connect(function()
			option.slider.BorderColor3 = Color3.new()
			if manualInput then
				if tonumber(option.title.Text) then
					option:SetValue(tonumber(option.title.Text))
				else
					option.title.Text = (option.text == "nil" and "" or option.text .. ": ") .. option.value .. option.suffix
				end
			end
			manualInput = false
		end)

		local interest = (option.sub or option.textpos) and option.slider or option.main
		interest.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				if inputService:IsKeyDown(Enum.KeyCode.LeftControl) or inputService:IsKeyDown(Enum.KeyCode.RightControl) then
					manualInput = true
					option.title:CaptureFocus()
				else
					library.slider = option
					option.slider.BorderColor3 = library.flags["Menu Accent Color"]
					local width = option.slider.AbsoluteSize.X
					if width > 0 then
						option:SetValue(option.min + ((input.Position.X - option.slider.AbsolutePosition.X) / width) * (option.max - option.min))
					end
				end
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					option.slider.BorderColor3 = library.flags["Menu Accent Color"]
				end
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
		end)

		interest.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		interest.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				library.tooltip.Position = UDim2.new(2)
				if option ~= library.slider then
					option.slider.BorderColor3 = Color3.new()
					--option.fill.BorderColor3 = Color3.new()
				end
			end
		end)

		function option:SetValue(value, nocallback)
			if typeof(value) ~= "number" then value = self.value or self.min end
			value = library.round(value, option.float)
			value = math.clamp(value, self.min, self.max)
			setSliderFill(option, value)
			library.flags[self.flag] = value
			self.value = value
			option.title.Text = (option.text == "nil" and "" or option.text .. ": ") .. option.value .. option.suffix
			if not nocallback then
				library:Invoke(self.callback, value)
			end
		end
		task.defer(function()
			if library and not library.unloaded then
				option:SetValue(option.value)
			end
		end)
	end

	library.createList = function(option, parent)
		option.hasInit = true

		if option.sub then
			option.main = option:getMain()
			option.main.Size = UDim2.new(1, 0, 0, 48)
		else
			option.main = library:Create("Frame", {
				LayoutOrder = option.position,
				Size = UDim2.new(1, 0, 0, option.text == "nil" and 30 or 48),
				BackgroundTransparency = 1,
				Parent = parent
			})

			if option.text ~= "nil" then
				library:Create("TextLabel", {
					Position = UDim2.new(0, 6, 0, 0),
					Size = UDim2.new(1, -12, 0, 18),
					BackgroundTransparency = 1,
					Text = option.text,
					TextSize = 15,
					Font = Enum.Font.Code,
					TextColor3 = Color3.fromRGB(210, 210, 210),
					TextXAlignment = Enum.TextXAlignment.Left,
					Parent = option.main
				})
			end
		end

		local function getMultiText()
			local s = ""
			for _, value in next, option.values do
				s = s .. (option.value[value] and (tostring(value) .. ", ") or "")
			end
			return string.sub(s, 1, #s - 2)
		end

		option.listvalue = library:Create("TextLabel", {
			Position = UDim2.new(0, 6, 0, (option.text == "nil" and not option.sub) and 4 or 22),
			Size = UDim2.new(1, -12, 0, 22),
			BackgroundColor3 = Color3.fromRGB(30, 35, 46),
			BorderColor3 = Color3.new(),
			Text = " " .. (typeof(option.value) == "string" and option.value or getMultiText()),
			TextSize = 15,
			Font = Enum.Font.Code,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = option.main
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2454009026",
			ImageColor3 = Color3.new(),
			ImageTransparency = 0.8,
			Parent = option.listvalue
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.listvalue
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.listvalue
		})

		option.arrow = library:Create("ImageLabel", {
			Position = UDim2.new(1, -16, 0, 7),
			Size = UDim2.new(0, 8, 0, 8),
			Rotation = 90,
			BackgroundTransparency = 1,
			Image = "rbxassetid://4918373417",
			ImageColor3 = Color3.new(1, 1, 1),
			ScaleType = Enum.ScaleType.Fit,
			ImageTransparency = 0.4,
			Parent = option.listvalue
		})

		option.holder = library:Create("TextButton", {
			ZIndex = 4,
			BackgroundColor3 = Color3.fromRGB(24, 28, 37),
			BorderColor3 = Color3.new(),
			Text = "",
			AutoButtonColor = false,
			Visible = false,
			Parent = library.base
		})

		option.content = library:Create("ScrollingFrame", {
			ZIndex = 4,
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarImageColor3 = Color3.new(),
			ScrollBarThickness = 3,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			VerticalScrollBarInset = Enum.ScrollBarInset.Always,
			TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
			BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
			Parent = option.holder
		})

		library:Create("ImageLabel", {
			ZIndex = 4,
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.holder
		})

		library:Create("ImageLabel", {
			ZIndex = 4,
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.holder
		})

		local layout = library:Create("UIListLayout", {
			Padding = UDim.new(0, 2),
			Parent = option.content
		})

		library:Create("UIPadding", {
			PaddingTop = UDim.new(0, 4),
			PaddingLeft = UDim.new(0, 4),
			Parent = option.content
		})

		local valueCount = 0
		layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
			option.holder.Size = UDim2.new(0, option.listvalue.AbsoluteSize.X, 0, 8 + (valueCount > option.max and (-2 + (option.max * 22)) or layout.AbsoluteContentSize.Y))
			option.content.CanvasSize = UDim2.new(0, 0, 0, 8 + layout.AbsoluteContentSize.Y)
		end)
		local interest = option.sub and option.listvalue or option.main

		option.listvalue.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				if library.popup == option then library.popup:Close() return end
				if library.popup then
					library.popup:Close()
				end
				option.arrow.Rotation = -90
				option.open = true
				option.holder.Visible = true
				local pos = option.main.AbsolutePosition
				option.holder.Position = UDim2.new(0, pos.X + 6, 0, pos.Y + ((option.text == "nil" and not option.sub) and 66 or 84))
				library.popup = option
				option.listvalue.BorderColor3 = library.flags["Menu Accent Color"]
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					option.listvalue.BorderColor3 = library.flags["Menu Accent Color"]
				end
			end
		end)

		option.listvalue.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if not option.open then
					option.listvalue.BorderColor3 = Color3.new()
				end
			end
		end)

		interest.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
		end)

		interest.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		interest.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				library.tooltip.Position = UDim2.new(2)
			end
		end)

		local selected
		function option:AddValue(value, state)
			value = tostring(value)
			if self.labels[value] then return end
			valueCount = valueCount + 1

			if not table.find(self.values, value) then
				table.insert(self.values, value)
			end
			if self.multiselect and self.value[value] == nil then
				self.value[value] = state == true
			end

			local label = library:Create("TextLabel", {
				ZIndex = 4,
				Size = UDim2.new(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Text = value,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextTransparency = self.multiselect and (self.value[value] and 1 or 0) or self.value == value and 1 or 0,
				TextColor3 = Color3.fromRGB(210, 210, 210),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = option.content
			})
			self.labels[value] = label

			local labelOverlay = library:Create("TextLabel", {
				ZIndex = 4,	
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 0.8,
				Text = " " ..value,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextColor3 = library.flags["Menu Accent Color"],
				TextXAlignment = Enum.TextXAlignment.Left,
				Visible = self.multiselect and self.value[value] or self.value == value,
				Parent = label
			})
			selected = selected or (self.value == value and label)
			library:AddThemeObject(labelOverlay)

			label.InputBegan:Connect(function(input)
				if input.UserInputType.Name == "MouseButton1" then
					if self.multiselect then
						self.value[value] = not self.value[value]
						self:SetValue(self.value)
					else
						self:SetValue(value)
						self:Close()
					end
				end
			end)
		end

		for i, value in next, option.values do
			option:AddValue(tostring(typeof(i) == "number" and value or i))
		end

		function option:RemoveValue(value)
			local label = self.labels[value]
			if label then
				label:Destroy()
				self.labels[value] = nil
				valueCount = valueCount - 1
				local valueIndex = table.find(self.values, value)
				if valueIndex then
					table.remove(self.values, valueIndex)
				end
				if self.multiselect then
					self.value[value] = nil
					self:SetValue(self.value)
				else
					if self.value == value then
						selected = nil
						self:SetValue(self.values[1] or "")
					end
				end
			end
		end

		function option:SetValue(value, nocallback)
			if self.multiselect and typeof(value) ~= "table" then
				value = {}
				for i,v in next, self.values do
					value[v] = false
				end
			end
			if typeof(value) == "table" then
				self.value = value
			else
				local selectedValue = table.find(self.values, value) and value or self.values[1] or ""
				self.value = tostring(selectedValue)
			end
			library.flags[self.flag] = self.value
			option.listvalue.Text = " " .. (self.multiselect and getMultiText() or self.value)
			if self.multiselect then
				for name, label in next, self.labels do
					label.TextTransparency = self.value[name] and 1 or 0
					if label:FindFirstChild"TextLabel" then
						label.TextLabel.Visible = self.value[name]
					end
				end
			else
				if selected then
					selected.TextTransparency = 0
					if selected:FindFirstChild"TextLabel" then
						selected.TextLabel.Visible = false
					end
				end
				if self.labels[self.value] then
					selected = self.labels[self.value]
					selected.TextTransparency = 1
					if selected:FindFirstChild"TextLabel" then
						selected.TextLabel.Visible = true
					end
				end
			end
			if not nocallback then
				library:Invoke(self.callback, self.value)
			end
		end
		task.defer(function()
			if library and not library.unloaded then
				option:SetValue(option.value)
			end
		end)

		function option:Close()
			library.popup = nil
			option.arrow.Rotation = 90
			self.open = false
			option.holder.Visible = false
			option.listvalue.BorderColor3 = Color3.new()
		end

		return option
	end

	library.createBox = function(option, parent)
		option.hasInit = true

		option.main = library:Create("Frame", {
			LayoutOrder = option.position,
			Size = UDim2.new(1, 0, 0, option.text == "nil" and 28 or 44),
			BackgroundTransparency = 1,
			Parent = parent
		})

		if option.text ~= "nil" then
			option.title = library:Create("TextLabel", {
				Position = UDim2.new(0, 6, 0, 0),
				Size = UDim2.new(1, -12, 0, 18),
				BackgroundTransparency = 1,
				Text = option.text,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextColor3 = Color3.fromRGB(210, 210, 210),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = option.main
			})
		end

		option.holder = library:Create("Frame", {
			Position = UDim2.new(0, 6, 0, option.text == "nil" and 4 or 20),
			Size = UDim2.new(1, -12, 0, 20),
			BackgroundColor3 = Color3.fromRGB(30, 35, 46),
			BorderColor3 = Color3.new(),
			Parent = option.main
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2454009026",
			ImageColor3 = Color3.new(),
			ImageTransparency = 0.8,
			Parent = option.holder
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.holder
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.holder
		})

		local inputvalue = library:Create("TextBox", {
			Position = UDim2.new(0, 4, 0, 0),
			Size = UDim2.new(1, -4, 1, 0),
			BackgroundTransparency = 1,
			Text = "  " .. option.value,
			TextSize = 15,
			Font = Enum.Font.Code,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			ClearTextOnFocus = false,
			Parent = option.holder
		})

		inputvalue.FocusLost:Connect(function(enter)
			option.holder.BorderColor3 = Color3.new()
			option:SetValue(inputvalue.Text, enter)
		end)

		inputvalue.Focused:Connect(function()
			option.holder.BorderColor3 = library.flags["Menu Accent Color"]
		end)

		inputvalue.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				inputvalue.Text = ""
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					option.holder.BorderColor3 = library.flags["Menu Accent Color"]
				end
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
		end)

		inputvalue.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		inputvalue.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if not inputvalue:IsFocused() then
					option.holder.BorderColor3 = Color3.new()
				end
				library.tooltip.Position = UDim2.new(2)
			end
		end)

		function option:SetValue(value, enter)
			if tostring(value) == "" then
				inputvalue.Text = self.value
			else
				library.flags[self.flag] = tostring(value)
				self.value = tostring(value)
				inputvalue.Text = self.value
				library:Invoke(self.callback, value, enter)
			end
		end
		task.defer(function()
			if library and not library.unloaded then
				option:SetValue(option.value)
			end
		end)
	end

	library.createColorPickerWindow = function(option)
		option.mainHolder = library:Create("TextButton", {
			ZIndex = 4,
			--Position = UDim2.new(1, -184, 1, 6),
			Size = UDim2.new(0, option.trans and 200 or 184, 0, 264),
			BackgroundColor3 = Color3.fromRGB(24, 28, 37),
			BorderColor3 = Color3.new(),
			AutoButtonColor = false,
			Visible = false,
			Parent = library.base
		})

		option.rgbBox = library:Create("Frame", {
			Position = UDim2.new(0, 6, 0, 214),
			Size = UDim2.new(0, (option.mainHolder.AbsoluteSize.X - 12), 0, 20),
			BackgroundColor3 = Color3.fromRGB(57, 57, 57),
			BorderColor3 = Color3.new(),
			ZIndex = 5;
			Parent = option.mainHolder
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2454009026",
			ImageColor3 = Color3.new(),
			ImageTransparency = 0.8,
			ZIndex = 6;
			Parent = option.rgbBox
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			ZIndex = 6;
			Parent = option.rgbBox
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			ZIndex = 6;
			Parent = option.rgbBox
		})

		option.rgbInput = library:Create("TextBox", {
			Position = UDim2.new(0, 4, 0, 0),
			Size = UDim2.new(1, -4, 1, 0),
			BackgroundTransparency = 1,
			Text = tostring(option.color),
			TextSize = 14,
			Font = Enum.Font.Code,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = true,
			ClearTextOnFocus = false,
			ZIndex = 6;
			Parent = option.rgbBox
		})

		option.hexBox = option.rgbBox:Clone()
		option.hexBox.Position = UDim2.new(0, 6, 0, 238)
		-- option.hexBox.Size = UDim2.new(0, (option.mainHolder.AbsoluteSize.X/2 - 10), 0, 20)
		option.hexBox.Parent = option.mainHolder
		option.hexInput = option.hexBox.TextBox;

		library:Create("ImageLabel", {
			ZIndex = 4,
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.mainHolder
		})

		library:Create("ImageLabel", {
			ZIndex = 4,
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.mainHolder
		})

		local hue, sat, val = Color3.toHSV(option.color)
		hue, sat, val = hue == 0 and 1 or hue, sat + 0.005, val - 0.005
		local editinghue
		local editingsatval
		local editingtrans

		local transMain
		if option.trans then
			transMain = library:Create("ImageLabel", {
				ZIndex = 5,
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2454009026",
				ImageColor3 = Color3.fromHSV(hue, 1, 1),
				Rotation = 180,
				Parent = library:Create("ImageLabel", {
					ZIndex = 4,
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -6, 0, 6),
					Size = UDim2.new(0, 10, 1, -60),
					BorderColor3 = Color3.new(),
					Image = "rbxassetid://4632082392",
					ScaleType = Enum.ScaleType.Tile,
					TileSize = UDim2.new(0, 5, 0, 5),
					Parent = option.mainHolder
				})
			})

			option.transSlider = library:Create("Frame", {
				ZIndex = 5,
				Position = UDim2.new(0, 0, option.trans, 0),
				Size = UDim2.new(1, 0, 0, 2),
				BackgroundColor3 = Color3.fromRGB(38, 41, 65),
				BorderColor3 = Color3.fromRGB(255, 255, 255),
				Parent = transMain
			})

			transMain.InputBegan:Connect(function(Input)
				if Input.UserInputType.Name == "MouseButton1" then
					editingtrans = true
					option:SetTrans(1 - ((Input.Position.Y - transMain.AbsolutePosition.Y) / transMain.AbsoluteSize.Y))
				end
			end)

			transMain.InputEnded:Connect(function(Input)
				if Input.UserInputType.Name == "MouseButton1" then
					editingtrans = false
				end
			end)
		end

		local hueMain = library:Create("Frame", {
			ZIndex = 4,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 6, 1, -54),
			Size = UDim2.new(1, option.trans and -28 or -12, 0, 10),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderColor3 = Color3.new(),
			Parent = option.mainHolder
		})

		local Gradient = library:Create("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
				ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 0, 255)),
				ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 0, 255)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(0, 255, 255)),
				ColorSequenceKeypoint.new(0.67, Color3.fromRGB(0, 255, 0)),
				ColorSequenceKeypoint.new(0.83, Color3.fromRGB(255, 255, 0)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
			}),
			Parent = hueMain
		})

		local hueSlider = library:Create("Frame", {
			ZIndex = 4,
			Position = UDim2.new(1 - hue, 0, 0, 0),
			Size = UDim2.new(0, 2, 1, 0),
			BackgroundColor3 = Color3.fromRGB(38, 41, 65),
			BorderColor3 = Color3.fromRGB(255, 255, 255),
			Parent = hueMain
		})

		hueMain.InputBegan:Connect(function(Input)
			if Input.UserInputType.Name == "MouseButton1" then
				editinghue = true
				local width = math.max(hueMain.AbsoluteSize.X, 1)
				local x = math.clamp((Input.Position.X - hueMain.AbsolutePosition.X) / width, 0, 0.995)
				option:SetColor(Color3.fromHSV(1 - x, sat, val))
			end
		end)

		hueMain.InputEnded:Connect(function(Input)
			if Input.UserInputType.Name == "MouseButton1" then
				editinghue = false
			end
		end)

		local satval = library:Create("ImageLabel", {
			ZIndex = 4,
			Position = UDim2.new(0, 6, 0, 6),
			Size = UDim2.new(1, option.trans and -28 or -12, 1, -74),
			BackgroundColor3 = Color3.fromHSV(hue, 1, 1),
			BorderColor3 = Color3.new(),
			Image = "rbxassetid://4155801252",
			ClipsDescendants = true,
			Parent = option.mainHolder
		})

		local satvalSlider = library:Create("Frame", {
			ZIndex = 4,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(sat, 0, 1 - val, 0),
			Size = UDim2.new(0, 4, 0, 4),
			Rotation = 45,
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			Parent = satval
		})

		satval.InputBegan:Connect(function(Input)
			if Input.UserInputType.Name == "MouseButton1" then
				editingsatval = true
				local width = math.max(satval.AbsoluteSize.X, 1)
				local height = math.max(satval.AbsoluteSize.Y, 1)
				local x = math.clamp((Input.Position.X - satval.AbsolutePosition.X) / width, 0.005, 1)
				local y = math.clamp((Input.Position.Y - satval.AbsolutePosition.Y) / height, 0, 0.995)
				option:SetColor(Color3.fromHSV(hue, x, 1 - y))
			end
		end)

		library:AddConnection(inputService.InputChanged, function(Input)
			if Input.UserInputType.Name == "MouseMovement" then
				if editingsatval then
					local width = math.max(satval.AbsoluteSize.X, 1)
					local height = math.max(satval.AbsoluteSize.Y, 1)
					local x = math.clamp((Input.Position.X - satval.AbsolutePosition.X) / width, 0.005, 1)
					local y = math.clamp((Input.Position.Y - satval.AbsolutePosition.Y) / height, 0, 0.995)
					option:SetColor(Color3.fromHSV(hue, x, 1 - y))
				elseif editinghue then
					local width = math.max(hueMain.AbsoluteSize.X, 1)
					local x = math.clamp((Input.Position.X - hueMain.AbsolutePosition.X) / width, 0, 0.995)
					option:SetColor(Color3.fromHSV(1 - x, sat, val))
				elseif editingtrans and transMain then
					local height = math.max(transMain.AbsoluteSize.Y, 1)
					option:SetTrans(1 - ((Input.Position.Y - transMain.AbsolutePosition.Y) / height))
				end
			end
		end)

		satval.InputEnded:Connect(function(Input)
			if Input.UserInputType.Name == "MouseButton1" then
				editingsatval = false
			end
		end)

		local r, g, b = library.round(option.color)
		option.hexInput.Text = string.format("#%02x%02x%02x", r, g, b)
		option.rgbInput.Text = table.concat({r, g, b}, ",")

		option.rgbInput.FocusLost:Connect(function()
			local r, g, b = option.rgbInput.Text:gsub("%s+", ""):match("(%d+),(%d+),(%d+)")
			if r and g and b then
				local red = math.clamp(tonumber(r) or 0, 0, 255)
				local green = math.clamp(tonumber(g) or 0, 0, 255)
				local blue = math.clamp(tonumber(b) or 0, 0, 255)
				return option:SetColor(Color3.fromRGB(red, green, blue))
			end

			local r, g, b = library.round(option.color)
			option.rgbInput.Text = table.concat({r, g, b}, ",")
		end)

		option.hexInput.FocusLost:Connect(function()
			local r, g, b = option.hexInput.Text:match("#?(..)(..)(..)")
			if r and g and b then
				local red = tonumber(r, 16)
				local green = tonumber(g, 16)
				local blue = tonumber(b, 16)
				if red and green and blue then
					return option:SetColor(Color3.fromRGB(red, green, blue))
				end
			end

			local r, g, b = library.round(option.color)
			option.hexInput.Text = string.format("#%02x%02x%02x", r, g, b)
		end)

		function option:updateVisuals(Color)
			hue, sat, val = Color3.toHSV(Color)
			hue = hue == 0 and 1 or hue
			satval.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			if option.trans then
				transMain.ImageColor3 = Color3.fromHSV(hue, 1, 1)
			end
			hueSlider.Position = UDim2.new(1 - hue, 0, 0, 0)
			satvalSlider.Position = UDim2.new(sat, 0, 1 - val, 0)

			local r, g, b = library.round(Color3.fromHSV(hue, sat, val))

			option.hexInput.Text = string.format("#%02x%02x%02x", r, g, b)
			option.rgbInput.Text = table.concat({r, g, b}, ",")
		end

		return option
	end

	library.createColor = function(option, parent)
		option.hasInit = true

		if option.sub then
			option.main = option:getMain()
		else
			option.main = library:Create("Frame", {
				LayoutOrder = option.position,
				Size = UDim2.new(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Parent = parent
			})

			option.title = library:Create("TextLabel", {
				Position = UDim2.new(0, 6, 0, 0),
				Size = UDim2.new(1, -12, 1, 0),
				BackgroundTransparency = 1,
				Text = option.text,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextColor3 = Color3.fromRGB(210, 210, 210),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = option.main
			})
		end

		option.visualize = library:Create(option.sub and "TextButton" or "Frame", {
			Position = UDim2.new(1, -(option.subpos or 0) - 24, 0, 4),
			Size = UDim2.new(0, 18, 0, 12),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = option.color,
			BorderColor3 = Color3.new(),
			Parent = option.main
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2454009026",
			ImageColor3 = Color3.new(),
			ImageTransparency = 0.6,
			Parent = option.visualize
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.fromRGB(44, 50, 65),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.visualize
		})

		library:Create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "rbxassetid://2592362371",
			ImageColor3 = Color3.new(),
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(2, 2, 62, 62),
			Parent = option.visualize
		})

		local interest = option.sub and option.visualize or option.main

		if option.sub then
			option.visualize.Text = ""
			option.visualize.AutoButtonColor = false
		end

		interest.InputBegan:Connect(function(input)
			if input.UserInputType.Name == "MouseButton1" then
				if not option.mainHolder then library.createColorPickerWindow(option) end
				if library.popup == option then library.popup:Close() return end
				if library.popup then library.popup:Close() end
				option.open = true
				local pos = option.main.AbsolutePosition
				option.mainHolder.Position = UDim2.new(0, pos.X + 36 + (option.trans and -16 or 0), 0, pos.Y + 56)
				option.mainHolder.Visible = true
				library.popup = option
				option.visualize.BorderColor3 = library.flags["Menu Accent Color"]
			end
			if input.UserInputType.Name == "MouseMovement" then
				if not library.warning and not library.slider then
					option.visualize.BorderColor3 = library.flags["Menu Accent Color"]
				end
				if option.tip then
					library.tooltip.Text = option.tip
					library.tooltip.Size = UDim2.new(0, textService:GetTextSize(option.tip, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X, 0, 20)
				end
			end
		end)

		interest.InputChanged:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if option.tip then
					library.tooltip.Position = UDim2.new(0, input.Position.X + 26, 0, input.Position.Y + 36)
				end
			end
		end)

		interest.InputEnded:Connect(function(input)
			if input.UserInputType.Name == "MouseMovement" then
				if not option.open then
					option.visualize.BorderColor3 = Color3.new()
				end
				library.tooltip.Position = UDim2.new(2)
			end
		end)

		function option:SetColor(newColor, nocallback)
			if typeof(newColor) == "table" then
				local red = tonumber(newColor[1]) or 1
				local green = tonumber(newColor[2]) or 1
				local blue = tonumber(newColor[3]) or 1
				newColor = Color3.new(math.clamp(red, 0, 1), math.clamp(green, 0, 1), math.clamp(blue, 0, 1))
			end
			if typeof(newColor) ~= "Color3" then
				newColor = Color3.new(1, 1, 1)
			end
			if self.mainHolder then
				self:updateVisuals(newColor)
			end
			option.visualize.BackgroundColor3 = newColor
			library.flags[self.flag] = newColor
			self.color = newColor
			if not nocallback then
				library:Invoke(self.callback, newColor)
			end
		end

		if option.trans then
			function option:SetTrans(value, manual)
				value = math.clamp(tonumber(value) or 0, 0, 1)
				if self.transSlider then
					self.transSlider.Position = UDim2.new(0, 0, value, 0)
				end
				self.trans = value
				library.flags[self.flag .. " Transparency"] = 1 - value
				library:Invoke(self.calltrans, value)
			end
			option:SetTrans(option.trans)
		end

		task.defer(function()
			if library and not library.unloaded then
				option:SetColor(option.color)
			end
		end)

		function option:Close()
			library.popup = nil
			self.open = false
			self.mainHolder.Visible = false
			option.visualize.BorderColor3 = Color3.new()
		end
	end

	function library:AddTab(title, pos)
		local order = tonumber(pos) or (#self.tabs + 1)
		local tab = {canInit = true, tabs = {}, columns = {}, title = tostring(title), order = order}
		local insertIndex = #self.tabs + 1
		for index, existing in ipairs(self.tabs) do
			if order < (tonumber(existing.order) or index) then
				insertIndex = index
				break
			end
		end
		table.insert(self.tabs, insertIndex, tab)

		function tab:AddColumn()
			local column = {sections = {}, position = #self.columns, canInit = true, tab = self}
			table.insert(self.columns, column)

			function column:AddSection(title)
				local section = {title = tostring(title), options = {}, canInit = true, column = self}
				table.insert(self.sections, section)

				function section:AddLabel(text)
					local option = {text = text}
					option.section = self
					option.type = "label"
					option.position = #self.options
					option.canInit = true
					table.insert(self.options, option)

					if library.hasInit and self.hasInit then
						library.createLabel(option, self.content)
					else
						option.Init = library.createLabel
					end

					return option
				end

				function section:AddDivider(text)
					local option = {text = text}
					option.section = self
					option.type = "divider"
					option.position = #self.options
					option.canInit = true
					table.insert(self.options, option)

					if library.hasInit and self.hasInit then
						library.createDivider(option, self.content)
					else
						option.Init = library.createDivider
					end

					return option
				end

				function section:AddToggle(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					option.state = option.state == nil and nil or (typeof(option.state) == "boolean" and option.state or false)
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.type = "toggle"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.subcount = 0
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					option.style = option.style == 2
					library.flags[option.flag] = option.state
					table.insert(self.options, option)
					library.options[option.flag] = option

					function option:AddColor(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddColor(subOption)
					end

					function option:AddBind(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddBind(subOption)
					end

					function option:AddList(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddList(subOption)
					end

					function option:AddSlider(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddSlider(subOption)
					end

					if library.hasInit and self.hasInit then
						library.createToggle(option, self.content)
					else
						option.Init = library.createToggle
					end

					return option
				end

				function section:AddButton(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.type = "button"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.subcount = 0
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					table.insert(self.options, option)
					library.options[option.flag] = option

					function option:AddBind(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() option.main.Size = UDim2.new(1, 0, 0, 40) return option.main end
						self.subcount = self.subcount + 1
						return section:AddBind(subOption)
					end

					function option:AddColor(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() option.main.Size = UDim2.new(1, 0, 0, 40) return option.main end
						self.subcount = self.subcount + 1
						return section:AddColor(subOption)
					end

					if library.hasInit and self.hasInit then
						library.createButton(option, self.content)
					else
						option.Init = library.createButton
					end

					return option
				end

				function section:AddBind(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					local requestedKey = (option.key and option.key.Name) or option.key or "none"
					option.key = type(requestedKey) == "string" and requestedKey or "none"
					option.nomouse = option.nomouse == true
					option.mode = option.mode == "hold" and "hold" or "toggle"
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.type = "bind"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					library.flags[option.flag] = false
					table.insert(self.options, option)
					library.options[option.flag] = option

					if library.hasInit and self.hasInit then
						library.createBind(option, self.content)
					else
						option.Init = library.createBind
					end

					return option
				end

				function section:AddSlider(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					option.min = typeof(option.min) == "number" and option.min or 0
					option.max = typeof(option.max) == "number" and option.max or (option.min + 100)
					if option.max <= option.min then
						option.max = option.min + 1
					end
					local requestedValue = typeof(option.value) == "number" and option.value or option.min
					option.value = math.clamp(requestedValue, option.min, option.max)
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.float = typeof(option.float) == "number" and math.abs(option.float) or 1
					if option.float == 0 then
						option.float = 1
					end
					option.suffix = option.suffix and tostring(option.suffix) or ""
					option.textpos = option.textpos == 2
					option.type = "slider"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.subcount = 0
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					library.flags[option.flag] = option.value
					table.insert(self.options, option)
					library.options[option.flag] = option

					function option:AddColor(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddColor(subOption)
					end

					function option:AddBind(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddBind(subOption)
					end

					if library.hasInit and self.hasInit then
						library.createSlider(option, self.content)
					else
						option.Init = library.createSlider
					end

					return option
				end

				function section:AddList(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					option.values = typeof(option.values) == "table" and option.values or {}
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.multiselect = typeof(option.multiselect) == "boolean" and option.multiselect or false
					--option.groupbox = (not option.multiselect) and (typeof(option.groupbox) == "boolean" and option.groupbox or false)
					option.value = option.multiselect and (typeof(option.value) == "table" and option.value or {}) or tostring(option.value or option.values[1] or "")
					if option.multiselect then
						for _, value in next, option.values do
							local key = tostring(value)
							option.value[key] = option.value[key] == true
						end
					end
					option.max = math.max(1, math.floor(tonumber(option.max) or 4))
					option.open = false
					option.type = "list"
					option.position = #self.options
					option.labels = {}
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.subcount = 0
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					library.flags[option.flag] = option.value
					table.insert(self.options, option)
					library.options[option.flag] = option

					function option:AddValue(value, state)
						value = tostring(value)
						if not table.find(self.values, value) then
							table.insert(self.values, value)
						end
						if self.multiselect and self.value[value] == nil then
							self.value[value] = state == true
						end
					end

					function option:AddColor(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddColor(subOption)
					end

					function option:AddBind(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddBind(subOption)
					end

					if library.hasInit and self.hasInit then
						library.createList(option, self.content)
					else
						option.Init = library.createList
					end

					return option
				end

				function section:AddBox(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					option.value = tostring(option.value or "")
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.type = "box"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					library.flags[option.flag] = option.value
					table.insert(self.options, option)
					library.options[option.flag] = option

					if library.hasInit and self.hasInit then
						library.createBox(option, self.content)
					else
						option.Init = library.createBox
					end

					return option
				end

				function section:AddColor(option)
					option = typeof(option) == "table" and option or {}
					option.section = self
					option.text = tostring(option.text)
					if typeof(option.color) == "table" then
						option.color = Color3.new(
							math.clamp(tonumber(option.color[1]) or 1, 0, 1),
							math.clamp(tonumber(option.color[2]) or 1, 0, 1),
							math.clamp(tonumber(option.color[3]) or 1, 0, 1)
						)
					elseif typeof(option.color) ~= "Color3" then
						option.color = Color3.new(1, 1, 1)
					end
					option.callback = typeof(option.callback) == "function" and option.callback or function() end
					option.calltrans = typeof(option.calltrans) == "function" and option.calltrans or (option.calltrans == 1 and option.callback) or function() end
					option.open = false
					option.trans = option.trans ~= nil and math.clamp(tonumber(option.trans) or 0, 0, 1) or nil
					option.subcount = 1
					option.type = "color"
					option.position = #self.options
					option.flag = (library.flagprefix and library.flagprefix .. " " or "") .. (option.flag or option.text)
					option.canInit = option.canInit ~= false
					option.tip = option.tip and tostring(option.tip)
					library.flags[option.flag] = option.color
					table.insert(self.options, option)
					library.options[option.flag] = option

					function option:AddColor(subOption)
						subOption = typeof(subOption) == "table" and subOption or {}
						subOption.sub = true
						subOption.subpos = self.subcount * 24
						function subOption:getMain() return option.main end
						self.subcount = self.subcount + 1
						return section:AddColor(subOption)
					end

					if option.trans then
						library.flags[option.flag .. " Transparency"] = option.trans
					end

					if library.hasInit and self.hasInit then
						library.createColor(option, self.content)
					else
						option.Init = library.createColor
					end

					return option
				end

				function section:SetTitle(newTitle)
					self.title = tostring(newTitle)
					if self.titleText then
						self.titleText.Text = tostring(newTitle)
					end
				end

				function section:Init()
					if self.hasInit then return end
					self.hasInit = true

					self.main = library:Create("Frame", {
						BackgroundColor3 = Color3.fromRGB(18, 21, 28),
						BorderColor3 = Color3.new(),
						Parent = column.main
					})

					self.content = library:Create("Frame", {
						Size = UDim2.new(1, 0, 1, 0),
						BackgroundColor3 = Color3.fromRGB(18, 21, 28),
						BorderColor3 = Color3.fromRGB(44, 50, 65),
						BorderMode = Enum.BorderMode.Inset,
						Parent = self.main
					})

					library:Create("ImageLabel", {
						Size = UDim2.new(1, -2, 1, -2),
						Position = UDim2.new(0, 1, 0, 1),
						BackgroundTransparency = 1,
						Image = "rbxassetid://2592362371",
						ImageColor3 = Color3.new(),
						ScaleType = Enum.ScaleType.Slice,
						SliceCenter = Rect.new(2, 2, 62, 62),
						Parent = self.main
					})

					library:AddThemeObject(library:Create("Frame", {
						Size = UDim2.new(1, 0, 0, 1),
						BackgroundColor3 = library.flags["Menu Accent Color"],
						BorderSizePixel = 0,
						BorderMode = Enum.BorderMode.Inset,
						Parent = self.main
					}))

					local layout = library:Create("UIListLayout", {
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						SortOrder = Enum.SortOrder.LayoutOrder,
						Padding = UDim.new(0, 2),
						Parent = self.content
					})

					library:Create("UIPadding", {
						PaddingTop = UDim.new(0, 12),
						Parent = self.content
					})

					self.titleText = library:Create("TextLabel", {
						AnchorPoint = Vector2.new(0, 0.5),
						Position = UDim2.new(0, 12, 0, 0),
						Size = UDim2.new(0, textService:GetTextSize(self.title, 15, Enum.Font.Code, Vector2.new(9e9, 9e9)).X + 10, 0, 3),
						BackgroundColor3 = Color3.fromRGB(18, 21, 28),
						BorderSizePixel = 0,
						Text = self.title,
						TextSize = 15,
						Font = Enum.Font.Code,
						TextColor3 = Color3.new(1, 1, 1),
						Parent = self.main
					})

					library:AddConnection(layout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
						if self.main then
							self.main.Size = UDim2.new(1, 0, 0, layout.AbsoluteContentSize.Y + 16)
							library:RequestLayout(column.tab)
						end
					end)

					for _, option in next, self.options do
						if option.canInit and type(option.Init) == "function" then
							local ok, err = pcall(option.Init, option, self.content)
							if not ok then
								warn("[xanhub] Failed to initialize " .. tostring(option.type) .. " '" .. tostring(option.text or option.flag) .. "': " .. tostring(err))
							end
						end
					end
				end

				if library.hasInit and self.hasInit then
					section:Init()
				end

				return section
			end

			function column:Init()
				if self.hasInit then return end
				self.hasInit = true

				self.main = library:Create("ScrollingFrame", {
					ZIndex = 2,
					Position = UDim2.new(0, 0, 0, 2),
					Size = UDim2.new(0, 233, 1, -4),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ScrollBarImageColor3 = Color3.fromRGB(44, 50, 65),
					ScrollBarThickness = 4,
					VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
					ScrollingDirection = Enum.ScrollingDirection.Y,
					Visible = false,
					Parent = library.columnHolder
				})

				local layout = library:Create("UIListLayout", {
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 10),
					Parent = self.main
				})
				self.layout = layout

				library:Create("UIPadding", {
					PaddingTop = UDim.new(0, 8),
					PaddingLeft = UDim.new(0, 2),
					PaddingRight = UDim.new(0, 2),
					Parent = self.main
				})

				local function updateMetrics()
					if not self.main or not layout then return end
					self.contentHeight = math.max(0, layout.AbsoluteContentSize.Y + 14)
					self.main.CanvasSize = UDim2.new(0, 0, 0, self.contentHeight)
					if library.currentTab == self.tab then
						library:RequestLayout(self.tab)
					end
				end

				library:AddConnection(layout:GetPropertyChangedSignal("AbsoluteContentSize"), updateMetrics)

				for _, section in next, self.sections do
					if section.canInit and #section.options > 0 then
						local ok, err = pcall(function() section:Init() end)
						if not ok then
							warn("[xanhub] Failed to initialize section '" .. tostring(section.title) .. "': " .. tostring(err))
						end
					end
				end

				task.defer(updateMetrics)
			end

			if library.hasInit and self.hasInit then
				column:Init()
			end

			return column
		end

		function tab:Init()
			if self.hasInit then return end
			self.hasInit = true
			local size = textService:GetTextSize(self.title, 18, Enum.Font.Code, Vector2.new(9e9, 9e9)).X + 10

			self.button = library:Create("TextLabel", {
				Position = UDim2.new(0, library.tabSize, 0, 22),
				Size = UDim2.new(0, size, 0, 30),
				BackgroundTransparency = 1,
				Text = self.title,
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = 15,
				Font = Enum.Font.Code,
				TextWrapped = true,
				ClipsDescendants = true,
				Visible = self.hidden ~= true,
				Parent = library.main
			})
			if self.hidden ~= true then
				library.tabSize = library.tabSize + size
			end

			self.button.InputBegan:Connect(function(input)
				if input.UserInputType.Name == "MouseButton1" then
					library:selectTab(self)
				end
			end)

			for _, column in next, self.columns do
				if column.canInit then
					local ok, err = pcall(function()
						column:Init()
					end)
					if not ok then
						warn("[xanhub] Failed to initialize a column in tab '" .. tostring(self.title) .. "': " .. tostring(err))
					end
				end
			end

			if self.hidden == true then
				for _, column in next, self.columns do
					if column.main then
						column.main.Visible = false
					end
				end
			end
		end

		if self.hasInit then
			tab:Init()
		end

		return tab
	end

	function library:AddWarning(warning)
		warning = typeof(warning) == "table" and warning or {}
		warning.text = tostring(warning.text) 
		warning.type = warning.type == "confirm" and "confirm" or ""

		local answer
		local function createDialogButton(parent, text, position, onSelect)
			local button = library:Create("TextButton", {
				ZIndex = 12,
				Position = position,
				Size = UDim2.new(0, 100, 0, 24),
				BackgroundColor3 = Color3.fromRGB(24, 28, 37),
				BorderColor3 = Color3.new(),
				Text = text,
				TextSize = 16,
				Font = Enum.Font.Code,
				TextColor3 = Color3.new(1, 1, 1),
				AutoButtonColor = false,
				Active = true,
				Parent = parent,
			})

			library:Create("ImageLabel", {
				ZIndex = 12,
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2454009026",
				ImageColor3 = Color3.new(),
				ImageTransparency = 0.8,
				Parent = button,
			})

			library:Create("ImageLabel", {
				ZIndex = 12,
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2592362371",
				ImageColor3 = Color3.fromRGB(44, 50, 65),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(2, 2, 62, 62),
				Parent = button,
			})

			button.MouseButton1Click:Connect(function()
				if answer == nil then
					answer = onSelect
				end
			end)

			return button
		end

		function warning:Show()
			answer = nil
			library.warning = warning

			if warning.main and warning.type == "" then
				return false
			end

			if library.popup then
				library.popup:Close()
			end

			if not warning.main then
				warning.main = library:Create("TextButton", {
					ZIndex = 10,
					Size = UDim2.new(1, 0, 1, 0),
					BackgroundTransparency = 0.6,
					BackgroundColor3 = Color3.new(),
					BorderSizePixel = 0,
					Text = "",
					AutoButtonColor = false,
					Active = true,
					Parent = library.main,
				})

				warning.message = library:Create("TextLabel", {
					ZIndex = 11,
					Position = UDim2.new(0, 20, 0.5, -60),
					Size = UDim2.new(1, -40, 0, 40),
					BackgroundTransparency = 1,
					TextSize = 16,
					Font = Enum.Font.Code,
					TextColor3 = Color3.new(1, 1, 1),
					TextWrapped = true,
					RichText = true,
					Parent = warning.main,
				})

				warning.main.MouseButton1Click:Connect(function()
					if answer == nil then
						answer = false
					end
				end)

				if warning.type == "confirm" then
					createDialogButton(warning.main, "Yes", UDim2.new(0.5, -105, 0.5, -10), true)
					createDialogButton(warning.main, "No", UDim2.new(0.5, 5, 0.5, -10), false)
				else
					createDialogButton(warning.main, "OK", UDim2.new(0.5, -50, 0.5, -10), true)
				end
			end

			answer = nil
			warning.main.Visible = true
			warning.message.Text = warning.text

			repeat
				task.wait()
			until answer ~= nil or library.unloaded

			local result = answer == true
			if library.unloaded and answer == nil then
				result = false
			end

			task.spawn(warning.Close)
			library.warning = nil
			return result
		end

		function warning:Close()
			answer = nil
			if not warning.main then return end
			warning.main.Visible = false
		end

		return warning
	end

	function library:SetOpen(state)
		if self.unloaded then return false end
		state = state == true
		self.open = state

		if not state then
			dragging = false
			dragInput = nil
			dragObject = nil
			if self.slider then
				pcall(function() self.slider.slider.BorderColor3 = Color3.new() end)
				self.slider = nil
			end
			if self.popup then
				pcall(function() self.popup:Close() end)
			end
			if self.tooltip then
				pcall(function() self.tooltip.Position = UDim2.new(2, 0, 2, 0) end)
			end
		end

		if self.main then
			self.main.Visible = state
		end
		if self.base then
			-- Keep the ScreenGui enabled so keybind listeners and notifications can
			-- continue working while only the main window is hidden.
			self.base.Enabled = true
		end

		-- Use Roblox's normal cursor. Drawing cursors vary heavily by executor.
		pcall(function()
			inputService.MouseIconEnabled = self.mousestate
		end)
		if self.cursor then pcall(function() self.cursor.Visible = false end) end
		if self.cursor1 then pcall(function() self.cursor1.Visible = false end) end
		return self.open
	end

	function library:Close()
		return self:SetOpen(not self.open)
	end

	function library:Toggle()
		return self:Close()
	end

	function library:IsInitialized()
		if self.initialized ~= true or not self.base or not self.main then
			return false
		end
		local ok, parent = pcall(function() return self.base.Parent end)
		return ok and parent ~= nil
	end

	function library:GetStatus()
		return {
			brand = self.brand,
			version = self.version,
			initialized = self:IsInitialized(),
			open = self.open == true,
			unloaded = self.unloaded == true,
			parent = self.uiParent,
			lastInitError = self.lastInitError,
		}
	end

	function library:GetViewportSize()
		local camera = workspace.CurrentCamera
		if camera then
			local ok, viewport = pcall(function()
				return camera.ViewportSize
			end)
			if ok and typeof(viewport) == "Vector2" and viewport.X > 0 and viewport.Y > 0 then
				return viewport
			end
		end
		return Vector2.new(1920, 1080)
	end

	function library:GetTabContentHeight(tab)
		local tallest = 0
		if tab then
			for _, column in ipairs(tab.columns or {}) do
				local height = tonumber(column.contentHeight) or 0
				if height <= 0 and column.layout then
					height = column.layout.AbsoluteContentSize.Y + 14
				end
				tallest = math.max(tallest, height)
			end
		end
		return tallest
	end

	function library:GetRequiredWindowSize(tab)
		-- Width is responsive, but height intentionally stays at the original
		-- full 600px so tabs never squash the menu vertically.
		local columnCount = math.max(1, tab and #tab.columns or 1)
		local gap = tonumber(self.columnGap) or 8
		local preferred = tonumber(self.preferredColumnWidth) or 285
		local contentWidth = 12 + (columnCount * preferred) + (math.max(0, columnCount - 1) * gap)
		local tabWidth = math.max(self.minimumWindowWidth or 494, (self.tabSize or 0) + 14)
		local desiredWidth = math.max(contentWidth, tabWidth)

		local viewport = self:GetViewportSize()
		local horizontalMargin = 28
		local maximumWidth = math.max(320, viewport.X - (horizontalMargin * 2))
		local width = math.min(desiredWidth, maximumWidth)
		local height = tonumber(self.windowHeight) or 600

		return Vector2.new(math.floor(width + 0.5), math.floor(height + 0.5))
	end

	function library:RequestLayout(tab)
		self.pendingLayoutTab = tab or self.currentTab
		if self.layoutQueued then return end
		self.layoutQueued = true
		task.defer(function()
			self.layoutQueued = false
			if not self.unloaded and self.main then
				self:UpdateWindowLayout(self.pendingLayoutTab or self.currentTab)
			end
		end)
	end

	function library:UpdateWindowLayout(tab)
		if not self.main then
			return false
		end

		tab = tab or self.currentTab
		local required = self:GetRequiredWindowSize(tab)
		self.main.Size = UDim2.fromOffset(required.X, required.Y)

		local columns = tab and tab.columns or {}
		local columnCount = math.max(1, #columns)
		local gap = tonumber(self.columnGap) or 8
		local holderWidth = math.max(1, required.X - 10)
		local columnWidth = math.floor((holderWidth - (gap * (columnCount + 1))) / columnCount)
		columnWidth = math.max(tonumber(self.minimumColumnWidth) or 220, columnWidth)

		for index, column in ipairs(columns) do
			if column.main then
				local x = gap + ((index - 1) * (columnWidth + gap))
				column.main.Position = UDim2.fromOffset(x, 2)
				column.main.Size = UDim2.new(0, columnWidth, 1, -4)
				local contentHeight = tonumber(column.contentHeight) or 0
				column.main.CanvasSize = UDim2.new(0, 0, 0, contentHeight)
				column.main.ScrollBarThickness = contentHeight > math.max(0, required.Y - 64) and 4 or 0
			end
		end

		-- Never uniformly scale the window. Uniform UIScale changes both width and
		-- height, which makes the full-length menu look vertically sandwiched.
		self.userScale = 1
		self.autoScale = 1
		if self.uiScale then
			self.uiScale.Scale = 1
		end
		return true
	end

	-- Kept as compatibility methods for older scripts/configs. The menu now uses
	-- horizontal layout resizing only, so these always remain at 1.
	function library:SetMenuScale(_)
		self.userScale = 1
		self.autoScale = 1
		if self.uiScale then
			self.uiScale.Scale = 1
		end
		self:UpdateWindowLayout(self.currentTab)
		return 1
	end

	function library:GetMenuScale()
		return 1
	end

	function library:Init()
		if self.unloaded then
			return nil, "xanhub has already been unloaded"
		end
		if self:IsInitialized() then
			return self
		end
		if self.initializing then
			return self
		end

		self.initializing = true
		self.lastInitError = nil

		local function traceback(message)
			if type(debug) == "table" and type(debug.traceback) == "function" then
				return debug.traceback(tostring(message), 2)
			end
			return tostring(message)
		end

		local success, initError = xpcall(function()
			self.base = library:Create("ScreenGui", {
				Name = "xanhub_ui",
				Enabled = true,
				IgnoreGuiInset = true,
				ResetOnSpawn = false,
				DisplayOrder = 999999,
				ZIndexBehavior = Enum.ZIndexBehavior.Global,
			})
			assert(self.base, "failed to create ScreenGui")

			local possibleParents = {}
			local function addParent(parent)
				if typeof(parent) == "Instance" and not table.find(possibleParents, parent) then
					table.insert(possibleParents, parent)
				end
			end
			local function addGetter(getter)
				if type(getter) == "function" then
					local ok, parent = pcall(getter)
					if ok then
						addParent(parent)
					end
				end
			end
			local function addService(name)
				local ok, service = pcall(function()
					return game:GetService(name)
				end)
				if ok and type(cloneref) == "function" then
					local cloneOk, cloned = pcall(cloneref, service)
					if cloneOk and cloned then
						service = cloned
					end
				end
				if ok then
					addParent(service)
				end
			end

			addGetter(gethui)
			addGetter(get_hidden_gui)
			addGetter(gethiddengui)
			addService("CoreGui")
			pcall(function()
				local player = playersService.LocalPlayer
				if player then
					addParent(player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5))
				end
			end)

			for _, parent in ipairs(possibleParents) do
				pcall(function()
					for _, child in ipairs(parent:GetChildren()) do
						if child:IsA("ScreenGui") and (child.Name == "xanhub_ui" or child.Name == "uwuware_ui") then
							child:Destroy()
						end
					end
				end)
			end

			if type(syn) == "table" and type(syn.protect_gui) == "function" then
				pcall(function()
					syn.protect_gui(self.base)
				end)
			elseif type(protectgui) == "function" then
				pcall(function()
					protectgui(self.base)
				end)
			end

			local parented = false
			local lastParentError = "no valid GUI parent was found"
			for _, parent in ipairs(possibleParents) do
				local ok, err = pcall(function()
					self.base.Parent = parent
				end)
				if ok and self.base.Parent ~= nil then
					parented = true
					break
				end
				lastParentError = tostring(err)
			end
			assert(parented, "failed to parent ScreenGui: " .. lastParentError)

			self.main = self:Create("ImageButton", {
				AutoButtonColor = false,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(0, 494, 0, 600),
				BackgroundColor3 = self.palette.background,
				BorderColor3 = self.palette.border,
				ScaleType = Enum.ScaleType.Tile,
				Modal = true,
				Visible = true,
				Parent = self.base,
			})
			assert(self.main, "failed to create main window")

			self.uiScale = self:Create("UIScale", {
				Scale = 1,
				Parent = self.main,
			})

			self.top = self:Create("Frame", {
				Size = UDim2.new(1, 0, 0, 50),
				BackgroundColor3 = self.palette.surfaceRaised,
				BorderColor3 = self.palette.border,
				Parent = self.main,
			})

			self.titleLabel = self:Create("TextLabel", {
				ZIndex = 3,
				Position = UDim2.new(0, 7, 0, -1),
				Size = UDim2.new(1, -14, 0, 21),
				BackgroundTransparency = 1,
				Text = self:FormatTitle(self.title),
				RichText = true,
				Font = Enum.Font.GothamSemibold,
				TextSize = 17,
				TextColor3 = Color3.new(1, 1, 1),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = self.main,
			})
			self:RegisterBrandLabel(self.titleLabel, self.title, true)

			self:AddThemeObject(self:Create("Frame", {
				ZIndex = 3,
				Size = UDim2.new(1, 0, 0, 1),
				Position = UDim2.new(0, 0, 0, 24),
				BackgroundColor3 = self.flags["Menu Accent Color"] or self.defaultAccent,
				BorderSizePixel = 0,
				Parent = self.main,
			}))

			self:Create("ImageLabel", {
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2454009026",
				ImageColor3 = Color3.new(),
				ImageTransparency = 0.45,
				Parent = self.top,
			})

			self.tabHighlight = self:Create("Frame", {
				ZIndex = 3,
				BackgroundColor3 = self.flags["Menu Accent Color"] or self.defaultAccent,
				BorderSizePixel = 0,
				Parent = self.main,
			})
			self:AddThemeObject(self.tabHighlight)

			self.columnHolder = self:Create("Frame", {
				Position = UDim2.new(0, 5, 0, 55),
				Size = UDim2.new(1, -10, 1, -60),
				BackgroundTransparency = 1,
				Parent = self.main,
			})

			self.cursor = nil
			self.cursor1 = nil

			self.tooltip = self:Create("TextLabel", {
				ZIndex = 20,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				TextSize = 15,
				Font = Enum.Font.Code,
				TextColor3 = Color3.new(1, 1, 1),
				Visible = true,
				Parent = self.base,
			})

			self:Create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 0),
				Size = UDim2.new(1, 10, 1, 0),
				Style = Enum.FrameStyle.RobloxRound,
				Parent = self.tooltip,
			})

			self:Create("ImageLabel", {
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2592362371",
				ImageColor3 = Color3.fromRGB(44, 50, 65),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(2, 2, 62, 62),
				Parent = self.main,
			})

			self:Create("ImageLabel", {
				Size = UDim2.new(1, -2, 1, -2),
				Position = UDim2.new(0, 1, 0, 1),
				BackgroundTransparency = 1,
				Image = "rbxassetid://2592362371",
				ImageColor3 = Color3.new(),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(2, 2, 62, 62),
				Parent = self.main,
			})

			self:AddConnection(self.top.InputBegan, function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					dragObject = self.main
					dragging = true
					dragStart = input.Position
					startPos = dragObject.Position
					if self.popup then
						self.popup:Close()
					end
				end
			end)
			self:AddConnection(self.top.InputChanged, function(input)
				if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
					dragInput = input
				end
			end)
			self:AddConnection(self.top.InputEnded, function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = false
				end
			end)

			function self:selectTab(tab)
				if not tab or not tab.button or tab.hidden == true or tab.button.Visible == false then
					return false
				end
				if self.currentTab == tab then
					return false
				end
				if self.popup then
					self.popup:Close()
				end
				if self.currentTab then
					pcall(function()
						self.currentTab.button.TextColor3 = Color3.fromRGB(235, 235, 235)
					end)
					for _, column in next, self.currentTab.columns do
						if column.main then
							column.main.Visible = false
						end
					end
				end
				self.currentTab = tab
				self:UpdateWindowLayout(tab)
				tab.button.TextColor3 = self.flags["Menu Accent Color"] or self.defaultAccent
				local tabWidth = tab.button.AbsoluteSize.X
				if tabWidth <= 0 then
					tabWidth = tab.button.Size.X.Offset
				end
				self:SafeTween(self.tabHighlight, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = UDim2.new(0, tab.button.Position.X.Offset, 0, 50),
					Size = UDim2.new(0, tabWidth, 0, 1),
				})
				for _, column in next, tab.columns do
					if column.main then
						column.main.Visible = true
					end
				end
				return true
			end

			function self:RefreshTabBar()
				local offset = 0
				for _, tab in ipairs(self.tabs) do
					if tab.button and tab.hidden ~= true then
						tab.button.Visible = true
						tab.button.Position = UDim2.new(0, offset, 0, 22)
						offset = offset + tab.button.Size.X.Offset
					elseif tab.button then
						tab.button.Visible = false
					end
				end
				self.tabSize = offset
				if self.currentTab and self.currentTab.button and self.currentTab.button.Visible then
					local tabWidth = self.currentTab.button.AbsoluteSize.X
					if tabWidth <= 0 then
						tabWidth = self.currentTab.button.Size.X.Offset
					end
					self:SafeTween(self.tabHighlight, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Position = UDim2.new(0, self.currentTab.button.Position.X.Offset, 0, 50),
						Size = UDim2.new(0, tabWidth, 0, 1),
					})
				end
			end

			function self:SetTabVisible(tab, visible)
				if not tab or not tab.button then
					return false
				end

				visible = visible == true
				tab.hidden = not visible

				if not visible and self.currentTab == tab then
					for _, candidate in ipairs(self.tabs) do
						if candidate ~= tab and candidate.hidden ~= true and candidate.button then
							self:selectTab(candidate)
							break
						end
					end
					for _, column in ipairs(tab.columns) do
						if column.main then
							column.main.Visible = false
						end
					end
				elseif visible and self.currentTab == tab then
					for _, column in ipairs(tab.columns) do
						if column.main then
							column.main.Visible = true
						end
					end
				end

				self:RefreshTabBar()
				return true
			end

			local firstTab
			for _, tab in next, self.tabs do
				if tab.canInit then
					local ok, err = pcall(function()
						tab:Init()
					end)
					if ok and tab.button then
						if tab.hidden == true then
							tab.button.Visible = false
							for _, column in ipairs(tab.columns) do
								if column.main then
									column.main.Visible = false
								end
							end
						else
							firstTab = firstTab or tab
						end
					else
						warn("[xanhub] Failed to initialize tab '" .. tostring(tab.title) .. "': " .. tostring(err))
					end
				end
			end
			if firstTab then
				self:selectTab(firstTab)
			else
				self:UpdateWindowLayout(nil)
			end

			local function connectViewportWatcher()
				local camera = workspace.CurrentCamera
				if camera then
					self:AddConnection(camera:GetPropertyChangedSignal("ViewportSize"), "ViewportScale", function()
						self:UpdateWindowLayout(self.currentTab)
					end)
				end
			end
			connectViewportWatcher()
			self:AddConnection(workspace:GetPropertyChangedSignal("CurrentCamera"), "CameraScaleWatcher", function()
				task.defer(function()
					connectViewportWatcher()
					self:UpdateWindowLayout(self.currentTab)
				end)
			end)

			self:AddConnection(inputService.InputEnded, function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 and self.slider then
					pcall(function()
						self.slider.slider.BorderColor3 = Color3.new()
					end)
					self.slider = nil
				end
			end)

			self:AddConnection(inputService.InputChanged, function(input)
				if not self.open or self.unloaded then
					return
				end
				if input.UserInputType == Enum.UserInputType.MouseMovement and self.slider then
					local width = self.slider.slider.AbsoluteSize.X
					if width > 0 then
						self.slider:SetValue(self.slider.min + ((input.Position.X - self.slider.slider.AbsolutePosition.X) / width) * (self.slider.max - self.slider.min))
					end
				end
				if input == dragInput and dragging and self.draggable and dragObject then
					local scale = (self.uiScale and self.uiScale.Scale) or 1
					local delta = (input.Position - dragStart) / math.max(scale, 0.01)
					local yPos = math.max(-36, startPos.Y.Offset + delta.Y)
					self:SafeTween(dragObject, TweenInfo.new(0.08, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
						Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, yPos),
					})
				end
			end)

			if self.capabilities.filesystem and self.options["Config List"] then
				task.spawn(function()
					while not self.unloaded and self.base and self.base.Parent do
						task.wait(5)
						if self.unloaded then
							break
						end
						local configOption = self.options["Config List"]
						if configOption then
							local configs = self:GetConfigs()
							for _, config in next, configs do
								if not table.find(configOption.values, config) then
									configOption:AddValue(config)
								end
							end
							for index = #configOption.values, 1, -1 do
								local config = configOption.values[index]
								if not table.find(configs, config) then
									configOption:RemoveValue(config)
								end
							end
						end
					end
				end)
			end

			self.open = true
			self.base.Enabled = true
			self.main.Visible = true
			self.uiParent = self.base.Parent
			pcall(function()
				inputService.MouseIconEnabled = self.mousestate
			end)
		end, traceback)

		self.initializing = false
		if not success then
			self.lastInitError = initError
			warn("[xanhub] Initialization warning: " .. tostring(initError))
			-- A noncritical control can fail after the window is already usable. Return
			-- the library in that case so caller assertions do not report a false failure.
			if self.base and self.main and self.base.Parent then
				self.hasInit = true
				self.initialized = true
				self.ready = true
				self:SetOpen(true)
				return self
			end
			self.hasInit = false
			self.initialized = false
			self.ready = false
			pcall(function()
				if self.base then
					self.base:Destroy()
				end
			end)
			self.base = nil
			self.main = nil
			return nil, initError
		end

		self.hasInit = true
		self.initialized = true
		self.ready = true
		self:SetAccent(self.flags["Menu Accent Color"] or self.defaultAccent)
		self:UpdateWindowLayout(self.currentTab)
		-- Place-scoped autoload after all options exist (feature modules register before Init)
		pcall(function()
			self:UpdateAutoloadLabel()
			self:TryAutoloadConfig()
		end)
		print("[xanhub " .. tostring(self.version) .. "] UI initialized | parent: " .. (self.uiParent and self.uiParent:GetFullName() or "unknown"))
		return self
	end

	library.Initialize = library.Init
	library.Start = library.Init
	library.Ready = function(self)
		return self:IsInitialized()
	end

	--LIBRARY END
	
	--custom notification thing, library required for this to work
	local LastNotification = 0
	function library:SendNotification(duration, message)
		local now = tick()
		if library.unloaded or now - LastNotification < 0.2 or not library.base then return nil end
		LastNotification = now
		if message == nil and type(duration) == "string" then
			message = duration
			duration = 2
		else
			duration = math.max(tonumber(duration) or 2, 2)
			message = message and tostring(message) or "Empty"
		end

		--create the thing
		local notification = library:Create("Frame", {
			AnchorPoint = Vector2.new(1, 1),
			Size = UDim2.new(0, 0, 0, 80),
			Position = UDim2.new(1, -5, 1, -5),
			BackgroundTransparency = 1,
			BackgroundColor3 = library.palette.surfaceRaised,
			BorderColor3 = library.palette.border,
			Parent = library.base
		})
		library:SafeTween(notification, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Size = UDim2.new(0, 240, 0, 80), BackgroundTransparency = 0})

		library:SafeTween(library:Create("TextLabel", {
			Position = UDim2.new(0, 5, 0, 25),
			Size = UDim2.new(1, -10, 0, 40),
			BackgroundTransparency = 1,
			Text = tostring(message),
			Font = Enum.Font.SourceSans,
			TextColor3 = Color3.fromRGB(255, 255, 255),
			TextSize = 18,
			TextTransparency = 1,
			TextWrapped = true,
			Parent = notification
		}), TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.3), {TextTransparency = 0})

		--bump existing notifications
		for _,notification in next, library.notifications do
			library:SafeTween(notification, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Position = UDim2.new(1, -5, 1, notification.Position.Y.Offset - 85)})
		end
		library.notifications[notification] = notification

		-- Create the remaining elements immediately. SafeTween handles either
		-- animated or instant rendering without yielding the caller.
		--create other things
		local progressBar = library:Create("Frame", {
			Position = UDim2.new(0, 0, 0, 20),
			Size = UDim2.new(0, 0, 0, 1),
			BackgroundColor3 = library.flags["Menu Accent Color"] or library.defaultAccent,
			BorderSizePixel = 0,
			Parent = notification
		})
		if progressBar then
			library:AddThemeObject(progressBar)
		end
		library:SafeTween(progressBar, TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out), {Size = UDim2.new(1, 0, 0, 1)})

		local notificationBrand = library:Create("TextLabel", {
			Position = UDim2.new(0, 4, 0, 0),
			Size = UDim2.new(0, 90, 0, 16),
			BackgroundTransparency = 1,
			Text = library:FormatBrand(library.brand),
			RichText = true,
			Font = Enum.Font.GothamSemibold,
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 16,
			TextTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = notification
		})
		library:RegisterBrandLabel(notificationBrand, library.brand)
		library:SafeTween(notificationBrand, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {TextTransparency = 0})

		--remove
		task.delay(duration, function()
			if not library or library.unloaded or not notification or notification.Parent == nil then return end
			library.notifications[notification] = nil
			--bump existing notifications down
			for _,otherNotif in next, library.notifications do
				if otherNotif.Position.Y.Offset < notification.Position.Y.Offset then
					library:SafeTween(otherNotif, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Position = UDim2.new(1, -5, 1, otherNotif.Position.Y.Offset + 85)})
				end
			end
			notification:Destroy()
		end)
		return notification
	end

	print("[xanhub " .. tostring(library.version) .. "] library loaded")
	return library

end)()
local createCombat = (function()
-- Auto Parry / Auto Feint / Camera Lock-On / Auto Stomp / Auto Revive / Auto Evasive for Balthazar.
--
-- How this game works, verified against the live client code:
--   * characters have no Humanoid and weapons are Models, so health, state and
--     the held weapon come from attributes and the game's Backpack module
--   * a fresh block press is the parry: 0.25 s window, 2.5 s cooldown, and a
--     landed parry does NOT reset the cooldown
--   * other players' swings arrive as AnimationPackets with a server timestamp,
--     50-85 ms before the animation is drawn; timing starts from that stamp
--   * the animation clip holds the exact `HitStart` times of every swing
--   * remotes that carry instances must go through the game's Net module
return function(env)
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local TweenService = game:GetService("TweenService")

	local LocalPlayer = Players.LocalPlayer
	local combat = {log = {}, version = env.version}

	combat.state = {
		-- Auto Parry
		parryEnabled = false,
		autoFeint = false,        -- unequip & re-equip fast to parry if already mid-attack
		coverage = 55,            -- % of the parry window placed before the hit
		range = 45,               -- upper limit; each swing also uses its own reach
		reachBuffer = 3,          -- extra studs on top of the measured weapon reach
		dodgeUnparryable = true,  -- roll instead of parrying hits the game marks unparryable
		pingCompensation = true,
		timingOffsetMs = 0,
		autoTune = true,
		onlyWhenArmed = true,
		blockOnCooldown = true,   -- plain block for hits the parry cooldown cannot cover
		parryProjectiles = true,  -- deflect ranged bullets, arrows, rockets, throwables & spells

		-- Camera Lock-On
		lockOnEnabled = true,     -- master enable for the Lock-On keybind
		lockOnActive = false,     -- whether currently locked onto a target
		lockFocusParry = true,    -- prioritize & focus Auto Parry on the locked target
		lockRotateChar = true,    -- smoothly face your character toward the locked target
		lockReleaseOnStomp = true,-- auto-release camera lock-on when stomping a downed target
		lockRange = 85,           -- max lock-on acquisition distance in studs
		lockOffsetX = 2.2,        -- over-the-shoulder right offset (studs)
		lockOffsetY = 1.15,       -- over-the-shoulder vertical lift (studs)
		lockKey = Enum.KeyCode.C,

		-- Auto Stomp & Auto Revive
		autoStomp = false,
		stompKey = Enum.KeyCode.B,
		stompRange = 10,
		autoRevive = false,
		reviveWhitelistOnly = true,
		reviveFriends = true,
		reviveWhitelist = {},

		-- Humanization
		chance = 100,
		humanize = false,
		jitterMs = 20,

		-- Auto Evasive
		evasiveEnabled = false,
		evasiveOnCooldownOnly = true,
		escapeGrab = true,

		-- Keys / input route
		parryKey = Enum.KeyCode.F,
		rollKey = Enum.KeyCode.Q,
		pressMode = "remote", -- "remote" | "auto" | "input"

		-- Targets
		ignoreEnabled = false,
		ignored = {},

		-- Ignore swings that are not aimed at you
		facingCheck = true,
		-- Skins use their own animation ids. Unknown swings are learned from the
		-- game's keyframe markers and pre-probed on a fast dummy rig.
		learnSkins = true,
	}

	combat.tuneMs = 0
	combat.attempts = 0
	combat.parries = 0
	combat.misses = 0
	combat.blocked = 0
	combat.whiffs = 0
	combat.rejected = 0       -- server answered BlockResult "Rejected"
	combat.refused = 0        -- press produced no parry, so no cooldown was spent
	combat.feints = 0
	combat.lastPressAt = 0
	combat.lastRollAt = 0
	combat.lastStompAt = 0
	combat.lastReviveAt = 0
	combat.lastFeintAt = 0
	combat.statusText = "Off"
	combat.statusKind = "idle"
	combat.route = nil
	combat.lastRoute = nil
	combat.keyFailures = 0
	combat.lockedTarget = nil
	combat.lockedPlayer = nil
	combat.reasons = {cooldown = 0, range = 0, facing = 0, armed = 0, busy = 0, late = 0}

	-- Hit markers of the few swings that have no HitStart.
	local FALLBACK_MARKERS = {
		Hit = true, hit = true, Hitbox = true, hitbox = true, slash = true, action = true,
		slam = true, Slam = true, stab = true, cut = true, spin = true, omg = true, ok = true,
	}

	-- Seconds from a swing's HitStart to the server judging the hit (measured
	-- 40-120 ms); used until a swing has its own measurement.
	local DEFAULT_CONTACT = 0.06

	local NON_ATTACK_COMBOS = {
		Spec_Idle = true,
		Spec_Fall = true,
		SprintEnd = true,
		Idle = true,
		Equip = true,
		Unequip = true,
	}

	local weapons = {byAnimation = {}, byName = {}}
	-- Everything learned in a fight survives a script reload for the session.
	local store = {}
	if getgenv then
		local genv = getgenv()
		genv.BalthazarLearnedStore = genv.BalthazarLearnedStore or {}
		store = genv.BalthazarLearnedStore
	end
	store.clips = store.clips or {}       -- animation id -> {hits = {seconds}, swing = bool}
	store.reach2 = store.reach2 or {}     -- key -> {contact = max contact dist, miss = min no-contact dist}
	store.contact2 = store.contact2 or {} -- key -> seconds from HitStart to the server's judgement
	local clips = store.clips
	local reachStats = store.reach2
	local contactDelay = store.contact2
	local threats = {}
	local swings = {}
	local friendCache = {}
	local ownConnections = {}
	local connections = {}

	local Game = {}
	for name, path in pairs({
		Net = "Shared.Net",
		ServerTime = "Shared.ServerTime",
		AnimationPackets = "Shared.AnimationPackets",
		Attributes = "Shared.Attributes",
		Constants = "Shared.CharacterConstants",
		Characters = "Client.Characters",
		Backpack = "Modules.Backpack",
		Link = "Modules.Packet.Link",
		Hitboxes = "Modules.Tools.Melee.Hitboxes",
	}) do
		local ok, module = pcall(function()
			local node = ReplicatedStorage
			for _, part in ipairs(string.split(path, ".")) do
				node = node:WaitForChild(part, 5)
			end
			return require(node)
		end)
		if ok and type(module) == "table" then
			Game[name] = module
		else
			warn("[balthazar] game module missing: " .. path)
		end
	end
	local Constants = Game.Constants or {}
	local lockGui = nil
	local lockDiamond = nil
	local lockInner = nil
	local lockNameLabel = nil
	local lockHpFill = nil
	local lockPulseUntil = 0
	local currentCamOffset = Vector3.zero
	local currentCamLook = nil
	local savedToolForRevive = nil
	local feintingNow = false
	local started = false
	local stopped = false

	-- Forward declarations
	local ownCharacter
	local releaseParry

	local function now()
		return os.clock()
	end

	local function clamp(value, low, high)
		if value < low then return low end
		if value > high then return high end
		return value
	end

	local function pushLog(text)
		table.insert(combat.log, 1, {time = now(), text = text})
		while #combat.log > 12 do
			table.remove(combat.log)
		end
	end

	local function setStatus(text, kind)
		combat.statusText = text
		combat.statusKind = kind or "idle"
	end

	-- Count each skip reason once per swing, not once per frame, so the
	-- decision log reflects how many swings were skipped and why.
	local function noteReason(threat, key)
		if threat then
			threat.reasonsSeen = threat.reasonsSeen or {}
			if threat.reasonsSeen[key] then return end
			threat.reasonsSeen[key] = true
		end
		combat.reasons[key] = (combat.reasons[key] or 0) + 1
	end

	local function heldItem(character)
		if not character then return nil end
		local ok, item = pcall(function() return Game.Backpack.Held(character) end)
		if ok and item then return item end
		for _, child in ipairs(character:GetChildren()) do
			if child:GetAttribute("IsTool") == true then return child end
		end
		return nil
	end

	-- The server only accepts a block from a melee weapon, never from a spell or potion.
	local function heldWeapon(character)
		local item = heldItem(character)
		return item and item:GetAttribute("IsMelee") == true and item or nil
	end

	-- Backpack.Equip finishes in a later callback that runs with executor rights, where
	-- the game's own require() throws and the weapon never comes back. Running that last
	-- step here with normal script rights equips in the same frame.
	local equipLand, equipPending = nil, nil
	pcall(function()
		for _, value in pairs(debug.getupvalues(Game.Backpack.Equip)) do
			if type(value) == "function" and debug.info(value, "n") == "Land" then
				local pending = debug.getupvalue(value, 1)
				if type(pending) == "table" then
					equipLand, equipPending = value, pending
				end
			end
		end
	end)

	local function asGameScript(callback, ...)
		if not (setthreadidentity and getthreadidentity) then return pcall(callback, ...) end
		local old = getthreadidentity()
		setthreadidentity(2)
		local result = table.pack(pcall(callback, ...))
		setthreadidentity(old)
		return table.unpack(result, 1, result.n)
	end

	local function canEquip(character, tool)
		if not equipLand then return false, "equip hook missing" end
		local ok, allowed, reason = asGameScript(Game.Backpack.CanEquip, character, tool, true)
		return ok and allowed == true, ok and reason or allowed
	end

	local function equipItem(character, tool)
		local allowed, reason = canEquip(character, tool)
		if not allowed then return false, reason end
		equipPending[character] = {tool = tool, system = true}
		local ok, failure = asGameScript(equipLand, character)
		return ok and heldItem(character) == tool, failure
	end

	local function healthOf(character)
		return tonumber(character:GetAttribute("Health")) or 100, tonumber(character:GetAttribute("MaxHealth")) or 100
	end

	-- The game encodes instances before sending; a raw FireServer is ignored.
	local function fireRemote(remote, ...)
		if Game.Net then
			return pcall(Game.Net.FireServer, remote, ...)
		end
		return pcall(remote.FireServer, remote, ...)
	end

	local function setOwn(name, value)
		local character = ownCharacter()
		if not character then return end
		pcall(function()
			if Game.Attributes then
				Game.Attributes.Set(character, name, value)
			else
				character:SetAttribute(name, value)
			end
		end)
	end

	local function pingTime()
		local ok, ping = pcall(function() return Game.Link.GetPing(LocalPlayer) end)
		if not ok or type(ping) ~= "number" or ping <= 0 then
			ok, ping = pcall(function() return LocalPlayer:GetNetworkPing() * 2 end)
		end
		return ok and type(ping) == "number" and clamp(ping, 0.005, 0.5) or 0.06
	end

	-- Press to server: half the round trip plus about one frame before it is sent.
	local function upstream()
		return pingTime() * 0.5 + 0.017
	end

	-- Server timestamp to local clock. Some packets carry no usable stamp.
	local function serverAge(stamp)
		local ok, age = pcall(function() return Game.ServerTime.Now() - stamp end)
		if ok and type(age) == "number" and age > -0.1 and age < 1 then
			return clamp(age, 0, 0.4)
		end
		return nil
	end

	local function digitsOnly(value)
		local text = tostring(value or "")
		local stripped = string.gsub(text, "[^%d]", "")
		if stripped == "" then
			return nil
		end
		return stripped
	end

	local function cacheFriendStatus(player)
		if not player or player == LocalPlayer then return end
		if friendCache[player.UserId] ~= nil then return end
		friendCache[player.UserId] = false
		task.spawn(function()
			local ok, isFriend = pcall(function()
				return LocalPlayer:IsFriendsWith(player.UserId)
			end)
			if ok and isFriend then
				friendCache[player.UserId] = true
			end
		end)
	end

	local watchedOwn = nil
	local function watchOwnCharacter(character)
		if not character or watchedOwn == character then return end
		for _, connection in ipairs(ownConnections) do
			pcall(function() connection:Disconnect() end)
		end
		table.clear(ownConnections)
		watchedOwn = character

		-- Also catches parries the player presses by hand, so the cooldown is shared.
		table.insert(ownConnections, character:GetAttributeChangedSignal("IsParrying"):Connect(function()
			if character:GetAttribute("IsParrying") == true and now() - combat.lastPressAt > 0.05 then
				combat.lastPressAt = now()
			end
		end))

		local lastHealth = healthOf(character)
		table.insert(ownConnections, character:GetAttributeChangedSignal("Health"):Connect(function()
			local health = healthOf(character)
			if health < lastHealth - 0.5 then
				combat.onDamage()
			end
			lastHealth = health
		end))
	end

	--------------------------------------------------------------------------
	-- Exact hit times, read from the animation clip itself
	--------------------------------------------------------------------------
	local clipLoading = {}
	local function readClip(animationId)
		local deadline = now() + 3
		while clipLoading[animationId] and now() < deadline do
			task.wait()
		end
		if clips[animationId] then return clips[animationId] end

		clipLoading[animationId] = true
		local ok, clip = pcall(function()
			return game:GetService("AnimationClipProvider"):GetAnimationClipAsync("rbxassetid://" .. animationId)
		end)
		clipLoading[animationId] = nil
		if not ok or not clip then return nil end

		local starts, others, hasEnd = {}, {}, false
		for _, marker in ipairs(clip:GetDescendants()) do
			if marker:IsA("KeyframeMarker") and marker.Parent:IsA("Keyframe") then
				if marker.Name == "HitStart" then
					table.insert(starts, marker.Parent.Time)
				elseif marker.Name == "HitEnd" then
					hasEnd = true
				elseif FALLBACK_MARKERS[marker.Name] then
					table.insert(others, marker.Parent.Time)
				end
			end
		end
		local hits = {}
		local source = #starts > 0 and starts or others
		table.sort(source)
		for _, hitTime in ipairs(source) do
			if #hits == 0 or hitTime - hits[#hits] > 0.035 then
				table.insert(hits, hitTime)
			end
		end
		clips[animationId] = {hits = hits, swing = #starts > 0 and hasEnd}
		return clips[animationId]
	end

	--------------------------------------------------------------------------
	-- Weapon index: animation id -> the timing data for that exact swing
	--------------------------------------------------------------------------
	local function registerAnimationRecord(id, record, recordsTable, comboKey)
		local animationId = digitsOnly(id)
		if not animationId then return false end
		if not weapons.byAnimation[animationId] then
			weapons.byAnimation[animationId] = record
		end
		if recordsTable and comboKey then
			recordsTable[tostring(comboKey)] = record
		end
		return true
	end

	-- Farthest hitbox corner from the grip: the real blade length.
	local function measureBlade(name)
		local tools = ReplicatedStorage:FindFirstChild("Tools")
		local sorcery = tools and tools:FindFirstChild("Sorcery")
		local melee = tools and tools:FindFirstChild("Melee")
		if not Game.Hitboxes or not ((sorcery and sorcery:FindFirstChild(name)) or (melee and melee:FindFirstChild(name))) then
			return nil
		end
		local longest = 0
		for _, boxes in pairs(Game.Hitboxes.LayoutAsync(name)) do
			for _, box in ipairs(boxes) do
				local half = box.size * 0.5
				for x = -1, 1, 2 do
					for y = -1, 1, 2 do
						for z = -1, 1, 2 do
							local corner = (box.offset * Vector3.new(half.X * x, half.Y * y, half.Z * z)).Magnitude
							if corner > longest and corner < 30 then longest = corner end
						end
					end
				end
			end
		end
		return longest > 0.5 and longest + (Game.Hitboxes.ReachAsync(name) or 0) or nil
	end

	function combat:BuildWeaponIndex()
		local tools = ReplicatedStorage:FindFirstChild("Tools")
		local configs = tools and tools:FindFirstChild("Configs")
		if not configs then
			return false, "Tools.Configs is missing"
		end

		table.clear(weapons.byAnimation)
		table.clear(weapons.byName)
		local indexed = 0

		for _, module in ipairs(configs:GetChildren()) do
			local ok, config = pcall(require, module)
			local attacks = ok and type(config) == "table" and type(config.animations) == "table" and config.animations.attack
			if type(attacks) == "table" and next(attacks) ~= nil then
				local name = module.Name
				local records = {}
				for combo, id in pairs(attacks) do
					local comboStr = tostring(combo)
					if not NON_ATTACK_COMBOS[comboStr] and type(id) == "number" then
						local info = type(config.attackInfo) == "table" and config.attackInfo[combo]
						info = type(info) == "table" and info or {}
						local isSpecial = string.find(comboStr, "Spec", 1, true) ~= nil
						local isGapCloser = isSpecial
							or string.find(comboStr, "Sprint", 1, true) ~= nil
							or string.find(comboStr, "Jump", 1, true) ~= nil
						local maxHit = tonumber(info.maxHitDistance) or 16
						local record = {
							weapon = name,
							combo = combo,
							hitStarts = type(info.hitStarts) == "table" and info.hitStarts or nil,
							maxHitDistance = isGapCloser and math.max(maxHit, 24) or maxHit,
							-- true, {[hit] = true}, or function(tool, swingCount)
							unparryable = info.unparryable,
							boostPower = tonumber(info.boostPower) or 0,
							isSpecial = isSpecial,
							isGapCloser = isGapCloser,
							key = name .. "#" .. comboStr,
						}
						if registerAnimationRecord(id, record, records, comboStr) then
							indexed = indexed + 1
						end
					end
				end
				weapons.byName[name] = {combos = records}
			end
		end

		if indexed == 0 then
			return false, "no attack animations found"
		end

		-- Stomps only land on downed players, who cannot parry, so only the kick counts.
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local animFolder = assets and assets:FindFirstChild("Animations")
		local kickFolder = animFolder and animFolder:FindFirstChild("Kick")
		for _, animation in ipairs(kickFolder and kickFolder:GetDescendants() or {}) do
			if animation:IsA("Animation") then
				registerAnimationRecord(animation.AnimationId, {
					weapon = "Kick", combo = animation.Name, maxHitDistance = 8, isKick = true, key = "Kick",
				})
			end
		end

		-- Load every clip up front so the first swing of a fight is already exact.
		local queue = {}
		for animationId in pairs(weapons.byAnimation) do
			if not clips[animationId] then table.insert(queue, animationId) end
		end
		for _ = 1, 8 do
			task.spawn(function()
				while not stopped and #queue > 0 do
					readClip(table.remove(queue))
				end
			end)
		end
		task.spawn(function()
			for name, entry in pairs(weapons.byName) do
				if stopped then return end
				local ok, blade = pcall(measureBlade, name)
				entry.blade = ok and blade or nil
			end
		end)

		return true, indexed
	end

	--------------------------------------------------------------------------
	-- Swings: packet arrival -> exact server hit time
	--------------------------------------------------------------------------

	-- Mirrors SharedFunctions.IsUnparryable: true, a per-hit table, or a
	-- function of (attacker tool, swing count) such as Baneblade's enchant.
	local function isUnparryableHit(record, hitIndex, attackerTool)
		local rule = record and record.unparryable
		if rule == true then return true end
		local kind = type(rule)
		if kind == "table" then
			return rule[hitIndex or 1] == true
		elseif kind == "function" then
			local ok, result = pcall(rule, attackerTool, hitIndex or 1)
			return ok and result == true
		end
		return false
	end

	-- Measured per swing, then per weapon, then overall.
	local function contactDelayFor(record)
		if record and combat.state.autoTune then
			for _, key in ipairs({record.key, record.weapon, "*"}) do
				local entry = contactDelay[key]
				if entry and entry.samples >= (key == "*" and 3 or 1) then
					return clamp(entry.value, 0, 0.18)
				end
			end
		end
		return DEFAULT_CONTACT
	end

	local function rememberContactDelay(record, sample)
		if not record or sample < -0.05 or sample > 0.3 then return end
		for _, key in ipairs({record.key, record.weapon, "*"}) do
			local entry = contactDelay[key] or {value = DEFAULT_CONTACT, samples = 0}
			contactDelay[key] = entry
			entry.value = entry.value * 0.65 + sample * 0.35
			entry.samples = entry.samples + 1
		end
		combat.tuneMs = math.floor((contactDelay["*"].value - DEFAULT_CONTACT) * 1000 + 0.5)
	end

	local function retime(swing)
		for _, threat in ipairs(swing.threats) do
			threat.paused = swing.speed <= 0.02
			if not threat.paused then
				threat.hitStartAt = swing.at + (threat.marker - swing.position) / swing.speed
				threat.hitAt = threat.hitStartAt + contactDelayFor(threat.record)
			end
		end
	end

	local function rollChance(threat)
		if combat.state.humanize then
			threat.jitter = (math.random() * 2 - 1) * (combat.state.jitterMs / 1000)
		end
		threat.skipped = math.random() * 100 > combat.state.chance
	end

	local function startSwing(swing, hits)
		if stopped or swing.cancelled then return end
		local character = swing.character
		for index, marker in ipairs(hits) do
			if marker > swing.position - 0.02 then
				local threat = {
					swing = swing,
					lifeId = swing.lifeId,
					player = swing.player,
					character = character,
					record = swing.record,
					weapon = swing.record.weapon,
					combo = tostring(swing.record.combo) .. (index > 1 and "#" .. index or ""),
					marker = marker,
					createdAt = now(),
					hitAt = math.huge,
					handled = false,
					unparryable = isUnparryableHit(swing.record, index, heldItem(character)),
				}
				rollChance(threat)
				table.insert(swing.threats, threat)
				table.insert(threats, threat)
			end
		end
		retime(swing)
	end

	local notSwing = {}
	-- A swing id that is not in the configs (new skin or weapon).
	local function learnSwing(animationId, character, clip)
		local tool = heldItem(character)
		if not clip.swing or not tool or (tool:GetAttribute("IsMelee") ~= true and not weapons.byName[tool.Name]) then
			notSwing[animationId] = true
			return nil
		end
		local record = {
			weapon = tool.Name, combo = "Skin", maxHitDistance = 24, key = tool.Name .. "#Skin_" .. animationId,
		}
		weapons.byAnimation[animationId] = record
		pushLog(string.format("learned swing: %s (%.2fs)", tool.Name, clip.hits[1]))
		return record
	end

	local function onSwingPlayed(lifeId, key, animationId, _, looped, speed, _, _, position, _, stamp)
		if stopped or looped or lifeId == Game.Characters.GetLocalId() then return end
		animationId = digitsOnly(animationId)
		if not animationId or notSwing[animationId] then return end
		local record = weapons.byAnimation[animationId]
		if not record and not combat.state.learnSkins then return end
		speed = tonumber(speed) or 1
		if speed < 0 then return end

		local startedAt = now() - (serverAge(stamp) or 0.065)
		local character = Game.Characters.GetModel(lifeId)
		if not character then return end
		local own = ownCharacter()
		local ownRoot = own and own:FindFirstChild("HumanoidRootPart")
		local root = character:FindFirstChild("HumanoidRootPart")
		if not ownRoot or not root or (root.Position - ownRoot.Position).Magnitude > combat.state.range + 40 then
			return
		end

		local swing = {
			lifeId = lifeId,
			character = character,
			player = Players:GetPlayerFromCharacter(character),
			record = record,
			position = tonumber(position) or 0,
			at = startedAt,
			speed = speed,
			threats = {},
		}
		swings[tostring(lifeId) .. ":" .. tostring(key)] = swing

		local function begin(clip)
			if not swing.record and clip then
				swing.record = learnSwing(animationId, character, clip)
			end
			if swing.record then
				startSwing(swing, clip and clip.hits or swing.record.hitStarts or {})
			end
		end
		if clips[animationId] then
			begin(clips[animationId])
		else
			task.spawn(function() begin(readClip(animationId)) end)
		end
	end

	-- Moves the swing's clock to a new position/speed (slow-down, charge, hold).
	local function reanchor(lifeId, key, speed, stamp, position)
		local swing = swings[tostring(lifeId) .. ":" .. tostring(key)]
		if not swing then return end
		local at = now() - (serverAge(stamp) or 0.065)
		swing.position = tonumber(position) or swing.position + math.max(0, at - swing.at) * swing.speed
		swing.at = at
		swing.speed = math.max(0, tonumber(speed) or 1)
		retime(swing)
	end

	-- A swing stopped before its hit started (feint, stun, parried) never lands.
	local function onSwingStopped(lifeId, key, _, stamp)
		local id = tostring(lifeId) .. ":" .. tostring(key)
		local swing = swings[id]
		if not swing then return end
		swings[id] = nil
		swing.cancelled = true
		local stoppedAt = now() - (serverAge(stamp) or 0.065)
		for _, threat in ipairs(swing.threats) do
			if threat.paused or threat.hitStartAt > stoppedAt then
				threat.cancelled = true
			end
		end
	end

	local function hookSwingPackets()
		local packets = Game.AnimationPackets
		if not packets or not Game.Characters then
			return false
		end
		local function listen(packet, callback)
			table.insert(connections, packet.OnClientEvent:Connect(function(...)
				local ok, failure = pcall(callback, ...)
				if not ok then pushLog("swing error: " .. tostring(failure)) end
			end))
		end
		listen(packets.Played, onSwingPlayed)
		listen(packets.Stopped, onSwingStopped)
		listen(packets.Adjusted, function(lifeId, key, speed, _, stamp) reanchor(lifeId, key, speed, stamp) end)
		listen(packets.HeldAt, function(lifeId, key, position) reanchor(lifeId, key, 0, nil, position) end)
		return true
	end

	--------------------------------------------------------------------------
	-- Ranged Projectiles, Throwables, & Spells Threat Detection
	--------------------------------------------------------------------------
	local function scheduleProjectileThreat(attackerChar, weaponName, comboName, origin, velocityOrDir, speedOverride, maxRadius)
		if stopped or not combat.state.parryProjectiles then return end
		local own = ownCharacter()
		if not own or attackerChar == own then return end
		local ownRoot = own:FindFirstChild("HumanoidRootPart")
		if not ownRoot then return end

		local attackerPlayer = attackerChar and Players:GetPlayerFromCharacter(attackerChar) or nil
		if attackerPlayer == LocalPlayer then return end

		local targetPos = ownRoot.Position
		if typeof(origin) ~= "Vector3" then
			local attackerRoot = attackerChar and attackerChar:FindFirstChild("HumanoidRootPart")
			origin = attackerRoot and attackerRoot.Position or nil
		end
		if not origin then return end

		local toMe = targetPos - origin
		local dist = toMe.Magnitude
		if dist < 1 or dist > 220 then return end

		local speed = tonumber(speedOverride) or 140
		local dirUnit = toMe.Unit
		if typeof(velocityOrDir) == "Vector3" and velocityOrDir.Magnitude > 0.01 then
			dirUnit = velocityOrDir.Unit
			if not speedOverride and velocityOrDir.Magnitude > 25 then
				speed = velocityOrDir.Magnitude
			end
		end

		local dot = dirUnit:Dot(toMe.Unit)
		if dot < 0.55 then return end
		local closestApproach = (toMe - dirUnit * toMe:Dot(dirUnit)).Magnitude
		local hitRadius = maxRadius or 9.5
		if closestApproach > hitRadius and dist > 12 then
			return
		end

		local flightTime = clamp(dist / math.max(speed, 25), 0.02, 2.0)
		local currentNow = now()
		local record = {
			weapon = weaponName or "Projectile",
			combo = comboName or "Shot",
			maxHitDistance = math.max(dist + 20, 60),
			isProjectile = true,
			key = tostring(weaponName or "Projectile") .. "#" .. tostring(comboName or "Shot"),
		}

		local threat = {
			player = attackerPlayer,
			character = attackerChar or own,
			weapon = record.weapon,
			combo = record.combo,
			record = record,
			isProjectile = true,
			createdAt = currentNow,
			hitAt = currentNow + flightTime,
			distance = dist,
			handled = false,
			rolled = false,
		}

		rollChance(threat)

		table.insert(threats, threat)
	end

	local function hookCombatRemotes()
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if not remotes then return end
		local toClient = remotes:FindFirstChild("ToClient")
		local toServer = remotes:FindFirstChild("ToServer")

		local function listen(remote, callback)
			if not remote or not remote:IsA("RemoteEvent") then return end
			local connection = Game.Net and Game.Net.OnClientEvent(remote, callback)
				or remote.OnClientEvent:Connect(callback)
			table.insert(connections, connection)
		end

		listen(toClient and toClient:FindFirstChild("BlockResult"), function(data)
			if stopped or type(data) ~= "table" then return end
			combat.onBlockResult(data)
		end)

		local visualizeBullet = toClient and toClient:FindFirstChild("VisualizeBullet")
		listen(visualizeBullet, function(data)
			if stopped or type(data) ~= "table" then return end
			local tool = data.Tool
			local weaponName = (typeof(tool) == "Instance" and tool.Name) or "Ranged"
			scheduleProjectileThreat(data.Char, weaponName, "Bullet", data.Origin, data.Direction, tonumber(data.Speed) or 180, 8.5)
		end)

		local throwingRemote = toServer and toServer:FindFirstChild("ThrowingWeapon")
		listen(throwingRemote, function(data)
			if stopped or type(data) ~= "table" then return end
			if data.Topic == "Throw" or data.Origin or data.Direction then
				local dir = data.Direction
				local speed = (typeof(dir) == "Vector3" and dir.Magnitude > 20) and dir.Magnitude or 160
				scheduleProjectileThreat(data.Character or data.Char, "Throwable", "Throw", data.Origin, dir, speed, 9.0)
			end
		end)

		if toClient then
			local spellRemotes = {
				{name = "Fireball", speed = 95, radius = 12},
				{name = "FrozenLightningBolt", speed = 130, radius = 12},
				{name = "RagingLightningBolt", speed = 140, radius = 12},
				{name = "SmitingLightningBolt", speed = 150, radius = 12},
				{name = "HeftyPot", speed = 85, radius = 14},
				{name = "Bomb", speed = 90, radius = 13},
				-- SpecialAttackFX is only the visual for melee specials (Strike/Slam);
				-- those swings are tracked from their animations instead.
			}
			for _, info in ipairs(spellRemotes) do
				listen(toClient:FindFirstChild(info.name), function(a1, a2, a3)
					if stopped then return end
					local data = type(a1) == "table" and a1 or (type(a2) == "table" and a2 or (type(a3) == "table" and a3 or nil))
					if not data then return end
					local char = data.Character or data.Char or (typeof(a1) == "Instance" and a1:IsA("Model") and a1) or nil
					local origin = data.Origin or data.Position or data.Start
					if origin or char then
						scheduleProjectileThreat(char, info.name, "Special", origin, data.Direction or data.Velocity, info.speed, info.radius)
					end
				end)
			end
		end
	end

	--------------------------------------------------------------------------
	-- Own state
	--------------------------------------------------------------------------
	function ownCharacter()
		local character = LocalPlayer.Character
		if character and character.Parent and character:FindFirstChild("HumanoidRootPart") then
			return character
		end
		local folder = workspace:FindFirstChild("Characters")
		local model = folder and folder:FindFirstChild(LocalPlayer.Name)
		if model and model:FindFirstChild("HumanoidRootPart") then
			return model
		end
		return nil
	end

	local function ownNumber(name, fallback)
		local character = ownCharacter()
		if not character then return fallback end
		local value = character:GetAttribute(name)
		if type(value) == "number" then return value end
		return fallback
	end

	local function ownFlag(name)
		local character = ownCharacter()
		return character ~= nil and character:GetAttribute(name) == true
	end

	local function isCurrentlyAttacking()
		local character = ownCharacter()
		if not character then return false end
		local attacking = character:GetAttribute("IsAttacking")
		if attacking and attacking ~= false then
			return true
		end
		if ownNumber("AttackDebounce", 0) > 0 or ownNumber("GlobalDebounce", 0) > 0 then
			return true
		end
		return false
	end

	local function parryWindow()
		return ownNumber("ParryFrames", Constants.ParryFrames or 0.25)
	end

	local function parryCooldown()
		return ownNumber("ParryCooldown", Constants.ParryCooldown or 2.5)
	end

	local function parryReadyIn()
		return math.max(0, combat.lastPressAt + parryCooldown() - now())
	end

	local function cannotAct()
		if ownFlag("IsDead") then return "dead" end
		if ownFlag("IsDowned") then return "downed" end
		if ownFlag("IsRagdolled") then return "ragdolled" end
		if ownFlag("IsInExecution") then return "execution" end
		if ownFlag("IsGrabbed") then return "grabbed" end
		if ownFlag("IsStunlocked") then return "stunlocked" end
		if ownFlag("IsStunned") then return "stunned" end
		if ownFlag("IsRolling") or ownFlag("IsRollingClient") then return "rolling" end
		if isCurrentlyAttacking() then
			return "attacking"
		end
		return nil
	end

	local function armed()
		local character = ownCharacter()
		if not character then return false end
		-- While Auto Feint swaps the weapon for one frame, still count as armed.
		return heldWeapon(character) ~= nil or feintingNow
	end

	local function facingMe(character, threat)
		if combat.state.lockOnActive and combat.lockedTarget and character == combat.lockedTarget then
			return true
		end
		local loose = false
		if threat then
			if threat.isProjectile then return true end
			local rec = threat.record
			if rec and rec.isSpell then
				return true
			end
			-- Lunges and specials turn while they travel, so they get a looser
			-- cone, but one aimed clearly at someone else is still ignored.
			loose = rec ~= nil and (rec.isSpecial or rec.isGapCloser) == true
		end
		local own = ownCharacter()
		if not own or not character then return true end
		local ownRoot = own:FindFirstChild("HumanoidRootPart")
		local theirRoot = character:FindFirstChild("HumanoidRootPart")
		if not ownRoot or not theirRoot then return true end
		local towardsMe = ownRoot.Position - theirRoot.Position
		local dist = towardsMe.Magnitude
		if dist < 7.5 then return true end
		local aim = theirRoot.CFrame.LookVector:Dot(towardsMe.Unit)
		if loose then
			local flatToMe = towardsMe * Vector3.new(1, 0, 1)
			if flatToMe.Magnitude < 1 then return true end
			local velocity = theirRoot.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			if velocity.Magnitude > 8 then
				-- Moving fast: judge by where they are heading.
				aim = math.max(aim, velocity.Unit:Dot(flatToMe.Unit))
			end
			return aim > 0.35
		end
		return aim > -0.05
	end

	local function distanceTo(character)
		local own = ownCharacter()
		if not own then return nil end
		local ownRoot = own:FindFirstChild("HumanoidRootPart")
		local theirRoot = character and character:FindFirstChild("HumanoidRootPart")
		if not ownRoot or not theirRoot then return nil end
		return (theirRoot.Position - ownRoot.Position).Magnitude
	end

	local function closingDistanceBonus(character, remainingTime)
		local own = ownCharacter()
		if not own or not character then return 0 end
		local ownRoot = own:FindFirstChild("HumanoidRootPart")
		local theirRoot = character:FindFirstChild("HumanoidRootPart")
		if not ownRoot or not theirRoot then return 0 end
		local toMe = ownRoot.Position - theirRoot.Position
		if toMe.Magnitude < 0.5 then return 0 end
		local relVel = theirRoot.AssemblyLinearVelocity - ownRoot.AssemblyLinearVelocity
		local closingSpeed = relVel:Dot(toMe.Unit)
		if closingSpeed <= 2 then return 0 end
		-- Sprint attacks decelerate into the swing, so cap the extrapolation.
		return clamp(closingSpeed * clamp(remainingTime or 0.25, 0.1, 0.5), 0, 10)
	end

	local function isIgnored(player, model)
		if player == LocalPlayer then return true end
		if combat.state.ignoreEnabled then
			if player and (combat.state.ignored[player.Name] or combat.state.ignored[player.DisplayName]) then
				return true
			end
			if model and combat.state.ignored[model.Name] then
				return true
			end
		end
		return false
	end

	local function isReviveWhitelisted(player, model)
		if isIgnored(player, model) then return false end
		local wl = combat.state.reviveWhitelist
		if player and (wl[player.Name] or wl[player.DisplayName]) then
			return true
		end
		if model and wl[model.Name] then
			return true
		end
		if combat.state.reviveFriends and player and friendCache[player.UserId] == true then
			return true
		end
		if not combat.state.reviveWhitelistOnly then
			return true
		end
		return false
	end

	--------------------------------------------------------------------------
	-- Input, Parry & Auto Feint (Unequip -> Re-Equip -> Parry)
	--------------------------------------------------------------------------
	local function virtualInput()
		local ok, service = pcall(function()
			return game:GetService("VirtualInputManager")
		end)
		if ok and service then return service end
		return nil
	end

	local function keyDown(key)
		local virtual = virtualInput()
		if virtual then
			local ok = pcall(function()
				virtual:SendKeyEvent(true, key, false, game)
			end)
			if ok then return "virtual" end
		end
		local press = rawget(getfenv(0), "keypress") or (getgenv and getgenv().keypress)
		if type(press) == "function" then
			local ok = pcall(press, key.Name)
			if ok then return "global" end
		end
		return nil
	end

	local function keyUp(key)
		local virtual = virtualInput()
		if virtual then
			pcall(function()
				virtual:SendKeyEvent(false, key, false, game)
			end)
		end
		local release = rawget(getfenv(0), "keyrelease") or (getgenv and getgenv().keyrelease)
		if type(release) == "function" then
			pcall(release, key.Name)
		end
	end

	local function meleeRemote()
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local toServer = remotes and remotes:FindFirstChild("ToServer")
		return toServer and toServer:FindFirstChild("MeleeRemote")
	end

	local function fireBlocking(action, explicitTool, canParry)
		local remote = meleeRemote()
		if not remote then return false end
		if action == "StopBlocking" then
			return (fireRemote(remote, action))
		end
		local tool = explicitTool or heldWeapon(ownCharacter())
		return tool ~= nil and (fireRemote(remote, action, {tool, canParry}))
	end

	function releaseParry()
		combat.guardUntil = nil
		if combat.lastRoute == "remote" then
			-- IsBlocking is only true here while the player holds block by hand.
			if not ownFlag("IsBlocking") then
				fireBlocking("StopBlocking")
			end
		else
			keyUp(combat.state.parryKey)
		end
	end

	local function pressParryInternal(explicitTool)
		local character = ownCharacter()
		if not character then
			return false, "no character"
		end

		local mode = combat.state.pressMode
		local wantRemote = mode == "remote" or (mode == "auto" and combat.route == "remote")
		local route = nil

		if not wantRemote then
			route = keyDown(combat.state.parryKey)
			if not route then
				if mode == "input" then
					return false, "input injection unavailable"
				end
				wantRemote = true
			end
		end

		local pressStamp = now()
		if wantRemote then
			if not fireBlocking("StartBlocking", explicitTool, true) then
				return false, "block remote unavailable"
			end
			route = "remote"
			combat.route = "remote"
		else
			combat.route = combat.route or "key"
			task.delay(0.2, function()
				if stopped or combat.route == "remote" then return end
				if ownFlag("IsBlocking") or ownFlag("IsParrying") then
					combat.keyFailures = 0
					return
				end
				combat.keyFailures = (combat.keyFailures or 0) + 1
				if fireBlocking("StartBlocking", explicitTool, true) then
					pushLog("key ignored; block remote used")
					combat.lastRoute = "remote"
					if combat.keyFailures >= 2 then
						combat.route = "remote"
					end
				end
			end)
		end

		combat.lastRoute = route
		combat.previousPressAt = combat.lastPressAt
		combat.lastPressAt = pressStamp
		combat.currentPressStamp = pressStamp
		combat.attempts = combat.attempts + 1
		if route == "remote" then
			-- Keeps the game's own cooldown and parry display in step. IsBlocking is
			-- left alone: the game would answer it with an early StopBlocking.
			setOwn("IsParrying", true)
		end

		local window = parryWindow()
		task.delay(window, function()
			if combat.currentPressStamp == pressStamp and route == "remote" then
				setOwn("IsParrying", false)
			end
		end)
		-- Held slightly past the window, so a late hit is blocked instead of taken.
		task.delay(window + 0.08, function()
			-- A guard raised meanwhile for a second hit is released by tick instead.
			if not stopped and combat.currentPressStamp == pressStamp and not combat.guardUntil then
				releaseParry()
			end
		end)
		return true
	end

	-- Plain block for hits that land while the parry is on cooldown.
	local function raiseGuard(untilTime)
		if combat.guardUntil then
			combat.guardUntil = math.max(combat.guardUntil, untilTime)
			return true
		end
		if ownFlag("IsBlocking") or ownNumber("Stamina", 0) < 25 then return false end
		if not fireBlocking("StartBlocking", nil, false) then return false end
		combat.lastRoute = "remote"
		combat.guardUntil = untilTime
		return true
	end

	-- Fast Unequip -> Re-equip feint to cancel your own active attack and immediately parry
	local function feintAndParry()
		local character = ownCharacter()
		if not character then
			return false, "no character"
		end
		local tool = heldWeapon(character)
		if not tool or not Game.Backpack then
			return false, "no weapon for feint"
		end

		-- Never drop the weapon when the game would not give it back.
		local allowed, reason = canEquip(character, tool)
		if not allowed then
			pushLog("feint skipped: " .. tostring(reason))
			return false, "feint not possible"
		end

		feintingNow = true
		combat.feints = (combat.feints or 0) + 1
		combat.lastFeintAt = now()

		local function clearLocks()
			setOwn("IsAttacking", false)
			setOwn("AttackDebounce", 0)
			setOwn("GlobalDebounce", 0)
		end
		pcall(Game.Backpack.Unequip, character)
		local equipped, failure = equipItem(character, tool)
		if not equipped then pushLog("re-equip failed: " .. tostring(failure)) end

		task.spawn(function()
			-- One frame, so the cancelled swing's AttackEnd reaches the server first.
			RunService.PreSimulation:Wait()
			if not stopped and (heldItem(character) == tool or equipItem(character, tool)) then
				clearLocks()
				pressParryInternal(tool)
			end
			feintingNow = false
			-- The server can still refuse the equip a moment later.
			for _ = 1, 8 do
				task.wait(0.15)
				if stopped or not character.Parent then break end
				if not heldItem(character) then equipItem(character, tool) end
			end
		end)

		pushLog("auto-feint -> parry (" .. tostring(tool.Name) .. ")")
		return true
	end

	local function pressParry(needFeint)
		if needFeint then
			return feintAndParry()
		end
		if combat.guardUntil or (ownFlag("IsBlocking") and not ownFlag("IsParrying")) then
			combat.guardUntil = nil
			fireBlocking("StopBlocking")
			task.delay(0.016, function()
				if stopped then return end
				pressParryInternal()
			end)
			return true
		end
		return pressParryInternal()
	end

	function combat:TestPress()
		local waitUntil = now() + 1.5
		while now() < waitUntil do
			if cannotAct() == nil and ownCharacter() then break end
			task.wait(0.05)
		end

		local ok, failure = pressParry(false)
		if not ok then
			return false, tostring(failure)
		end
		local deadline = now() + 0.45
		local sawBlocking, sawParrying = false, false
		while now() < deadline do
			task.wait(0.03)
			if ownFlag("IsBlocking") then sawBlocking = true end
			if ownFlag("IsParrying") then sawParrying = true end
			if sawBlocking and sawParrying then break end
		end
		local detail = string.format(
			"route=%s blocking=%s parrying=%s",
			tostring(combat.lastRoute), tostring(sawBlocking), tostring(sawParrying)
		)
		return sawParrying, detail
	end

	local function pressRoll()
		local route = keyDown(combat.state.rollKey)
		if not route then return false end
		combat.lastRollAt = now()
		task.delay(0.05, function()
			if not stopped then
				keyUp(combat.state.rollKey)
			end
		end)
		return true
	end

	--------------------------------------------------------------------------
	-- Camera Lock-On System & Native In-Game Reticle UI
	--------------------------------------------------------------------------
	local LOCK_COLOR_IDLE = Color3.fromRGB(240, 224, 170)
	local LOCK_COLOR_THREAT = Color3.fromRGB(255, 78, 78)
	local LOCK_COLOR_PARRY = Color3.fromRGB(86, 235, 138)
	local LOCK_COLOR_DOWNED = Color3.fromRGB(255, 162, 54)
	local stompReleasePending = false

	local function destroyLockGui()
		if lockGui then
			pcall(function()
				lockGui:Destroy()
			end)
			lockGui = nil
			lockDiamond = nil
			lockInner = nil
			lockNameLabel = nil
			lockHpFill = nil
		end
	end

	local function ensureLockGui(targetPart)
		if lockGui and lockGui.Parent then
			lockGui.Adornee = targetPart
			return
		end
		destroyLockGui()

		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if not playerGui then return end

		lockGui = Instance.new("BillboardGui")
		lockGui.Name = "BalthazarLockOnReticle"
		lockGui.Adornee = targetPart
		lockGui.Size = UDim2.fromOffset(140, 90)
		lockGui.AlwaysOnTop = true
		lockGui.ResetOnSpawn = false
		lockGui.LightInfluence = 0
		lockGui.Parent = playerGui

		local center = Instance.new("Frame")
		center.Name = "ReticleCenter"
		center.AnchorPoint = Vector2.new(0.5, 0.5)
		center.Position = UDim2.fromScale(0.5, 0.42)
		center.Size = UDim2.fromOffset(38, 38)
		center.BackgroundTransparency = 1
		center.Parent = lockGui

		lockDiamond = Instance.new("Frame")
		lockDiamond.Name = "OuterDiamond"
		lockDiamond.AnchorPoint = Vector2.new(0.5, 0.5)
		lockDiamond.Position = UDim2.fromScale(0.5, 0.5)
		lockDiamond.Size = UDim2.fromOffset(22, 22)
		lockDiamond.Rotation = 45
		lockDiamond.BackgroundTransparency = 1
		lockDiamond.Parent = center

		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 2
		stroke.Color = LOCK_COLOR_IDLE
		stroke.Transparency = 0.08
		stroke.Parent = lockDiamond

		lockInner = Instance.new("Frame")
		lockInner.Name = "InnerCore"
		lockInner.AnchorPoint = Vector2.new(0.5, 0.5)
		lockInner.Position = UDim2.fromScale(0.5, 0.5)
		lockInner.Size = UDim2.fromOffset(6, 6)
		lockInner.Rotation = 45
		lockInner.BackgroundColor3 = LOCK_COLOR_IDLE
		lockInner.BorderSizePixel = 0
		lockInner.Parent = center

		lockNameLabel = Instance.new("TextLabel")
		lockNameLabel.Name = "TargetName"
		lockNameLabel.AnchorPoint = Vector2.new(0.5, 0)
		lockNameLabel.Position = UDim2.new(0.5, 0, 0.42, 18)
		lockNameLabel.Size = UDim2.fromOffset(140, 15)
		lockNameLabel.BackgroundTransparency = 1
		lockNameLabel.Font = Enum.Font.GothamBold
		lockNameLabel.TextSize = 12
		lockNameLabel.TextColor3 = Color3.fromRGB(245, 242, 232)
		lockNameLabel.TextStrokeTransparency = 0.3
		lockNameLabel.Text = ""
		lockNameLabel.Parent = lockGui

		local hpBack = Instance.new("Frame")
		hpBack.Name = "HpBack"
		hpBack.AnchorPoint = Vector2.new(0.5, 0)
		hpBack.Position = UDim2.new(0.5, 0, 0.42, 34)
		hpBack.Size = UDim2.fromOffset(64, 4)
		hpBack.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
		hpBack.BackgroundTransparency = 0.2
		hpBack.BorderSizePixel = 0
		hpBack.Parent = lockGui

		local hpStroke = Instance.new("UIStroke")
		hpStroke.Thickness = 1
		hpStroke.Color = Color3.fromRGB(0, 0, 0)
		hpStroke.Transparency = 0.35
		hpStroke.Parent = hpBack

		lockHpFill = Instance.new("Frame")
		lockHpFill.Name = "HpFill"
		lockHpFill.Size = UDim2.fromScale(1, 1)
		lockHpFill.BackgroundColor3 = LOCK_COLOR_PARRY
		lockHpFill.BorderSizePixel = 0
		lockHpFill.Parent = hpBack

		-- Pop-in lock animation so it feels like a native game lock-on
		lockDiamond.Size = UDim2.fromOffset(38, 38)
		TweenService:Create(
			lockDiamond,
			TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{Size = UDim2.fromOffset(20, 20)}
		):Play()
	end

	local function isValidLockCandidate(model)
		local own = ownCharacter()
		if not model or model == own or model.Name == LocalPlayer.Name or not model:IsA("Model") then
			return false
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		if not root or healthOf(model) <= 0 or model:GetAttribute("IsDead") == true then
			return false
		end
		local player = Players:GetPlayerFromCharacter(model)
		if isIgnored(player, model) then
			return false
		end
		if combat.state.autoRevive and model:GetAttribute("IsDowned") == true and isReviveWhitelisted(player, model) then
			return false
		end
		return true
	end

	local function findBestLockTarget()
		local camera = workspace.CurrentCamera
		local own = ownCharacter()
		local ownRoot = own and own:FindFirstChild("HumanoidRootPart")
		if not camera or not ownRoot then return nil end

		local viewportCenter = camera.ViewportSize * 0.5
		local maxDist = combat.state.lockRange or 85
		local bestModel = nil
		local bestScore = math.huge

		local charsFolder = workspace:FindFirstChild("Characters")
		local candidates = charsFolder and charsFolder:GetChildren() or {}

		for _, model in ipairs(candidates) do
			if isValidLockCandidate(model) then
				local root = model:FindFirstChild("HumanoidRootPart")
				local worldDist = (root.Position - ownRoot.Position).Magnitude
				if worldDist <= maxDist then
					local screenPos, onScreen = camera:WorldToViewportPoint(root.Position + Vector3.new(0, 0.5, 0))
					if onScreen and screenPos.Z > 0 then
						local screenDist = (Vector2.new(screenPos.X, screenPos.Y) - viewportCenter).Magnitude
						local score = screenDist + worldDist * 2.2
						if score < bestScore then
							bestScore = score
							bestModel = model
						end
					end
				end
			end
		end

		-- Fallback: closest valid enemy within 25 studs even if off-screen
		if not bestModel then
			local closestDist = 25
			for _, model in ipairs(candidates) do
				if isValidLockCandidate(model) then
					local root = model:FindFirstChild("HumanoidRootPart")
					local worldDist = (root.Position - ownRoot.Position).Magnitude
					if worldDist < closestDist then
						closestDist = worldDist
						bestModel = model
					end
				end
			end
		end

		return bestModel
	end

	function combat:SetLockTarget(model)
		if not model or not isValidLockCandidate(model) then
			combat.lockedTarget = nil
			combat.lockedPlayer = nil
			combat.state.lockOnActive = false
			destroyLockGui()
			return nil
		end

		combat.lockedTarget = model
		combat.lockedPlayer = Players:GetPlayerFromCharacter(model)
		combat.state.lockOnActive = true
		local torso = model:FindFirstChild("Torso") or model:FindFirstChild("UpperTorso") or model:FindFirstChild("HumanoidRootPart")
		if torso then
			ensureLockGui(torso)
		end
		local displayName = (combat.lockedPlayer and combat.lockedPlayer.DisplayName) or model.Name
		pushLog("locked onto " .. tostring(displayName))
		return model
	end

	function combat:ToggleLockOn()
		if not combat.state.lockOnEnabled then
			if combat.state.lockOnActive then
				self:SetLockTarget(nil)
			end
			return nil
		end
		if combat.state.lockOnActive and combat.lockedTarget then
			self:SetLockTarget(nil)
			pushLog("lock-on released")
			return nil
		end
		local target = findBestLockTarget()
		return self:SetLockTarget(target)
	end

	function combat:GetLockTarget()
		return combat.lockedTarget, combat.lockedPlayer
	end

	local function stepLockOnCamera(dt)
		local frameDt = math.clamp(dt or 0.016, 0.001, 0.1)
		local own = ownCharacter()

		if stopped or not combat.state.lockOnEnabled or not combat.state.lockOnActive then
			if lockGui then
				destroyLockGui()
			end
			currentCamLook = nil
			if currentCamOffset.Magnitude > 0.01 then
				local releaseAlpha = math.clamp(1 - (0.0004 ^ frameDt), 0.08, 0.45)
				currentCamOffset = currentCamOffset:Lerp(Vector3.zero, releaseAlpha)
			elseif currentCamOffset.Magnitude > 0 then
				currentCamOffset = Vector3.zero
			end
			return
		end

		local target = combat.lockedTarget
		local ownRoot = own and own:FindFirstChild("HumanoidRootPart")
		local camera = workspace.CurrentCamera

		if not target or not target.Parent or not isValidLockCandidate(target) or not ownRoot or not camera then
			combat:SetLockTarget(nil)
			return
		end

		local targetRoot = target:FindFirstChild("HumanoidRootPart")
		local targetTorso = target:FindFirstChild("Torso") or target:FindFirstChild("UpperTorso") or targetRoot
		if not targetRoot or not targetTorso then
			combat:SetLockTarget(nil)
			return
		end

		local dist = (targetRoot.Position - ownRoot.Position).Magnitude
		if dist > (combat.state.lockRange or 85) + 25 then
			combat:SetLockTarget(nil)
			return
		end

		local targetDowned = target:GetAttribute("IsDowned") == true or target:GetAttribute("IsRagdolled") == true

		-- Auto-release lock-on when stomping a downed target (works for both manual B stomp and Auto Stomp)
		if combat.state.lockReleaseOnStomp and targetDowned and ownFlag("IsStomping") and not stompReleasePending then
			stompReleasePending = true
			task.delay(0.32, function()
				stompReleasePending = false
				if not stopped and combat.lockedTarget == target then
					combat:SetLockTarget(nil)
					pushLog("auto-released lock after stomp")
				end
			end)
		end

		-- Update in-game Lock-On Reticle UI
		ensureLockGui(targetTorso)
		if lockGui and lockDiamond and lockInner and lockNameLabel and lockHpFill then
			local player = combat.lockedPlayer or Players:GetPlayerFromCharacter(target)
			local displayName = (player and player.DisplayName ~= "" and player.DisplayName) or target.Name
			lockNameLabel.Text = targetDowned and (displayName .. " [DOWNED]") or displayName

			local health, maxHealth = healthOf(target)
			local pct = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
			lockHpFill.Size = UDim2.fromScale(pct, 1)
			if targetDowned then
				lockHpFill.BackgroundColor3 = LOCK_COLOR_DOWNED
			elseif pct >= 0.5 then
				lockHpFill.BackgroundColor3 = Color3.fromRGB(245, 200, 66):Lerp(Color3.fromRGB(86, 235, 138), (pct - 0.5) * 2)
			else
				lockHpFill.BackgroundColor3 = Color3.fromRGB(255, 68, 68):Lerp(Color3.fromRGB(245, 200, 66), pct * 2)
			end

			local targetSwinging = false
			for _, t in ipairs(threats) do
				if not t.handled and t.character == target then
					targetSwinging = true
					break
				end
			end

			local reticleColor = LOCK_COLOR_IDLE
			if now() < lockPulseUntil or ownFlag("IsParrying") then
				reticleColor = LOCK_COLOR_PARRY
			elseif targetSwinging then
				reticleColor = LOCK_COLOR_THREAT
			elseif targetDowned then
				reticleColor = LOCK_COLOR_DOWNED
			end

			local stroke = lockDiamond:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = reticleColor
			end
			lockInner.BackgroundColor3 = reticleColor
			lockInner.Rotation = (now() * 90) % 360
		end

		-- Smoothly glide over-the-shoulder offset (a little to the right and up;
		-- when the opponent is downed, smoothly elevate to a cinematic angle looking down so you can walk up and stomp)
		local inFirstPerson = own:GetAttribute("IsInFirstPerson") == true
		local baseX = combat.state.lockOffsetX or 2.2
		local baseY = combat.state.lockOffsetY or 1.15
		if targetDowned then
			baseX = baseX + 0.55
			baseY = baseY + 1.85
		end
		local desiredOffset = inFirstPerson
			and Vector3.zero
			or Vector3.new(baseX, baseY, 0)
		local offsetAlpha = math.clamp(1 - (0.0003 ^ frameDt), 0.08, 0.38)
		currentCamOffset = currentCamOffset:Lerp(desiredOffset, offsetAlpha)

		-- Smoothly orient camera toward target while preserving zoom distance & over-the-shoulder framing
		local camCFrame = camera.CFrame
		local camPos = camCFrame.Position
		if not inFirstPerson then
			camPos = camPos + camCFrame.RightVector * currentCamOffset.X + Vector3.new(0, currentCamOffset.Y, 0)
		end

		local aimPoint = targetTorso.Position + Vector3.new(0, targetDowned and -0.25 or 0.35, 0)
		local smoothAlpha = math.clamp(1 - (0.00025 ^ frameDt), 0.10, 0.48)
		if currentCamLook then
			currentCamLook = currentCamLook:Lerp(aimPoint, smoothAlpha)
		else
			currentCamLook = (camPos + camCFrame.LookVector * math.max(dist, 12)):Lerp(aimPoint, smoothAlpha)
		end

		local toAim = currentCamLook - camPos
		if toAim.Magnitude > 1.5 then
			local desiredCFrame = CFrame.lookAt(camPos, currentCamLook)
			camera.CFrame = camCFrame.Rotation:Lerp(desiredCFrame.Rotation, smoothAlpha) + camPos
			pcall(function()
				camera:SetAttribute("UnaffectedCFrame", camera.CFrame)
			end)
		end

		-- Smoothly face character horizontally toward the locked target
		if combat.state.lockRotateChar then
			local disableRotate = ownNumber("DisableRotate", 0)
			if disableRotate <= 0
				and not ownFlag("IsDead")
				and not ownFlag("IsDowned")
				and not ownFlag("IsRagdolled")
				and not ownFlag("IsInExecution")
				and not ownFlag("IsInReviveState")
			then
				local flatTarget = Vector3.new(targetRoot.Position.X, ownRoot.Position.Y, targetRoot.Position.Z)
				if (flatTarget - ownRoot.Position).Magnitude > 1.0 then
					local desiredRoot = CFrame.lookAt(ownRoot.Position, flatTarget)
					local charAlpha = math.clamp(1 - (0.0001 ^ frameDt), 0.16, 0.65)
					ownRoot.CFrame = ownRoot.CFrame:Lerp(desiredRoot, charAlpha)
				end
			end
		end
	end

	--------------------------------------------------------------------------
	-- Auto Stomp (on B) & Auto Revive (with Revive Whitelist)
	--------------------------------------------------------------------------
	local function hasImminentThreat(withinSeconds)
		local currentNow = now()
		local window = withinSeconds or 0.45
		for _, t in ipairs(threats) do
			-- Only swings that could actually reach us should hold off stomp/revive.
			local reach = combat.state.range + combat.state.reachBuffer
			local close = t.isProjectile or (t.distance or 999) <= reach
			if not t.handled and not t.skipped and close and t.character and t.character.Parent
				and not isIgnored(t.player, t.character)
			then
				local rem = t.hitAt - currentNow
				if rem >= -0.05 and rem <= window then
					return true
				end
			end
		end
		return false
	end

	local function stepAutoRevive()
		local own = ownCharacter()
		if not own then return false end

		-- If we finished reviving and have a saved weapon, re-equip it
		if savedToolForRevive and not ownFlag("IsInReviveState") and now() - combat.lastReviveAt > 0.8 then
			if heldItem(own) or savedToolForRevive.Parent == nil or now() - combat.lastReviveAt > 6 then
				savedToolForRevive = nil
			elseif cannotAct() == nil and Game.Backpack then
				equipItem(own, savedToolForRevive)
			end
		end

		if not combat.state.autoRevive then return false end
		if ownFlag("IsDead") or ownFlag("IsDowned") or ownFlag("IsRagdolled") or ownFlag("IsInExecution") then
			return false
		end
		if ownFlag("IsInReviveState") then
			setStatus("Reviving ally...", "active")
			return true
		end
		if hasImminentThreat(0.55) then
			return false
		end
		if now() - combat.lastReviveAt < 0.65 then
			return false
		end

		local ownRoot = own:FindFirstChild("HumanoidRootPart")
		if not ownRoot then return false end

		local charsFolder = workspace:FindFirstChild("Characters")
		if not charsFolder then return false end

		local bestTarget = nil
		local bestDist = 7.0

		for _, model in ipairs(charsFolder:GetChildren()) do
			if model ~= own and model.Name ~= LocalPlayer.Name and model:IsA("Model") then
				if model:GetAttribute("IsCharacter")
					and model:GetAttribute("Loaded")
					and model:GetAttribute("IsDowned") == true
					and not model:GetAttribute("IsDead")
					and not model:GetAttribute("IsInExecution")
				then
					local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
					if root then
						local dist = (root.Position - ownRoot.Position).Magnitude
						if dist <= bestDist then
							local player = Players:GetPlayerFromCharacter(model)
							if isReviveWhitelisted(player, model) then
								bestDist = dist
								bestTarget = model
							end
						end
					end
				end
			end
		end

		if not bestTarget then return false end

		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local toServer = remotes and remotes:FindFirstChild("ToServer")
		local downedRemote = toServer and toServer:FindFirstChild("DownedInteractions")
		if not downedRemote then return false end

		combat.lastReviveAt = now()
		local currentTool = heldItem(own)
		if currentTool and Game.Backpack then
			savedToolForRevive = currentTool
			pcall(Game.Backpack.Unequip, own)
		end

		local targetRoot = bestTarget.PrimaryPart or bestTarget:FindFirstChild("HumanoidRootPart")
		if targetRoot then
			pcall(function()
				ownRoot.CFrame = CFrame.lookAt(
					ownRoot.Position,
					Vector3.new(targetRoot.Position.X, ownRoot.Position.Y, targetRoot.Position.Z)
				)
			end)
		end

		fireRemote(downedRemote, {ToDo = "Revive", Target = bestTarget})

		local targetPlayer = Players:GetPlayerFromCharacter(bestTarget)
		local display = (targetPlayer and targetPlayer.DisplayName) or bestTarget.Name
		setStatus("Reviving " .. tostring(display), "active")
		pushLog("auto-reviving " .. tostring(display))
		return true
	end

	local function stepAutoStomp()
		if not combat.state.autoStomp then return end
		if ownFlag("IsDead")
			or ownFlag("IsDowned")
			or ownFlag("IsRagdolled")
			or ownFlag("IsInExecution")
			or ownFlag("IsInReviveState")
			or ownFlag("IsBlocking")
			or ownFlag("IsParrying")
			or ownFlag("IsRollingClient")
			or ownFlag("IsStunlocked")
			or ownFlag("IsStunned")
		then
			return
		end
		if ownNumber("GlobalDebounce", 0) > 0 or isCurrentlyAttacking() then
			return
		end
		if hasImminentThreat(0.45) then
			return
		end
		if now() - combat.lastStompAt < 0.88 then
			return
		end

		local own = ownCharacter()
		local ownRoot = own and own:FindFirstChild("HumanoidRootPart")
		if not own or not ownRoot then return end

		local charsFolder = workspace:FindFirstChild("Characters")
		if not charsFolder then return end

		local maxRange = combat.state.stompRange or 10
		local bestTarget = nil
		local bestDist = maxRange

		local candidates = charsFolder:GetChildren()
		local npcsFolder = charsFolder:FindFirstChild("NPCs")
		if npcsFolder then
			for _, npc in ipairs(npcsFolder:GetChildren()) do
				table.insert(candidates, npc)
			end
		end

		for _, model in ipairs(candidates) do
			if model ~= own and model.Name ~= LocalPlayer.Name and model:IsA("Model") then
				if model:GetAttribute("IsCharacter") and not model:GetAttribute("IsDead") then
					if model:GetAttribute("IsDowned") == true
						or model:GetAttribute("IsRagdolled") == true
						or model:GetAttribute("IsStunlocked") == true
					then
						local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
						if root then
							local dist = (root.Position - ownRoot.Position).Magnitude
							if dist <= bestDist then
								local player = Players:GetPlayerFromCharacter(model)
								if not isIgnored(player, model) then
									-- Never stomp someone on the Revive Whitelist!
									local shouldSaveForRevive = (combat.state.autoRevive or combat.state.reviveWhitelistOnly)
										and player
										and (combat.state.reviveWhitelist[player.Name]
											or combat.state.reviveWhitelist[player.DisplayName]
											or (combat.state.reviveFriends and friendCache[player.UserId] == true))
									if not shouldSaveForRevive then
										bestDist = dist
										bestTarget = model
									end
								end
							end
						end
					end
				end
			end
		end

		if not bestTarget then return end

		combat.lastStompAt = now()

		-- `StarterCharacterScripts.Character.Stomp` checks `not a1:GetAttribute("IsSprinting")`
		-- and triggers the native Stomp/Kick when `DoStomp == true` or when the Stomp key (B) is pressed.
		pcall(function()
			own:SetAttribute("IsSprinting", false)
			own:SetAttribute("DoStomp", true)
		end)
		if combat.state.pressMode == "input" then
			local route = keyDown(combat.state.stompKey)
			if route then
				task.delay(0.05, function()
					if not stopped then
						keyUp(combat.state.stompKey)
					end
				end)
			end
		end

		-- Also fire the `Stomp` remote at the `HitStart` frame (0.20s) so the hit never whiffs
		task.delay(0.20, function()
			if stopped or not bestTarget or not bestTarget.Parent then return end
			local currentOwn = ownCharacter()
			local currentRoot = currentOwn and currentOwn:FindFirstChild("HumanoidRootPart")
			local targetRoot = bestTarget.PrimaryPart or bestTarget:FindFirstChild("HumanoidRootPart")
			if not currentRoot or not targetRoot then return end
			if (targetRoot.Position - currentRoot.Position).Magnitude > maxRange + 2 then return end

			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local toServer = remotes and remotes:FindFirstChild("ToServer")
			local stompRemote = toServer and toServer:FindFirstChild("Stomp")
			if not stompRemote then return end

			local isRagdolled = bestTarget:GetAttribute("IsRagdolled") == true
			local hitPart = bestTarget:FindFirstChild("Head") or bestTarget:FindFirstChild("Torso") or targetRoot
			if isRagdolled then
				for _, limbName in ipairs({"Right Arm", "Left Arm", "Right Leg", "Left Leg", "Head"}) do
					local limb = bestTarget:FindFirstChild(limbName)
					if limb and not limb:GetAttribute("IsAmputated") then
						hitPart = limb
						break
					end
				end
			end

			fireRemote(stompRemote, {
				IsStomp = isRagdolled,
				Hit = hitPart,
				LV = currentRoot.CFrame.LookVector,
				Tick = workspace:GetAttribute("Tick"),
			})

			if combat.state.lockReleaseOnStomp and combat.lockedTarget == bestTarget then
				task.delay(0.15, function()
					if not stopped and combat.lockedTarget == bestTarget then
						combat:SetLockTarget(nil)
						pushLog("auto-released lock after auto-stomp")
					end
				end)
			end
		end)

		local targetPlayer = Players:GetPlayerFromCharacter(bestTarget)
		local display = (targetPlayer and targetPlayer.DisplayName) or bestTarget.Name
		setStatus("Stomping " .. tostring(display), "active")
		pushLog("auto-stomp vs " .. tostring(display))
	end

	--------------------------------------------------------------------------
	-- Outcome learning
	--------------------------------------------------------------------------
	-- How far this swing can really connect, root to root. The config's
	-- maxHitDistance is only the server's anti-cheat cap (100 on a Halberd
	-- Special), so the base is the measured blade plus arm and body width.
	local function swingReach(threat)
		local record = threat.record
		local serverCap = ((record and record.maxHitDistance) or 16) + 2
		if record and record.isKick then return 7 end
		local tool = heldItem(threat.character)
		local weapon = tool and weapons.byName[tool.Name]
		local blade = weapon and weapon.blade
		-- Arm length, then half a body width.
		local base = blade and (3 + blade + 1.5) or math.min(serverCap, 16)
		-- Only the configured lunge is added here; the attacker's actual
		-- approach speed is added live in pickThreat, so it is not counted twice.
		-- Slams that reach past the blade are learned from real contacts.
		if record and (record.boostPower or 0) > 0 then
			base = base + math.min(record.boostPower * 1.5, 6)
		end
		local stats = record and reachStats[record.key]
		if stats then
			if stats.contact then
				base = math.max(base, stats.contact + 1.5)
			end
			if stats.miss and (stats.missCount or 0) >= 2 and stats.miss > (stats.contact or 0) + 1 then
				-- A no-contact swing may simply have been aimed at someone else,
				-- so misses can trim the measured reach by at most 20%.
				local floor = math.max(base * 0.8, (stats.contact or 0) + 1.5)
				base = math.max(math.min(base, stats.miss - 0.5), floor)
			end
		end
		return math.min(base, serverCap)
	end

	local function rememberReach(record, distance, contact)
		if not record or not distance or distance <= 0 or distance > 120 then return end
		local stats = reachStats[record.key]
		if not stats then
			stats = {missCount = 0}
			reachStats[record.key] = stats
		end
		if contact then
			stats.contact = math.max(stats.contact or 0, distance)
		else
			stats.missCount = (stats.missCount or 0) + 1
			if not stats.miss or distance < stats.miss then
				stats.miss = distance
			end
		end
	end

	-- The swing a server judgement belongs to: the nearest predicted hit.
	local function matchThreat(judgedAt, lifeId)
		local best, bestError = nil, 0.3
		for _, threat in ipairs(threats) do
			local matches = not threat.resolved and not threat.paused
			if lifeId ~= nil then
				matches = matches and threat.lifeId == lifeId
			else
				matches = matches and threat.inReach
			end
			local err = math.abs(judgedAt - threat.hitAt)
			if matches and err < bestError then
				best, bestError = threat, err
			end
		end
		return best
	end

	local function labelOf(threat)
		return threat and string.format("%s (%s)", threat.weapon, tostring(threat.combo)) or "unknown hit"
	end

	-- Learn exactly when and from how far this swing connects.
	local function learnHit(threat, judgedAt)
		if not threat then return end
		threat.resolved = true
		if threat.hitStartAt then
			rememberContactDelay(threat.record, judgedAt - threat.hitStartAt)
			rememberReach(threat.record, threat.distance, true)
		end
	end

	-- How long after our press reached the server the hit was judged, in ms.
	local function marginMs(threat, judgedAt)
		return threat and threat.pressedAt and (judgedAt - threat.pressedAt - upstream()) * 1000 or nil
	end

	function combat.onBlockResult(data)
		local age = data.SentTime and serverAge(data.SentTime)
		if age then
			combat.downstream = (combat.downstream or age) * 0.8 + age * 0.2
		end
		local judgedAt = now() - (age or combat.downstream or pingTime())
		local kind = data.Type

		if kind == "Parried" or kind == "Blocked" then
			local threat = matchThreat(judgedAt, data.Attacker)
			local margin = marginMs(threat, judgedAt)
			combat.lastGuardAt = now()
			if kind == "Parried" then
				combat.parries = combat.parries + 1
				lockPulseUntil = now() + 0.45
				pushLog(string.format("PARRIED %s%s", labelOf(threat), margin and string.format(" (%.0f ms in)", margin) or ""))
			elseif margin then
				combat.blocked = combat.blocked + 1
				pushLog(string.format("early vs %s (%.0f ms in, blocked)", labelOf(threat), margin))
			else
				pushLog("blocked " .. labelOf(threat))
			end
			learnHit(threat, judgedAt)
		elseif kind == "Rejected" then
			combat.rejected = combat.rejected + 1
			if not combat.guardUntil and now() - combat.lastPressAt < 0.4 and combat.previousPressAt then
				-- The server never started this parry, so no cooldown was spent.
				combat.refused = combat.refused + 1
				combat.lastPressAt = combat.previousPressAt
				combat.previousPressAt = nil
				combat.currentPressStamp = nil
				setOwn("IsParrying", false)
				local threat = combat.pressedThreat
				if threat and not threat.retried and threat.hitAt - now() > upstream() then
					-- Still time for the next tick to press once more.
					threat.retried = true
					threat.handled = false
					threat.pressedAt = nil
				end
			end
			combat.guardUntil = nil
			pushLog(string.format("block rejected (stamina %.0f)", ownNumber("Stamina", -1)))
		elseif kind == "Break" then
			combat.guardUntil = nil
			pushLog("guard broken")
		end
	end

	function combat.onDamage()
		-- Chip damage of a hit that BlockResult already explained.
		if now() - (combat.lastGuardAt or -1) < 0.1 then return end
		local judgedAt = now() - (combat.downstream or pingTime())
		local threat = matchThreat(judgedAt)
		if not threat then return end
		local margin = marginMs(threat, judgedAt)
		if margin then
			combat.misses = combat.misses + 1
			pushLog(string.format("%s vs %s (%.0f ms in)", margin < 0 and "late" or "missed", labelOf(threat), margin))
		elseif combat.state.parryEnabled then
			pushLog(string.format("hit by %s (%s)", labelOf(threat), threat.reasonsSeen and next(threat.reasonsSeen) or "no press"))
		end
		learnHit(threat, judgedAt)
	end

	--------------------------------------------------------------------------
	-- Frame logic
	--------------------------------------------------------------------------
	local function leadTime()
		local window = parryWindow()
		local lead = window * (combat.state.coverage / 100)

		if combat.state.pingCompensation then
			-- The press must reach the server before the hit is judged there.
			lead = lead + upstream()
		end

		lead = lead - combat.state.timingOffsetMs / 1000
		return math.max(0.015, lead)
	end

	local function pickThreat()
		local best, bestLocked, bestRejected = nil, nil, nil
		local currentNow = now()
		local lockedTarget = (combat.state.lockOnActive and combat.state.lockFocusParry) and combat.lockedTarget or nil

		for _, threat in ipairs(threats) do
			if not threat.handled and not threat.skipped and threat.character and threat.character.Parent and not isIgnored(threat.player, threat.character) then
				if not threat.paused and not threat.cancelled then
					local remaining = threat.hitAt - currentNow
					if remaining >= -0.06 then
						local distance = distanceTo(threat.character) or threat.distance or 999
						threat.distance = distance

						local isLockedAttacker = (lockedTarget ~= nil and threat.character == lockedTarget)
						local baseReach = threat.reach
						if not baseReach then
							baseReach = swingReach(threat)
							threat.reach = baseReach
						end
						local velocityBonus = closingDistanceBonus(threat.character, remaining)
						local lockBonus = isLockedAttacker and 3 or 0
						local reach = baseReach + combat.state.reachBuffer + velocityBonus + lockBonus
						local maxAllowed = threat.isProjectile and math.max(combat.state.range * 2.5, 120) or math.min(combat.state.range, reach)
						local eligible = distance <= maxAllowed

						if eligible and combat.state.facingCheck and not facingMe(threat.character, threat) then
							eligible = false
						end
						threat.inReach = eligible

						if eligible then
							if isLockedAttacker then
								if not bestLocked or threat.hitAt < bestLocked.hitAt then
									bestLocked = threat
								end
							end
							if not best or threat.hitAt < best.hitAt then
								best = threat
							end
						elseif not bestRejected or threat.hitAt < bestRejected.hitAt then
							bestRejected = threat
						end
					end
				end
			end
		end

		-- When locked onto a target with Lock-On Focus enabled, prioritize the locked target!
		if lockedTarget then
			if bestLocked then
				return bestLocked, bestRejected
			end
			-- If locked target isn't currently swinging, still allow emergency parries
			-- against point-blank threats (< 12 studs) so you don't get third-partied.
			if best and (best.distance or 999) <= 12 then
				return best, bestRejected
			end
			return nil, bestRejected
		end

		return best, bestRejected
	end

	local function pruneThreats()
		local currentNow = now()
		for index = #threats, 1, -1 do
			local threat = threats[index]
			if threat.cancelled
				or currentNow - threat.createdAt > 6.5
				or currentNow - threat.hitAt > 0.35
				or not threat.character
				or not threat.character.Parent
			then
				table.remove(threats, index)
				if threat.pressedAt and not threat.resolved then
					combat.whiffs = combat.whiffs + 1
					if threat.cancelled then
						pushLog("they feinted " .. labelOf(threat))
					else
						if threat.record and not threat.isProjectile then
							rememberReach(threat.record, threat.distance, false)
						end
						pushLog(string.format("no contact %s at %.0f studs", labelOf(threat), threat.distance or 0))
					end
				end
			end
		end
	end

	local function clearThreats()
		table.clear(swings)
		table.clear(threats)
	end

	-- Finished swings are dropped on Stopped; this clears any that never got one.
	local lastSweepAt = 0
	local function sweepSwings()
		if now() - lastSweepAt < 3 then return end
		lastSweepAt = now()
		for id, swing in pairs(swings) do
			if now() - swing.at > 7 then swings[id] = nil end
		end
	end

	local function stepParry()
		local threat, rejected = pickThreat()
		if not threat then
			if combat.state.parryEnabled then
				if rejected then
					noteReason(rejected, "range")
					setStatus(string.format(
						"Out of reach %.0f (%s (%s))",
						rejected.distance or 0, rejected.weapon, tostring(rejected.combo)
					), "paused")
				elseif not ownCharacter() then
					setStatus("Waiting: respawning", "waiting")
				elseif not armed() and combat.state.onlyWhenArmed then
					setStatus("Waiting: no weapon equipped", "waiting")
				elseif combat.state.lockOnActive and combat.lockedTarget then
					local name = (combat.lockedPlayer and combat.lockedPlayer.DisplayName) or combat.lockedTarget.Name
					setStatus("Locked: " .. tostring(name), "watching")
				else
					setStatus("Watching for swings", "watching")
				end
			end
			return
		end

		local remaining = threat.hitAt - now()
		local label = string.format("%s (%s)", threat.weapon, tostring(threat.combo))

		if not combat.state.parryEnabled then
			setStatus(string.format("Incoming %s %.2fs", label, math.max(0, remaining)), "threat")
			return
		end

		if not ownCharacter() then
			noteReason(threat, "armed")
			setStatus("Waiting: respawning", "waiting")
			return
		end

		if combat.state.onlyWhenArmed and not armed() then
			noteReason(threat, "armed")
			setStatus("Waiting: no weapon equipped", "waiting")
			return
		end

		if threat.unparryable then
			-- The game would ignore the parry; never spend the cooldown on it.
			noteReason(threat, "unparryable")
			setStatus(string.format(
				"Unparryable %s %.2fs%s", label, math.max(0, remaining),
				combat.state.dodgeUnparryable and " - dodging" or ""
			), "threat")
			return
		end

		-- Only hits inside the window of our own press are covered. A parry pressed
		-- by hand has no known start time, so that one uses a short guess.
		local pressStamp = combat.currentPressStamp or 0
		local coveredUntil = now() + 0.14
		if now() - pressStamp < parryWindow() then
			coveredUntil = pressStamp + upstream() + parryWindow() - 0.02
		end
		if ownFlag("IsParrying") and threat.hitAt <= coveredUntil then
			threat.handled = true
			setStatus(string.format("Active parry covering %s", label), "active")
			return
		end

		local blocked = cannotAct()
		local needFeint = false
		if blocked then
			-- Auto Feint swaps the weapon, so only for a real swing. The debounces
			-- also run after equipping and blocking; those clear by themselves.
			local attacking = ownCharacter():GetAttribute("IsAttacking")
			local swinging = attacking and attacking ~= ""
			local viaRemote = combat.state.pressMode == "remote" or combat.route == "remote"
			if blocked == "attacking" and swinging and combat.state.autoFeint then
				needFeint = true
			elseif blocked ~= "attacking" or swinging or not viaRemote then
				-- The server accepts a block during a mere debounce, so the remote
				-- route presses on time there instead of taking the hit.
				noteReason(threat, "busy")
				setStatus("Paused: " .. blocked, "paused")
				return
			end
		end

		if remaining < -0.05 then
			threat.handled = true
			noteReason(threat, "late")
			setStatus("Too late: " .. label, "paused")
			return
		end

		local readyIn = parryReadyIn()
		if readyIn > 0 then
			noteReason(threat, "cooldown")
			if combat.state.blockOnCooldown and not needFeint and remaining <= upstream() + 0.1
				and raiseGuard(threat.hitAt + 0.14)
			then
				threat.handled = true
				setStatus("Blocking " .. label, "active")
				return
			end
			setStatus(string.format("Blocked: cooldown %.1fs", readyIn), "paused")
			return
		end

		-- Add 20ms extra lead when feinting to cover the 1-frame unequip/re-equip hop
		local lead = leadTime() + (threat.jitter or 0) + (needFeint and 0.022 or 0)
		if remaining <= lead then
			local ok, failure = pressParry(needFeint)
			if ok then
				threat.handled = true
				combat.pressedThreat = threat
				lockPulseUntil = now() + 0.4
				threat.pressedAt = now()
				if needFeint then
					setStatus(string.format("Feint + Parry %s (%.2fs)", label, math.max(0, remaining)), "active")
				else
					setStatus(string.format("Parrying %s (%.2fs)", label, math.max(0, remaining)), "active")
				end
			else
				threat.handled = true
				setStatus("Input failed: " .. tostring(failure), "error")
			end
		else
			setStatus(string.format("Incoming %s %.2fs", label, remaining), "threat")
		end
	end

	local function rollReadyIn()
		local cooldown = ownNumber("RollingCooldown", 1.3)
		local ready = combat.lastRollAt + cooldown
		local debounce = ownNumber("RollingDebounce", 0)
		if debounce > ready and debounce - now() < 10 then
			ready = debounce
		end
		return math.max(0, ready - now())
	end

	local function stepEvasive()
		local threat = pickThreat()
		if not threat then return end
		-- Unparryable hits are dodged whenever Auto Parry is on, even if Auto
		-- Roll itself is off, because a parry cannot stop them.
		local forced = threat.unparryable and combat.state.parryEnabled and combat.state.dodgeUnparryable
		if not combat.state.evasiveEnabled and not forced then return end
		if not forced and combat.state.evasiveOnCooldownOnly and parryReadyIn() <= 0 then return end
		-- Our own parry window is already covering this moment; a roll would
		-- only cancel it.
		if not forced and (ownFlag("IsParrying") or now() - (combat.currentPressStamp or 0) < parryWindow()) then
			return
		end
		if cannotAct() then return end
		if threat.character.Parent == nil then return end

		local remaining = threat.hitAt - now()
		if remaining < -0.05 or remaining > 0.45 then return end

		-- Roll i-frames are checked on the server too, so lead by the latency.
		local iframes = ownNumber("IFramesDuration", Constants.IFramesDuration or 0.22)
		local lead = iframes * 0.5 + upstream()
		if remaining > lead then return end
		if threat.rolled then return end
		if rollReadyIn() > 0 then return end

		if pressRoll() then
			threat.rolled = true
			threat.rollAt = now()
			if forced then
				threat.handled = true
			end
			setStatus(string.format(
				"%s %s (%.2fs)", forced and "Dodging unparryable" or "Rolling",
				threat.weapon, math.max(0, remaining)
			), "active")
			pushLog((forced and "dodge unparryable " or "roll vs ") .. threat.weapon)
		end
	end

	local function stepEscape()
		if not combat.state.escapeGrab then return end
		if not (ownFlag("IsGrabbed") or ownFlag("ExecutionVictim")) then return end
		if rollReadyIn() > 0 then return end
		if pressRoll() then
			setStatus("Escaping grab", "active")
		end
	end

	local function tick()
		if stopped then return end
		local own = ownCharacter()
		if own and own ~= watchedOwn then
			pcall(watchOwnCharacter, own)
		end
		sweepSwings()
		pruneThreats()
		if combat.guardUntil and now() > combat.guardUntil then
			releaseParry()
		end
		pcall(stepEscape)
		pcall(stepParry)
		pcall(stepEvasive)
		pcall(stepAutoRevive)
		pcall(stepAutoStomp)
	end

	--------------------------------------------------------------------------
	-- Lifecycle
	--------------------------------------------------------------------------
	-- The player's real binds from the game's own settings (roll defaults to
	-- C, block to MouseButton2), so simulated presses hit the right key.
	function combat:GameKeybinds()
		local result = {}
		local ok, shared = pcall(function()
			return require(ReplicatedStorage:WaitForChild("SharedFunctions", 2))
		end)
		if not ok or type(shared) ~= "table" or type(shared.GetKeybind) ~= "function" then
			return result
		end
		for field, info in pairs({
			roll = {"Rolling", Enum.KeyCode.C},
			block = {"Blocking", Enum.UserInputType.MouseButton2},
			stomp = {"Stomp", Enum.KeyCode.B},
		}) do
			local okKey, key = pcall(function()
				return shared:GetKeybind(LocalPlayer, info[1], info[2])
			end)
			if okKey and typeof(key) == "EnumItem" and key ~= Enum.KeyCode.Unknown and key ~= Enum.KeyCode.None then
				result[field] = key
			end
		end
		return result
	end

	function combat:Start()
		if started then return true end
		stopped = false
		local gameKeys = self:GameKeybinds()
		if gameKeys.roll and gameKeys.roll.EnumType == Enum.KeyCode then
			self.state.rollKey = gameKeys.roll
		end
		if gameKeys.stomp and gameKeys.stomp.EnumType == Enum.KeyCode then
			self.state.stompKey = gameKeys.stomp
		end
		local ok, detail = self:BuildWeaponIndex()
		if not ok then
			setStatus("Weapon data missing: " .. tostring(detail), "error")
		end

		local function watchPlayer(player)
			if player == LocalPlayer then return end
			cacheFriendStatus(player)
		end

		for _, player in ipairs(Players:GetPlayers()) do
			watchPlayer(player)
		end

		table.insert(connections, Players.PlayerAdded:Connect(watchPlayer))
		table.insert(connections, Players.PlayerRemoving:Connect(function(player)
			friendCache[player.UserId] = nil
			if combat.lockedPlayer == player then
				combat:SetLockTarget(nil)
			end
		end))

		if not hookSwingPackets() then
			setStatus("Swing data missing: the game changed", "error")
		end

		hookCombatRemotes()

		local function onCharacter(character)
			clearThreats()
			for _, connection in ipairs(ownConnections) do
				pcall(function()
					connection:Disconnect()
				end)
			end
			table.clear(ownConnections)
			watchOwnCharacter(character)
			pushLog("character loaded")
		end
		table.insert(connections, LocalPlayer.CharacterAdded:Connect(onCharacter))
		watchOwnCharacter(LocalPlayer.Character)
		table.insert(connections, RunService.RenderStepped:Connect(tick))

		pcall(function()
			RunService:BindToRenderStep(
				"BalthazarLockOn",
				Enum.RenderPriority.Camera.Value + 1,
				stepLockOnCamera
			)
		end)

		started = true
		setStatus("Off")
		return true
	end

	function combat:Stop()
		stopped = true
		pcall(function()
			RunService:UnbindFromRenderStep("BalthazarLockOn")
		end)
		destroyLockGui()
		combat.lockedTarget = nil
		combat.lockedPlayer = nil
		self.state.lockOnActive = false

		pcall(releaseParry)
		pcall(function()
			keyUp(combat.state.parryKey)
			keyUp(combat.state.rollKey)
			keyUp(combat.state.stompKey)
		end)
		pcall(function()
			fireBlocking("StopBlocking")
		end)

		for _, connection in ipairs(connections) do
			pcall(function()
				connection:Disconnect()
			end)
		end
		table.clear(connections)
		for _, connection in ipairs(ownConnections) do
			pcall(function()
				connection:Disconnect()
			end)
		end
		table.clear(ownConnections)
		watchedOwn = nil
		clearThreats()
		self.state.parryEnabled = false
		self.state.evasiveEnabled = false
		self.state.autoStomp = false
		self.state.autoRevive = false
		started = false
		setStatus("Off")
	end

	-- The soonest in-reach swing from this character, for the ESP highlight.
	function combat:ThreatFor(character)
		local best = nil
		local currentNow = now()
		for _, threat in ipairs(threats) do
			if threat.character == character and threat.inReach and not threat.skipped then
				local remaining = threat.hitAt - currentNow
				if remaining > -0.05 and remaining < 0.9 and (not best or remaining < best.remaining) then
					best = {
						remaining = math.max(0, remaining),
						unparryable = threat.unparryable == true,
						weapon = threat.weapon,
					}
				end
			end
		end
		return best
	end

	function combat:Status()
		return combat.statusText, combat.statusKind
	end

	function combat:Stats()
		return {
			attempts = combat.attempts,
			parries = combat.parries,
			misses = combat.misses,
			blocked = combat.blocked,
			whiffs = combat.whiffs,
			rejected = combat.rejected,
			refused = combat.refused,
			rttMs = math.floor(pingTime() * 1000 + 0.5),
			feints = combat.feints,
			tune = combat.tuneMs,
			reasons = combat.reasons,
			learned = (function()
				local count = 0
				for _ in pairs(clips) do
					count = count + 1
				end
				return count
			end)(),
		}
	end

	function combat:ParryReadyIn()
		return parryReadyIn()
	end

	function combat:Window()
		return parryWindow()
	end

	function combat:Cooldown()
		return parryCooldown()
	end

	function combat:Stamina()
		return ownNumber("Stamina", 0), ownNumber("ConstStamina", 100)
	end

	return combat
end

end)()
local createVisuals = (function()
-- Player & World visuals for Balthazar: box, display name, health bar, health %,
-- distance, live health-based chams, tracers, downed/level tags, plus world lighting
-- overrides (Fullbright, Remove Fog, Remove Blur/DoF, Time of Day, Custom Sky/Ambient Colors).
return function(env)
	local Lighting = game:GetService("Lighting")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local LocalPlayer = Players.LocalPlayer
	local visuals = {version = env.version}

	visuals.state = {
		enabled = false,
		box = true,
		name = true,
		displayName = true,
		showUsernameSub = false,
		healthBar = true,
		healthPercent = true,
		showDistance = true,
		chams = false,
		healthChams = true,
		tracer = false,
		downedTag = true,
		threatHighlight = true, -- red box + countdown on players about to hit you
		showLevel = false,

		boxColor = Color3.fromRGB(235, 235, 245),
		nameColor = Color3.fromRGB(255, 255, 255),
		healthColor = Color3.fromRGB(86, 224, 132),
		chamsColor = Color3.fromRGB(255, 84, 84),
		tracerColor = Color3.fromRGB(255, 255, 255),

		thickness = 1,
		textSize = 13,
		maxDistance = 900,
		gradientHealth = true,
		barSide = "Left",
		barWidth = 3,
		ignoreDead = true,
		fillTransparency = 0.72,

		-- World / Environment Visuals (Misc tab)
		removeFog = false,
		removeBlur = false,
		removeBloom = false,
		removeWeather = false,
		fullbright = false,
		customTimeEnabled = false,
		clockTime = 14,
		customColorEnabled = false,
		ambientColor = Color3.fromRGB(145, 155, 195),
		skyTintColor = Color3.fromRGB(160, 185, 255),
		saturationBoost = 0,
	}

	local gui, root
	local entries = {}
	local highlights = {}
	local chamsCurrentColor = {}
	local connection
	local running = false
	local drawnCount = 0

	-- Snapshot of original Lighting / Atmosphere properties so turning features off restores the game cleanly
	local baseLighting = nil
	local function captureBaseLighting()
		if baseLighting then return end
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
		local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
		local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
		local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")
		baseLighting = {
			Brightness = Lighting.Brightness,
			ClockTime = Lighting.ClockTime,
			FogEnd = Lighting.FogEnd,
			FogStart = Lighting.FogStart,
			GlobalShadows = Lighting.GlobalShadows,
			Ambient = Lighting.Ambient,
			OutdoorAmbient = Lighting.OutdoorAmbient,
			ColorShift_Top = Lighting.ColorShift_Top,
			ColorShift_Bottom = Lighting.ColorShift_Bottom,
			atmoDensity = atmo and atmo.Density or 0.3,
			atmoHaze = atmo and atmo.Haze or 1,
			atmoGlare = atmo and atmo.Glare or 0,
			atmoColor = atmo and atmo.Color or Color3.fromRGB(255, 255, 255),
			atmoDecay = atmo and atmo.Decay or Color3.fromRGB(180, 180, 180),
			ccTint = cc and cc.TintColor or Color3.fromRGB(255, 255, 255),
			ccSat = cc and cc.Saturation or 0,
			dofEnabled = dof and dof.Enabled or false,
			bloomEnabled = bloom and bloom.Enabled or true,
			sunRaysEnabled = sunRays and sunRays.Enabled or true,
		}
	end

	local function restoreLightingProperty(kind)
		if not baseLighting then return end
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
		local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
		local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
		local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")

		if kind == "fog" or kind == "all" then
			pcall(function()
				Lighting.FogEnd = baseLighting.FogEnd
				Lighting.FogStart = baseLighting.FogStart
				if atmo then
					atmo.Density = baseLighting.atmoDensity
					atmo.Haze = baseLighting.atmoHaze
					atmo.Glare = baseLighting.atmoGlare
				end
			end)
		end
		if kind == "blur" or kind == "all" then
			pcall(function()
				if dof then dof.Enabled = baseLighting.dofEnabled end
			end)
		end
		if kind == "bloom" or kind == "all" then
			pcall(function()
				if bloom then bloom.Enabled = baseLighting.bloomEnabled end
				if sunRays then sunRays.Enabled = baseLighting.sunRaysEnabled end
			end)
		end
		if kind == "fullbright" or kind == "colors" or kind == "all" then
			pcall(function()
				Lighting.Brightness = baseLighting.Brightness
				Lighting.GlobalShadows = baseLighting.GlobalShadows
				Lighting.Ambient = baseLighting.Ambient
				Lighting.OutdoorAmbient = baseLighting.OutdoorAmbient
				Lighting.ColorShift_Top = baseLighting.ColorShift_Top
				Lighting.ColorShift_Bottom = baseLighting.ColorShift_Bottom
				if atmo then
					atmo.Color = baseLighting.atmoColor
					atmo.Decay = baseLighting.atmoDecay
				end
				if cc then
					cc.TintColor = baseLighting.ccTint
					cc.Saturation = baseLighting.ccSat
				end
			end)
		end
		if kind == "time" or kind == "all" then
			pcall(function()
				workspace:SetAttribute("TimeOfDayOverride", nil)
				Lighting.ClockTime = baseLighting.ClockTime
			end)
		end
	end

	function visuals:ResetWorld(kind)
		restoreLightingProperty(kind or "all")
	end

	local function stepWorldVisuals()
		local state = visuals.state
		local anyWorldActive = state.removeFog
			or state.removeBlur
			or state.removeBloom
			or state.removeWeather
			or state.fullbright
			or state.customTimeEnabled
			or state.customColorEnabled
			or (state.saturationBoost and state.saturationBoost ~= 0)

		if not anyWorldActive then
			return
		end

		captureBaseLighting()

		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
		local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
		local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
		local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")

		if state.removeFog then
			Lighting.FogEnd = 1000000
			Lighting.FogStart = 1000000
			if atmo then
				atmo.Density = 0
				atmo.Haze = 0
				atmo.Glare = 0
			end
		end

		if state.removeWeather then
			local values = ReplicatedStorage:FindFirstChild("Values")
			local weather = values and values:FindFirstChild("Weather")
			if weather then
				for _, child in ipairs(weather:GetChildren()) do
					if child:IsA("BoolValue") and child.Value == true then
						child.Value = false
					end
				end
			end
		end

		if state.removeBlur then
			if dof then dof.Enabled = false end
			for _, effect in ipairs(Lighting:GetChildren()) do
				if effect:IsA("BlurEffect") or effect:IsA("DepthOfFieldEffect") then
					effect.Enabled = false
				end
			end
			local cam = workspace.CurrentCamera
			if cam then
				for _, effect in ipairs(cam:GetChildren()) do
					if effect:IsA("BlurEffect") or effect:IsA("DepthOfFieldEffect") then
						effect.Enabled = false
					end
				end
			end
		end

		if state.removeBloom then
			if bloom then bloom.Enabled = false end
			if sunRays then sunRays.Enabled = false end
		end

		if state.customTimeEnabled then
			local desiredTime = math.clamp(tonumber(state.clockTime) or 14, 0.05, 23.95)
			workspace:SetAttribute("TimeOfDayOverride", desiredTime)
			Lighting.ClockTime = desiredTime
		end

		if state.fullbright then
			Lighting.Brightness = 2.6
			Lighting.GlobalShadows = false
			if not state.customColorEnabled then
				Lighting.Ambient = Color3.fromRGB(185, 185, 192)
				Lighting.OutdoorAmbient = Color3.fromRGB(185, 185, 192)
			end
		end

		if state.customColorEnabled then
			Lighting.Ambient = state.ambientColor
			Lighting.OutdoorAmbient = state.ambientColor
			Lighting.ColorShift_Top = state.skyTintColor
			if atmo then
				atmo.Color = state.skyTintColor
				atmo.Decay = state.skyTintColor
			end
			if cc then
				cc.TintColor = Color3.fromRGB(255, 255, 255):Lerp(state.skyTintColor, 0.35)
			end
		end

		if cc and state.saturationBoost ~= 0 then
			cc.Saturation = (baseLighting and baseLighting.ccSat or 0) + (state.saturationBoost / 100)
		end
	end

	local function healthOf(character)
		return tonumber(character:GetAttribute("Health")) or 100, tonumber(character:GetAttribute("MaxHealth")) or 100
	end

	local function resolveCharacter(player)
		if not player then return nil end
		local character = player.Character
		if character and character.Parent and character:FindFirstChild("HumanoidRootPart") then
			return character
		end
		local folder = workspace:FindFirstChild("Characters")
		if folder then
			local model = folder:FindFirstChild(player.Name)
			if model and model:IsA("Model") and model:FindFirstChild("HumanoidRootPart") then
				return model
			end
		end
		return nil
	end

	local function ensureGui()
		if gui and gui.Parent then return end
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10)
		if not playerGui then return end
		gui = Instance.new("ScreenGui")
		gui.Name = "BalthazarVisuals"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 20
		gui.Parent = playerGui

		root = Instance.new("Frame")
		root.Name = "Root"
		root.BackgroundTransparency = 1
		root.Size = UDim2.fromScale(1, 1)
		root.Parent = gui
	end

	local function newFrame(parent, name)
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = Color3.new(1, 1, 1)
		frame.BorderSizePixel = 0
		frame.Visible = false
		frame.Parent = parent
		return frame
	end

	local function newLabel(parent, name)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 14
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeTransparency = 0.35
		label.Text = ""
		label.Visible = false
		label.Parent = parent
		return label
	end

	local function createEntry(player)
		local container = Instance.new("Frame")
		container.Name = player.Name
		container.BackgroundTransparency = 1
		container.BorderSizePixel = 0
		container.Visible = false
		container.Parent = root

		local entry = {
			player = player,
			container = container,
			top = newFrame(container, "Top"),
			bottom = newFrame(container, "Bottom"),
			left = newFrame(container, "Left"),
			right = newFrame(container, "Right"),
			nameLabel = newLabel(container, "Name"),
			distanceLabel = newLabel(container, "Distance"),
			healthBack = newFrame(container, "HealthBack"),
			healthFill = newFrame(container, "HealthFill"),
			healthText = newLabel(container, "HealthText"),
			downedLabel = newLabel(container, "Downed"),
			tracer = newFrame(root, "Tracer-" .. player.Name),
		}
		entry.healthBack.BackgroundColor3 = Color3.fromRGB(15, 15, 18)
		entry.healthFill.Parent = entry.healthBack
		entry.healthFill.BackgroundColor3 = Color3.fromRGB(86, 224, 132)
		entries[player] = entry
		return entry
	end

	local function boundsOf(character, camera)
		local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
		local any = false

		for _, part in ipairs(character:GetChildren()) do
			if part:IsA("BasePart") and part.Transparency < 1 then
				local size = part.Size * 0.5
				local cframe = part.CFrame
				for xs = -1, 1, 2 do
					for ys = -1, 1, 2 do
						for zs = -1, 1, 2 do
							local world = cframe * Vector3.new(size.X * xs, size.Y * ys, size.Z * zs)
							local screen = camera:WorldToViewportPoint(world)
							if screen.Z > 0 then
								any = true
								if screen.X < minX then minX = screen.X end
								if screen.Y < minY then minY = screen.Y end
								if screen.X > maxX then maxX = screen.X end
								if screen.Y > maxY then maxY = screen.Y end
							end
						end
					end
				end
			end
		end

		if not any or maxX <= minX or maxY <= minY then
			return nil
		end
		return minX, minY, maxX, maxY
	end

	local COLOR_HIGH = Color3.fromRGB(72, 232, 122)
	local COLOR_MID = Color3.fromRGB(245, 200, 66)
	local COLOR_LOW = Color3.fromRGB(255, 64, 64)
	local COLOR_DOWNED = Color3.fromRGB(255, 152, 56)
	local COLOR_THREAT = Color3.fromRGB(255, 58, 58)
	local COLOR_UNPARRYABLE = Color3.fromRGB(255, 140, 0)

	local function computeHealthGradient(percent)
		local p = math.clamp(percent or 0, 0, 1)
		if p >= 0.5 then
			return COLOR_MID:Lerp(COLOR_HIGH, (p - 0.5) * 2)
		else
			return COLOR_LOW:Lerp(COLOR_MID, p * 2)
		end
	end

	local function healthColor(percent)
		if not visuals.state.gradientHealth then
			return visuals.state.healthColor
		end
		return computeHealthGradient(percent)
	end

	local function formatPlayerName(player)
		local state = visuals.state
		local display = player.DisplayName
		local username = player.Name
		local baseName
		if state.displayName and type(display) == "string" and display ~= "" then
			if state.showUsernameSub and display ~= username then
				baseName = string.format("%s (@%s)", display, username)
			else
				baseName = display
			end
		else
			baseName = username
		end

		if state.showLevel then
			local level = player:GetAttribute("Level")
			if level then
				baseName = tostring(level) .. " | " .. baseName
			end
		end
		return baseName
	end

	local function setVisible(entry, visible)
		entry.container.Visible = visible
		if not visible then
			for _, key in ipairs({ "top", "bottom", "left", "right", "nameLabel", "distanceLabel", "healthBack", "healthFill", "healthText", "downedLabel", "tracer" }) do
				entry[key].Visible = false
			end
		end
	end

	local function updateEntry(entry, character, camera, viewport)
		local player = entry.player
		local state = visuals.state

		if player == LocalPlayer or not character or not character.Parent then
			setVisible(entry, false)
			return false
		end

		local health, maxHealth = healthOf(character)
		if state.ignoreDead and (health <= 0 or character:GetAttribute("IsDead") == true) then
			setVisible(entry, false)
			return false
		end

		local head = character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
		local ownChar = resolveCharacter(LocalPlayer)
		local ownRoot = ownChar and ownChar:FindFirstChild("HumanoidRootPart")
		local reference = character:FindFirstChild("HumanoidRootPart") or head
		if not head or not reference then
			setVisible(entry, false)
			return false
		end

		local distance = ownRoot and (reference.Position - ownRoot.Position).Magnitude or 0
		if distance > state.maxDistance then
			setVisible(entry, false)
			return false
		end

		local minX, minY, maxX, maxY = boundsOf(character, camera)
		if not minX then
			setVisible(entry, false)
			return false
		end

		local width = maxX - minX
		local height = maxY - minY
		if width < 4 or height < 4 then
			setVisible(entry, false)
			return false
		end

		entry.container.Visible = true
		entry.container.Position = UDim2.fromOffset(minX, minY)
		entry.container.Size = UDim2.fromOffset(width, height)

		local thickness = state.thickness
		-- A swing from this player that can reach you turns the box red
		-- (orange when the game marks the hit unparryable).
		local threatInfo = nil
		if state.threatHighlight and visuals.combat and visuals.combat.ThreatFor then
			local ok, info = pcall(visuals.combat.ThreatFor, visuals.combat, character)
			threatInfo = ok and info or nil
		end
		local boxColor = state.boxColor
		if threatInfo then
			boxColor = threatInfo.unparryable and COLOR_UNPARRYABLE or COLOR_THREAT
			thickness = math.max(thickness, 2)
		end
		local boxVisible = state.box or threatInfo ~= nil

		entry.top.Visible = boxVisible
		entry.bottom.Visible = boxVisible
		entry.left.Visible = boxVisible
		entry.right.Visible = boxVisible
		if boxVisible then
			entry.top.Position = UDim2.fromOffset(0, 0)
			entry.top.Size = UDim2.new(1, 0, 0, thickness)
			entry.bottom.Position = UDim2.new(0, 0, 1, -thickness)
			entry.bottom.Size = UDim2.new(1, 0, 0, thickness)
			entry.left.Position = UDim2.fromOffset(0, 0)
			entry.left.Size = UDim2.new(0, thickness, 1, 0)
			entry.right.Position = UDim2.new(1, -thickness, 0, 0)
			entry.right.Size = UDim2.new(0, thickness, 1, 0)
			for _, key in ipairs({ "top", "bottom", "left", "right" }) do
				entry[key].BackgroundColor3 = boxColor
			end
		end

		entry.nameLabel.Visible = state.name
		if state.name then
			entry.nameLabel.Text = formatPlayerName(player)
			entry.nameLabel.TextColor3 = state.nameColor
			entry.nameLabel.TextSize = state.textSize
			entry.nameLabel.TextXAlignment = Enum.TextXAlignment.Center
			entry.nameLabel.AnchorPoint = Vector2.new(0.5, 0)
			entry.nameLabel.Size = UDim2.new(0, 260, 0, state.textSize + 4)
			entry.nameLabel.Position = UDim2.new(0.5, 0, 0, -(state.textSize + 6))
		end

		entry.distanceLabel.Visible = state.showDistance
		if state.showDistance then
			entry.distanceLabel.Text = string.format("%d studs", math.floor(distance + 0.5))
			entry.distanceLabel.TextColor3 = state.nameColor
			entry.distanceLabel.TextSize = math.max(9, state.textSize - 3)
			entry.distanceLabel.TextXAlignment = Enum.TextXAlignment.Center
			entry.distanceLabel.AnchorPoint = Vector2.new(0.5, 0)
			entry.distanceLabel.Size = UDim2.new(0, 160, 0, state.textSize)
			entry.distanceLabel.Position = UDim2.new(0.5, 0, 1, 2)
		end

		local percent = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
		local side = state.barSide == "Right" and 1 or -1
		local barWidth = state.barWidth

		entry.healthBack.Visible = state.healthBar
		entry.healthFill.Visible = state.healthBar
		if state.healthBar then
			local xOffset = side < 0 and -(barWidth + 2) or 1
			entry.healthBack.Position = UDim2.new(side < 0 and 0 or 1, xOffset, 0, 0)
			entry.healthBack.Size = UDim2.new(0, barWidth, 1, 0)
			entry.healthFill.Position = UDim2.new(0, 0, 1, 0)
			entry.healthFill.AnchorPoint = Vector2.new(0, 1)
			entry.healthFill.Size = UDim2.new(1, 0, percent, 0)
			entry.healthFill.BackgroundColor3 = healthColor(percent)
		end

		entry.healthText.Visible = state.healthPercent
		if state.healthPercent then
			entry.healthText.Text = string.format("%d%%", math.floor(percent * 100 + 0.5))
			entry.healthText.TextColor3 = healthColor(percent)
			entry.healthText.TextSize = math.max(9, state.textSize - 3)
			entry.healthText.Size = UDim2.new(0, 40, 0, state.textSize)
			entry.healthText.Position = UDim2.new(0, side < 0 and -(barWidth + 44) or (barWidth + 4), 1, -state.textSize)
			entry.healthText.TextXAlignment = side < 0 and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
		end

		local downed = character:GetAttribute("IsDowned") == true
		local showTag = (state.downedTag and downed) or (threatInfo ~= nil and not downed)
		entry.downedLabel.Visible = showTag
		if showTag then
			if downed then
				entry.downedLabel.Text = "DOWNED"
				entry.downedLabel.TextColor3 = Color3.fromRGB(255, 196, 92)
			else
				entry.downedLabel.Text = string.format(
					"%s %.2fs", threatInfo.unparryable and "UNPARRYABLE" or "SWING", threatInfo.remaining
				)
				entry.downedLabel.TextColor3 = boxColor
			end
			entry.downedLabel.TextSize = math.max(10, state.textSize - 2)
			entry.downedLabel.Size = UDim2.new(1, 0, 0, state.textSize + 2)
			entry.downedLabel.Position = UDim2.new(0, 0, 1, state.textSize + 4)
		end

		local onScreen = maxX > 0 and minX < viewport.X and maxY > 0 and minY < viewport.Y
		entry.tracer.Visible = state.tracer and onScreen
		if state.tracer and onScreen then
			local from = Vector2.new(viewport.X / 2, viewport.Y)
			local to = Vector2.new(minX + width / 2, maxY)
			local delta = to - from
			local length = delta.Magnitude
			entry.tracer.BackgroundColor3 = state.tracerColor
			entry.tracer.AnchorPoint = Vector2.new(0, 0.5)
			entry.tracer.Position = UDim2.fromOffset(from.X, from.Y)
			entry.tracer.Size = UDim2.fromOffset(math.max(length, 0), 1)
			entry.tracer.Rotation = math.deg(math.atan2(delta.Y, delta.X))
		end

		return true
	end

	local function updateChams(player, character)
		local state = visuals.state
		local existing = highlights[player]

		if not state.chams or player == LocalPlayer or not character or not character.Parent then
			if existing then
				existing:Destroy()
				highlights[player] = nil
				chamsCurrentColor[player] = nil
			end
			return
		end

		local health, maxHealth = healthOf(character)
		if state.ignoreDead and (health <= 0 or character:GetAttribute("IsDead") == true) then
			if existing then
				existing:Destroy()
				highlights[player] = nil
				chamsCurrentColor[player] = nil
			end
			return
		end

		local targetColor = state.chamsColor
		if state.healthChams then
			if character:GetAttribute("IsDowned") == true then
				targetColor = COLOR_DOWNED
			else
				local percent = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
				targetColor = computeHealthGradient(percent)
			end
		end

		local current = chamsCurrentColor[player]
		if current then
			current = current:Lerp(targetColor, 0.22)
		else
			current = targetColor
		end
		chamsCurrentColor[player] = current

		if existing and existing.Parent == character then
			existing.Adornee = character
			existing.FillColor = current
			existing.FillTransparency = state.fillTransparency
			existing.OutlineColor = state.healthChams and current or state.boxColor
			existing.OutlineTransparency = 0.25
			return
		end
		if existing then
			existing:Destroy()
			highlights[player] = nil
		end

		local highlight = Instance.new("Highlight")
		highlight.Name = "BalthazarChams"
		highlight.Adornee = character
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.FillColor = current
		highlight.FillTransparency = state.fillTransparency
		highlight.OutlineColor = state.healthChams and current or state.boxColor
		highlight.OutlineTransparency = 0.25
		highlight.Parent = character
		highlights[player] = highlight
	end

	local function clearAll()
		for player, entry in pairs(entries) do
			setVisible(entry, false)
			entry.container:Destroy()
			entries[player] = nil
		end
		for player, highlight in pairs(highlights) do
			pcall(function()
				highlight:Destroy()
			end)
			highlights[player] = nil
			chamsCurrentColor[player] = nil
		end
		drawnCount = 0
	end

	local function render()
		if not running then return end
		pcall(stepWorldVisuals)

		local state = visuals.state
		if not state.enabled then
			if drawnCount > 0 or next(highlights) ~= nil then
				clearAll()
			end
			return
		end

		ensureGui()
		if not root or not root.Parent then return end

		local camera = workspace.CurrentCamera
		if not camera then return end
		local viewport = camera.ViewportSize

		local count = 0
		for _, player in ipairs(Players:GetPlayers()) do
			local character = resolveCharacter(player)
			local entry = entries[player] or createEntry(player)
			local shown = updateEntry(entry, character, camera, viewport)
			if shown then
				count = count + 1
			end
			pcall(updateChams, player, character)
		end

		for player, entry in pairs(entries) do
			if not player.Parent then
				entry.container:Destroy()
				entries[player] = nil
				local highlight = highlights[player]
				if highlight then
					highlight:Destroy()
					highlights[player] = nil
				end
				chamsCurrentColor[player] = nil
			end
		end

		drawnCount = count
	end

	function visuals:Start()
		if running then return true end
		running = true
		ensureGui()
		connection = RunService.RenderStepped:Connect(function()
			local ok, failure = pcall(render)
			if not ok then
				warn("[balthazar] visuals: " .. tostring(failure))
			end
		end)
		return true
	end

	function visuals:Stop()
		self.state.enabled = false
		self.state.removeFog = false
		self.state.removeBlur = false
		self.state.removeBloom = false
		self.state.removeWeather = false
		self.state.fullbright = false
		self.state.customTimeEnabled = false
		self.state.customColorEnabled = false
		self.state.saturationBoost = 0
		restoreLightingProperty("all")
		clearAll()
		if connection then
			pcall(function()
				connection:Disconnect()
			end)
			connection = nil
		end
		running = false
	end

	function visuals:Destroy()
		self:Stop()
		if gui then
			pcall(function()
				gui:Destroy()
			end)
			gui = nil
			root = nil
		end
	end

	function visuals:Count()
		return drawnCount
	end

	function visuals:SetVisible(enabled)
		self.state.enabled = enabled == true
		if not self.state.enabled then
			clearAll()
		end
	end

	return visuals
end

end)()
local startMenu = (function()
-- xanhub | Balthazar - menu, settings and feature wiring.
--
-- The panel is built on the bundled xanhub base. Every option below is new for
-- this game; nothing is carried over from another title.
return function(library, createCombat, createVisuals)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local LocalPlayer = Players.LocalPlayer

	local VERSION = "1.2.0"

	-- Loading the script again replaces the previous instance instead of stacking
	-- a second panel on top of it.
	if getgenv then
		local environment = getgenv()
		local previous = environment.BalthazarApi
		if previous and type(previous.Unload) == "function" then
			-- Unloading switches every toggle off, and each toggle callback saves.
			-- Keep the settings from before the unload so a re-run restores them.
			local snapshot = environment.BalthazarSavedBeforeLoad or table.clone(environment.BalthazarSaved or {})
			pcall(function()
				previous:Unload()
			end)
			environment.BalthazarSaved = snapshot
			environment.BalthazarApi = nil
			environment.BalthazarLibrary = nil
		end
		environment.BalthazarSavedBeforeLoad = nil
	end

	-- Ensure library's saved mouse state is true (Balthazar's crosshair script sets
	-- MouseIconEnabled = false during gameplay, which otherwise tricks xanhub-ui into
	-- hiding the cursor when opening the menu).
	library.mousestate = true

	local combat = createCombat({library = library, version = VERSION})
	local visuals = createVisuals({library = library, version = VERSION})
	local api = {version = VERSION, combat = combat, visuals = visuals}
	visuals.combat = combat

	local combatState = combat.state
	local visualState = visuals.state

	local function savedTable()
		if not getgenv then return {} end
		local environment = getgenv()
		environment.BalthazarSaved = environment.BalthazarSaved or {}
		return environment.BalthazarSaved
	end
	local saved = savedTable()
	-- Building the UI fires every toggle callback with its default, and each
	-- callback saves. Restore from a copy taken before any of that happens.
	local initial = table.clone(saved)

	local parryLabel, lockLabel, evasiveLabel, espLabel, keysLabel
	local parryKeyOption, rollKeyOption, stompBindOption, lockKeyOption, pressModeOption
	local dodgeUnparryableToggle, blockCooldownToggle
	local parryToggle, autoFeintToggle, evasiveToggle, stompToggle, reviveToggle, espToggle, chamsToggle
	local fullbrightToggle, noFogToggle, noBlurToggle, noBloomToggle, noWeatherToggle, customTimeToggle, customColorToggle
	local startupToggle = {state = true}
	local ignoreListOption, reviveListOption

	local function saveState()
		saved.parry = combatState.parryEnabled
		saved.feintSwap = combatState.autoFeint
		saved.evasive = combatState.evasiveEnabled
		saved.esp = visualState.enabled
		saved.chams = visualState.chams
		saved.healthChams = visualState.healthChams
		saved.displayName = visualState.displayName
		saved.range = combatState.range
		saved.buffer = combatState.reachBuffer
		saved.reachModel = 2
		saved.dodgeUnparryable = combatState.dodgeUnparryable
		saved.blockOnCooldown = combatState.blockOnCooldown
		saved.coverage = combatState.coverage
		saved.offset = combatState.timingOffsetMs
		saved.chance = combatState.chance
		saved.autoTune = combatState.autoTune
		saved.facing = combatState.facingCheck
		saved.projectiles = combatState.parryProjectiles
		saved.lockOnEnabled = combatState.lockOnEnabled
		saved.lockFocusParry = combatState.lockFocusParry
		saved.lockRotateChar = combatState.lockRotateChar
		saved.lockReleaseOnStomp = combatState.lockReleaseOnStomp
		if lockKeyOption and lockKeyOption.key then
			saved.lockKey = lockKeyOption.key
		end
		if stompBindOption and stompBindOption.key then
			saved.stompBind = stompBindOption.key
		end
		saved.autoStomp = combatState.autoStomp
		saved.autoRevive = combatState.autoRevive
		saved.reviveFriends = combatState.reviveFriends
		saved.reviveWhitelistOnly = combatState.reviveWhitelistOnly
		saved.fullbright = visualState.fullbright
		saved.removeFog = visualState.removeFog
		saved.removeBlur = visualState.removeBlur
		saved.removeBloom = visualState.removeBloom
		saved.removeWeather = visualState.removeWeather
		saved.customTimeEnabled = visualState.customTimeEnabled
		saved.clockTime = visualState.clockTime
		saved.customColorEnabled = visualState.customColorEnabled
	end

	local COLOR_READY = Color3.fromRGB(86, 224, 132)
	local COLOR_WAIT = Color3.fromRGB(230, 190, 92)
	local COLOR_OFF = Color3.fromRGB(150, 156, 172)

	local function notify(message)
		library:SendNotification(2, message)
	end

	local function setLabel(option, text, color)
		if not option then return end
		local target = option.title
		if not target then return end
		target.Text = text
		if color then
			target.TextColor3 = color
		end
	end

	local function enumKey(name)
		if type(name) ~= "string" or name == "none" then return nil end
		local ok, key = pcall(function()
			return Enum.KeyCode[name]
		end)
		if ok and key then return key end
		return nil
	end

	local function buildServerPlayerNames()
		local names = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= LocalPlayer then
				table.insert(names, player.Name)
			end
		end
		table.sort(names)
		return names
	end

	------------------------------------------------------------------
	-- Combat
	------------------------------------------------------------------
	library.preferredColumnWidth = 330
	library.minimumColumnWidth = 300
	library.minimumWindowWidth = 700
	library.columnGap = 10
	library.windowHeight = 640

	local combatTab = library:AddTab("Combat")
	local parryColumn = combatTab:AddColumn()
	local utilityColumn = combatTab:AddColumn()

	local parrySection = parryColumn:AddSection("Auto Parry")
	parryToggle = parrySection:AddToggle({
		text = "Auto Parry",
		flag = "BalthazarAutoParry",
		state = false,
		tip = "Presses the game's own parry input so the window covers an incoming swing. Balthazar parries on a fresh block press.",
		callback = function(state)
			combatState.parryEnabled = state == true
			saveState()
			notify(combatState.parryEnabled and "Auto Parry on" or "Auto Parry off")
			if not combatState.parryEnabled then
				setLabel(parryLabel, "Off", COLOR_OFF)
			end
		end,
	})
	parryLabel = parrySection:AddLabel("Off")

	autoFeintToggle = parrySection:AddToggle({
		text = "Auto Feint to Parry",
		flag = "BalthazarAutoFeint",
		state = false,
		tip = "Off by default because it swaps your weapon. If an enemy attack is about to land while you are mid-swing, rapidly unequips and re-equips your weapon to cancel your swing and parry.",
		callback = function(state)
			combatState.autoFeint = state == true
			saveState()
		end,
	})
	dodgeUnparryableToggle = parrySection:AddToggle({
		text = "Dodge Unparryable Hits",
		flag = "BalthazarDodgeUnparryable",
		state = true,
		tip = "Some hits are marked unparryable by the game (Greatsword Special 3rd hit, Bludgeon, Baneblade while enchanted...). Instead of wasting the parry, rolls through them.",
		callback = function(state)
			combatState.dodgeUnparryable = state == true
			saveState()
		end,
	})
	parrySection:AddToggle({
		text = "Only When Armed",
		flag = "BalthazarParryArmed",
		state = true,
		tip = "Idle unless a weapon is out. Balthazar cannot parry bare-handed.",
		callback = function(state)
			combatState.onlyWhenArmed = state == true
		end,
	})
	blockCooldownToggle = parrySection:AddToggle({
		text = "Block On Cooldown",
		flag = "BalthazarBlockOnCooldown",
		state = true,
		tip = "Raises a normal block for hits that land while the parry is on its 2.5 s cooldown. Uses stamina.",
		callback = function(state)
			combatState.blockOnCooldown = state == true
			saveState()
		end,
	})
	parrySection:AddToggle({
		text = "Parry Projectiles / Spells",
		flag = "BalthazarParryProjectiles",
		state = true,
		tip = "Deflects incoming arrows, bolts, bullets, rockets, thrown weapons, and spells.",
		callback = function(state)
			combatState.parryProjectiles = state == true
			saveState()
		end,
	})
	parrySection:AddSlider({
		text = "Coverage",
		flag = "BalthazarParryCoverage",
		min = 20,
		max = 90,
		value = 55,
		suffix = "%",
		tip = "How much of the parry window is placed before the hit lands. Higher covers slower react; lower is tighter.",
		callback = function(value)
			combatState.coverage = value
			saveState()
		end,
	})
	parrySection:AddSlider({
		text = "Trigger Range",
		flag = "BalthazarParryRange",
		min = 6,
		max = 60,
		value = 45,
		suffix = " studs",
		tip = "Upper limit only. Each swing is also capped by the attacker's own weapon reach, so a parry is never spent on an attack that cannot connect.",
		callback = function(value)
			combatState.range = value
			saveState()
		end,
	})
	parrySection:AddSlider({
		text = "Closing Buffer",
		flag = "BalthazarParryBuffer",
		min = 0,
		max = 15,
		value = 3,
		suffix = " studs",
		tip = "Extra studs on top of each weapon's measured reach. Closing speed and lunges are already added automatically; raise this only if fast attackers still land hits from just outside range.",
		callback = function(value)
			combatState.reachBuffer = value
			saveState()
		end,
	})

	local lockSection = parryColumn:AddSection("Camera Lock-On")
	lockSection:AddToggle({
		text = "Enable Lock-On",
		flag = "BalthazarLockOnEnabled",
		state = true,
		tip = "Allows locking your camera and character onto an opponent with an over-the-shoulder angle, reticle and health readout.",
		callback = function(state)
			combatState.lockOnEnabled = state == true
			if not combatState.lockOnEnabled and combatState.lockOnActive then
				combat:SetLockTarget(nil)
			end
			saveState()
		end,
	})
	lockLabel = lockSection:AddLabel("Unlocked (Press M3)")
	lockKeyOption = lockSection:AddBind({
		text = "Lock-On Target",
		flag = "BalthazarLockKey",
		key = initial.lockKey or "MouseButton3",
		nomouse = false,
		mode = "toggle",
		tip = "Press Middle Mouse (M3) or your chosen key to lock onto the enemy closest to your crosshair, or press again to unlock.",
		callback = function()
			saveState()
			if not combatState.lockOnEnabled then return end
			local target = combat:ToggleLockOn()
			if target then
				local _, player = combat:GetLockTarget()
				local display = (player and player.DisplayName) or target.Name
				notify("Locked onto " .. tostring(display))
			else
				notify("Lock-On released")
			end
		end,
	})
	lockSection:AddToggle({
		text = "Focus Auto Parry on Target",
		flag = "BalthazarLockFocusParry",
		state = true,
		tip = "While locked on, focuses Auto Parry on your locked opponent's attacks so bystanders do not bait your parry cooldown.",
		callback = function(state)
			combatState.lockFocusParry = state == true
			saveState()
		end,
	})
	lockSection:AddToggle({
		text = "Face Locked Target",
		flag = "BalthazarLockRotateChar",
		state = true,
		tip = "Smoothly rotates your character horizontally toward the locked opponent.",
		callback = function(state)
			combatState.lockRotateChar = state == true
			saveState()
		end,
	})
	lockSection:AddToggle({
		text = "Auto Release on Stomp",
		flag = "BalthazarLockReleaseStomp",
		state = true,
		tip = "Automatically releases Camera Lock-On as soon as you stomp a downed target.",
		callback = function(state)
			combatState.lockReleaseOnStomp = state == true
			saveState()
		end,
	})
	lockSection:AddSlider({
		text = "Shoulder Right Offset",
		flag = "BalthazarLockOffsetX",
		min = 0,
		max = 5,
		float = 0.1,
		value = 2.2,
		suffix = " studs",
		tip = "Shifts the lock-on camera slightly to the right over your shoulder.",
		callback = function(value)
			combatState.lockOffsetX = value
		end,
	})
	lockSection:AddSlider({
		text = "Shoulder Up Offset",
		flag = "BalthazarLockOffsetY",
		min = 0,
		max = 4,
		float = 0.1,
		value = 1.2,
		suffix = " studs",
		tip = "Lifts the lock-on camera slightly upward (and elevates further automatically when the opponent is downed).",
		callback = function(value)
			combatState.lockOffsetY = value
		end,
	})
	lockSection:AddSlider({
		text = "Lock-On Range",
		flag = "BalthazarLockRange",
		min = 25,
		max = 150,
		value = 85,
		suffix = " studs",
		tip = "Maximum distance to acquire and maintain a camera lock-on.",
		callback = function(value)
			combatState.lockRange = value
		end,
	})

	local timingSection = parryColumn:AddSection("Timing")
	timingSection:AddToggle({
		text = "Ping Compensation",
		flag = "BalthazarParryPing",
		state = true,
		tip = "Shifts the press earlier by half your round trip so it lands inside the window on the server.",
		callback = function(state)
			combatState.pingCompensation = state == true
		end,
	})
	timingSection:AddSlider({
		text = "Manual Offset",
		flag = "BalthazarParryOffset",
		min = -150,
		max = 150,
		value = 0,
		suffix = " ms",
		tip = "Negative presses earlier, positive later. Use small steps: 10-20 ms is already a lot here.",
		callback = function(value)
			combatState.timingOffsetMs = value
			saveState()
		end,
	})
	timingSection:AddToggle({
		text = "Facing Check",
		flag = "BalthazarParryFacing",
		state = true,
		tip = "Ignores swings aimed away from you, so the cooldown is never spent on an attack that cannot hit.",
		callback = function(state)
			combatState.facingCheck = state == true
			saveState()
		end,
	})
	timingSection:AddToggle({
		text = "Learn Skin Swings",
		flag = "BalthazarLearnSkins",
		state = true,
		tip = "Skins use their own animations. Unknown swings are fast-probed at 6x speed and parried on the very first swing.",
		callback = function(state)
			combatState.learnSkins = state == true
		end,
	})
	timingSection:AddToggle({
		text = "Auto Tune",
		flag = "BalthazarParryTune",
		state = true,
		tip = "Learns from real hits and misses and nudges the press itself. Manual Offset stays as the base.",
		callback = function(state)
			combatState.autoTune = state == true
			saveState()
		end,
	})

	local stompReviveSection = utilityColumn:AddSection("Stomp & Revive")
	stompToggle = stompReviveSection:AddToggle({
		text = "Auto Stomp",
		flag = "BalthazarAutoStomp",
		state = false,
		tip = "Automatically stomps or kicks downed/ragdolled enemies within range (skips Ignored and Revive Whitelisted players).",
		callback = function(state)
			combatState.autoStomp = state == true
			saveState()
			notify(combatState.autoStomp and "Auto Stomp on" or "Auto Stomp off")
		end,
	})
	-- Default toggle key is V so it never collides with B (Balthazar's manual Stomp key).
	stompBindOption = stompReviveSection:AddBind({
		text = "Toggle Auto Stomp",
		flag = "BalthazarStompBind",
		key = initial.stompBind or "V",
		nomouse = false,
		mode = "toggle",
		tip = "Keybind to toggle Auto Stomp on or off (default V so manual Stomp on B is untouched).",
		callback = function()
			local nextState = not combatState.autoStomp
			combatState.autoStomp = nextState
			if stompToggle then
				stompToggle:SetState(nextState)
			end
			saveState()
		end,
	})
	reviveToggle = stompReviveSection:AddToggle({
		text = "Auto Revive",
		flag = "BalthazarAutoRevive",
		state = false,
		tip = "Automatically unequips your weapon, revives whitelisted downed allies within 7 studs, and re-equips your weapon afterwards.",
		callback = function(state)
			combatState.autoRevive = state == true
			saveState()
			notify(combatState.autoRevive and "Auto Revive on" or "Auto Revive off")
		end,
	})
	stompReviveSection:AddToggle({
		text = "Revive Roblox Friends",
		flag = "BalthazarReviveFriends",
		state = true,
		tip = "Automatically treats your Roblox friends as whitelisted for Auto Revive (and never Auto Stomps them).",
		callback = function(state)
			combatState.reviveFriends = state == true
			saveState()
		end,
	})
	stompReviveSection:AddToggle({
		text = "Revive Whitelist Only",
		flag = "BalthazarReviveWhitelistOnly",
		state = true,
		tip = "When on, only revives players selected in Revive Whitelist (and Roblox Friends if enabled). Turn off to revive anyone.",
		callback = function(state)
			combatState.reviveWhitelistOnly = state == true
			saveState()
		end,
	})
	local initialPlayers = buildServerPlayerNames()
	reviveListOption = stompReviveSection:AddList({
		text = "Revive Whitelist",
		flag = "BalthazarReviveList",
		multiselect = true,
		values = initialPlayers,
		max = 6,
		tip = "Select players to Auto Revive when downed (Auto Stomp will also skip them).",
		callback = function(value)
			if type(value) == "table" then
				combatState.reviveWhitelist = value
			end
		end,
	})
	stompReviveSection:AddButton({
		text = "Clear Revive Whitelist",
		tip = "Clears all manually selected players from the Revive Whitelist.",
		callback = function()
			combatState.reviveWhitelist = {}
			if reviveListOption and type(reviveListOption.SetValue) == "function" then
				reviveListOption:SetValue({})
			end
		end,
	})

	local evasiveSection = utilityColumn:AddSection("Auto Evasive")
	evasiveToggle = evasiveSection:AddToggle({
		text = "Auto Roll",
		flag = "BalthazarAutoRoll",
		state = false,
		tip = "Rolls through an incoming swing while a parry is unavailable.",
		callback = function(state)
			combatState.evasiveEnabled = state == true
			saveState()
			notify(combatState.evasiveEnabled and "Auto Roll on" or "Auto Roll off")
			if not combatState.evasiveEnabled then
				setLabel(evasiveLabel, "Off", COLOR_OFF)
			end
		end,
	})
	evasiveLabel = evasiveSection:AddLabel("Off")
	evasiveSection:AddToggle({
		text = "Only When Parry On Cooldown",
		flag = "BalthazarRollOnCooldown",
		state = true,
		tip = "Rolls only while a parry is unavailable, so a ready parry is never traded for a roll.",
		callback = function(state)
			combatState.evasiveOnCooldownOnly = state == true
		end,
	})
	evasiveSection:AddToggle({
		text = "Escape Grab / Execution",
		flag = "BalthazarEscapeGrab",
		state = true,
		tip = "Rolls out when you are grabbed or held as an execution victim.",
		callback = function(state)
			combatState.escapeGrab = state == true
		end,
	})

	local humanSection = utilityColumn:AddSection("Humanization")
	humanSection:AddSlider({
		text = "Parry Chance",
		flag = "BalthazarParryChance",
		min = 0,
		max = 100,
		value = 100,
		suffix = "%",
		tip = "Decided once per swing. Below 100% it deliberately lets some attacks through.",
		callback = function(value)
			combatState.chance = value
			saveState()
		end,
	})
	humanSection:AddToggle({
		text = "Humanize Timing",
		flag = "BalthazarParryHumanize",
		state = false,
		tip = "Randomises the press so it is never the same frame twice.",
		callback = function(state)
			combatState.humanize = state == true
		end,
	})
	humanSection:AddSlider({
		text = "Timing Jitter",
		flag = "BalthazarParryJitter",
		min = 0,
		max = 60,
		value = 20,
		suffix = " ms",
		tip = "Largest random shift applied while Humanize Timing is on.",
		callback = function(value)
			combatState.jitterMs = value
		end,
	})

	local targetSection = utilityColumn:AddSection("Targets")
	targetSection:AddToggle({
		text = "Ignore Players",
		flag = "BalthazarIgnoreEnabled",
		state = false,
		tip = "Stop reacting to the players selected below. Applies to parry, stomp, and roll.",
		callback = function(state)
			combatState.ignoreEnabled = state == true
		end,
	})
	ignoreListOption = targetSection:AddList({
		text = "Ignored",
		flag = "BalthazarIgnoreList",
		multiselect = true,
		values = initialPlayers,
		max = 6,
		tip = "Pick players that Auto Parry, Auto Stomp, and Auto Roll must never react to.",
		callback = function(value)
			if type(value) == "table" then
				combatState.ignored = value
			end
		end,
	})
	targetSection:AddButton({
		text = "Clear Ignored List",
		tip = "Empty the list and stop ignoring everyone.",
		callback = function()
			combatState.ignored = {}
			if ignoreListOption and type(ignoreListOption.SetValue) == "function" then
				ignoreListOption:SetValue({})
			end
		end,
	})

	local logSection = utilityColumn:AddSection("Decision Log")
	logSection:AddButton({
		text = "Print Decision Log",
		tip = "Writes the last parry decisions and counters to the executor console.",
		callback = function()
			local stats = combat:Stats()
			print(string.format(
				"[balthazar] attempts=%d parries=%d early-blocks=%d misses=%d no-contact=%d refused=%d rejected=%d feints=%d tune=%dms learned=%d",
				stats.attempts, stats.parries, stats.blocked or 0, stats.misses, stats.whiffs or 0,
				stats.refused or 0, stats.rejected or 0, stats.feints or 0, stats.tune, stats.learned
			))
			print(string.format("  measured round trip=%s ms", tostring(stats.rttMs or "?")))
			local reasons = stats.reasons or {}
			print(string.format(
				"  swings skipped: cooldown=%d range=%d busy=%d unarmed=%d late=%d unparryable=%d",
				reasons.cooldown or 0, reasons.range or 0, reasons.busy or 0, reasons.armed or 0, reasons.late or 0,
				reasons.unparryable or 0
			))
			for _, entry in ipairs(combat.log) do
				print(string.format("  %+.2fs  %s", entry.time - os.clock(), entry.text))
			end
		end,
	})

	------------------------------------------------------------------
	-- Visuals
	------------------------------------------------------------------
	local visualTab = library:AddTab("Visuals")
	local playerColumn = visualTab:AddColumn()
	local lookColumn = visualTab:AddColumn()

	local playerSection = playerColumn:AddSection("Players")
	espToggle = playerSection:AddToggle({
		text = "Player ESP",
		flag = "BalthazarVisuals",
		state = false,
		tip = "Master switch for every player overlay below.",
		callback = function(state)
			visuals:SetVisible(state == true)
			saveState()
			notify(state and "Player ESP on" or "Player ESP off")
		end,
	})
	espLabel = playerSection:AddLabel("Off")

	playerSection:AddToggle({
		text = "Box",
		flag = "BalthazarEspBox",
		state = true,
		tip = "Corner box around each player.",
		callback = function(state)
			visualState.box = state == true
		end,
	})
	playerSection:AddToggle({
		text = "Name",
		flag = "BalthazarEspName",
		state = true,
		tip = "Player name above the box.",
		callback = function(state)
			visualState.name = state == true
		end,
	})
	playerSection:AddToggle({
		text = "Use Roblox Display Name",
		flag = "BalthazarEspDisplayName",
		state = true,
		tip = "Shows the player's Roblox DisplayName instead of only their account username.",
		callback = function(state)
			visualState.displayName = state == true
			saveState()
		end,
	})
	playerSection:AddToggle({
		text = "Show @Username Next To Display Name",
		flag = "BalthazarEspUsernameSub",
		state = false,
		tip = "Appends (@Username) when a player's DisplayName is different from their username.",
		callback = function(state)
			visualState.showUsernameSub = state == true
		end,
	})
	playerSection:AddToggle({
		text = "Distance",
		flag = "BalthazarEspDistance",
		state = true,
		tip = "Distance in studs below the box.",
		callback = function(state)
			visualState.showDistance = state == true
		end,
	})

	local barSection = playerColumn:AddSection("Health")
	barSection:AddToggle({
		text = "Health Bar",
		flag = "BalthazarEspBar",
		state = true,
		tip = "Vertical bar beside the box, filled from the bottom.",
		callback = function(state)
			visualState.healthBar = state == true
		end,
	})
	barSection:AddToggle({
		text = "Health Percent",
		flag = "BalthazarEspPercent",
		state = true,
		tip = "Numeric health readout next to the bar.",
		callback = function(state)
			visualState.healthPercent = state == true
		end,
	})
	barSection:AddToggle({
		text = "Gradient Health",
		flag = "BalthazarEspGradient",
		state = true,
		tip = "Fades the bar from green to gold to crimson as health drops. Off uses your own colour.",
		callback = function(state)
			visualState.gradientHealth = state == true
		end,
	})
	barSection:AddList({
		text = "Bar Side",
		flag = "BalthazarEspBarSide",
		values = { "Left", "Right" },
		value = "Left",
		max = 2,
		tip = "Which side of the box the health bar sits on.",
		callback = function(value)
			if type(value) == "string" then
				visualState.barSide = value
			end
		end,
	})
	barSection:AddSlider({
		text = "Bar Width",
		flag = "BalthazarEspBarWidth",
		min = 1,
		max = 8,
		value = 3,
		tip = "Thickness of the health bar in pixels.",
		callback = function(value)
			visualState.barWidth = value
		end,
	})

	local tagSection = playerColumn:AddSection("Tags")
	tagSection:AddToggle({
		text = "Downed Tag",
		flag = "BalthazarEspDowned",
		state = true,
		tip = "Marks players in the downed state, the ones you can finish or revive.",
		callback = function(state)
			visualState.downedTag = state == true
		end,
	})
	tagSection:AddToggle({
		text = "Highlight Attackers",
		flag = "BalthazarEspThreat",
		state = true,
		tip = "Turns a player's box red with a SWING countdown when their attack can reach you, orange with UNPARRYABLE when the game will not let you parry it.",
		callback = function(state)
			visualState.threatHighlight = state == true
		end,
	})
	tagSection:AddToggle({
		text = "Level",
		flag = "BalthazarEspLevel",
		state = false,
		tip = "Shows the player's level in front of their name.",
		callback = function(state)
			visualState.showLevel = state == true
		end,
	})

	local extrasSection = lookColumn:AddSection("Extras")
	chamsToggle = extrasSection:AddToggle({
		text = "Chams",
		flag = "BalthazarEspChams",
		state = false,
		tip = "Always-on-top highlight fill through walls.",
		callback = function(state)
			visualState.chams = state == true
			saveState()
		end,
	})
	extrasSection:AddToggle({
		text = "Health-Based Live Chams",
		flag = "BalthazarEspHealthChams",
		state = true,
		tip = "Dynamically colors Chams in real time from green (full HP) to gold (mid HP) to crimson (low HP), and amber when downed.",
		callback = function(state)
			visualState.healthChams = state == true
			saveState()
		end,
	})
	extrasSection:AddToggle({
		text = "Tracer",
		flag = "BalthazarEspTracer",
		state = false,
		tip = "Line from the bottom of the screen to each player.",
		callback = function(state)
			visualState.tracer = state == true
		end,
	})
	extrasSection:AddSlider({
		text = "Chams Opacity",
		flag = "BalthazarEspChamsFill",
		min = 0,
		max = 100,
		value = 28,
		suffix = "%",
		tip = "How solid the chams fill is. 25-30% reads as a clean live glow; above 50% it hides the model.",
		callback = function(value)
			visualState.fillTransparency = 1 - value / 100
		end,
	})

	local styleSection = lookColumn:AddSection("Style")
	styleSection:AddColor({
		text = "Box Colour",
		flag = "BalthazarEspBoxColor",
		color = Color3.fromRGB(235, 235, 245),
		tip = "Colour of the box, and the outline of the chams when Health Chams is off.",
		callback = function(color)
			visualState.boxColor = color
		end,
	})
	styleSection:AddColor({
		text = "Name Colour",
		flag = "BalthazarEspNameColor",
		color = Color3.fromRGB(255, 255, 255),
		tip = "Colour of the name and distance text.",
		callback = function(color)
			visualState.nameColor = color
		end,
	})
	styleSection:AddColor({
		text = "Health Colour",
		flag = "BalthazarEspHealthColor",
		color = Color3.fromRGB(86, 224, 132),
		tip = "Bar colour while Gradient Health is off.",
		callback = function(color)
			visualState.healthColor = color
		end,
	})
	styleSection:AddColor({
		text = "Static Chams Colour",
		flag = "BalthazarEspChamsColor",
		color = Color3.fromRGB(255, 84, 84),
		tip = "Fill colour for chams when Health-Based Live Chams is turned off.",
		callback = function(color)
			visualState.chamsColor = color
		end,
	})
	styleSection:AddColor({
		text = "Tracer Colour",
		flag = "BalthazarEspTracerColor",
		color = Color3.fromRGB(255, 255, 255),
		tip = "Colour of the tracer lines.",
		callback = function(color)
			visualState.tracerColor = color
		end,
	})
	styleSection:AddSlider({
		text = "Box Thickness",
		flag = "BalthazarEspThickness",
		min = 1,
		max = 4,
		value = 1,
		tip = "Thickness of the box lines in pixels.",
		callback = function(value)
			visualState.thickness = value
		end,
	})
	styleSection:AddSlider({
		text = "Text Size",
		flag = "BalthazarEspTextSize",
		min = 9,
		max = 22,
		value = 13,
		tip = "Size of the name, distance and health text.",
		callback = function(value)
			visualState.textSize = value
		end,
	})

	local filterSection = lookColumn:AddSection("Filters")
	filterSection:AddSlider({
		text = "Max Distance",
		flag = "BalthazarEspMaxDistance",
		min = 75,
		max = 2000,
		value = 900,
		suffix = " studs",
		tip = "Players further away than this are not drawn at all.",
		callback = function(value)
			visualState.maxDistance = value
		end,
	})
	filterSection:AddToggle({
		text = "Hide Dead",
		flag = "BalthazarEspHideDead",
		state = true,
		tip = "Skips players with no health left.",
		callback = function(state)
			visualState.ignoreDead = state == true
		end,
	})

	------------------------------------------------------------------
	-- Misc (World Visuals, Atmosphere, HUD & Utility)
	------------------------------------------------------------------
	local miscTab = library:AddTab("Misc")
	local miscLeft = miscTab:AddColumn()
	local miscRight = miscTab:AddColumn()

	local worldSection = miscLeft:AddSection("World Visuals")
	fullbrightToggle = worldSection:AddToggle({
		text = "Fullbright",
		flag = "BalthazarFullbright",
		state = false,
		tip = "Brightens the entire map and removes dark shadows.",
		callback = function(state)
			visualState.fullbright = state == true
			if not visualState.fullbright then
				visuals:ResetWorld("fullbright")
			end
			saveState()
		end,
	})
	noFogToggle = worldSection:AddToggle({
		text = "Remove Fog & Haze",
		flag = "BalthazarRemoveFog",
		state = false,
		tip = "Clears distance fog and Atmosphere density/haze for crystal-clear visibility.",
		callback = function(state)
			visualState.removeFog = state == true
			if not visualState.removeFog then
				visuals:ResetWorld("fog")
			end
			saveState()
		end,
	})
	noBlurToggle = worldSection:AddToggle({
		text = "Remove Blur & Depth of Field",
		flag = "BalthazarRemoveBlur",
		state = false,
		tip = "Disables DepthOfField and camera/lighting blur effects.",
		callback = function(state)
			visualState.removeBlur = state == true
			if not visualState.removeBlur then
				visuals:ResetWorld("blur")
			end
			saveState()
		end,
	})
	noBloomToggle = worldSection:AddToggle({
		text = "Remove Bloom & SunRays",
		flag = "BalthazarRemoveBloom",
		state = false,
		tip = "Disables Bloom glare and SunRays.",
		callback = function(state)
			visualState.removeBloom = state == true
			if not visualState.removeBloom then
				visuals:ResetWorld("bloom")
			end
			saveState()
		end,
	})
	noWeatherToggle = worldSection:AddToggle({
		text = "Remove Weather (Rain / Fog VFX)",
		flag = "BalthazarRemoveWeather",
		state = false,
		tip = "Turns off rain and ground fog particle emitters.",
		callback = function(state)
			visualState.removeWeather = state == true
			saveState()
		end,
	})

	local skySection = miscLeft:AddSection("Time & Sky Colours")
	customTimeToggle = skySection:AddToggle({
		text = "Custom Time of Day",
		flag = "BalthazarCustomTime",
		state = false,
		tip = "Locks the game's clock to the Time of Day slider below.",
		callback = function(state)
			visualState.customTimeEnabled = state == true
			if not visualState.customTimeEnabled then
				visuals:ResetWorld("time")
			end
			saveState()
		end,
	})
	skySection:AddSlider({
		text = "Time of Day",
		flag = "BalthazarClockTime",
		min = 0,
		max = 24,
		float = 0.25,
		value = 14,
		suffix = "h",
		tip = "Sets the sun/moon position (14h = bright afternoon, 0h = midnight).",
		callback = function(value)
			visualState.clockTime = value
			saveState()
		end,
	})
	customColorToggle = skySection:AddToggle({
		text = "Custom Sky & Ambient Colours",
		flag = "BalthazarCustomColors",
		state = false,
		tip = "Overrides sky/atmosphere tint and world ambient lighting colours.",
		callback = function(state)
			visualState.customColorEnabled = state == true
			if not visualState.customColorEnabled then
				visuals:ResetWorld("colors")
			end
			saveState()
		end,
	})
	skySection:AddColor({
		text = "Sky & Atmosphere Tint",
		flag = "BalthazarSkyTint",
		color = Color3.fromRGB(160, 185, 255),
		tip = "Tint applied to the sky, atmosphere horizon, and colour correction.",
		callback = function(color)
			visualState.skyTintColor = color
		end,
	})
	skySection:AddColor({
		text = "Ambient Light Colour",
		flag = "BalthazarAmbientColor",
		color = Color3.fromRGB(145, 155, 195),
		tip = "Colour of indoor and outdoor ambient world lighting.",
		callback = function(color)
			visualState.ambientColor = color
		end,
	})
	skySection:AddSlider({
		text = "Saturation Boost",
		flag = "BalthazarSaturation",
		min = -50,
		max = 100,
		value = 0,
		suffix = "%",
		tip = "Boosts or reduces colour vibrancy across the game.",
		callback = function(value)
			visualState.saturationBoost = value
			if value == 0 and not visualState.customColorEnabled then
				visuals:ResetWorld("colors")
			end
		end,
	})
	skySection:AddButton({
		text = "Reset World Visuals",
		tip = "Restores original game lighting, fog, blur, and sky settings.",
		callback = function()
			if fullbrightToggle then fullbrightToggle:SetState(false) end
			if noFogToggle then noFogToggle:SetState(false) end
			if noBlurToggle then noBlurToggle:SetState(false) end
			if noBloomToggle then noBloomToggle:SetState(false) end
			if noWeatherToggle then noWeatherToggle:SetState(false) end
			if customTimeToggle then customTimeToggle:SetState(false) end
			if customColorToggle then customColorToggle:SetState(false) end
			visualState.saturationBoost = 0
			visuals:ResetWorld("all")
			saveState()
			notify("World visuals restored")
		end,
	})

	local hudSection = miscRight:AddSection("HUD")
	local hudState = {enabled = false, showStamina = true, showInfo = true}
	api.hud = hudState
	hudSection:AddToggle({
		text = "Combat HUD",
		flag = "BalthazarHud",
		state = false,
		tip = "Shows parry readiness, stamina and connection under the crosshair.",
		callback = function(state)
			hudState.enabled = state == true
		end,
	})
	hudSection:AddToggle({
		text = "Stamina",
		flag = "BalthazarHudStamina",
		state = true,
		tip = "Stamina bar inside the combat HUD.",
		callback = function(state)
			hudState.showStamina = state == true
		end,
	})
	hudSection:AddToggle({
		text = "FPS / Ping",
		flag = "BalthazarHudInfo",
		state = true,
		tip = "Frame rate and round trip inside the combat HUD.",
		callback = function(state)
			hudState.showInfo = state == true
		end,
	})

	local utilitySection = miscRight:AddSection("Utility")
	utilitySection:AddToggle({
		text = "Anti AFK",
		flag = "BalthazarAntiAfk",
		state = true,
		tip = "Answers the game's idle check so long sessions are not disconnected.",
		callback = function(state)
			api.antiAfk = state == true
		end,
	})
	utilitySection:AddButton({
		text = "Copy Job ID",
		tip = "Copies the server JobId to the clipboard, useful for a rejoin or a report.",
		callback = function()
			local ok = pcall(function()
				setclipboard(game.JobId)
			end)
			notify(ok and "JobId copied" or "Clipboard unavailable")
		end,
	})
	utilitySection:AddButton({
		text = "Copy Server Info",
		tip = "Copies place, job and region to the clipboard.",
		callback = function()
			local region = "?"
			local values = game:GetService("ReplicatedStorage"):FindFirstChild("Values")
			local regionValue = values and values:FindFirstChild("Region")
			if regionValue then
				region = tostring(regionValue.Value)
			end
			local ok = pcall(function()
				setclipboard(string.format("place=%d job=%s region=%s", game.PlaceId, game.JobId, region))
			end)
			notify(ok and "Server info copied" or "Clipboard unavailable")
		end,
	})

	------------------------------------------------------------------
	-- Settings
	------------------------------------------------------------------
	local settingsColumn = library:AddTab("Settings"):AddColumn()
	local menuSection = settingsColumn:AddSection("Menu")
	menuSection:AddBind({
		text = "Open / Close",
		flag = "BalthazarMenuKey",
		key = "Insert",
		nomouse = true,
		mode = "toggle",
		tip = "Key that shows and hides this panel.",
		callback = function()
			library:Toggle()
		end,
	})
	menuSection:AddColor({
		text = "Accent Colour",
		flag = "Menu Accent Color",
		color = library.defaultAccent,
		tip = "Accent used by tabs, sliders, toggles and notifications.",
		callback = function(color)
			library:SetAccent(color)
		end,
	})
	startupToggle = menuSection:AddToggle({
		text = "Show On Startup",
		flag = "BalthazarShowOnStart",
		state = true,
		tip = "Open the panel as soon as the script runs.",
		callback = function(state)
			startupToggle.state = state == true
		end,
	})
	menuSection:AddButton({
		text = "Recenter Panel",
		tip = "Puts the panel back in the middle of the screen.",
		callback = function()
			local camera = workspace.CurrentCamera
			if camera and library.main then
				local viewport = camera.ViewportSize
				local size = library.main.AbsoluteSize
				library.main.Position = UDim2.fromOffset(
					math.max(12, (viewport.X - size.X) / 2),
					math.max(12, (viewport.Y - size.Y) / 2)
				)
			end
		end,
	})

	local keysSection = settingsColumn:AddSection("Keys")
	-- Seed both binds from the player's real in-game keybinds.
	local gameKeys = combat:GameKeybinds()
	local function keyName(enumItem, fallback)
		if enumItem and enumItem.EnumType == Enum.KeyCode then
			return enumItem.Name
		end
		return fallback
	end
	parryKeyOption = keysSection:AddBind({
		text = "Game Parry Key",
		flag = "BalthazarParryKey",
		key = keyName(gameKeys.block, "F"),
		nomouse = true,
		mode = "toggle",
		tip = "The game's parry input. Default F; rebind it here if you changed it in game.",
	})
	rollKeyOption = keysSection:AddBind({
		text = "Game Roll Key",
		flag = "BalthazarRollKey",
		key = keyName(gameKeys.roll, "C"),
		nomouse = true,
		mode = "toggle",
		tip = "The game's roll input. Read from your in-game keybinds at load (the game's default is C).",
	})
	pressModeOption = keysSection:AddList({
		text = "Input Route",
		flag = "BalthazarInputRoute",
		values = { "Remote", "Auto", "Simulate" },
		value = "Remote",
		max = 3,
		tip = "Remote fires the game's block remote and never sends key events, which keeps your own hotkeys untouched. Auto tries the key first, Simulate uses keys only.",
		callback = function(value)
			if value == "Simulate" then
				combatState.pressMode = "input"
				combat.route = nil
			elseif value == "Auto" then
				combatState.pressMode = "auto"
				combat.route = nil
			else
				combatState.pressMode = "remote"
			end
		end,
	})
	keysSection:AddButton({
		text = "Test Parry Input",
		tip = "Presses parry once and reports whether your character entered the block state.",
		callback = function()
			local ok, detail = combat:TestPress()
			notify((ok and "Parry registered: " or "Parry failed: ") .. tostring(detail))
		end,
	})
	keysLabel = keysSection:AddLabel("Parry F | Roll Q | AutoStomp V | Lock M3")

	local sessionSection = settingsColumn:AddSection("Session")
	sessionSection:AddButton({
		text = "Stop All",
		tip = "Turns every feature off and clears the overlays. Keeps the panel open.",
		callback = function()
			api:StopAll()
		end,
	})
	sessionSection:AddButton({
		text = "Unload",
		tip = "Removes the panel, the overlays and every listener.",
		callback = function()
			api:Unload()
		end,
	})

	local aboutSection = settingsColumn:AddSection("About")
	aboutSection:AddLabel("xanhub | Balthazar " .. VERSION)
	aboutSection:AddLabel("Place " .. tostring(game.PlaceId))

	------------------------------------------------------------------
	-- Status refresh
	------------------------------------------------------------------
	local function refreshLabels()
		local text, kind = combat:Status()
		if combatState.parryEnabled then
			setLabel(parryLabel, text, kind == "active" and COLOR_READY or (kind == "error" and Color3.fromRGB(255, 120, 120) or COLOR_WAIT))
		end

		local lockTarget, lockPlayer = combat:GetLockTarget()
		local rawLockKey = (lockKeyOption and lockKeyOption.key) or "MouseButton3"
		local lockKeyName = tostring(rawLockKey):gsub("MouseButton", "M")
		if combatState.lockOnEnabled and combatState.lockOnActive and lockTarget then
			local display = (lockPlayer and lockPlayer.DisplayName) or lockTarget.Name
			setLabel(lockLabel, "Locked: " .. tostring(display), COLOR_READY)
		elseif combatState.lockOnEnabled then
			setLabel(lockLabel, "Unlocked (Press " .. tostring(lockKeyName) .. ")", COLOR_OFF)
		else
			setLabel(lockLabel, "Disabled", COLOR_OFF)
		end

		if combatState.evasiveEnabled then
			local color = kind == "active" and COLOR_READY or COLOR_WAIT
			if kind == "paused" and string.find(text, "cooldown", 1, true) then
				color = COLOR_OFF
			end
			setLabel(evasiveLabel, text, color)
		end
		if visualState.enabled then
			setLabel(espLabel, string.format("%d player(s) drawn", visuals:Count()), COLOR_READY)
		end

		local parryKey = parryKeyOption and parryKeyOption.key or "F"
		local rollKey = rollKeyOption and rollKeyOption.key or "Q"
		local stompBind = (stompBindOption and stompBindOption.key or "V"):gsub("MouseButton", "M")
		setLabel(
			keysLabel,
			string.format("Parry %s | Roll %s | AutoStomp %s | Lock %s", tostring(parryKey), tostring(rollKey), tostring(stompBind), tostring(lockKeyName))
		)
		local parryEnum = enumKey(parryKey)
		if parryEnum then combatState.parryKey = parryEnum end
		local rollEnum = enumKey(rollKey)
		if rollEnum then combatState.rollKey = rollEnum end
		local lockEnum = enumKey(rawLockKey)
		if lockEnum then combatState.lockKey = lockEnum end
	end

	------------------------------------------------------------------
	-- Menu Cursor Overlay (Always visible above menu + forces Roblox cursor)
	------------------------------------------------------------------
	local cursorGui, cursorPointer, cursorOutline
	local wasMenuOpen = false

	local function ensureCursorGui()
		if cursorGui and cursorGui.Parent then return end
		local parent = (library.base and library.base.Parent) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if not parent then return end

		cursorGui = Instance.new("ScreenGui")
		cursorGui.Name = "BalthazarMenuCursor"
		cursorGui.ResetOnSpawn = false
		cursorGui.IgnoreGuiInset = true
		cursorGui.DisplayOrder = 2147483647
		cursorGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		cursorGui.Parent = parent

		-- Crisp arrow/diamond pointer with dark stroke + Roblox cursor icon so it renders in all executors
		cursorOutline = Instance.new("ImageLabel")
		cursorOutline.Name = "CursorIcon"
		cursorOutline.BackgroundTransparency = 1
		cursorOutline.Size = UDim2.fromOffset(22, 22)
		cursorOutline.AnchorPoint = Vector2.new(0.15, 0.15)
		cursorOutline.Image = "rbxasset://textures/Cursors/KeyboardMouse/ArrowFarCursor.png"
		cursorOutline.ZIndex = 2147483647
		cursorOutline.Visible = false
		cursorOutline.Parent = cursorGui

		cursorPointer = Instance.new("Frame")
		cursorPointer.Name = "CursorTip"
		cursorPointer.Size = UDim2.fromOffset(5, 5)
		cursorPointer.AnchorPoint = Vector2.new(0.5, 0.5)
		cursorPointer.Rotation = 45
		cursorPointer.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		cursorPointer.BorderSizePixel = 0
		cursorPointer.ZIndex = 2147483647
		cursorPointer.Visible = false
		cursorPointer.Parent = cursorGui

		local tipStroke = Instance.new("UIStroke")
		tipStroke.Thickness = 1.5
		tipStroke.Color = Color3.fromRGB(12, 14, 20)
		tipStroke.Parent = cursorPointer
	end

	local function stepMenuCursor()
		local isOpen = library.open == true and not library.unloaded
		if isOpen then
			wasMenuOpen = true
			pcall(function()
				library.mousestate = true
				UserInputService.MouseIconEnabled = true
				if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
					UserInputService.MouseBehavior = Enum.MouseBehavior.Default
				end
			end)
			ensureCursorGui()
			if cursorOutline and cursorPointer then
				local mousePos = UserInputService:GetMouseLocation()
				cursorOutline.Position = UDim2.fromOffset(mousePos.X, mousePos.Y)
				cursorOutline.Visible = true
				cursorPointer.Position = UDim2.fromOffset(mousePos.X, mousePos.Y)
				cursorPointer.Visible = true
			end
		elseif wasMenuOpen then
			wasMenuOpen = false
			if cursorOutline then cursorOutline.Visible = false end
			if cursorPointer then cursorPointer.Visible = false end
		end
	end

	------------------------------------------------------------------
	-- Combat HUD
	------------------------------------------------------------------
	local hudGui, hudPanel, hudParryBar, hudParryFill, hudParryText
	local hudStaminaBar, hudStaminaFill, hudStaminaText, hudInfoText
	local frameCounter, frameClock, currentFps = 0, os.clock(), 60

	local function buildHud()
		if hudGui and hudGui.Parent then return end
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if not playerGui then return end

		hudGui = Instance.new("ScreenGui")
		hudGui.Name = "BalthazarHud"
		hudGui.ResetOnSpawn = false
		hudGui.IgnoreGuiInset = true
		hudGui.DisplayOrder = 15
		hudGui.Parent = playerGui

		hudPanel = Instance.new("Frame")
		hudPanel.Name = "Panel"
		hudPanel.AnchorPoint = Vector2.new(0.5, 1)
		hudPanel.Position = UDim2.new(0.5, 0, 1, -96)
		hudPanel.Size = UDim2.fromOffset(228, 12)
		hudPanel.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
		hudPanel.BackgroundTransparency = 0.25
		hudPanel.BorderSizePixel = 0
		hudPanel.Visible = false
		hudPanel.Parent = hudGui

		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 8)
		padding.PaddingRight = UDim.new(0, 8)
		padding.PaddingTop = UDim.new(0, 6)
		padding.PaddingBottom = UDim.new(0, 6)
		padding.Parent = hudPanel

		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 4)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = hudPanel

		local function row(order, text)
			local frame = Instance.new("Frame")
			frame.Size = UDim2.new(1, 0, 0, 14)
			frame.BackgroundTransparency = 1
			frame.LayoutOrder = order
			frame.Parent = hudPanel

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.new(0.5, 0, 1, 0)
			label.Font = Enum.Font.GothamBold
			label.TextSize = 11
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = Color3.fromRGB(220, 224, 236)
			label.Text = text
			label.Parent = frame

			local bar = Instance.new("Frame")
			bar.AnchorPoint = Vector2.new(1, 0.5)
			bar.Position = UDim2.new(1, 0, 0.5, 0)
			bar.Size = UDim2.new(0.45, 0, 0, 4)
			bar.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
			bar.BorderSizePixel = 0
			bar.Parent = frame

			local fill = Instance.new("Frame")
			fill.Size = UDim2.new(1, 0, 1, 0)
			fill.BackgroundColor3 = Color3.fromRGB(86, 224, 132)
			fill.BorderSizePixel = 0
			fill.Parent = bar

			return label, bar, fill
		end

		hudParryText, hudParryBar, hudParryFill = row(1, "PARRY")
		hudStaminaText, hudStaminaBar, hudStaminaFill = row(2, "STAMINA")

		hudInfoText = Instance.new("TextLabel")
		hudInfoText.Size = UDim2.new(1, 0, 0, 12)
		hudInfoText.BackgroundTransparency = 1
		hudInfoText.Font = Enum.Font.Gotham
		hudInfoText.TextSize = 10
		hudInfoText.TextXAlignment = Enum.TextXAlignment.Left
		hudInfoText.TextColor3 = Color3.fromRGB(150, 156, 172)
		hudInfoText.LayoutOrder = 3
		hudInfoText.Text = ""
		hudInfoText.Parent = hudPanel
	end

	local function updateHud()
		if not hudState.enabled then
			if hudPanel then
				hudPanel.Visible = false
			end
			return
		end
		buildHud()
		if not hudPanel or not hudPanel.Parent then return end
		hudPanel.Visible = true

		local readyIn = combat:ParryReadyIn()
		local cooldown = math.max(combat:Cooldown(), 0.01)
		local window = combat:Window()
		if readyIn <= 0 then
			hudParryText.Text = string.format("PARRY READY  %.0fms", window * 1000)
			hudParryText.TextColor3 = COLOR_READY
			hudParryFill.BackgroundColor3 = COLOR_READY
			hudParryFill.Size = UDim2.new(1, 0, 1, 0)
		else
			hudParryText.Text = string.format("PARRY  %.1fs", readyIn)
			hudParryText.TextColor3 = COLOR_WAIT
			hudParryFill.BackgroundColor3 = COLOR_WAIT
			hudParryFill.Size = UDim2.new(math.clamp(1 - readyIn / cooldown, 0, 1), 0, 1, 0)
		end

		hudStaminaText.Visible = hudState.showStamina
		hudStaminaBar.Visible = hudState.showStamina
		if hudState.showStamina then
			local stamina, maximum = combat:Stamina()
			local percent = maximum > 0 and math.clamp(stamina / maximum, 0, 1) or 0
			hudStaminaText.Text = string.format("STAMINA  %d", math.floor(stamina + 0.5))
			hudStaminaText.TextColor3 = Color3.fromRGB(220, 224, 236)
			hudStaminaFill.BackgroundColor3 = percent < 0.3 and Color3.fromRGB(255, 120, 120) or Color3.fromRGB(92, 168, 255)
			hudStaminaFill.Size = UDim2.new(percent, 0, 1, 0)
		end

		hudInfoText.Visible = hudState.showInfo
		if hudState.showInfo then
			local ping = 0
			local ok, value = pcall(function()
				return LocalPlayer:GetNetworkPing()
			end)
			if ok and type(value) == "number" then
				ping = value * 1000
			end
			hudInfoText.Text = string.format("%d fps | %d ms | parry %d%% coverage", math.floor(currentFps + 0.5), math.floor(ping + 0.5), combatState.coverage)
		end

		local height = 12
		if hudState.showStamina then height = height + 18 end
		if hudState.showInfo then height = height + 16 end
		hudPanel.Size = UDim2.fromOffset(228, height + 12)
	end

	------------------------------------------------------------------
	-- Lifecycle
	------------------------------------------------------------------
	local function startAntiAfk()
		local virtualUser = game:GetService("VirtualUser")
		library:AddConnection(LocalPlayer.Idled, "BalthazarAntiAfk", function()
			if not api.antiAfk then return end
			pcall(function()
				virtualUser:CaptureController()
				virtualUser:ClickButton2(Vector2.new())
			end)
		end)
	end

	function api:StopAll()
		if parryToggle then parryToggle:SetState(false) end
		if evasiveToggle then evasiveToggle:SetState(false) end
		if stompToggle then stompToggle:SetState(false) end
		if reviveToggle then reviveToggle:SetState(false) end
		if espToggle then espToggle:SetState(false) end
		combat:SetLockTarget(nil)
		combatState.parryEnabled = false
		combatState.evasiveEnabled = false
		combatState.autoStomp = false
		combatState.autoRevive = false
		visuals:SetVisible(false)
		setLabel(parryLabel, "Off", COLOR_OFF)
		setLabel(lockLabel, "Unlocked (Press M3)", COLOR_OFF)
		setLabel(evasiveLabel, "Off", COLOR_OFF)
		setLabel(espLabel, "Off", COLOR_OFF)
		notify("Everything stopped")
	end

	function api:Unload()
		combat:Stop()
		visuals:Destroy()
		if hudGui then
			pcall(function()
				hudGui:Destroy()
			end)
			hudGui = nil
		end
		if cursorGui then
			pcall(function()
				cursorGui:Destroy()
			end)
			cursorGui = nil
		end
		library:Unload()
	end

	function api:Status()
		local lockTarget, lockPlayer = combat:GetLockTarget()
		return {
			combat = combat:Status(),
			stats = combat:Stats(),
			lockedTarget = lockTarget and ((lockPlayer and lockPlayer.DisplayName) or lockTarget.Name) or nil,
			playersDrawn = visuals:Count(),
			parryLog = combat.log,
		}
	end

	api.antiAfk = true
	combat:Start()
	visuals:Start()
	startAntiAfk()

	library:AddConnection(UserInputService.InputBegan, "BalthazarEscape", function(input)
		if input.KeyCode ~= Enum.KeyCode.Escape then return end
		if UserInputService:GetFocusedTextBox() then return end
		if library.open then
			library:Close()
		end
	end)

	library:AddCleanup(function()
		pcall(function()
			combat:Stop()
		end)
		pcall(function()
			visuals:Destroy()
		end)
		if cursorGui then
			pcall(function()
				cursorGui:Destroy()
			end)
			cursorGui = nil
		end
	end)

	local ok, detail = library:Init()
	if not ok then
		warn("[balthazar] menu failed to build: " .. tostring(detail))
		return api
	end

	if getgenv then
		local environment = getgenv()
		environment.BalthazarApi = api
		environment.BalthazarLibrary = library
	end

	library:SetOpen(startupToggle.state ~= false)

	-- Restore previous session's choices
	if type(initial.range) == "number" then combatState.range = initial.range end
	-- Closing Buffer used to pad the config's anti-cheat cap; it now pads the
	-- measured blade reach, so values saved by older builds are dropped.
	if type(initial.buffer) == "number" and initial.reachModel == 2 then combatState.reachBuffer = initial.buffer end
	if type(initial.dodgeUnparryable) == "boolean" then
		combatState.dodgeUnparryable = initial.dodgeUnparryable
		if dodgeUnparryableToggle then dodgeUnparryableToggle:SetState(initial.dodgeUnparryable) end
	end
	if type(initial.blockOnCooldown) == "boolean" then
		combatState.blockOnCooldown = initial.blockOnCooldown
		if blockCooldownToggle then blockCooldownToggle:SetState(initial.blockOnCooldown) end
	end
	if type(initial.coverage) == "number" then combatState.coverage = initial.coverage end
	if type(initial.offset) == "number" then combatState.timingOffsetMs = initial.offset end
	if type(initial.chance) == "number" then combatState.chance = initial.chance end
	if type(initial.autoTune) == "boolean" then combatState.autoTune = initial.autoTune end
	if type(initial.facing) == "boolean" then combatState.facingCheck = initial.facing end
	if type(initial.projectiles) == "boolean" then combatState.parryProjectiles = initial.projectiles end
	if type(initial.feintSwap) == "boolean" then
		combatState.autoFeint = initial.feintSwap
		if autoFeintToggle then autoFeintToggle:SetState(initial.feintSwap) end
	end
	if type(initial.lockOnEnabled) == "boolean" then combatState.lockOnEnabled = initial.lockOnEnabled end
	if type(initial.lockFocusParry) == "boolean" then combatState.lockFocusParry = initial.lockFocusParry end
	if type(initial.lockRotateChar) == "boolean" then combatState.lockRotateChar = initial.lockRotateChar end
	if type(initial.lockReleaseOnStomp) == "boolean" then combatState.lockReleaseOnStomp = initial.lockReleaseOnStomp end
	if type(initial.displayName) == "boolean" then visualState.displayName = initial.displayName end
	if type(initial.healthChams) == "boolean" then visualState.healthChams = initial.healthChams end
	if type(initial.clockTime) == "number" then visualState.clockTime = initial.clockTime end
	if initial.fullbright and fullbrightToggle then fullbrightToggle:SetState(true) end
	if initial.removeFog and noFogToggle then noFogToggle:SetState(true) end
	if initial.removeBlur and noBlurToggle then noBlurToggle:SetState(true) end
	if initial.removeBloom and noBloomToggle then noBloomToggle:SetState(true) end
	if initial.removeWeather and noWeatherToggle then noWeatherToggle:SetState(true) end
	if initial.customTimeEnabled and customTimeToggle then customTimeToggle:SetState(true) end
	if initial.customColorEnabled and customColorToggle then customColorToggle:SetState(true) end
	if initial.chams and chamsToggle then chamsToggle:SetState(true) end
	if initial.parry and parryToggle then parryToggle:SetState(true) end
	if initial.evasive and evasiveToggle then evasiveToggle:SetState(true) end
	if initial.autoStomp and stompToggle then stompToggle:SetState(true) end
	if initial.autoRevive and reviveToggle then reviveToggle:SetState(true) end
	if initial.esp and espToggle then espToggle:SetState(true) end

	setLabel(parryLabel, "Off", COLOR_OFF)
	setLabel(lockLabel, "Unlocked (Press M3)", COLOR_OFF)
	setLabel(evasiveLabel, "Off", COLOR_OFF)
	setLabel(espLabel, "Off", COLOR_OFF)
	notify("xanhub | Balthazar " .. VERSION)

	task.spawn(function()
		while not library.unloaded do
			local okRefresh = pcall(refreshLabels)
			if not okRefresh then break end
			local okHud = pcall(updateHud)
			if not okHud then break end
			task.wait(0.2)
		end
	end)

	library:AddConnection(RunService.RenderStepped, "BalthazarFps", function()
		pcall(stepMenuCursor)
		frameCounter = frameCounter + 1
		local elapsed = os.clock() - frameClock
		if elapsed >= 1 then
			currentFps = frameCounter / elapsed
			frameCounter = 0
			frameClock = os.clock()
		end
	end)

	return api
end

end)()
return startMenu(library, createCombat, createVisuals)
