--[[=========================================================================
	SVCLUTCHER HUB // FIXED BUILD 3
	--------------------------------------------------------------------
	FIX IN THIS PASS
	 - Hardened loader. `loadstring(...)()` on line 1 was the crash:
	   loadstring may be missing, or HttpGet returned nil on the GitHub
	   redirect. Now: loadstring -> load fallback, request / http_request /
	   syn.http / http.request fetch backends, 3 WindUI mirrors, pcall on
	   every stage, prints each failure instead of throwing.
	 - Everything from build 2 kept: nil-wired toggles fixed, single Fly
	   declaration, ToLobbyHider restored, theme validated, ESP accumulator.
	 - Align fly only, speed capped 40, bomb bus folded into early collect.
=========================================================================]]

local function log(message)
	pcall(function() print("[SVCLUTCHER HUB] " .. tostring(message)) end)
end

log("build 3 loading")

local function httpGet(url)
	local methods = {}
	if type(request) == "function" then
		table.insert(methods, function()
			local response = request({ Url = url, Method = "GET" })
			return response and (response.Body or response.body)
		end)
	end
	if type(http_request) == "function" then
		table.insert(methods, function()
			local response = http_request({ Url = url, Method = "GET" })
			return response and (response.Body or response.body)
		end)
	end
	if type(syn) == "table" and type(syn.request) == "function" then
		table.insert(methods, function()
			local response = syn.request({ Url = url, Method = "GET" })
			return response and (response.Body or response.body)
		end)
	end
	if type(http) == "table" and type(http.request) == "function" then
		table.insert(methods, function()
			local response = http.request({ Url = url, Method = "GET" })
			return response and (response.Body or response.body)
		end)
	end
	table.insert(methods, function() return game:HttpGet(url) end)
	for _, method in ipairs(methods) do
		local ok, body = pcall(method)
		if ok and type(body) == "string" and #body > 64 then return body end
	end
	return nil
end

local function compile(source)
	if type(source) ~= "string" or source == "" then return nil end
	local loader = loadstring or load
	if type(loader) ~= "function" then return nil end
	local ok, chunk = pcall(loader, source)
	if ok and type(chunk) == "function" then return chunk end
	return nil
end

local function loadFirst(urls, label)
	for _, url in ipairs(urls) do
		local source = httpGet(url)
		if source then
			local chunk = compile(source)
			if chunk then
				local ok, err = pcall(chunk)
				if ok then
					log(label .. " loaded from " .. url)
					return true
				end
				warn("[SVCLUTCHER HUB] " .. label .. " ran but errored: " .. tostring(err))
			else
				warn("[SVCLUTCHER HUB] " .. label .. " body was not Lua: " .. url)
			end
		else
			warn("[SVCLUTCHER HUB] " .. label .. " fetch failed: " .. url)
		end
	end
	warn("[SVCLUTCHER HUB] " .. label .. " could not be loaded from any mirror")
	return false
end

loadFirst({
	"https://raw.githubusercontent.com/SHAITHESCRIPTER/Slaproyalemovementbypasses/refs/heads/main/Movementsr.lua",
	"https://cdn.jsdelivr.net/gh/SHAITHESCRIPTER/Slaproyalemovementbypasses@main/Movementsr.lua"
}, "movement bypass")

local WindUILoaded = loadFirst({
	"https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
	"https://raw.githubusercontent.com/Footagesus/WindUI/main/main.lua",
	"https://cdn.jsdelivr.net/gh/Footagesus/WindUI@main/main.lua"
}, "WindUI")

if not WindUILoaded then
	warn("[SVCLUTCHER HUB] WindUI unavailable, hub cannot build")
end

local Services = {
	Players = game:GetService("Players"),
	RunService = game:GetService("RunService"),
	TweenService = game:GetService("TweenService"),
	UserInputService = game:GetService("UserInputService"),
	MarketplaceService = game:GetService("MarketplaceService"),
	ContextActionService = game:GetService("ContextActionService"),
	ReplicatedStorage = game:GetService("ReplicatedStorage"),
	TeleportService = game:GetService("TeleportService"),
	GuiService = game:GetService("GuiService"),
	ProximityPromptService = game:GetService("ProximityPromptService"),
	VirtualInputManager = game:GetService("VirtualInputManager"),
	HttpService = game:GetService("HttpService")
}

local Players = Services.Players
local RunService = Services.RunService
local TweenService = Services.TweenService
local UserInputService = Services.UserInputService
local MarketplaceService = Services.MarketplaceService
local ContextActionService = Services.ContextActionService
local ReplicatedStorage = Services.ReplicatedStorage
local ProximityPromptService = Services.ProximityPromptService
local VirtualInputManager = Services.VirtualInputManager
local HttpService = Services.HttpService
local player = Players.LocalPlayer

--=========================================================================
-- NET
--=========================================================================
local Net = {
	SlapRemote = nil, LastRemoteScan = 0,
	Queue = {}, QueueCount = 0, LastPartFire = {}, LastPruneAt = 0,
	Tokens = 5, Capacity = 5, RefillRate = 14, MaxDrainPerTick = 1, SamePartGap = 0.15,
	LastTeleportAt = 0, TeleportSpread = 1.4,
	Stats = { Fired = 0, Dropped = 0, Teleports = 0 }
}

function Net.GetSlapRemote()
	if Net.SlapRemote and Net.SlapRemote.Parent then return Net.SlapRemote end
	if os.clock() - Net.LastRemoteScan < 5 then return nil end
	Net.LastRemoteScan = os.clock()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local direct = remotes and remotes:FindFirstChild("Slap")
	if direct and direct:IsA("RemoteEvent") then
		Net.SlapRemote = direct
		return direct
	end
	for _, object in ipairs(ReplicatedStorage:GetDescendants()) do
		if object:IsA("RemoteEvent") and string.find(string.lower(object.Name), "slap", 1, true) then
			Net.SlapRemote = object
			return object
		end
	end
	return nil
end

function Net.QueueSlap(target)
	if not target or not target.Parent then return false end
	local now = os.clock()
	local last = Net.LastPartFire[target]
	if last and now - last < Net.SamePartGap then
		Net.Stats.Dropped += 1
		return false
	end
	if Net.QueueCount >= 24 then
		Net.Stats.Dropped += 1
		return false
	end
	Net.LastPartFire[target] = now
	Net.QueueCount += 1
	table.insert(Net.Queue, target)
	return true
end

function Net.FireSlap(target)
	local remote = Net.GetSlapRemote()
	if not remote then return false end
	Net.Stats.Fired += 1
	return pcall(function() remote:FireServer(target) end)
end

RunService.Heartbeat:Connect(function(dt)
	Net.Tokens = math.min(Net.Capacity, Net.Tokens + Net.RefillRate * dt)
	if os.clock() - Net.LastPruneAt > 1.5 then
		Net.LastPruneAt = os.clock()
		local cutoff = os.clock() - 2
		for part, at in pairs(Net.LastPartFire) do
			if at < cutoff then Net.LastPartFire[part] = nil end
		end
	end
	if Net.QueueCount == 0 then return end
	local drained = 0
	while Net.QueueCount > 0 and Net.Tokens >= 1 and drained < Net.MaxDrainPerTick do
		local target = table.remove(Net.Queue, 1)
		Net.QueueCount -= 1
		drained += 1
		Net.Tokens -= 1
		if target and target.Parent then Net.FireSlap(target) end
	end
end)

local function netRandomSpread(radius)
	local angle = math.random() * math.pi * 2
	local distance = math.random() * (radius or Net.TeleportSpread)
	return Vector3.new(math.cos(angle) * distance, math.random() * 0.3, math.sin(angle) * distance)
end

function Net.Teleport(root, cframe, lookAt)
	if not root or not root.Parent or typeof(cframe) ~= "CFrame" then return false end
	local originCFrame = root.CFrame
	local target = cframe.Position + netRandomSpread()
	local facing = lookAt or (originCFrame.Position + originCFrame.LookVector)
	local flatFacing = Vector3.new(facing.X, target.Y, facing.Z)
	local goal
	if (flatFacing - target).Magnitude > 0.1 then
		goal = CFrame.lookAt(target, flatFacing)
	else
		goal = CFrame.new(target) * (originCFrame - originCFrame.Position)
	end
	root.CFrame = goal
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	Net.LastTeleportAt = os.clock()
	Net.Stats.Teleports += 1
	return true
end

player.CharacterAdded:Connect(function()
	Net.Queue = {}
	Net.QueueCount = 0
	table.clear(Net.LastPartFire)
end)

--=========================================================================
-- HELPERS
--=========================================================================
local Wait = {}
local Guard = {}

function Wait.Sleep(seconds, keepGoing)
	local deadline = os.clock() + (tonumber(seconds) or 0)
	while os.clock() < deadline do
		if keepGoing and not keepGoing() then return false end
		task.wait(math.clamp(deadline - os.clock(), 0.01, 0.05))
	end
	return true
end

function Wait.For(predicate, timeout, interval)
	local deadline = os.clock() + (tonumber(timeout) or 5)
	local step = interval or 0.05
	while os.clock() < deadline do
		local ok, value = pcall(predicate)
		if ok and value then return value end
		task.wait(step)
	end
	return nil
end

function Wait.ForChild(parent, name, timeout)
	if not parent or not parent.Parent then return nil end
	return Wait.For(function()
		local child = parent:FindFirstChild(name)
		return child and child.Parent and child
	end, timeout or 5)
end

function Wait.ForCharacter(instance, timeout)
	local owner = instance or player
	local found = Wait.For(function()
		local character = owner.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root.Parent then
			return { Character = character, Root = root }
		end
	end, timeout or 5)
	if not found then return nil, nil end
	if not found.Root.Parent then return nil, nil end
	return found.Character, found.Root
end

function Guard.Run(state, key, body)
	if state[key] then return false end
	state[key] = true
	local ok, err = pcall(body)
	state[key] = false
	if not ok then warn("[SVCLUTCHER HUB] " .. tostring(key) .. " failed: " .. tostring(err)) end
	return ok, err
end

local isTouchDevice = UserInputService.TouchEnabled

--=========================================================================
-- SINGLE INSTANCE
--=========================================================================
local sharedEnvironment = nil
do
	local success, environment = pcall(function()
		return type(getgenv) == "function" and getgenv() or nil
	end)
	if success and type(environment) == "table" then
		sharedEnvironment = environment
		if environment.SVCLUTCHER_HUB_LOADED and type(environment.SVCLUTCHER_HUBCleanup) == "function" then
			pcall(environment.SVCLUTCHER_HUBCleanup)
			task.wait(0.25)
		end
		environment.SVCLUTCHER_HUBCleanup = nil
		environment.SVCLUTCHER_HUB_LOADED = true
	end
end

local function nukeStrayHubGuis()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return end
	for _, object in ipairs(playerGui:GetChildren()) do
		if object:IsA("ScreenGui") then
			local isHub = false
			for _, descendant in ipairs(object:GetDescendants()) do
				if (descendant:IsA("TextLabel") or descendant:IsA("TextButton"))
					and (string.find(tostring(descendant.Text), "SVCLUTCHER", 1, true)
						or string.find(tostring(descendant.Text), "T3LEP0RT", 1, true)) then
					isHub = true
					break
				end
			end
			if isHub then pcall(function() object:Destroy() end) end
		end
	end
end

nukeStrayHubGuis()

--=========================================================================
-- UNDER MAP PLATFORM
--=========================================================================
local UNDER_MAP_Y = -35
local UNDER_MAP_OFFSET = 4
local UNDER_MAP_SIZE = Vector3.new(12000, 0.2, 12000)
local UnderMapPlatform = nil

local function isUnderMapPlatform(object)
	return object:IsA("BasePart") and object.Anchored and object.Transparency >= 1
		and math.abs(object.Position.Y - UNDER_MAP_Y) <= 1
		and object.Size.X >= UNDER_MAP_SIZE.X * 0.9
		and object.Size.Z >= UNDER_MAP_SIZE.Z * 0.9
end

local function clearUnderMapPlatform()
	if UnderMapPlatform and UnderMapPlatform.Parent then
		UnderMapPlatform.CanCollide = false
		UnderMapPlatform.CanTouch = false
		UnderMapPlatform.CanQuery = false
	end
	for _, object in ipairs(workspace:GetChildren()) do
		if isUnderMapPlatform(object) then
			object.CanCollide = false
			object.CanTouch = false
			object.CanQuery = false
		end
	end
	UnderMapPlatform = nil
end

local function ensureUnderMapPlatform()
	if UnderMapPlatform and UnderMapPlatform.Parent then return UnderMapPlatform end
	for _, object in ipairs(workspace:GetChildren()) do
		if isUnderMapPlatform(object) then
			UnderMapPlatform = object
			return object
		end
	end
	local platform = Instance.new("Part")
	platform.Name = "Part"
	platform.Size = UNDER_MAP_SIZE
	platform.Position = Vector3.new(0, UNDER_MAP_Y, 0)
	platform.Anchored = true
	platform.CanCollide = false
	platform.CanTouch = false
	platform.CanQuery = false
	platform.Transparency = 1
	platform.Material = Enum.Material.SmoothPlastic
	platform.Parent = workspace
	UnderMapPlatform = platform
	return platform
end

clearUnderMapPlatform()

--=========================================================================
-- WINDUI
--=========================================================================
local WindUI = nil
do
	local loader = loadstring or load
	local ok, result = pcall(function()
		local source = httpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua")
			or httpGet("https://raw.githubusercontent.com/Footagesus/WindUI/main/main.lua")
			or httpGet("https://cdn.jsdelivr.net/gh/Footagesus/WindUI@main/main.lua")
		if not source then error("no WindUI source") end
		local chunk = loader(source)
		if not chunk then error("WindUI compile failed") end
		return chunk()
	end)
	if ok then
		WindUI = result
	else
		warn("[SVCLUTCHER HUB] WindUI load error: " .. tostring(result))
	end
end

local NotificationsDisabled = false

local function notify(title, message, kind, duration)
	if NotificationsDisabled or not WindUI then return end
	local payload = {
		Title = tostring(title or "SVCLUTCHER HUB"),
		Content = tostring(message or ""),
		Icon = "bell",
		Duration = duration or 3
	}
	local ok = pcall(function() WindUI:Notify(payload) end)
	if not ok then warn("[SVCLUTCHER HUB] " .. payload.Title .. ": " .. payload.Content) end
end

local createNotification = notify

--=========================================================================
-- MODULE TABLES + FLAG DEFAULTS
--=========================================================================
local Utility = {}
local Main = {}
local Teleport = {}
local Items = {}
local Combat = {}
local Anti = {}
local UI = { ToggleRefs = {}, InputRefs = {} }

local Speed = { Enabled = false, Value = 32, Min = 16, Max = 40, Step = 2, LastApplied = 0 }

local Fly = {
	Enabled = false, Speed = 45, Min = 15, Max = 100, Step = 5,
	Attachment = nil, Position = nil, Orientation = nil
}

UI.SpeedBoostEnabled = false
UI.InstantLandEnabled = false
UI.InfiniteJumpEnabled = false
UI.InfiniteJumpConnection = nil
UI.AutoEarlyBusJumpEnabled = false
UI.AutoEarlyBusJumpThread = nil
UI.AutoEarlyBusJumpFiredInBus = false
UI.LastAutoEarlyBusJumpAt = 0
UI.JumpBusExitSent = false
UI.JumpBusTrackedObject = nil
UI.LastSlapRoyaleTimerNumber = nil
UI.LastSlapRoyaleTimerZeroAt = -math.huge
UI.JumpBusSearchStartedAt = 0
UI.JumpBusTimerSeen = false
UI.BusSearchCache = {}
UI.LastBusSearchAt = 0
UI.JumpBusSearchActive = false
UI.AutoRejoinEnabled = false
UI.AutoRejoinConnections = {}
UI.AutoRejoinBusy = false
UI.AutoRejoinPlaceId = 9426795465
UI.HideUsernameEnabled = false

Items.GetAllItemsEnabled = false
Items.AutoGotoCrateEnabled = false
Items.AutoCollectEnabled = false
Items.AutoCollectThread = nil
Items.AutoCollectToggle = nil
Items.EarlyAutoCollectEnabled = false
Items.EarlyAutoCollectThread = nil
Items.EarlyAutoCollectToggle = nil
Items.EarlyBombThread = nil
Items.EarlyAutoCollectPauseUntil = 0
Items.EarlyAutoCollectZeroPauseTriggered = false
Items.EarlyAutoCollectZeroPauseWatcherActive = false
Items.FullPriorityCollectUnlocked = nil
Items.EarlyAutoCollectSawTimer = false
Items.AutoPickupEnabled = false
Items.MovementPaused = false
Items.EarlyBusFBlockActive = false
Items.BusLandingFBlockActive = false
Items.SearchNameLookup = nil

--=========================================================================
-- PREFERENCES
--=========================================================================
local PREFERENCES_FOLDER = "SVCLUTCHER_HUB"
local PREFERENCES_FILE = PREFERENCES_FOLDER .. "/preferences.json"
local PREFERENCES_FALLBACK = PREFERENCES_FOLDER .. "_preferences.json"
local THEME_LIST = {
	"Dark", "Light", "Rose", "Crimson", "Plant", "Indigo", "Sky", "Violet", "Amber",
	"Matrix", "Neon Green"
}
local Preferences = {
	Toggles = {}, Sliders = {}, Dropdowns = {}, Inputs = {},
	Theme = "Matrix", TeleportMenuOpen = false, TeleportMenuTab = "Items"
}
local preferencesSaveQueued = false

local function isValidTheme(themeName)
	for _, theme in ipairs(THEME_LIST) do
		if theme == themeName then return true end
	end
	return false
end

local function ensurePreferenceTables()
	if type(Preferences.Toggles) ~= "table" then Preferences.Toggles = {} end
	if type(Preferences.Sliders) ~= "table" then Preferences.Sliders = {} end
	if type(Preferences.Dropdowns) ~= "table" then Preferences.Dropdowns = {} end
	if type(Preferences.Inputs) ~= "table" then Preferences.Inputs = {} end
	if type(Preferences.Theme) ~= "string" or not isValidTheme(Preferences.Theme) then Preferences.Theme = "Matrix" end
	local validTab = { Items = true, Players = true, Locations = true, Tools = true }
	if not validTab[Preferences.TeleportMenuTab] then Preferences.TeleportMenuTab = "Items" end
end

local function loadPreferences()
	if type(readfile) ~= "function" or type(isfile) ~= "function" then return end
	local encoded = nil
	for _, fileName in ipairs({ PREFERENCES_FILE, PREFERENCES_FALLBACK }) do
		local ok, exists = pcall(isfile, fileName)
		if ok and exists then
			local readOk, contents = pcall(readfile, fileName)
			if readOk and type(contents) == "string" and contents ~= "" then
				encoded = contents
				break
			end
		end
	end
	if not encoded then return end
	local decodeOk, decoded = pcall(function() return HttpService:JSONDecode(encoded) end)
	if decodeOk and type(decoded) == "table" then
		for key, value in pairs(decoded) do
			if Preferences[key] == nil or type(Preferences[key]) == type(value) then
				Preferences[key] = value
			end
		end
	end
	ensurePreferenceTables()
end

local function savePreferences()
	ensurePreferenceTables()
	if type(writefile) ~= "function" then return end
	local encoded = HttpService:JSONEncode(Preferences)
	local saved = false
	local ok = pcall(function()
		if type(makefolder) == "function" then
			local ready = false
			if type(isfolder) == "function" then
				local existsOk, exists = pcall(isfolder, PREFERENCES_FOLDER)
				ready = existsOk and exists == true
			end
			if not ready then pcall(makefolder, PREFERENCES_FOLDER) end
		end
		writefile(PREFERENCES_FILE, encoded)
		saved = true
	end)
	if not ok or not saved then pcall(function() writefile(PREFERENCES_FALLBACK, encoded) end) end
end

local function queueSavePreferences()
	if preferencesSaveQueued then return end
	preferencesSaveQueued = true
	task.delay(0.3, function()
		preferencesSaveQueued = false
		savePreferences()
	end)
end

local function getSavedToggle(key, defaultValue)
	local saved = Preferences.Toggles[key]
	if saved == nil then return defaultValue == true end
	return saved == true
end

local function getSavedSlider(key, defaultValue)
	return tonumber(Preferences.Sliders[key]) or defaultValue
end

local function getSavedDropdown(key, defaultValue, values)
	local saved = Preferences.Dropdowns[key]
	if saved ~= nil then
		local savedText = tostring(saved)
		for _, value in ipairs(values or {}) do
			if tostring(value) == savedText then return saved end
		end
	end
	return defaultValue
end

loadPreferences()
ensurePreferenceTables()

--=========================================================================
-- TELEPORT CORE
--=========================================================================
Teleport.DefaultMaxStrikes = 3
Teleport.DefaultCooldown = 5.0
Teleport.DefaultDebounce = 0.65
Teleport.DefaultPostFLock = 0.35
Teleport.MaxStrikes = Teleport.DefaultMaxStrikes
Teleport.Cooldown = Teleport.DefaultCooldown
Teleport.Debounce = Teleport.DefaultDebounce
Teleport.PostFLock = Teleport.DefaultPostFLock
Teleport.Strikes = 0
Teleport.LockedUntil = 0
Teleport.LastClickAt = 0
Teleport.BlockFUntil = 0
Teleport.StabilityWait = 2.5
Teleport.LastJumpAt = 0
Teleport.LastRagdolledAt = 0
Teleport.LastBusLandingAt = 0
Teleport.StabilityConnection = nil
Teleport.LastStabilityCheckAt = 0
Teleport.BusTopRidePlatform = nil
Teleport.BusTopRideConnection = nil
Teleport.BusTopRideLastCFrame = nil
Teleport.AutoOptimizeCooldownApplying = false
Teleport.CustomSettingDefinitions = {
	CustomStrikes = { Default = Teleport.DefaultMaxStrikes, Min = 1, Max = 50, Integer = true },
	CustomTPDebounce = { Default = Teleport.DefaultDebounce, Min = 0, Max = 7 },
	CustomFLock = { Default = Teleport.DefaultPostFLock, Min = 0, Max = 60 }
}

Items.TeleportDebounce = Teleport.Debounce

function Teleport.GetCooldownLeft() return math.max(0, math.ceil(Teleport.LockedUntil - os.clock())) end
function Teleport.IsLocked() return os.clock() < Teleport.LockedUntil end

function Teleport.ResetStrikesIfReady()
	local lastClickAt = tonumber(Teleport.LastClickAt) or 0
	local cooldown = tonumber(Teleport.Cooldown) or 0
	if lastClickAt == 0 or os.clock() - lastClickAt >= cooldown then
		Teleport.Strikes = 0
		Teleport.LockedUntil = 0
	end
end

function Teleport.ShowWarning(secondsText)
	notify("Cooldown", "Wait " .. secondsText .. " before teleporting again.", "Warning", 2.6)
end

function Teleport.ShowStabilityWarning(reason, secondsLeft)
	notify("Teleport", reason .. " Wait " .. tostring(math.max(1, math.ceil(secondsLeft))) .. " seconds.", "Warning", 2.6)
end

function Teleport.IsLocalRagdolled(character, humanoid)
	if not character or not humanoid then return false end
	local statuses = { "Ragdoll", "Ragdolled", "IsRagdolled", "Knocked", "KnockedDown", "Downed" }
	for _, statusName in ipairs(statuses) do
		if character:GetAttribute(statusName) == true or humanoid:GetAttribute(statusName) == true then return true end
		local statusObject = character:FindFirstChild(statusName, true) or humanoid:FindFirstChild(statusName, true)
		if statusObject then
			if statusObject:IsA("BoolValue") then
				if statusObject.Value == true then return true end
			else
				return true
			end
		end
	end
	local state = humanoid:GetState()
	return humanoid.PlatformStand or state == Enum.HumanoidStateType.Ragdoll
		or state == Enum.HumanoidStateType.Physics or state == Enum.HumanoidStateType.FallingDown
end

function Teleport.UpdateLocalStability()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local now = os.clock()
	if not humanoid or not root or humanoid.Health <= 0 then
		Teleport.LastRagdolledAt = now
		return
	end
	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall then
		Teleport.LastJumpAt = now
	end
	if Teleport.IsLocalRagdolled(character, humanoid) then
		Teleport.LastRagdolledAt = now
	end
end

function Teleport.StartStabilityWatcher()
	if Teleport.StabilityConnection then return end
	Teleport.StabilityConnection = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - Teleport.LastStabilityCheckAt < 0.5 then return end
		Teleport.LastStabilityCheckAt = now
		Teleport.UpdateLocalStability()
	end)
end

function Teleport.CanPassStabilityGate()
	local now = os.clock()
	local waitTime = Teleport.StabilityWait
	local jumpLeft = waitTime - (now - (Teleport.LastJumpAt or 0))
	if jumpLeft > 0 then
		Teleport.ShowStabilityWarning("Wait after jumping before teleporting.", jumpLeft)
		return false
	end
	local ragdollLeft = waitTime - (now - (Teleport.LastRagdolledAt or now))
	if ragdollLeft > 0 then
		Teleport.ShowStabilityWarning("Recover from ragdoll before teleporting.", ragdollLeft)
		return false
	end
	local busLeft = waitTime - (now - (Teleport.LastBusLandingAt or 0))
	if busLeft > 0 then
		Teleport.ShowStabilityWarning("Wait after landing from the bus.", busLeft)
		return false
	end
	return true
end

function Teleport.GetWaitBeforeTeleport(debounceOverride)
	local now = os.clock()
	if Teleport.IsLocked() then return math.max(0, Teleport.LockedUntil - now) end
	local debounce = tonumber(debounceOverride or Teleport.Debounce) or 0
	local lastClickAt = tonumber(Teleport.LastClickAt) or 0
	if lastClickAt ~= 0 then return math.max(0, debounce - (now - lastClickAt)) end
	return 0
end

function Teleport.CanTeleport(debounceOverride, ignoreStability, silent)
	if not ignoreStability and not Teleport.CanPassStabilityGate() then return false end
	if Teleport.IsLocked() then
		if not silent then Teleport.ShowWarning(tostring(Teleport.GetCooldownLeft())) end
		return false
	end
	local now = os.clock()
	local debounce = tonumber(debounceOverride or Teleport.Debounce) or 0
	local lastClickAt = tonumber(Teleport.LastClickAt) or 0
	local debounceLeft = debounce - (now - lastClickAt)
	if lastClickAt ~= 0 and debounceLeft > 0 then
		if not silent then Teleport.ShowWarning(tostring(math.max(1, math.ceil(debounceLeft)))) end
		return false
	end
	Teleport.ResetStrikesIfReady()
	return true
end

Teleport.StartStabilityWatcher()

function Teleport.AddStrike()
	Teleport.LastClickAt = os.clock()
	Teleport.Strikes += 1
	if Teleport.Strikes >= Teleport.MaxStrikes then
		Teleport.LockedUntil = os.clock() + Teleport.Cooldown
		Teleport.Strikes = 0
	end
end

function Teleport.AddFixedStrike(maxStrikes, cooldown)
	Teleport.LastClickAt = os.clock()
	Teleport.Strikes += 1
	if Teleport.Strikes >= (maxStrikes or Teleport.DefaultMaxStrikes) then
		Teleport.LockedUntil = os.clock() + (cooldown or Teleport.DefaultCooldown)
		Teleport.Strikes = 0
	end
end

function Teleport.GetCustomSettingValue(key)
	ensurePreferenceTables()
	local definition = Teleport.CustomSettingDefinitions[key]
	if not definition then return nil end
	local number = tonumber(Preferences.Inputs[key])
	if not number then return definition.Default end
	number = math.clamp(number, definition.Min, definition.Max)
	if definition.Integer then number = math.floor(number + 0.5) end
	return number
end

function Teleport.HasCustomSetting(key)
	ensurePreferenceTables()
	return tonumber(Preferences.Inputs[key]) ~= nil
end

function Teleport.ApplyCustomSettings()
	Teleport.MaxStrikes = Teleport.GetCustomSettingValue("CustomStrikes") or Teleport.DefaultMaxStrikes
	Teleport.Debounce = Teleport.GetCustomSettingValue("CustomTPDebounce") or Teleport.DefaultDebounce
	Teleport.PostFLock = Teleport.GetCustomSettingValue("CustomFLock") or Teleport.DefaultPostFLock
	Items.TeleportDebounce = Teleport.Debounce
end

function Teleport.SetCustomSetting(key, rawValue, skipSave)
	ensurePreferenceTables()
	local definition = Teleport.CustomSettingDefinitions[key]
	if not definition then return false end
	local text = tostring(rawValue or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local changed = false
	if text == "" then
		changed = Preferences.Inputs[key] ~= nil
		Preferences.Inputs[key] = nil
	else
		local number = tonumber(text)
		if not number then return false end
		number = math.clamp(number, definition.Min, definition.Max)
		if definition.Integer then number = math.floor(number + 0.5) end
		local savedText = tostring(number)
		changed = Preferences.Inputs[key] ~= savedText
		Preferences.Inputs[key] = savedText
	end
	Teleport.ApplyCustomSettings()
	if changed and not skipSave then queueSavePreferences() end
	return true
end

function Teleport.ResetCustomSettings(skipSave)
	ensurePreferenceTables()
	Preferences.Inputs.CustomStrikes = nil
	Preferences.Inputs.CustomTPDebounce = nil
	Preferences.Inputs.CustomFLock = nil
	Teleport.ApplyCustomSettings()
	if not skipSave then queueSavePreferences() end
end

Teleport.ApplyCustomSettings()

function Teleport.GetCustomFLockDuration(defaultDuration)
	if Teleport.HasCustomSetting("CustomFLock") then
		return Teleport.GetCustomSettingValue("CustomFLock") or Teleport.DefaultPostFLock
	end
	return tonumber(defaultDuration) or Teleport.PostFLock or Teleport.DefaultPostFLock
end

function Teleport.GetEarlyAutoCollectResumeDelay()
	return (Teleport.GetCustomFLockDuration(10) or 10) + 1
end

function Teleport.StartFBlock(duration)
	local fLockDuration = Teleport.GetCustomFLockDuration(duration)
	Teleport.BlockFUntil = math.max(Teleport.BlockFUntil or 0, os.clock() + fLockDuration)
	Teleport.RefreshPickupLock()
end

function Teleport.StartBusLandingFBlock(duration)
	local now = os.clock()
	local unlockAt = now + (Teleport.GetCustomFLockDuration(duration or 10) or 10)
	Teleport.BlockFUntil = math.max(Teleport.BlockFUntil or 0, unlockAt)
	Items.BusLandingFBlockActive = true
	Teleport.RefreshPickupLock()
	task.delay(math.max(0.05, unlockAt - os.clock()), function()
		if Teleport.BlockFUntil <= unlockAt + 0.02 then Items.BusLandingFBlockActive = false end
	end)
end

function Teleport.RefreshPickupLock()
	local unlockAt = Teleport.BlockFUntil
	pcall(function() ProximityPromptService.Enabled = false end)
	task.delay(math.max(0.05, unlockAt - os.clock()), function()
		if Teleport.BlockFUntil <= unlockAt + 0.02 then
			pcall(function() ProximityPromptService.Enabled = true end)
		end
	end)
end

function Teleport.ShowFBlockedWarning()
	local secondsLeft = math.max(0.1, Teleport.BlockFUntil - os.clock())
	notify("Cooldown", "Wait " .. string.format("%.1f", secondsLeft) .. " seconds before pressing F again.", "Warning", 1.4)
end

function Teleport.MoveRoot(root, targetCFrame, lookAtPosition)
	if not root or not root.Parent or typeof(targetCFrame) ~= "CFrame" then return false end
	return Net.Teleport(root, targetCFrame, lookAtPosition)
end

function Teleport.WaitForFullGameLoad()
	if not game:IsLoaded() then game.Loaded:Wait() end
	local character = Wait.ForCharacter(player, 15)
	if character then Wait.ForChild(character, "Humanoid", 15) end
	for _ = 1, 60 do
		if workspace.CurrentCamera then break end
		task.wait(0.2)
	end
	task.wait(1)
end

function Teleport.ReadCurrentPing()
	local candidates = {}
	local function addCandidate(milliseconds)
		milliseconds = tonumber(milliseconds)
		if milliseconds and milliseconds >= 1 and milliseconds <= 500 then table.insert(candidates, milliseconds) end
	end
	local networkSamples = {}
	for sampleIndex = 1, 5 do
		local ok, rawPing = pcall(function() return player:GetNetworkPing() end)
		local rawNumber = tonumber(rawPing)
		if ok and rawNumber and rawNumber > 0 then
			local milliseconds = rawNumber <= 10 and (rawNumber * 1000) or rawNumber
			if milliseconds >= 1 and milliseconds <= 500 then table.insert(networkSamples, milliseconds) end
		end
		if sampleIndex < 5 then task.wait(0.04) end
	end
	if #networkSamples > 0 then
		table.sort(networkSamples)
		addCandidate(networkSamples[math.ceil(#networkSamples / 2)])
	end
	if #candidates == 0 then return nil end
	table.sort(candidates)
	return candidates[1]
end

function Teleport.GetOptimizedCooldownSettingsForPing(ping)
	ping = tonumber(ping) or 131
	if ping <= 80 then return { FLock = 0.2, TPDebounce = 0.6, MaxStrikes = 3 } end
	if ping <= 130 then return { FLock = 0.3, TPDebounce = 0.65, MaxStrikes = 3 } end
	return { FLock = 0.5, TPDebounce = 1, MaxStrikes = 3 }
end

function Teleport.ApplyAutoOptimizedCooldownSettings(ping, silent)
	local settings = Teleport.GetOptimizedCooldownSettingsForPing(ping)
	Teleport.SetCustomSetting("CustomStrikes", settings.MaxStrikes, true)
	Teleport.SetCustomSetting("CustomTPDebounce", settings.TPDebounce, true)
	Teleport.SetCustomSetting("CustomFLock", settings.FLock, true)
	queueSavePreferences()
	if UI.SyncCustomSettingInputVisuals then UI.SyncCustomSettingInputVisuals() end
	if not silent then
		createNotification("Cooldown settings", "Optimized for " .. tostring(math.floor((tonumber(ping) or 131) + 0.5)) .. " ms ping.", "Success")
	end
end

function Teleport.RunAutoOptimizeCooldownSettings(silent)
	if Teleport.AutoOptimizeCooldownApplying then
		if not silent then createNotification("Cooldown settings", "Already checking ping.", "Info") end
		return
	end
	Teleport.AutoOptimizeCooldownApplying = true
	task.spawn(function()
		local ok, err = pcall(function()
			Teleport.WaitForFullGameLoad()
			Teleport.ApplyAutoOptimizedCooldownSettings(Teleport.ReadCurrentPing() or 131, silent)
		end)
		Teleport.AutoOptimizeCooldownApplying = false
		if not ok then warn("[SVCLUTCHER HUB] ping optimize: " .. tostring(err)) end
	end)
	if not silent then createNotification("Cooldown settings", "Checking ping and optimizing settings.", "Info") end
end

--=========================================================================
-- MOVEMENT: SPEED + ALIGN FLY
--=========================================================================
function Speed.Apply(dt)
	if not Speed.Enabled then return end
	if Fly.Enabled then return end
	if os.clock() - (Net.LastTeleportAt or 0) < 0.12 then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or humanoid.Health <= 0 or not root.Parent then return end
	if Items.MovementPaused or humanoid.PlatformStand then return end
	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Ragdoll or state == Enum.HumanoidStateType.Physics
		or state == Enum.HumanoidStateType.FallingDown then return end
	local direction = humanoid.MoveDirection
	if direction.Magnitude <= 0.01 then return end
	direction = Vector3.new(direction.X, 0, direction.Z).Unit
	local velocity = root.AssemblyLinearVelocity
	local target = direction * Speed.Value
	local blend = math.clamp((dt or 0.016) * 14, 0, 1)
	root.AssemblyLinearVelocity = Vector3.new(
		velocity.X + (target.X - velocity.X) * blend,
		velocity.Y,
		velocity.Z + (target.Z - velocity.Z) * blend
	)
	Speed.LastApplied = os.clock()
end

function Speed.Release()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local velocity = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
end

function Speed.SetEnabled(state, silent)
	Speed.Enabled = state == true
	if Speed.Enabled then
		if not silent then
			createNotification("Walk Speed", "Speed enabled at " .. tostring(Speed.Value) .. " (WalkSpeed stays 16).", "Success")
		end
	else
		Speed.Release()
		if not silent then createNotification("Walk Speed", "Speed disabled.") end
	end
end

function Speed.SetValue(value, silent)
	Speed.Value = math.clamp(tonumber(value) or Speed.Value, Speed.Min, Speed.Max)
	if Speed.Enabled and not silent then
		createNotification("Walk Speed", "Speed set to " .. tostring(math.floor(Speed.Value + 0.5)) .. ".")
	end
end

function Fly.DestroyRig()
	if Fly.Position then pcall(function() Fly.Position:Destroy() end) end
	if Fly.Orientation then pcall(function() Fly.Orientation:Destroy() end) end
	if Fly.Attachment then pcall(function() Fly.Attachment:Destroy() end) end
	Fly.Position, Fly.Orientation, Fly.Attachment = nil, nil, nil
end

function Fly.BuildRig()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then return false end
	Fly.DestroyRig()
	local attachment = Instance.new("Attachment")
	attachment.Name = "SVCFlyAttachment"
	attachment.Parent = root
	local alignPosition = Instance.new("AlignPosition")
	alignPosition.Name = "SVCFlyPosition"
	alignPosition.Attachment0 = attachment
	alignPosition.Mode = Enum.PositionAlignmentMode.OneAttachment
	alignPosition.Position = root.Position
	alignPosition.MaxForce = 1e6
	alignPosition.MaxVelocity = math.huge
	alignPosition.Responsiveness = 220
	alignPosition.ApplyAtCenterOfMass = false
	alignPosition.Parent = root
	local alignOrientation = Instance.new("AlignOrientation")
	alignOrientation.Name = "SVCFlyOrientation"
	alignOrientation.Attachment0 = attachment
	alignOrientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOrientation.CFrame = root.CFrame
	alignOrientation.MaxTorque = 1e6
	alignOrientation.MaxAngularVelocity = math.huge
	alignOrientation.Responsiveness = 220
	alignOrientation.Parent = root
	Fly.Attachment, Fly.Position, Fly.Orientation = attachment, alignPosition, alignOrientation
	return true
end

function Fly.GetDirection()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local camera = workspace.CurrentCamera
	if not camera then return Vector3.zero end
	local cameraCFrame = camera.CFrame
	local direction = Vector3.zero
	if UserInputService:IsKeyDown(Enum.KeyCode.W) then direction += cameraCFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then direction -= cameraCFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then direction += cameraCFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then direction -= cameraCFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then direction += Vector3.yAxis end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then direction -= Vector3.yAxis end
	if direction.Magnitude < 0.05 and humanoid then
		local move = humanoid.MoveDirection
		if move.Magnitude > 0.05 then direction = move end
	end
	return direction
end

function Fly.Step(dt)
	if not Fly.Enabled then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or humanoid.Health <= 0 or not root.Parent then return end
	if os.clock() - (Net.LastTeleportAt or 0) < 0.1 then return end
	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Ragdoll or state == Enum.HumanoidStateType.Physics then return end
	if not (Fly.Position and Fly.Position.Parent and Fly.Attachment and Fly.Attachment.Parent) then
		if not Fly.BuildRig() then return end
	end
	if humanoid.PlatformStand ~= true then humanoid.PlatformStand = true end
	if humanoid.AutoRotate then humanoid.AutoRotate = false end
	local step = math.clamp(dt or 0.016, 0, 0.05)
	local direction = Fly.GetDirection()
	if direction.Magnitude > 0.05 then
		Fly.Position.Position = root.Position + direction.Unit * Fly.Speed * step
	else
		Fly.Position.Position = root.Position
	end
	local camera = workspace.CurrentCamera
	if camera then
		local look = camera.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 0.01 then
			Fly.Orientation.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
		end
	end
end

function Fly.SetSpeed(value)
	Fly.Speed = math.clamp(tonumber(value) or Fly.Speed, Fly.Min, Fly.Max)
end

function Fly.SetEnabled(state, silent)
	state = state == true
	if state == Fly.Enabled then return end
	if state then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root then
			if not silent then createNotification("Fly", "Spawn in before flying.", "Warning") end
			task.defer(function() if UI.ToggleRefs.Fly then UI.ToggleRefs.Fly.Set(false, false) end end)
			return
		end
		Fly.Enabled = true
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		Fly.BuildRig()
		if not silent then createNotification("Fly", "Align fly enabled. WASD, Space up, Ctrl down.", "Success") end
	else
		Fly.Enabled = false
		Fly.DestroyRig()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		if humanoid then
			pcall(function()
				humanoid.PlatformStand = false
				humanoid.AutoRotate = true
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
			end)
		end
		if not silent then createNotification("Fly", "Fly disabled.") end
	end
end

player.CharacterAdded:Connect(function(character)
	task.wait(0.4)
	Fly.DestroyRig()
	if not Fly.Enabled then return end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid and root then
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		root.AssemblyLinearVelocity = Vector3.zero
		Fly.BuildRig()
	end
end)

RunService.RenderStepped:Connect(function(dt)
	Speed.Apply(dt)
	Fly.Step(dt)
end)

--=========================================================================
-- LOCATIONS / GEOMETRY HELPERS
--=========================================================================
Teleport.Locations = {
	{ Name = "Acid", Position = Vector3.new(-113, 14, -625) },
	{ Name = "Barn", Position = Vector3.new(477, 87, 318) },
	{ Name = "Beach", Position = Vector3.new(-463, 13, -702) },
	{ Name = "Bob Cave", Position = Vector3.new(315, 49, -576) },
	{ Name = "Bone Pit", Position = Vector3.new(-344, -150, -414) },
	{ Name = "Bunker", Position = Vector3.new(464, 29, 323) },
	{ Name = "Crystal", Position = Vector3.new(488, -50, -272) },
	{ Name = "Forest", Position = Vector3.new(7, 18, 4) },
	{ Name = "Lighthouse", Position = Vector3.new(113, 14, -625) },
	{ Name = "Saloon", Position = Vector3.new(-576, 17, -188) },
	{ Name = "School", Position = Vector3.new(494, 47, -322) },
	{ Name = "Shop", Position = Vector3.new(-575, 13, -481) },
	{ Name = "Towers", Position = Vector3.new(-31, 93, 428) },
	{ Name = "Tunnels", Position = Vector3.new(-561, -35, -234) },
	{ Name = "Volcano", Position = Vector3.new(-304, -26, 379) },
	{ Name = "Watch Tower", Position = Vector3.new(78, 124, 101) }
}

function Utility.NormalizeName(text)
	return string.lower(tostring(text):gsub("’", "'"))
end

function Utility.GetObjectCFrame(object)
	if object:IsA("BasePart") then return object.CFrame end
	if object:IsA("Model") then return object:GetPivot() end
	if object:IsA("Tool") then
		local handle = object:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then return handle.CFrame end
	end
	local part = object:FindFirstChildWhichIsA("BasePart", true)
	return part and part.CFrame or nil
end

function Teleport.GetGroundCFrame(position, excludeInstances, stayClose)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excludeInstances or {}
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = excludeInstances or {}
	local function hasRoom(candidatePosition)
		local touching = workspace:GetPartBoundsInBox(CFrame.new(candidatePosition + Vector3.new(0, 2, 0)), Vector3.new(4, 5, 4), overlapParams)
		for _, part in ipairs(touching) do
			if part.CanCollide and part.Transparency < 0.95 then return false end
		end
		return true
	end
	local offsets = stayClose and {
		Vector3.zero, Vector3.new(2, 0, 0), Vector3.new(-2, 0, 0), Vector3.new(0, 0, 2), Vector3.new(0, 0, -2),
		Vector3.new(3, 0, 3), Vector3.new(-3, 0, 3), Vector3.new(3, 0, -3), Vector3.new(-3, 0, -3)
	} or {
		Vector3.zero, Vector3.new(6, 0, 0), Vector3.new(-6, 0, 0), Vector3.new(0, 0, 6), Vector3.new(0, 0, -6),
		Vector3.new(8, 0, 8), Vector3.new(-8, 0, 8), Vector3.new(8, 0, -8), Vector3.new(-8, 0, -8)
	}
	for _, offset in ipairs(offsets) do
		local result = workspace:Raycast(position + offset + Vector3.new(0, 6, 0), Vector3.new(0, -90, 0), params)
		local candidatePosition = result and (result.Position + Vector3.new(0, 4, 0)) or (position + offset + Vector3.new(0, 4, 0))
		if hasRoom(candidatePosition) then return CFrame.new(candidatePosition) end
	end
	return CFrame.new(position + Vector3.new(0, 4, 0))
end

function Teleport.GetItemCFrame(itemPart, excludeInstances)
	local position = itemPart.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excludeInstances or {}
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = excludeInstances or {}
	local function hasRoom(candidatePosition)
		local touching = workspace:GetPartBoundsInBox(CFrame.new(candidatePosition + Vector3.new(0, 1.8, 0)), Vector3.new(2.8, 4.4, 2.8), overlapParams)
		for _, part in ipairs(touching) do
			if part ~= itemPart and part.CanCollide and part.Transparency < 0.95 then return false end
		end
		return true
	end
	local function canSeeItem(candidatePosition)
		local itemFocus = position + Vector3.new(0, 1, 0)
		local viewPosition = candidatePosition + Vector3.new(0, 1.6, 0)
		local direction = itemFocus - viewPosition
		if direction.Magnitude <= 0.1 then return true end
		local result = workspace:Raycast(viewPosition, direction, params)
		return not result or (result.Position - itemFocus).Magnitude <= 1.5
	end
	local roofResult = workspace:Raycast(position + Vector3.new(0, 0.5, 0), Vector3.new(0, 7, 0), params)
	local hasRoofAbove = roofResult and roofResult.Instance and roofResult.Instance.CanCollide and roofResult.Instance.Transparency < 0.95
	local centerOffsets = { Vector3.zero, Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
	local roofOffsets = {
		Vector3.new(0.8, 0, 0), Vector3.new(-0.8, 0, 0), Vector3.new(0, 0, 0.8), Vector3.new(0, 0, -0.8),
		Vector3.new(1.4, 0, 1.4), Vector3.new(-1.4, 0, 1.4), Vector3.new(1.4, 0, -1.4), Vector3.new(-1.4, 0, -1.4),
		Vector3.new(2, 0, 0), Vector3.new(-2, 0, 0), Vector3.new(0, 0, 2), Vector3.new(0, 0, -2)
	}
	local sideOffsets = {
		Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3),
		Vector3.new(4, 0, 4), Vector3.new(-4, 0, 4), Vector3.new(4, 0, -4), Vector3.new(-4, 0, -4)
	}
	local searchOffsets = hasRoofAbove and roofOffsets or centerOffsets
	if not hasRoofAbove then
		local rayStartHeight = math.min((itemPart.Size.Y / 2) + 1.5, 4)
		local result = workspace:Raycast(position + Vector3.new(0, rayStartHeight, 0), Vector3.new(0, -35, 0), params)
		if result and result.Position.Y <= position.Y + 0.6 and position.Y - result.Position.Y <= 18 then
			local candidatePosition = result.Position + Vector3.new(0, 4, 0)
			if hasRoom(candidatePosition) then return CFrame.new(candidatePosition) end
		end
	end
	for _, offset in ipairs(searchOffsets) do
		local rayStartHeight = math.min((itemPart.Size.Y / 2) + 1.5, 4)
		local result = workspace:Raycast(position + offset + Vector3.new(0, rayStartHeight, 0), Vector3.new(0, -35, 0), params)
		if result and result.Position.Y <= position.Y + 0.6 and position.Y - result.Position.Y <= 18 then
			local candidatePosition = result.Position + Vector3.new(0, 4, 0)
			if hasRoom(candidatePosition) and (not hasRoofAbove or canSeeItem(candidatePosition)) then
				return CFrame.new(candidatePosition)
			end
		end
	end
	for _, offset in ipairs(searchOffsets) do
		local result = workspace:Raycast(position + offset + Vector3.new(0, 1.5, 0), Vector3.new(0, -20, 0), params)
		if result and math.abs(result.Position.Y - position.Y) <= 12 then
			local candidatePosition = result.Position + Vector3.new(0, 4, 0)
			if hasRoom(candidatePosition) and (not hasRoofAbove or canSeeItem(candidatePosition)) then
				return CFrame.new(candidatePosition)
			end
		end
	end
	for _, offset in ipairs(searchOffsets) do
		local candidatePosition = position + offset + Vector3.new(0, 4, 0)
		if hasRoom(candidatePosition) and (not hasRoofAbove or canSeeItem(candidatePosition)) then
			return CFrame.new(candidatePosition)
		end
	end
	if hasRoofAbove then
		for _, offset in ipairs(sideOffsets) do
			local result = workspace:Raycast(position + offset + Vector3.new(0, 1.5, 0), Vector3.new(0, -20, 0), params)
			if result and math.abs(result.Position.Y - position.Y) <= 12 then
				local candidatePosition = result.Position + Vector3.new(0, 4, 0)
				if hasRoom(candidatePosition) and canSeeItem(candidatePosition) then return CFrame.new(candidatePosition) end
			end
		end
	end
	return CFrame.new(position + Vector3.new(0, 4, 0))
end

function Teleport.ToLocation(locationName, position, forceTeleport)
	if forceTeleport then
		Teleport.LockedUntil = 0
		Teleport.LastClickAt = 0
		Teleport.Strikes = 0
	elseif not Teleport.CanTeleport() then
		return
	end
	if typeof(position) == "CFrame" then position = position.Position end
	if typeof(position) ~= "Vector3" then
		for _, location in ipairs(Teleport.Locations) do
			if location.Name == locationName then
				position = location.Position
				break
			end
		end
	end
	if typeof(position) ~= "Vector3" then
		createNotification("Teleport", "Could not find location: " .. tostring(locationName), "Error")
		return
	end
	local character, root = Wait.ForCharacter(player, 6)
	if not character or not root then
		createNotification("Teleport", "Could not find your character.", "Error")
		return
	end
	Teleport.MoveRoot(root, Teleport.GetGroundCFrame(position, { character }))
	if not forceTeleport then
		Teleport.AddStrike()
		Teleport.StartFBlock()
	end
	createNotification("Teleport", "Teleported to " .. locationName)
end

function Teleport.ToLobbyHider()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local lobby = workspace:FindFirstChild("Lobby")
	local ceiling = lobby and lobby:FindFirstChild("Ceiling")
	if not root or not ceiling then
		createNotification("Lobby Hider", "Could not find the lobby ceiling.", "Warning")
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local base = ceiling.Position
	local result = workspace:Raycast(base + Vector3.new(0, 50, 0), Vector3.new(0, -600, 0), params)
	local top = result and (result.Position + Vector3.new(0, 4, 0)) or (base + Vector3.new(0, 50, 0))
	Net.Teleport(root, CFrame.new(top, root.Position + root.CFrame.LookVector))
	createNotification("Lobby Hider", "Hid above the lobby.", "Success")
end

--=========================================================================
-- BUS
--=========================================================================
function Teleport.GetBusCandidateFromObject(object)
	local current = object
	local candidate = nil
	while current and current ~= workspace do
		local name = Utility.NormalizeName(current.Name)
		if string.find(name, "bus", 1, true) and (current:IsA("Model") or current:IsA("BasePart")) then candidate = current end
		current = current.Parent
	end
	return candidate
end

function Teleport.GetBusParts(candidate)
	local parts = {}
	if not candidate or not candidate.Parent then return parts end
	if candidate:IsA("BasePart") then
		table.insert(parts, candidate)
		return parts
	end
	for _, object in ipairs(candidate:GetDescendants()) do
		if object:IsA("BasePart") then table.insert(parts, object) end
	end
	return parts
end

function Teleport.GetObjectWorldPosition(object)
	if object:IsA("BasePart") then return object.Position end
	if object:IsA("Model") then
		local ok, pivot = pcall(function() return object:GetPivot() end)
		if ok and pivot then return pivot.Position end
		local boxOk, cframe = pcall(function() return object:GetBoundingBox() end)
		if boxOk and cframe then return cframe.Position end
	end
	return nil
end

function Teleport.IsSchoolHouseBusCandidate(candidate)
	local position = Teleport.GetObjectWorldPosition(candidate)
	return position and (position - Vector3.new(494, 47, -322)).Magnitude <= 220
end

function Teleport.FindSchoolBusTopTarget()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local seen = {}
	local bestCandidate, bestParts, bestDistance = nil, nil, math.huge
	for _, object in ipairs(workspace:GetDescendants()) do
		local candidate = Teleport.GetBusCandidateFromObject(object)
		if candidate and candidate.Parent and not seen[candidate] and not Teleport.IsSchoolHouseBusCandidate(candidate) then
			seen[candidate] = true
			local parts = Teleport.GetBusParts(candidate)
			local position = Teleport.GetObjectWorldPosition(candidate)
			if #parts > 0 and position then
				local distance = root and (root.Position - position).Magnitude or 0
				if distance < bestDistance then
					bestDistance = distance
					bestCandidate = candidate
					bestParts = parts
				end
			end
		end
	end
	return bestCandidate, bestParts
end

function Teleport.MakeBusCollidable(parts)
	for _, part in ipairs(parts or {}) do
		if part and part.Parent then
			pcall(function()
				part.CanCollide = true
				part.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1, 0, 100, 0)
			end)
		end
	end
end

function Teleport.ClearBusTopRidePlatform()
	if Teleport.BusTopRideConnection then
		Teleport.BusTopRideConnection:Disconnect()
		Teleport.BusTopRideConnection = nil
	end
	if Teleport.BusTopRidePlatform and Teleport.BusTopRidePlatform.Parent then Teleport.BusTopRidePlatform:Destroy() end
	Teleport.BusTopRidePlatform = nil
	Teleport.BusTopRideLastCFrame = nil
end

function Teleport.GetBusTopCFrame(candidate, parts)
	local topPart = nil
	local topY = -math.huge
	for _, part in ipairs(parts or {}) do
		if part and part.Parent then
			local partTopY = part.Position.Y + (part.Size.Y * 0.5)
			if partTopY > topY then
				topY = partTopY
				topPart = part
			end
		end
	end
	if not topPart then return nil end
	local targetPosition = topPart.Position + Vector3.new(0, (topPart.Size.Y * 0.5) + 5, 0)
	local platformPosition = Vector3.new(topPart.Position.X, topY + 0.15, topPart.Position.Z)
	if candidate and candidate:IsA("Model") then
		local ok, boxCFrame, boxSize = pcall(function() return candidate:GetBoundingBox() end)
		if ok and boxCFrame and boxSize then
			targetPosition = Vector3.new(boxCFrame.Position.X, boxCFrame.Position.Y + (boxSize.Y * 0.5) + 5, boxCFrame.Position.Z)
			platformPosition = Vector3.new(boxCFrame.Position.X, boxCFrame.Position.Y + (boxSize.Y * 0.5) + 0.15, boxCFrame.Position.Z)
		end
	end
	return CFrame.new(targetPosition), CFrame.new(platformPosition), topPart
end

function Teleport.IsRootOnBusTopRide(root, platformCFrame)
	if not root or not platformCFrame then return false end
	local localPosition = platformCFrame:PointToObjectSpace(root.Position)
	return math.abs(localPosition.X) <= 18 and math.abs(localPosition.Z) <= 18
		and localPosition.Y >= -4 and localPosition.Y <= 12
end

function Teleport.CreateBusTopRidePlatform(candidate, parts, platformCFrame, topPart)
	Teleport.ClearBusTopRidePlatform()
	if not platformCFrame then return end
	local platform = Instance.new("Part")
	platform.Name = "Part"
	platform.Size = Vector3.new(18, 0.3, 18)
	platform.CFrame = platformCFrame
	platform.Anchored = topPart == nil
	platform.Massless = true
	platform.CanCollide = true
	platform.CanTouch = false
	platform.CanQuery = false
	platform.Transparency = 1
	platform.Material = Enum.Material.SmoothPlastic
	platform.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1, 0, 100, 0)
	platform.Parent = workspace
	if topPart and topPart.Parent then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = platform
		weld.Part1 = topPart
		weld.Parent = platform
	end
	Teleport.BusTopRidePlatform = platform
	Teleport.BusTopRideLastCFrame = platformCFrame
	Teleport.BusTopRideConnection = RunService.Heartbeat:Connect(function(dt)
		if not platform.Parent or not candidate or not candidate.Parent or (topPart and not topPart.Parent) then
			Teleport.ClearBusTopRidePlatform()
			return
		end
		local _, nextPlatformCFrame = Teleport.GetBusTopCFrame(candidate, parts)
		if nextPlatformCFrame then
			local lastCFrame = Teleport.BusTopRideLastCFrame or platform.CFrame
			local delta = nextPlatformCFrame.Position - lastCFrame.Position
			local horizontalDelta = Vector3.new(delta.X, 0, delta.Z)
			if platform.Anchored then platform.CFrame = nextPlatformCFrame end
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and Teleport.IsRootOnBusTopRide(root, lastCFrame)
				and horizontalDelta.Magnitude > 0.001 and horizontalDelta.Magnitude < 80 then
				root.CFrame = root.CFrame + horizontalDelta
				local velocity = root.AssemblyLinearVelocity
				local followDt = math.max(dt or 0, 1 / 240)
				root.AssemblyLinearVelocity = Vector3.new(horizontalDelta.X / followDt, velocity.Y, horizontalDelta.Z / followDt)
			end
			Teleport.BusTopRideLastCFrame = nextPlatformCFrame
		end
	end)
end

function Teleport.ToSchoolBusTop()
	if not Teleport.CanTeleport(Teleport.DefaultDebounce) then return end
	local character, root = Wait.ForCharacter(player, 6)
	if not character or not root then
		createNotification("School Bus", "Could not find your character.", "Error")
		return
	end
	local bus, parts = Teleport.FindSchoolBusTopTarget()
	local targetCFrame, platformCFrame, topPart = Teleport.GetBusTopCFrame(bus, parts)
	if not bus or not targetCFrame then
		createNotification("School Bus", "Could not find a bus outside the schoolhouse area.", "Warning")
		return
	end
	Teleport.MakeBusCollidable(parts)
	Teleport.CreateBusTopRidePlatform(bus, parts, platformCFrame, topPart)
	Teleport.MoveRoot(root, targetCFrame)
	Teleport.AddFixedStrike(Teleport.DefaultMaxStrikes, Teleport.DefaultCooldown)
	Teleport.StartFBlock()
	createNotification("School Bus", "Teleported on top of the bus.", "Success")
end

--=========================================================================
-- ITEM SEARCH
--=========================================================================
Items.SearchRootName = "Items"
Items.SearchCache = {}
Items.SearchChildrenCache = {}
Items.SearchCacheBusy = false
Items.LastSearchCacheAt = 0
Items.SearchCacheCooldown = 60
Items.SearchCacheDirty = true
Items.SearchCacheRoot = nil
Items.SearchCacheRootConnections = {}

function Items.GetSearchRoot()
	local exactRoot = workspace:FindFirstChild(Items.SearchRootName)
	if exactRoot then return exactRoot end
	local wantedName = string.lower(Items.SearchRootName)
	for _, child in ipairs(workspace:GetChildren()) do
		if string.lower(child.Name) == wantedName then return child end
	end
	return nil
end

function Items.MarkSearchCacheDirty() Items.SearchCacheDirty = true end

function Items.ClearSearchRootConnections()
	for _, connection in ipairs(Items.SearchCacheRootConnections) do
		if connection then connection:Disconnect() end
	end
	Items.SearchCacheRootConnections = {}
end

function Items.WatchSearchRoot(root)
	if Items.SearchCacheRoot == root then return end
	Items.ClearSearchRootConnections()
	Items.SearchCacheRoot = root
	if not root then return end
	table.insert(Items.SearchCacheRootConnections, root.ChildAdded:Connect(Items.MarkSearchCacheDirty))
	table.insert(Items.SearchCacheRootConnections, root.ChildRemoved:Connect(Items.MarkSearchCacheDirty))
end

function Items.RebuildSearchCache()
	if Items.SearchCacheBusy then return end
	Items.SearchCacheBusy = true
	local ok, err = pcall(function()
		local root = Items.GetSearchRoot()
		Items.WatchSearchRoot(root)
		if not root then
			Items.SearchCache = {}
			Items.SearchChildrenCache = {}
			Items.LastSearchCacheAt = os.clock()
			Items.SearchCacheDirty = false
			return
		end
		local children = root:GetChildren()
		local results = {}
		local lookup = Items.SearchNameLookup
		for _, object in ipairs(children) do
			if not lookup or lookup[Utility.NormalizeName(object.Name)] then table.insert(results, object) end
		end
		Items.SearchCache = results
		Items.SearchChildrenCache = children
		Items.LastSearchCacheAt = os.clock()
		Items.SearchCacheDirty = false
	end)
	Items.SearchCacheBusy = false
	if not ok then warn("[SVCLUTCHER HUB] search cache: " .. tostring(err)) end
end

function Items.GetSearchDescendants()
	if Items.SearchCacheDirty or os.clock() - Items.LastSearchCacheAt > Items.SearchCacheCooldown then Items.RebuildSearchCache() end
	return Items.SearchCache
end

function Items.GetSearchChildren()
	if Items.SearchCacheDirty or os.clock() - Items.LastSearchCacheAt > Items.SearchCacheCooldown then Items.RebuildSearchCache() end
	return Items.SearchChildrenCache
end

local itemNameAliases = { ["Bull's Essence"] = { "Bull's essence" }, ["Sphere of Fury"] = { "Sphere of fury" } }
local getFullCollectibleSearchPool
local getItemTeleportDiscoveryPool
local getStrictItemMatchObject
local getLiveItemPart
local findLiveItemByName
local isSameItemStillThere
local setItemSearchTargets
local pressF

local function strictItemNameMatches(candidateName, wantedName)
	local normalizedCandidate = Utility.NormalizeName(candidateName)
	local normalizedWanted = Utility.NormalizeName(wantedName)
	if candidateName == wantedName or normalizedCandidate == normalizedWanted then return true end
	local aliases = itemNameAliases[wantedName]
	if aliases then
		for _, alias in ipairs(aliases) do
			if candidateName == alias or normalizedCandidate == Utility.NormalizeName(alias) then return true end
		end
	end
	return false
end

function Items.FindManualItem(itemName)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return nil, nil end
	local closestObject, closestPart, closestDistance = nil, nil, math.huge
	local searchPool = getItemTeleportDiscoveryPool and getItemTeleportDiscoveryPool()
		or (getFullCollectibleSearchPool and getFullCollectibleSearchPool()) or Items.GetSearchDescendants()
	for _, object in ipairs(searchPool) do
		local matchObject = getStrictItemMatchObject and getStrictItemMatchObject(object, itemName) or nil
		if matchObject or strictItemNameMatches(object.Name, itemName) then
			local itemObject = matchObject or object
			if Utility.GetObjectCFrame(itemObject) then
				local part = itemObject:IsA("BasePart") and itemObject or itemObject:FindFirstChildWhichIsA("BasePart", true)
				if part and part.Parent and part:IsDescendantOf(workspace) and part.Transparency < 0.95
					and part.Size.X > 0 and part.Size.Y > 0 and part.Size.Z > 0 then
					local distance = (root.Position - part.Position).Magnitude
					if distance < closestDistance then
						closestDistance = distance
						closestObject = itemObject
						closestPart = part
					end
				end
			end
		end
	end
	return closestObject, closestPart
end

function Teleport.StabilizeItemView(root, itemPart)
	if not root or not root.Parent or not itemPart or not itemPart.Parent then return end
	local camera = workspace.CurrentCamera
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	if not camera then return end
	local focus = itemPart.Position + Vector3.new(0, 0.8, 0)
	local ignore = { character, itemPart }
	if itemPart.Parent then table.insert(ignore, itemPart.Parent) end
	local rayParams = RaycastParams.new()
	rayParams.FilterDescendantsInstances = ignore
	pcall(function() rayParams.FilterType = Enum.RaycastFilterType.Exclude end)
	local overlapParams = OverlapParams.new()
	overlapParams.FilterDescendantsInstances = ignore
	pcall(function() overlapParams.FilterType = Enum.RaycastFilterType.Exclude end)
	local function isBlockingCameraPart(part)
		if not part or not part:IsA("BasePart") then return false end
		if character and part:IsDescendantOf(character) then return false end
		return part.CanCollide and part.Transparency < 0.95
	end
	local function isCameraSpotClear(position)
		local parts = workspace:GetPartBoundsInBox(CFrame.new(position), Vector3.new(1.6, 1.6, 1.6), overlapParams)
		for _, part in ipairs(parts) do
			if isBlockingCameraPart(part) then return false end
		end
		local headPosition = root.Position + Vector3.new(0, 2.5, 0)
		local overheadHit = workspace:Raycast(headPosition, position - headPosition, rayParams)
		if overheadHit and isBlockingCameraPart(overheadHit.Instance) then return false end
		local viewHit = workspace:Raycast(position, focus - position, rayParams)
		if viewHit and isBlockingCameraPart(viewHit.Instance) and (viewHit.Position - focus).Magnitude > 2.5 then return false end
		return true
	end
	local cameraPositions = {
		root.Position + Vector3.new(0, 13, 0),
		root.Position + root.CFrame.LookVector * 2 + Vector3.new(0, 10, 0),
		root.Position - root.CFrame.LookVector * 10 + Vector3.new(0, 4, 0),
		root.Position + root.CFrame.RightVector * 8 + Vector3.new(0, 5, 0),
		root.Position - root.CFrame.RightVector * 8 + Vector3.new(0, 5, 0)
	}
	local cameraPosition = cameraPositions[3]
	for _, position in ipairs(cameraPositions) do
		if isCameraSpotClear(position) then
			cameraPosition = position
			break
		end
	end
	if humanoid then camera.CameraSubject = humanoid end
	camera.CameraType = Enum.CameraType.Custom
	camera.CFrame = CFrame.lookAt(cameraPosition, focus)
end

function Items.TeleportTo(itemName)
	if not Teleport.CanTeleport(Items.TeleportDebounce) then return end
	local character, root = Wait.ForCharacter(player, 5)
	if not character or not root then
		createNotification("Items", "Could not find your character.", "Error")
		return
	end
	local itemObject, itemPart = Items.FindManualItem(itemName)
	if not itemObject or not itemPart then
		createNotification("Items", itemName .. " is not currently available.")
		return
	end
	Wait.Sleep(0.08)
	if not itemObject.Parent or not itemPart.Parent or not itemPart:IsDescendantOf(workspace) or itemPart.Transparency >= 0.95 then
		createNotification("Items", itemName .. " disappeared before teleporting.")
		return
	end
	Teleport.MoveRoot(root, Teleport.GetItemCFrame(itemPart, { character, itemObject }), itemPart.Position)
	Teleport.StabilizeItemView(root, itemPart)
	Teleport.AddStrike()
	Teleport.StartFBlock()
	createNotification("Items", "Teleported to " .. itemName)
end

local movementSave = nil

local function setMovementPaused(paused)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	Items.MovementPaused = paused == true
	if not humanoid then return end
	if paused then
		if not movementSave or movementSave.Character ~= character then
			movementSave = {
				Character = character, WalkSpeed = humanoid.WalkSpeed, JumpPower = humanoid.JumpPower,
				JumpHeight = humanoid.JumpHeight, AutoRotate = humanoid.AutoRotate
			}
		end
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
		humanoid.AutoRotate = false
	elseif movementSave then
		if movementSave.Character == character then
			humanoid.WalkSpeed = movementSave.WalkSpeed
			humanoid.JumpPower = movementSave.JumpPower
			humanoid.JumpHeight = movementSave.JumpHeight
			humanoid.AutoRotate = movementSave.AutoRotate
		end
		movementSave = nil
	end
end

--=========================================================================
-- CRATES
--=========================================================================
Items.Crates = {}
Items.KnownCrates = {}
Items.CratePartCache = {}
Items.CrateFireCache = {}
Items.CrateUsedCache = {}
Items.CrateWatcherConnections = {}
Items.CrateWatcherRoot = nil
Items.CrateWatcherStarted = false
Items.CrateWatcherStarting = false
Items.CrateWatcherBooting = false
Items.CrateCollectPart = nil
Items.CollectCratesBusy = false
Items.CollectCratesSlapInterval = 0.12
Items.CollectCratesMaxRuntime = 180
Items.FastCollectCratesEnabled = false
Items.FastCollectCratesThread = nil
Items.FastCollectCratesInterval = 0.14
Items.FastCollectCratesLastScan = 0
Items.FastCollectCratesScanInterval = 1.5
Items.FastCollectCratesBox = nil
Items.FastCollectCratesBoxSize = Vector3.new(20, 20, 20)
Items.FastCollectCratesLastNearbyScan = 0
Items.FastCollectCratesNearbyScanInterval = 0.35
Items.FastCollectCratesNearbyCache = {}
Items.CrateFireCacheInterval = 0.35
Items.CrateUsedCacheInterval = 0.08
Items.CrateAuraEnabled = false
Items.CrateAuraThread = nil
Items.CrateAuraInterval = 0.12
Items.LastCrateNotificationAt = 0
Items.CrateNotificationCooldown = 3
Items.AutoCollectCratesLastStart = 0
Items.AutoCollectCratesStartCooldown = 1
Items.LastCrateActivateAt = 0

function Items.GetCratePart(crate)
	if not crate or not crate.Parent or not crate:IsDescendantOf(workspace) then return nil end
	if crate:IsA("BasePart") then
		Items.CratePartCache[crate] = crate
		return crate
	end
	local cachedPart = Items.CratePartCache[crate]
	if cachedPart and cachedPart.Parent and cachedPart:IsDescendantOf(crate) then return cachedPart end
	local part = crate:IsA("Model") and (crate.PrimaryPart or crate:FindFirstChildWhichIsA("BasePart", true))
		or crate:FindFirstChildWhichIsA("BasePart", true)
	if part then Items.CratePartCache[crate] = part end
	return part
end

function Items.GetShipmentCratesRoot()
	local shipments = workspace:FindFirstChild("Shipments")
	return shipments and shipments:FindFirstChild("Crates")
end

function Items.GetShipmentCrates()
	local cratesRoot = Items.GetShipmentCratesRoot()
	local crates = {}
	if not cratesRoot then return crates end
	for _, object in ipairs(cratesRoot:GetChildren()) do
		if object.Name == "Crate" then table.insert(crates, object) end
	end
	return crates
end

function Items.GetCrateRoot(object)
	local cratesRoot = Items.GetShipmentCratesRoot()
	if cratesRoot and object and object:IsDescendantOf(cratesRoot) then
		local current = object
		while current and current ~= cratesRoot do
			if current.Name == "Crate" and Items.GetCratePart(current) then return current end
			current = current.Parent
		end
	end
	return nil
end

function Items.RefreshCrates()
	local liveCrates = {}
	for _, crate in ipairs(Items.Crates) do
		if Items.GetCratePart(crate) then
			table.insert(liveCrates, crate)
		else
			Items.KnownCrates[crate] = nil
			Items.CratePartCache[crate] = nil
			Items.CrateFireCache[crate] = nil
			Items.CrateUsedCache[crate] = nil
		end
	end
	Items.Crates = liveCrates
end

function Items.TrackCrate(crate, withNotify)
	local crateRoot = Items.GetCrateRoot(crate)
	if not crateRoot then return end
	local current = crateRoot.Parent
	while current and current ~= workspace do
		if Items.KnownCrates[current] then return end
		current = current.Parent
	end
	for knownCrate in pairs(Items.KnownCrates) do
		if knownCrate.Parent and knownCrate:IsDescendantOf(crateRoot) then Items.KnownCrates[knownCrate] = nil end
	end
	if Items.KnownCrates[crateRoot] then return end
	Items.KnownCrates[crateRoot] = true
	Items.CratePartCache[crateRoot] = Items.GetCratePart(crateRoot)
	Items.CrateFireCache[crateRoot] = nil
	Items.CrateUsedCache[crateRoot] = nil
	table.insert(Items.Crates, crateRoot)
	if not Items.CrateWatcherBooting then Items.RefreshCrates() end
	if withNotify then
		local now = os.clock()
		if now - (Items.LastCrateNotificationAt or 0) >= Items.CrateNotificationCooldown then
			Items.LastCrateNotificationAt = now
			createNotification("Meteor Crate", "Crate detected.", "Info")
		end
		if Items.FastCollectCratesEnabled and not Items.CollectCratesBusy then
			task.defer(function() Items.TryStartAutoCollectCrates() end)
		end
	end
	table.insert(Items.CrateWatcherConnections, crateRoot.AncestryChanged:Connect(function()
		if not crateRoot.Parent then
			Items.KnownCrates[crateRoot] = nil
			Items.CratePartCache[crateRoot] = nil
			Items.CrateFireCache[crateRoot] = nil
			Items.CrateUsedCache[crateRoot] = nil
		end
		Items.RefreshCrates()
	end))
end

function Items.ClearFastCollectCratesBox()
	if Items.FastCollectCratesBox then
		pcall(function() Items.FastCollectCratesBox:Destroy() end)
		Items.FastCollectCratesBox = nil
	end
	table.clear(Items.FastCollectCratesNearbyCache)
	table.clear(Items.CratePartCache)
	table.clear(Items.CrateFireCache)
	table.clear(Items.CrateUsedCache)
	Items.FastCollectCratesLastNearbyScan = 0
end

function Items.UpdateFastCollectCratesBox(root)
	if not Items.FastCollectCratesEnabled or not root or not root.Parent then
		Items.ClearFastCollectCratesBox()
		return nil
	end
	local box = Items.FastCollectCratesBox
	if not box or not box.Parent then
		box = Instance.new("Part")
		box.Name = "Part"
		box.Size = Items.FastCollectCratesBoxSize
		box.Anchored = true
		box.CanCollide = false
		box.CanTouch = false
		box.CanQuery = false
		box.Transparency = 1
		box.Parent = workspace
		Items.FastCollectCratesBox = box
	end
	box.Size = Items.FastCollectCratesBoxSize
	box.CFrame = root.CFrame
	return box
end

function Items.IsCratePartInFastCollectBox(cratePart, root)
	if not cratePart or not cratePart.Parent or not root or not root.Parent then return false end
	local relativePosition = root.CFrame:PointToObjectSpace(cratePart.Position)
	local halfSize = Items.FastCollectCratesBoxSize / 2
	return math.abs(relativePosition.X) <= halfSize.X
		and math.abs(relativePosition.Y) <= halfSize.Y
		and math.abs(relativePosition.Z) <= halfSize.Z
end

function Items.GetNearbyCrateParts(root)
	local parts = {}
	local seen = {}
	if not root or not root.Parent then return parts end
	local now = os.clock()
	if now - (Items.FastCollectCratesLastNearbyScan or 0) < Items.FastCollectCratesNearbyScanInterval then
		return Items.FastCollectCratesNearbyCache or parts
	end
	Items.FastCollectCratesLastNearbyScan = now
	for _, crateRoot in ipairs(Items.GetShipmentCrates()) do
		local cratePart = Items.GetCratePart(crateRoot)
		if cratePart and not seen[crateRoot] and Items.IsCratePartInFastCollectBox(cratePart, root) then
			seen[crateRoot] = true
			table.insert(parts, cratePart)
			Items.TrackCrate(crateRoot, false)
		end
	end
	Items.FastCollectCratesNearbyCache = parts
	return parts
end

function Items.GetTrackedCrateParts(root)
	local parts = {}
	local seen = {}
	if os.clock() - (Items.FastCollectCratesLastScan or 0) >= Items.FastCollectCratesScanInterval then
		Items.FastCollectCratesLastScan = os.clock()
		Items.ScanCratesNow()
	else
		Items.RefreshCrates()
	end
	for _, crate in ipairs(Items.Crates) do
		local part = Items.GetCratePart(crate)
		if part and (not root or Items.IsCratePartInFastCollectBox(part, root)) then
			seen[crate] = true
			table.insert(parts, part)
		end
	end
	if root then
		for _, part in ipairs(Items.GetNearbyCrateParts(root)) do
			local crateRoot = Items.GetCrateRoot(part) or part
			if not seen[crateRoot] then
				seen[crateRoot] = true
				table.insert(parts, part)
			end
		end
	end
	return parts
end

function Items.StartFastCollectCrates()
	if Items.FastCollectCratesThread then return end
	Items.FastCollectCratesThread = task.spawn(function()
		while Items.FastCollectCratesEnabled do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			Items.UpdateFastCollectCratesBox(root)
			if not Items.CollectCratesBusy then
				for _, cratePart in ipairs(Items.GetTrackedCrateParts(root)) do
					if not Items.FastCollectCratesEnabled then break end
					Items.SlapCrate(cratePart)
				end
			end
			task.wait(Items.FastCollectCratesInterval)
		end
		Items.FastCollectCratesThread = nil
	end)
end

function Items.SetFastCollectCrates(state, silent)
	Items.FastCollectCratesEnabled = state == true
	if Items.FastCollectCratesEnabled then
		Items.StartCrateWatcher()
		Items.StartFastCollectCrates()
		task.defer(function() Items.TryStartAutoCollectCrates() end)
		if not silent then createNotification("Auto collect crates", "Auto collect crates enabled.", "Success") end
	else
		Items.ClearFastCollectCratesBox()
		if not silent then createNotification("Auto collect crates", "Auto collect crates disabled.") end
	end
end

function Items.StartCrateAura()
	if Items.CrateAuraThread then return end
	Items.CrateAuraThread = task.spawn(function()
		while Items.CrateAuraEnabled do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root then
				for _, cratePart in ipairs(Items.GetTrackedCrateParts(root)) do
					if not Items.CrateAuraEnabled then break end
					Items.SlapCrate(cratePart)
				end
			end
			task.wait(Items.CrateAuraInterval)
		end
		Items.CrateAuraThread = nil
	end)
end

function Items.SetCrateAura(state, silent)
	Items.CrateAuraEnabled = state == true
	if Items.CrateAuraEnabled then
		Items.StartCrateWatcher()
		Items.StartCrateAura()
		if not silent then createNotification("Crate Aura", "Crate Aura enabled.", "Success") end
	elseif not silent then
		createNotification("Crate Aura", "Crate Aura disabled.")
	end
end

function Items.FindNearestCrate()
	Items.ScanCratesNow()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local nearestCrate, nearestPart, nearestDistance = nil, nil, math.huge
	for _, crate in ipairs(Items.Crates) do
		local part = Items.GetCratePart(crate)
		if part then
			local distance = root and (root.Position - part.Position).Magnitude or 0
			if distance < nearestDistance then
				nearestDistance = distance
				nearestCrate = crate
				nearestPart = part
			end
		end
	end
	return nearestCrate, nearestPart
end

function Items.TeleportToCrate()
	if not Teleport.CanTeleport(Items.TeleportDebounce) then return end
	local character, root = Wait.ForCharacter(player, 5)
	if not character or not root then return end
	local crate, part = Items.FindNearestCrate()
	if not crate or not part then
		createNotification("Meteor Crate", "No crate found.", "Warning")
		return
	end
	Teleport.MoveRoot(root, CFrame.new(part.Position + Vector3.new(0, (part.Size.Y / 2) + 4, 0)))
	Teleport.AddStrike()
	Teleport.StartFBlock()
	createNotification("Meteor Crate", "Teleported to crate.", "Success")
end

function Items.ClearCrateCollectPart()
	if Items.CrateCollectPart then
		pcall(function() Items.CrateCollectPart:Destroy() end)
		Items.CrateCollectPart = nil
	end
end

function Items.GetCrateUnderMapCFrame(crate, cratePart)
	local centerPosition = cratePart.Position
	local bottomY = cratePart.Position.Y - (cratePart.Size.Y / 2)
	if crate and crate:IsA("Model") then
		local ok, modelCFrame, modelSize = pcall(function() return crate:GetBoundingBox() end)
		if ok and modelCFrame and modelSize then
			centerPosition = modelCFrame.Position
			bottomY = modelCFrame.Position.Y - (modelSize.Y / 2)
		end
	elseif crate and crate:IsA("BasePart") then
		centerPosition = crate.Position
		bottomY = crate.Position.Y - (crate.Size.Y / 2)
	end
	return CFrame.new(Vector3.new(centerPosition.X, bottomY - 4, centerPosition.Z), cratePart.Position)
end

function Items.EnsureCrateCollectPart(targetCFrame)
	Items.ClearCrateCollectPart()
	local part = Instance.new("Part")
	local platformHeight = 6
	part.Name = "Part"
	part.Size = Vector3.new(64, platformHeight, 64)
	part.Anchored = true
	part.CanCollide = true
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.CFrame = CFrame.new(targetCFrame.Position - Vector3.new(0, (platformHeight * 0.5) + 3, 0))
	part.Parent = workspace
	Items.CrateCollectPart = part
	return part
end

function Items.MoveUnderMapAfterCrates()
	Items.ClearCrateCollectPart()
	local character, root = Wait.ForCharacter(player, 5)
	if not character or not root then return false end
	local platform = ensureUnderMapPlatform()
	platform.CanCollide = true
	platform.CanTouch = false
	platform.CanQuery = false
	platform.Transparency = 1
	Anti.HideUnderMapEnabled = true
	if UI.ToggleRefs.HideUnderMap then UI.ToggleRefs.HideUnderMap.Set(true, false) end
	local targetCFrame = CFrame.new(root.Position.X, platform.Position.Y + (platform.Size.Y * 0.5) + UNDER_MAP_OFFSET, root.Position.Z)
	Teleport.MoveRoot(root, targetCFrame)
	Wait.Sleep(0.08, function() return root.Parent ~= nil end)
	if root and root.Parent then Teleport.MoveRoot(root, targetCFrame) end
	return true
end

function Items.GetCrateCollectTargets()
	Items.ScanCratesNow()
	local targets = {}
	local seen = {}
	for _, crate in ipairs(Items.GetShipmentCrates()) do
		if crate and crate.Parent and not seen[crate] then
			seen[crate] = true
			table.insert(targets, crate)
		end
	end
	for _, crate in ipairs(Items.Crates) do
		if crate and crate.Parent and not seen[crate] and Items.GetCratePart(crate) then
			seen[crate] = true
			table.insert(targets, crate)
		end
	end
	return targets
end

function Items.CountShipmentCrates()
	local count = 0
	for _, crate in ipairs(Items.GetShipmentCrates()) do
		if crate and crate.Parent and crate:IsDescendantOf(workspace) then count += 1 end
	end
	return count
end

function Items.IsCrateUsedUp(crate)
	if not crate or not crate.Parent or not crate:IsDescendantOf(workspace) then return true end
	local now = os.clock()
	local cached = Items.CrateUsedCache[crate]
	if cached and now - cached.At < Items.CrateUsedCacheInterval then return cached.Value end
	local usedUp = false
	local durability = crate:GetAttribute("Durability") or crate:GetAttribute("Health") or crate:GetAttribute("HP") or crate:GetAttribute("Uses")
	if type(durability) == "number" and durability <= 0 then usedUp = true end
	local part = Items.GetCratePart(crate)
	if not part or not part.Parent or not part:IsDescendantOf(workspace) then return true end
	if part:GetAttribute("Durability") == 0 or part:GetAttribute("Health") == 0 or part:GetAttribute("HP") == 0 or part:GetAttribute("Uses") == 0 then
		usedUp = true
	end
	if not usedUp and crate:IsA("BasePart") then usedUp = crate.Size.X <= 0 or crate.Size.Y <= 0 or crate.Size.Z <= 0 end
	if not usedUp then
		local foundUsablePart = false
		for _, object in ipairs(crate:GetDescendants()) do
			if object:IsA("BasePart") and object.Parent and object:IsDescendantOf(workspace)
				and object.Size.X > 0 and object.Size.Y > 0 and object.Size.Z > 0 then
				foundUsablePart = true
				break
			end
		end
		usedUp = not foundUsablePart
	end
	Items.CrateUsedCache[crate] = { At = now, Value = usedUp }
	return usedUp
end

function Items.GetReadyCrateTarget()
	local liveCount = 0
	for _, crate in ipairs(Items.GetCrateCollectTargets()) do
		if crate and not Items.IsCrateUsedUp(crate) then
			liveCount += 1
			if not Items.CrateHasActiveFire(crate) then return crate, liveCount end
		end
	end
	return nil, liveCount
end

function Items.GetFirstLiveCrateTarget()
	for _, crate in ipairs(Items.GetCrateCollectTargets()) do
		if crate and crate.Parent and Items.GetCratePart(crate) then return crate end
	end
	return nil
end

function Items.TeleportUnderCrate(crate)
	if not crate or not crate.Parent then return false end
	local character, root = Wait.ForCharacter(player, 5)
	local part = Items.GetCratePart(crate)
	if not character or not root or not part then return false end
	local targetCFrame = Items.GetCrateUnderMapCFrame(crate, part)
	local platform = Items.EnsureCrateCollectPart(targetCFrame)
	if not platform or not platform.Parent then return false end
	Teleport.MoveRoot(root, targetCFrame, part.Position)
	return true
end

function Items.CollectSingleCrate(crate, alreadyTeleported)
	if not crate or not crate.Parent or Items.CrateHasActiveFire(crate) then return false end
	if not alreadyTeleported and not Items.TeleportUnderCrate(crate) then return false end
	local startedAt = os.clock()
	while not Items.IsCrateUsedUp(crate) and Items.CollectCratesBusy do
		if os.clock() - startedAt > 8 then break end
		setMovementPaused(true)
		local part = Items.GetCratePart(crate)
		if not part then break end
		if not Items.CrateHasActiveFire(crate) then Items.SlapCrate(part) end
		task.wait(Items.CollectCratesSlapInterval)
	end
	return true
end

function Items.CollectCrates()
	if Items.CollectCratesBusy then
		createNotification("Collect Crates", "Already collecting crates.", "Info")
		return
	end
	Items.CollectCratesBusy = true
	Items.StartCrateWatcher()
	setMovementPaused(true)
	task.spawn(function()
		local deadline = os.clock() + Items.CollectCratesMaxRuntime
		local ok, err = pcall(function()
			local targets = Items.GetCrateCollectTargets()
			if #targets == 0 then
				createNotification("Collect Crates", "No crates found.", "Warning")
				return
			end
			local currentCrate = nil
			createNotification("Collect Crates", "Collecting " .. tostring(math.max(#targets, Items.CountShipmentCrates())) .. " crate(s).", "Info")
			local function moveToCrate(crate)
				if not crate or not crate.Parent or not Items.GetCratePart(crate) then return false end
				if Items.TeleportUnderCrate(crate) then
					currentCrate = crate
					return true
				end
				return false
			end
			moveToCrate(Items.GetReadyCrateTarget() or Items.GetFirstLiveCrateTarget())
			while Items.CollectCratesBusy do
				if os.clock() > deadline then break end
				setMovementPaused(true)
				if currentCrate and Items.IsCrateUsedUp(currentCrate) then currentCrate = nil end
				if not currentCrate then
					local readyCrate, liveCount = Items.GetReadyCrateTarget()
					if liveCount <= 0 then break end
					moveToCrate(readyCrate or Items.GetFirstLiveCrateTarget())
				elseif not Items.CrateHasActiveFire(currentCrate) then
					Items.CollectSingleCrate(currentCrate, true)
					currentCrate = nil
				else
					local readyCrate = Items.GetReadyCrateTarget()
					if readyCrate and readyCrate ~= currentCrate then
						moveToCrate(readyCrate)
					else
						task.wait(0.1)
					end
				end
			end
			Items.RefreshCrates()
		end)
		Items.CollectCratesBusy = false
		setMovementPaused(false)
		if ok then
			Items.MoveUnderMapAfterCrates()
			createNotification("Collect Crates", "Finished collecting crates.", "Success")
		else
			Items.ClearCrateCollectPart()
			createNotification("Collect Crates", "Stopped: " .. tostring(err), "Error")
		end
	end)
end

function Items.HasLiveCrateTargets()
	for _, crate in ipairs(Items.GetCrateCollectTargets()) do
		if crate and not Items.IsCrateUsedUp(crate) then return true end
	end
	return false
end

function Items.TryStartAutoCollectCrates()
	if not Items.FastCollectCratesEnabled or Items.CollectCratesBusy then return false end
	local now = os.clock()
	if now - (Items.AutoCollectCratesLastStart or 0) < Items.AutoCollectCratesStartCooldown then return false end
	if not Items.HasLiveCrateTargets() then return false end
	Items.AutoCollectCratesLastStart = now
	task.delay(0.2, function()
		if Items.FastCollectCratesEnabled and not Items.CollectCratesBusy then Items.CollectCrates() end
	end)
	return true
end

function Items.IsActiveCrateFireObject(object)
	if not object then return false end
	local objectName = Utility.NormalizeName(object.Name)
	if object:IsA("Fire") and object.Enabled ~= false then return true end
	if object:IsA("ParticleEmitter") and object.Enabled ~= false then
		return string.find(objectName, "fire") or string.find(objectName, "flame") or string.find(objectName, "burn")
			or string.find(objectName, "smoke") or string.find(objectName, "ember")
	end
	if object:IsA("PointLight") or object:IsA("SpotLight") or object:IsA("SurfaceLight") then
		return object.Enabled ~= false and (string.find(objectName, "fire") or string.find(objectName, "flame") or string.find(objectName, "burn"))
	end
	return false
end

function Items.CrateHasActiveFire(crate)
	if not crate or not crate.Parent then return false end
	local now = os.clock()
	local cached = Items.CrateFireCache[crate]
	if cached and now - cached.At < Items.CrateFireCacheInterval then return cached.Value end
	local hasFire = Items.IsActiveCrateFireObject(crate)
	if not hasFire then
		for _, object in ipairs(crate:GetDescendants()) do
			if Items.IsActiveCrateFireObject(object) then
				hasFire = true
				break
			end
		end
	end
	Items.CrateFireCache[crate] = { At = now, Value = hasFire }
	return hasFire
end

function Items.CanSlapCrate(cratePart)
	if not cratePart or not cratePart.Parent then return false end
	local crateRoot = Items.GetCrateRoot(cratePart) or cratePart
	return not (Items.CrateHasActiveFire(crateRoot) or Items.CrateHasActiveFire(cratePart))
end

function Items.SlapCrate(cratePart)
	if not cratePart or not cratePart.Parent or not Items.CanSlapCrate(cratePart) then return false end
	if not Net.QueueSlap(cratePart) then return false end
	local now = os.clock()
	if now - (Items.LastCrateActivateAt or 0) > 0.15 then
		Items.LastCrateActivateAt = now
		local tool = Combat.GetEquippedTool and Combat.GetEquippedTool()
		if tool then pcall(function() tool:Activate() end) end
	end
	return true
end

function Items.ScanCratesNow()
	local shipmentCratesRoot = Items.GetShipmentCratesRoot()
	if not shipmentCratesRoot then return end
	for _, object in ipairs(shipmentCratesRoot:GetChildren()) do
		if object.Name == "Crate" then Items.TrackCrate(object, false) end
	end
	Items.RefreshCrates()
end

function Items.ClearCrateWatcher()
	for _, connection in ipairs(Items.CrateWatcherConnections) do
		pcall(function() connection:Disconnect() end)
	end
	table.clear(Items.CrateWatcherConnections)
	table.clear(Items.Crates)
	table.clear(Items.KnownCrates)
	table.clear(Items.CratePartCache)
	table.clear(Items.CrateFireCache)
	table.clear(Items.CrateUsedCache)
	Items.CrateWatcherStarted = false
	Items.CrateWatcherRoot = nil
	Items.CrateWatcherStarting = false
end

function Items.StartCrateWatcher()
	if Items.CrateWatcherStarted or Items.CrateWatcherStarting then return end
	Items.CrateWatcherStarting = true
	local root = Items.GetShipmentCratesRoot()
	if not root then
		task.spawn(function()
			for _ = 1, 300 do
				task.wait(1)
				root = Items.GetShipmentCratesRoot()
				if root then
					Items.CrateWatcherStarting = false
					Items.StartCrateWatcher()
					return
				end
			end
			Items.CrateWatcherStarting = false
		end)
		return
	end
	if Items.CrateWatcherRoot == root then
		Items.CrateWatcherStarting = false
		return
	end
	Items.CrateWatcherRoot = root
	Items.CrateWatcherStarted = true
	Items.CrateWatcherStarting = false
	local function trackShipmentCrate(object, withNotify)
		if not object or object.Name ~= "Crate" then return end
		task.defer(function() Items.TrackCrate(object, withNotify) end)
		task.delay(0.25, function() Items.TrackCrate(object, withNotify) end)
	end
	table.insert(Items.CrateWatcherConnections, root.ChildAdded:Connect(function(object) trackShipmentCrate(object, true) end))
	table.insert(Items.CrateWatcherConnections, root.ChildRemoved:Connect(function(object)
		Items.KnownCrates[object] = nil
		Items.CratePartCache[object] = nil
		Items.CrateFireCache[object] = nil
		Items.CrateUsedCache[object] = nil
		Items.RefreshCrates()
	end))
	task.spawn(function()
		Items.CrateWatcherBooting = true
		Items.ScanCratesNow()
		Items.CrateWatcherBooting = false
		Items.RefreshCrates()
	end)
end

task.defer(Items.StartCrateWatcher)

ContextActionService:BindActionAtPriority("BlockFAfterTeleport", function(_, inputState)
	if inputState == Enum.UserInputState.Begin and os.clock() < Teleport.BlockFUntil then
		Teleport.ShowFBlockedWarning()
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end, false, 3000, Enum.KeyCode.F)

--=========================================================================
-- ITEM LISTS
--=========================================================================
local normalizeName = Utility.NormalizeName

local itemNames = {
	"Apple", "Bandage", "Boba", "Bomb", "Bull's Essence", "Cube of Ice", "First Aid Kit",
	"Forcefield Crystal", "Frog Potion", "Gravitation Shard", "Healing Potion", "Lightning Potion",
	"Potion of Strength", "Speed Potion", "Sphere of Fury", "Tomahawk", "True Power", "Bombs"
}

local autoCollectPriority = {
	"True Power", "Potion of Strength", "Bull's Essence", "Boba", "Speed Potion",
	"Sphere of Fury", "First Aid Kit", "Apple", "Forcefield Crystal", "Lightning Potion"
}

local earlyCollectPriority = {
	"Bomb", "Bombs", "True Power", "Potion of Strength", "Bull's Essence", "Boba", "Speed Potion",
	"Sphere of Fury", "First Aid Kit", "Apple", "Forcefield Crystal", "Lightning Potion"
}

local function matchesItem(toolName, itemList)
	if not toolName or not itemList then return false end
	local normalized = normalizeName(toolName)
	for _, itemName in ipairs(itemList) do
		if normalized == normalizeName(itemName) then return true end
	end
	return false
end

local function getItemDisplayName(object) return object.Name end

function getStrictItemMatchObject(object, wantedName)
	local current = object
	while current and current ~= workspace do
		if strictItemNameMatches(current.Name, wantedName) then return current end
		current = current.Parent
	end
	return nil
end

local function itemNameMatches(object, wantedName)
	return getStrictItemMatchObject(object, wantedName) ~= nil
end

local visitedCollectPositions = {}
local ignoredCollectTargets = {}
local ignoredCollectPositions = {}
local AUTO_COLLECT_POSITION_RADIUS = 7

local function isItemMarkedGone(object)
	if not object then return true end
	local now = os.clock()
	if ignoredCollectTargets[object] and ignoredCollectTargets[object] > now then return true end
	local current = object
	while current and current ~= workspace do
		if ignoredCollectTargets[current] and ignoredCollectTargets[current] > now then return true end
		current = current.Parent
	end
	return object:GetAttribute("Collected") == true or object:GetAttribute("PickedUp") == true
		or object:GetAttribute("Available") == false or object:GetAttribute("Enabled") == false
end

function getLiveItemPart(object)
	if not object or not object.Parent or not object:IsDescendantOf(workspace) or isItemMarkedGone(object) then return nil end
	local part = object:IsA("BasePart") and object or object:FindFirstChildWhichIsA("BasePart", true)
	if not part or not part.Parent or not part:IsDescendantOf(workspace) then return nil end
	if part.Transparency >= 0.95 or part.Size.X <= 0 or part.Size.Y <= 0 or part.Size.Z <= 0 then return nil end
	local characterModel = part:FindFirstAncestorOfClass("Model")
	if characterModel and Players:GetPlayerFromCharacter(characterModel) then return nil end
	return part
end

local function isVisitedCollectPosition(position)
	local now = os.clock()
	for index = #ignoredCollectPositions, 1, -1 do
		local entry = ignoredCollectPositions[index]
		if not entry or entry.Until <= now then
			table.remove(ignoredCollectPositions, index)
		elseif (entry.Position - position).Magnitude <= AUTO_COLLECT_POSITION_RADIUS * 1.75 then
			return true
		end
	end
	for _, visitedPosition in ipairs(visitedCollectPositions) do
		if (visitedPosition - position).Magnitude <= AUTO_COLLECT_POSITION_RADIUS then return true end
	end
	return false
end

local function markVisitedCollectPosition(position) table.insert(visitedCollectPositions, position) end

local collectibleSearchPoolCache = {}
local collectibleSearchPoolCacheAt = 0
local COLLECTIBLE_POOL_CACHE_TIME = 0.05

local function invalidateCollectibleSearchPool()
	collectibleSearchPoolCache = {}
	collectibleSearchPoolCacheAt = 0
	Items.SearchCacheDirty = true
end

local function ignoreCollectedTarget(itemObject, itemPart, itemPosition)
	local ignoreUntil = os.clock() + 8
	if itemObject then ignoredCollectTargets[itemObject] = ignoreUntil end
	if itemPart then ignoredCollectTargets[itemPart] = ignoreUntil end
	if itemPosition then
		table.insert(ignoredCollectPositions, { Position = itemPosition, Until = ignoreUntil })
		markVisitedCollectPosition(itemPosition)
	elseif itemPart then
		table.insert(ignoredCollectPositions, { Position = itemPart.Position, Until = ignoreUntil })
		markVisitedCollectPosition(itemPart.Position)
	end
	invalidateCollectibleSearchPool()
end

local function getCollectibleSearchPool()
	local now = os.clock()
	if now - collectibleSearchPoolCacheAt <= COLLECTIBLE_POOL_CACHE_TIME then return collectibleSearchPoolCache end
	collectibleSearchPoolCache = Items.GetSearchDescendants()
	collectibleSearchPoolCacheAt = now
	return collectibleSearchPoolCache
end

local primaryCollectOrder = autoCollectPriority

function getFullCollectibleSearchPool() return Items.GetSearchChildren() end

Items.PermanentCollectStopOrder = { "True Power", "Potion of Strength", "Bull's Essence", "Boba", "Speed Potion" }

local searchAllItemsUnlocked = false

function setItemSearchTargets(itemList)
	Items.SearchNameLookup = {}
	for _, itemName in ipairs(itemList) do
		Items.SearchNameLookup[normalizeName(itemName)] = true
		local aliases = itemNameAliases[itemName]
		if aliases then
			for _, alias in ipairs(aliases) do Items.SearchNameLookup[normalizeName(alias)] = true end
		end
	end
	Items.SearchCache = {}
	Items.LastSearchCacheAt = 0
	Items.SearchCacheDirty = true
	Items.RebuildSearchCache()
end

setItemSearchTargets(itemNames)

function findLiveItemByName(wantedName, allowVisited)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return nil, nil, nil, nil, nil end
	local closestObject, closestPart, closestDistance = nil, nil, math.huge
	for _, object in ipairs(getCollectibleSearchPool()) do
		if itemNameMatches(object, wantedName) then
			local part = getLiveItemPart(object)
			if part and (allowVisited or not isVisitedCollectPosition(part.Position)) then
				local distance = (root.Position - part.Position).Magnitude
				if distance < closestDistance then
					closestDistance = distance
					closestObject = object
					closestPart = part
				end
			end
		end
	end
	if closestObject and closestPart then
		return wantedName, closestPart.CFrame, closestPart.Position, closestObject, closestPart
	end
	return nil, nil, nil, nil, nil
end

local function findNextCollectTarget()
	for _, wantedName in ipairs(primaryCollectOrder) do
		local itemName, _, _, itemObject, itemPart = findLiveItemByName(wantedName)
		if itemName and itemObject and itemPart then return itemName, itemPart.CFrame, itemPart.Position, itemObject, itemPart end
	end
	for _, wantedName in ipairs(primaryCollectOrder) do
		local itemName, _, _, itemObject, itemPart = findLiveItemByName(wantedName, true)
		if itemName and itemObject and itemPart then return itemName, itemPart.CFrame, itemPart.Position, itemObject, itemPart end
	end
	return nil, nil, nil, nil, nil
end

local function isItemScanLoading() return Items.SearchCacheBusy or Items.LastSearchCacheAt == 0 end

function isSameItemStillThere(itemObject, itemPart, wantedName)
	if not itemObject or not itemPart or not itemObject.Parent or not itemPart.Parent then return false end
	if not itemNameMatches(itemObject, wantedName) then return false end
	if itemObject:GetAttribute("Collected") == true or itemObject:GetAttribute("PickedUp") == true
		or itemObject:GetAttribute("Available") == false or itemObject:GetAttribute("Enabled") == false then
		return false
	end
	if not itemPart:IsDescendantOf(workspace) or itemPart.Transparency >= 0.95
		or itemPart.Size.X <= 0 or itemPart.Size.Y <= 0 or itemPart.Size.Z <= 0 then
		return false
	end
	local characterModel = itemPart:FindFirstAncestorOfClass("Model")
	if characterModel and Players:GetPlayerFromCharacter(characterModel) then return false end
	return true
end

function pressF(skipPickupLock)
	local pressed = false
	if not skipPickupLock and Items.IsPickupInputLocked() then return false end
	pcall(function()
		local deadline = os.clock() + 12
		while not skipPickupLock and os.clock() < (Teleport.BlockFUntil or 0) and os.clock() < deadline do
			if Items.EarlyBusFBlockActive or Items.BusLandingFBlockActive then return end
			task.wait(0.04)
		end
		if not skipPickupLock and Items.IsPickupInputLocked() then return end
		VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.F, false, game)
		task.wait(0.05)
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.F, false, game)
		pressed = true
	end)
	return pressed
end

function Items.IsPickupInputLocked()
	return os.clock() < (Teleport.BlockFUntil or 0)
		or Items.EarlyBusFBlockActive or Items.BusLandingFBlockActive
end

function Items.UsePickupInput(itemObject, itemPart, skipPickupLock)
	if not skipPickupLock and Items.IsPickupInputLocked() then return false end
	return pressF(skipPickupLock) == true
end

--=========================================================================
-- AUTO PICKUP
--=========================================================================
Items.AutoPickupPart = nil
Items.AutoPickupFollowConnection = nil
Items.AutoPickupTouchedConnection = nil
Items.AutoPickupTouchEndedConnection = nil
Items.AutoPickupThread = nil
Items.AutoPickupTouching = {}
Items.AutoPickupScanInterval = 0.25
Items.AutoPickupFollowInterval = 0.05
Items.LastAutoPickupFollowAt = 0

function Items.GetAutoPickupRoot()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

function Items.FindAutoPickupItemFromPart(touchedPart)
	if not touchedPart or not touchedPart.Parent then return nil end
	for _, object in ipairs(getCollectibleSearchPool()) do
		local itemPart = getLiveItemPart(object)
		if itemPart and (touchedPart == itemPart or touchedPart:IsDescendantOf(object) or itemPart:IsDescendantOf(touchedPart)) then
			for _, itemName in ipairs(itemNames) do
				if itemNameMatches(object, itemName) then return object, itemPart, itemName end
			end
		end
	end
	return nil
end

function Items.IsPartInsideAutoPickupZone(itemPart, root)
	if not itemPart or not itemPart.Parent or not root then return false end
	local localPosition = root.CFrame:PointToObjectSpace(itemPart.Position)
	local halfItemSize = itemPart.Size * 0.5
	local halfZoneSize = 15
	return math.abs(localPosition.X) <= halfZoneSize + halfItemSize.X
		and math.abs(localPosition.Y) <= halfZoneSize + halfItemSize.Y
		and math.abs(localPosition.Z) <= halfZoneSize + halfItemSize.Z
end

function Items.TrackAutoPickupItem(itemObject, itemPart, itemName)
	if not itemObject or not itemPart or not itemName then return end
	Items.AutoPickupTouching[itemObject] = { Object = itemObject, Part = itemPart, Name = itemName }
end

function Items.ScanAutoPickupItems()
	local root = Items.GetAutoPickupRoot()
	if not root then return end
	for _, object in ipairs(getCollectibleSearchPool()) do
		local itemPart = getLiveItemPart(object)
		if itemPart and Items.IsPartInsideAutoPickupZone(itemPart, root) then
			for _, itemName in ipairs(itemNames) do
				if itemNameMatches(object, itemName) then
					Items.TrackAutoPickupItem(object, itemPart, itemName)
					break
				end
			end
		end
	end
end

function Items.ClearAutoPickupPart()
	if Items.AutoPickupFollowConnection then
		Items.AutoPickupFollowConnection:Disconnect()
		Items.AutoPickupFollowConnection = nil
	end
	if Items.AutoPickupTouchedConnection then
		Items.AutoPickupTouchedConnection:Disconnect()
		Items.AutoPickupTouchedConnection = nil
	end
	if Items.AutoPickupTouchEndedConnection then
		Items.AutoPickupTouchEndedConnection:Disconnect()
		Items.AutoPickupTouchEndedConnection = nil
	end
	if Items.AutoPickupPart then
		pcall(function() Items.AutoPickupPart:Destroy() end)
		Items.AutoPickupPart = nil
	end
	Items.AutoPickupTouching = {}
end

function Items.EnsureAutoPickupPart()
	local root = Items.GetAutoPickupRoot()
	if not root then
		Items.ClearAutoPickupPart()
		return nil
	end
	if Items.AutoPickupPart and Items.AutoPickupPart.Parent then return Items.AutoPickupPart end
	local pickupPart = Instance.new("Part")
	pickupPart.Name = "Part"
	pickupPart.Size = Vector3.new(30, 30, 30)
	pickupPart.Transparency = 1
	pickupPart.Anchored = true
	pickupPart.CanCollide = false
	pickupPart.CanQuery = false
	pickupPart.CanTouch = true
	pickupPart.CFrame = root.CFrame
	pickupPart.Parent = workspace
	Items.AutoPickupPart = pickupPart
	Items.AutoPickupTouchedConnection = pickupPart.Touched:Connect(function(hit)
		Items.TrackAutoPickupItem(Items.FindAutoPickupItemFromPart(hit))
	end)
	Items.AutoPickupTouchEndedConnection = pickupPart.TouchEnded:Connect(function(hit)
		local itemObject = Items.FindAutoPickupItemFromPart(hit)
		if itemObject then Items.AutoPickupTouching[itemObject] = nil end
	end)
	Items.AutoPickupFollowConnection = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - (Items.LastAutoPickupFollowAt or 0) < Items.AutoPickupFollowInterval then return end
		Items.LastAutoPickupFollowAt = now
		local currentRoot = Items.GetAutoPickupRoot()
		if currentRoot and pickupPart.Parent then pickupPart.CFrame = currentRoot.CFrame end
	end)
	return pickupPart
end

function Items.StartAutoPickupThread()
	if Items.AutoPickupThread then return end
	Items.AutoPickupThread = task.spawn(function()
		while Items.AutoPickupEnabled do
			Items.EnsureAutoPickupPart()
			Items.ScanAutoPickupItems()
			local root = Items.GetAutoPickupRoot()
			local shouldPressPickup = false
			for itemObject, entry in pairs(Items.AutoPickupTouching) do
				local itemPart = getLiveItemPart(itemObject)
				if not root or not itemPart or not isSameItemStillThere(itemObject, itemPart, entry.Name)
					or not Items.IsPartInsideAutoPickupZone(itemPart, root) then
					Items.AutoPickupTouching[itemObject] = nil
				else
					shouldPressPickup = true
					entry.Part = itemPart
					if not Items.IsPickupInputLocked() then
						pcall(function() ProximityPromptService.Enabled = true end)
					end
					if isTouchDevice then Items.UsePickupInput(itemObject, itemPart) end
				end
			end
			if shouldPressPickup and not isTouchDevice then Items.UsePickupInput(nil, nil) end
			task.wait(Items.AutoPickupScanInterval)
		end
		Items.AutoPickupThread = nil
	end)
end

function Items.SetAutoPickup(state, silent)
	Items.AutoPickupEnabled = state == true
	if Items.AutoPickupEnabled then
		Items.EnsureAutoPickupPart()
		Items.StartAutoPickupThread()
		if not silent then createNotification("Auto pick up", "Auto pick up enabled.", "Success") end
	else
		Items.ClearAutoPickupPart()
		if not silent then createNotification("Auto pick up", "Auto pick up disabled.") end
	end
end

--=========================================================================
-- TOOLS / PERMANENTS / HEAL
--=========================================================================
local autoPermanentEnabled = false
local autoPermanentToggle = nil
local autoPermanentThread = nil
local lastAutoPermanentUseAt = 0
local AUTO_PERMANENT_USE_DEBOUNCE = 0.06
local AUTO_PERMANENT_SCAN_INTERVAL = 0.05
local runAutoUsePermanentItems = nil
local toolUseBusy = false
local lastToolUseAt = 0
local TOOL_USE_SPACING = 0.35

local healingItems = { "First Aid Kit", "Healing Potion", "Apple", "Bandage" }
local permanentUseItems = { "Potion of Strength", "Bull's Essence", "Boba", "Speed Potion", "Frog Potion" }

local function getInventoryTools()
	local tools = {}
	local character = player.Character
	local backpack = player:FindFirstChild("Backpack")
	if character then
		for _, tool in ipairs(character:GetChildren()) do
			if tool:IsA("Tool") then table.insert(tools, tool) end
		end
	end
	if backpack then
		for _, tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") then table.insert(tools, tool) end
		end
	end
	return tools
end

local function setAutoPermanentItems(state, silent)
	if state == true and (Items.AutoCollectEnabled or Items.EarlyAutoCollectEnabled) then
		autoPermanentEnabled = false
		lastAutoPermanentUseAt = 0
		if autoPermanentToggle and autoPermanentToggle.Set then autoPermanentToggle.Set(false, false) end
		if not silent then createNotification("Auto Use", "Auto Use Permanent Items stays off while collecting.", "Info") end
		return
	end
	autoPermanentEnabled = state == true
	if autoPermanentEnabled then
		lastAutoPermanentUseAt = 0
		if not silent then createNotification("Auto Use", "Auto Use Permanent Items enabled.", "Success") end
		if not autoPermanentThread and runAutoUsePermanentItems then
			autoPermanentThread = task.spawn(function()
				runAutoUsePermanentItems()
				autoPermanentThread = nil
			end)
		end
	elseif not silent then
		createNotification("Auto Use", "Auto Use Permanent Items disabled.")
	end
end

function Items.ForceAutoPermanentItemsOff()
	autoPermanentEnabled = false
	lastAutoPermanentUseAt = 0
	if autoPermanentToggle and autoPermanentToggle.Set then autoPermanentToggle.Set(false, false) end
	task.delay(0.4, function()
		if Items.AutoCollectEnabled or Items.EarlyAutoCollectEnabled then
			autoPermanentEnabled = false
			if autoPermanentToggle and autoPermanentToggle.Set then autoPermanentToggle.Set(false, false) end
		end
	end)
end

function Items.GetPriorityCollectTitle(mode)
	return mode == "Auto" and "Auto collect" or "Early Auto Collect"
end

function Items.IsPriorityCollectEnabled(mode)
	if mode == "Auto" then return Items.AutoCollectEnabled == true end
	return Items.EarlyAutoCollectEnabled == true
end

function Items.SetPriorityCollectEnabled(mode, state)
	if mode == "Auto" then
		Items.AutoCollectEnabled = state == true
	else
		Items.EarlyAutoCollectEnabled = state == true
	end
end

function Items.SpamPickupForPriorityCollect(mode, itemObject, itemPart, itemName, duration)
	local stopAt = os.clock() + duration
	task.spawn(function()
		while Items.IsPriorityCollectEnabled(mode) and os.clock() < stopAt and isSameItemStillThere(itemObject, itemPart, itemName) do
			if mode ~= "Auto" and os.clock() < (Items.EarlyAutoCollectPauseUntil or 0) then break end
			Items.UsePickupInput(itemObject, itemPart)
			task.wait(0.09)
		end
	end)
end

function Items.StopPriorityCollect(mode, message)
	Items.SetPriorityCollectEnabled(mode, false)
	setMovementPaused(false)
	if mode == "Auto" and Items.AutoCollectToggle then
		Items.AutoCollectToggle.Set(false, false)
	elseif Items.EarlyAutoCollectToggle then
		Items.EarlyAutoCollectToggle.Set(false, false)
	end
	if message then createNotification(Items.GetPriorityCollectTitle(mode), message) end
end

function Items.ResetPriorityCollectState(mode)
	local collectOrder = mode == "Auto" and autoCollectPriority or earlyCollectPriority
	Items.SetPriorityCollectEnabled(mode, true)
	Items.EarlyAutoCollectPauseUntil = 0
	Items.EarlyAutoCollectZeroPauseTriggered = false
	Items.FullPriorityCollectUnlocked = true
	primaryCollectOrder = collectOrder
	searchAllItemsUnlocked = true
	setItemSearchTargets(collectOrder)
	visitedCollectPositions = {}
	ignoredCollectTargets = {}
	ignoredCollectPositions = {}
	invalidateCollectibleSearchPool()
	Teleport.ApplyCustomSettings()
end

function Items.UnlockFullPriorityCollect()
	if Items.FullPriorityCollectUnlocked then return end
	Items.FullPriorityCollectUnlocked = true
	primaryCollectOrder = autoCollectPriority
	searchAllItemsUnlocked = true
	setItemSearchTargets(autoCollectPriority)
	invalidateCollectibleSearchPool()
	createNotification("Auto collect", "Permanent items collected. Continuing priority order.", "Success")
end

function Items.StartEarlyAutoCollectZeroPauseWatcher()
	if Items.EarlyAutoCollectZeroPauseWatcherActive then return end
	Items.EarlyAutoCollectZeroPauseWatcherActive = true
	Items.EarlyAutoCollectZeroPauseTriggered = false
	task.spawn(function()
		local sawTimer = false
		local lastNumber = nil
		local deadline = os.clock() + 120
		while Items.EarlyAutoCollectEnabled and os.clock() < deadline do
			local number = Main.FindSlapRoyaleTimer()
			if number then
				sawTimer = true
				lastNumber = number
				if number <= 0 then break end
			elseif sawTimer and lastNumber and lastNumber <= 1 then
				break
			end
			task.wait(0.2)
		end
		if Items.EarlyAutoCollectEnabled and not Items.EarlyAutoCollectZeroPauseTriggered then
			Items.EarlyAutoCollectZeroPauseTriggered = true
			task.wait(1)
			if Items.EarlyAutoCollectEnabled then
				local resumeDelay = Teleport.GetEarlyAutoCollectResumeDelay()
				Items.EarlyAutoCollectPauseUntil = math.max(Items.EarlyAutoCollectPauseUntil or 0, os.clock() + resumeDelay)
				setMovementPaused(false)
				createNotification("Early Auto Collect", "Round started. Pausing for " .. string.format("%.1f", resumeDelay) .. "s.", "Info")
			end
		end
		Items.EarlyAutoCollectZeroPauseWatcherActive = false
	end)
end

function Items.RunEarlyBombBus()
	if Items.EarlyBombThread then return end
	Items.EarlyBombThread = task.spawn(function()
		local deadline = os.clock() + 150
		local departed = false
		while Items.EarlyAutoCollectEnabled and os.clock() < deadline do
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			if head and head.Transparency == 1 then
				departed = true
				break
			end
			task.wait(0.1)
		end
		if not departed then
			Items.EarlyBombThread = nil
			return
		end
		createNotification("Bus Bomb", "Bus left. Bombing in 10s.", "Info")
		Wait.Sleep(10.3, function() return Items.EarlyAutoCollectEnabled end)
		local character = player.Character
		local backpack = player:FindFirstChild("Backpack")
		local bomb = (character and character:FindFirstChild("Bomb"))
			or (character and character:FindFirstChild("Bombs"))
			or (backpack and backpack:FindFirstChild("Bomb"))
			or (backpack and backpack:FindFirstChild("Bombs"))
		if bomb and character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid and bomb.Parent == backpack then pcall(function() humanoid:EquipTool(bomb) end) end
			task.wait(0.15)
			pcall(function() bomb:Activate() end)
			createNotification("Bus Bomb", "Bomb dropped on the bus.", "Success")
		else
			createNotification("Bus Bomb", "No bomb in inventory.", "Warning")
		end
		Items.EarlyBombThread = nil
	end)
end

function Items.ShouldFinishEarlyAutoCollectPermanents()
	for _, wantedName in ipairs(Items.PermanentCollectStopOrder) do
		for _, object in ipairs(getCollectibleSearchPool()) do
			if itemNameMatches(object, wantedName) and getLiveItemPart(object) then return false end
		end
	end
	return true
end

function Items.RunPriorityAutoCollect(mode)
	local isEarly = mode ~= "Auto"
	local title = Items.GetPriorityCollectTitle(mode)
	local emptyTargetCount = 0
	setMovementPaused(true)
	if isEarly then
		Items.EarlyAutoCollectSawTimer = false
		Items.StartEarlyAutoCollectZeroPauseWatcher()
		local waitDeadline = os.clock() + 120
		while Items.EarlyAutoCollectEnabled and os.clock() < waitDeadline do
			local number = Main.FindSlapRoyaleTimer()
			if number then
				Items.EarlyAutoCollectSawTimer = true
				if number <= 3 then break end
			elseif Items.EarlyAutoCollectSawTimer then
				break
			end
			task.wait(0.2)
		end
	end
	if not Items.IsPriorityCollectEnabled(mode) then
		setMovementPaused(false)
		return
	end
	Teleport.ApplyCustomSettings()
	createNotification(title, isEarly and "Timer hit 3. Starting priority collection." or "Starting priority collection.", "Success")
	if isEarly then Items.RunEarlyBombBus() end
	local runtimeDeadline = os.clock() + 600
	while Items.IsPriorityCollectEnabled(mode) and os.clock() < runtimeDeadline do
		setMovementPaused(true)
		while isEarly and Items.IsPriorityCollectEnabled(mode) and os.clock() < (Items.EarlyAutoCollectPauseUntil or 0) do
			setMovementPaused(false)
			task.wait(0.05)
		end
		if isEarly and Items.IsPriorityCollectEnabled(mode) then setMovementPaused(true) end
		if Items.IsPriorityCollectEnabled(mode) and not Items.FullPriorityCollectUnlocked and Items.ShouldFinishEarlyAutoCollectPermanents() then
			Items.UnlockFullPriorityCollect()
		end
		local teleportWait = Teleport.GetWaitBeforeTeleport(Items.TeleportDebounce)
		if teleportWait > 0 then
			task.wait(math.clamp(teleportWait, 0.1, 0.5))
			continue
		end
		if not Teleport.CanTeleport(Items.TeleportDebounce, true, true) then
			task.wait(0.15)
			continue
		end
		local itemName, itemCFrame, itemPosition, itemObject, itemPart = findNextCollectTarget()
		if not itemName then
			if isItemScanLoading() then
				emptyTargetCount = 0
				task.wait(0.05)
				continue
			end
			if not Items.FullPriorityCollectUnlocked then
				Items.UnlockFullPriorityCollect()
				emptyTargetCount = 0
				task.wait(0.05)
				continue
			end
			emptyTargetCount += 1
			if emptyTargetCount >= 8 then
				Items.StopPriorityCollect(mode, "Priority list finished.")
				break
			end
			task.wait(0.1)
			continue
		end
		emptyTargetCount = 0
		if not isSameItemStillThere(itemObject, itemPart, itemName) then
			ignoreCollectedTarget(itemObject, itemPart, itemPosition)
			task.wait(0.05)
			continue
		end
		local character, root = Wait.ForCharacter(player, 5)
		if root then
			ignoreCollectedTarget(itemObject, itemPart, itemPosition)
			Teleport.MoveRoot(root, Teleport.GetItemCFrame(itemPart, { character, itemObject }), itemPart.Position)
			Teleport.StabilizeItemView(root, itemPart)
			Teleport.AddStrike()
			Teleport.StartFBlock()
			createNotification(title, "Collected " .. itemName)
			task.delay(0.05, function()
				if Items.IsPriorityCollectEnabled(mode) and isSameItemStillThere(itemObject, itemPart, itemName) then
					Items.SpamPickupForPriorityCollect(mode, itemObject, itemPart, itemName, 1.35)
				end
			end)
		end
		task.wait(0.55)
	end
	setMovementPaused(false)
end

function Items.SetEarlyAutoCollect(state, silent)
	if state then
		if UI.IsLocalPlayerInBus and UI.IsLocalPlayerInBus() then
			if not silent then createNotification("Early Auto Collect", "You cannot start this while in the bus.", "Warning") end
			task.defer(function() if Items.EarlyAutoCollectToggle then Items.EarlyAutoCollectToggle.Set(false, false) end end)
			return
		end
		local timerNumber = Main.FindSlapRoyaleTimer()
		if not timerNumber then
			if not silent then createNotification("Early Auto Collect", "No countdown detected.", "Warning") end
			task.defer(function() if Items.EarlyAutoCollectToggle then Items.EarlyAutoCollectToggle.Set(false, false) end end)
			return
		end
		if timerNumber <= 3 then
			if not silent then createNotification("Early Auto Collect", "Activate before there are 3 seconds left.", "Warning") end
			task.defer(function() if Items.EarlyAutoCollectToggle then Items.EarlyAutoCollectToggle.Set(false, false) end end)
			return
		end
		if Items.EarlyAutoCollectEnabled then return end
		if Items.AutoCollectEnabled then
			if not silent then createNotification("Early Auto Collect", "Turn Auto collect off first.", "Warning") end
			task.defer(function() if Items.EarlyAutoCollectToggle then Items.EarlyAutoCollectToggle.Set(false, false) end end)
			return
		end
		if UI.ToggleRefs.EarlyBusJump then UI.ToggleRefs.EarlyBusJump.Set(true, false) end
		if UI.SetAutoEarlyBusJump then UI.SetAutoEarlyBusJump(true, true) end
		Items.ForceAutoPermanentItemsOff()
		Items.ResetPriorityCollectState("Early")
		if not silent then createNotification("Early Auto Collect", "Waiting for countdown to end. Bombs first.", "Info") end
		if not Items.EarlyAutoCollectThread then
			Items.EarlyAutoCollectThread = task.spawn(function()
				Items.RunPriorityAutoCollect("Early")
				Items.EarlyAutoCollectThread = nil
			end)
		end
	else
		Items.EarlyAutoCollectEnabled = false
		setMovementPaused(false)
		if not silent then createNotification("Early Auto Collect", "Early Auto Collect disabled.") end
	end
end

function Items.SetAutoCollect(state, silent)
	if state then
		if Items.AutoCollectEnabled then return end
		if Items.EarlyAutoCollectEnabled then
			if not silent then createNotification("Auto collect", "Turn Early Auto Collect off first.", "Warning") end
			task.defer(function() if Items.AutoCollectToggle then Items.AutoCollectToggle.Set(false, false) end end)
			return
		end
		Items.ForceAutoPermanentItemsOff()
		Items.ResetPriorityCollectState("Auto")
		if not silent then createNotification("Auto collect", "Starting priority collection.", "Info") end
		if not Items.AutoCollectThread then
			Items.AutoCollectThread = task.spawn(function()
				Items.RunPriorityAutoCollect("Auto")
				Items.AutoCollectThread = nil
			end)
		end
	else
		Items.AutoCollectEnabled = false
		setMovementPaused(false)
		if not silent then createNotification("Auto collect", "Auto collect disabled.") end
	end
end

--=========================================================================
-- AUTO HEAL
--=========================================================================
local autoHealEnabled = false
local autoHealThread = nil
local autoHealConnection = nil
local lastAutoHealUseAt = 0
local AUTO_HEAL_USE_DEBOUNCE = 0.1

local function useTool(tool, fastMode)
	if toolUseBusy then return false end
	local now = os.clock()
	local spacing = fastMode and AUTO_PERMANENT_USE_DEBOUNCE or TOOL_USE_SPACING
	if now - lastToolUseAt < spacing then return false end
	local character, root = Wait.ForCharacter(player, 4)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or not tool or not tool:IsA("Tool") or humanoid.Health <= 0 then return false end
	toolUseBusy = true
	local used = false
	local backpack = player:FindFirstChild("Backpack")
	pcall(function()
		humanoid.PlatformStand = false
		humanoid.Sit = false
		humanoid.AutoRotate = true
		humanoid:ChangeState(Enum.HumanoidStateType.Running)
		if root then
			root.AssemblyAngularVelocity = Vector3.zero
			root.AssemblyLinearVelocity = Vector3.zero
		end
		if backpack and tool.Parent == backpack then
			humanoid:EquipTool(tool)
			Wait.For(function() return tool.Parent == character end, 0.6, 0.02)
		end
		if tool.Parent == character then
			if root then
				root.AssemblyAngularVelocity = Vector3.zero
				root.AssemblyLinearVelocity = Vector3.zero
			end
			used = pcall(function()
				tool:Activate()
				if fastMode then
					task.wait(0.03)
					tool:Activate()
				end
			end)
			task.wait(fastMode and 0.03 or 0.35)
			humanoid.PlatformStand = false
			humanoid.Sit = false
			if humanoid:GetState() ~= Enum.HumanoidStateType.Running then
				humanoid:ChangeState(Enum.HumanoidStateType.Running)
			end
			lastToolUseAt = os.clock()
			task.wait(fastMode and 0.005 or 0.3)
		end
	end)
	toolUseBusy = false
	return used and tool.Parent == character
end

local function findMatchingTool(itemList)
	local character = player.Character
	local backpack = player:FindFirstChild("Backpack")
	if character then
		for _, tool in ipairs(character:GetChildren()) do
			if tool:IsA("Tool") and matchesItem(tool.Name, itemList) then return tool end
		end
	end
	if backpack then
		for _, tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") and matchesItem(tool.Name, itemList) then return tool end
		end
	end
	return nil
end

function Items.GetMatchingInventoryTools(itemList)
	local tools = {}
	for _, tool in ipairs(getInventoryTools()) do
		if tool:IsA("Tool") and matchesItem(tool.Name, itemList) then table.insert(tools, tool) end
	end
	return tools
end

function Items.ToolIsInInventory(tool)
	local character = player.Character
	local backpack = player:FindFirstChild("Backpack")
	return tool and tool.Parent
		and ((character and tool:IsDescendantOf(character)) or (backpack and tool:IsDescendantOf(backpack)))
end

function Items.PulseToolUseInput(tool)
	if not tool or not tool.Parent then return false end
	local activated = false
	for _ = 1, 2 do
		if not tool.Parent then break end
		if pcall(function() tool:Activate() end) then activated = true end
		task.wait(0.03)
	end
	return activated
end

function Items.UseAllMatchingTools(itemList, label, pluralName)
	task.spawn(function()
		if #Items.GetMatchingInventoryTools(itemList) == 0 then
			createNotification(label, "No " .. pluralName .. " found.", "Warning")
			return
		end
		local usedCount = 0
		local failedAttempts = 0
		local deadline = os.clock() + 15
		for _ = 1, 80 do
			if os.clock() > deadline then break end
			local tool = findMatchingTool(itemList)
			if not tool then break end
			local used = false
			for _ = 1, 12 do
				if not tool.Parent or not matchesItem(tool.Name, itemList) or not Items.ToolIsInInventory(tool) then
					used = true
					break
				end
				useTool(tool, true)
				Items.PulseToolUseInput(tool)
				for _ = 1, 5 do
					if not tool.Parent or not matchesItem(tool.Name, itemList) or not Items.ToolIsInInventory(tool) then
						used = true
						break
					end
					task.wait(0.025)
				end
				if used then break end
				task.wait(0.035)
			end
			if used then
				usedCount += 1
				failedAttempts = 0
				task.wait(0.04)
			else
				failedAttempts += 1
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid then pcall(function() humanoid:UnequipTools() end) end
				if failedAttempts >= 2 then break end
				task.wait(0.08)
			end
		end
		if usedCount > 0 then
			createNotification(label, "Used " .. tostring(usedCount) .. " " .. pluralName .. ".", "Success")
		else
			createNotification(label, "Could not use any " .. pluralName .. ".", "Warning")
		end
	end)
end

function Items.UseSpheres() Items.UseAllMatchingTools({ "Sphere of Fury" }, "Use Spheres", "Sphere(s) of Fury") end
function Items.UseCubes() Items.UseAllMatchingTools({ "Cube of Ice" }, "Use Cubes", "Cube(s) of Ice") end
function Items.UseAllItems() Items.UseAllMatchingTools(itemNames, "Use All Items", "item(s)") end

function Items.DropTool(tool)
	if not tool or not tool:IsA("Tool") or not tool.Parent then return false end
	local character = Wait.ForCharacter(player, 4)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return false end
	pcall(function() tool.CanBeDropped = true end)
	if tool.Parent ~= character then
		pcall(function() humanoid:EquipTool(tool) end)
		Wait.For(function() return tool.Parent == character end, 0.4, 0.02)
	end
	if tool.Parent ~= character then return false end
	local ok = pcall(function()
		VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Backspace, false, game)
		task.wait(0.02)
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Backspace, false, game)
	end)
	if not ok then return false end
	for _ = 1, 4 do
		if not Items.ToolIsInInventory(tool) then return true end
		task.wait(0.01)
	end
	return not Items.ToolIsInInventory(tool)
end

function Items.DropMatchingTools(itemList, label, pluralName)
	task.spawn(function()
		local tools = Items.GetMatchingInventoryTools(itemList)
		if #tools == 0 then
			createNotification(label, "No " .. pluralName .. " found.", "Warning")
			return
		end
		local droppedCount = 0
		local deadline = os.clock() + 20
		for _, tool in ipairs(tools) do
			if os.clock() > deadline then break end
			if tool and tool.Parent and matchesItem(tool.Name, itemList) then
				if Items.DropTool(tool) then droppedCount += 1 end
				task.wait(0.02)
			end
		end
		if droppedCount > 0 then
			createNotification(label, "Dropped " .. tostring(droppedCount) .. " " .. pluralName .. ".", "Success")
		else
			createNotification(label, "Could not drop any " .. pluralName .. ".", "Warning")
		end
	end)
end

function Items.DropAllItems() Items.DropMatchingTools(itemNames, "Drop All Items", "item(s)") end
function Items.DropAllPermanents() Items.DropMatchingTools(permanentUseItems, "Drop Permanent Items", "permanent item(s)") end

function Items.GetTemporaryDropItems()
	local tempItems = {}
	for _, itemName in ipairs(itemNames) do
		if not matchesItem(itemName, permanentUseItems) then table.insert(tempItems, itemName) end
	end
	return tempItems
end

function Items.DropTempItems() Items.DropMatchingTools(Items.GetTemporaryDropItems(), "Drop Temp Items", "temporary item(s)") end

local function tryAutoHeal()
	if not autoHealEnabled or toolUseBusy or os.clock() - lastToolUseAt < TOOL_USE_SPACING then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local now = os.clock()
	local threshold = humanoid and math.max(30, humanoid.MaxHealth * 0.45) or 30
	if humanoid and humanoid.Health > 0 and humanoid.Health <= threshold and now - lastAutoHealUseAt >= AUTO_HEAL_USE_DEBOUNCE then
		local tool = findMatchingTool(healingItems)
		if tool then
			lastAutoHealUseAt = now
			if not useTool(tool) then lastAutoHealUseAt = os.clock() end
		end
	end
end

local function tryAutoUsePermanentItem()
	if not autoPermanentEnabled or toolUseBusy or os.clock() - lastAutoPermanentUseAt < AUTO_PERMANENT_USE_DEBOUNCE then return false end
	local tool = nil
	for _, candidate in ipairs(getInventoryTools()) do
		if candidate:IsA("Tool") and matchesItem(candidate.Name, permanentUseItems) then
			tool = candidate
			break
		end
	end
	if not tool then return false end
	lastAutoPermanentUseAt = os.clock()
	if useTool(tool, true) then return true end
	lastAutoPermanentUseAt = os.clock()
	return false
end

runAutoUsePermanentItems = function()
	while autoPermanentEnabled do
		local used = tryAutoUsePermanentItem()
		task.wait(used and AUTO_PERMANENT_SCAN_INTERVAL or 0.25)
	end
end

local function hookAutoHealCharacter()
	if autoHealConnection then
		autoHealConnection:Disconnect()
		autoHealConnection = nil
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		autoHealConnection = humanoid.HealthChanged:Connect(function() tryAutoHeal() end)
	end
end

local function runAutoHeal()
	hookAutoHealCharacter()
	while autoHealEnabled do
		tryAutoHeal()
		task.wait(0.5)
	end
	autoHealThread = nil
end

function Items.SetAutoHeal(state, silent)
	autoHealEnabled = state == true
	if autoHealEnabled then
		hookAutoHealCharacter()
		if not autoHealThread then autoHealThread = task.spawn(runAutoHeal) end
		if not silent then createNotification("Auto Heal", "Auto Heal enabled.", "Success") end
	else
		if autoHealConnection then
			autoHealConnection:Disconnect()
			autoHealConnection = nil
		end
		if not silent then createNotification("Auto Heal", "Auto Heal disabled.") end
	end
end

function Items.SetAutoPermanentItems(state, silent) setAutoPermanentItems(state, silent) end

player.CharacterAdded:Connect(function()
	task.wait(0.25)
	if autoHealEnabled then hookAutoHealCharacter() end
end)

--=========================================================================
-- GET ALL ITEMS
--=========================================================================
local getAllItemsRunning = false
local getAllItemsNoclipConnection = nil

local function setGetAllItemsNoclip(enabled)
	if getAllItemsNoclipConnection then
		getAllItemsNoclipConnection:Disconnect()
		getAllItemsNoclipConnection = nil
	end
	local character = player.Character
	if character then
		for _, object in ipairs(character:GetDescendants()) do
			if object:IsA("BasePart") then object.CanCollide = not enabled end
		end
	end
	if not enabled then return end
	getAllItemsNoclipConnection = RunService.Stepped:Connect(function()
		local current = Items.GetAllItemsEnabled and player.Character
		if not current then return end
		for _, object in ipairs(current:GetDescendants()) do
			if object:IsA("BasePart") and object.CanCollide then object.CanCollide = false end
		end
	end)
end

local function findClosestGetAllTool()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local itemsRoot = workspace:FindFirstChild("Items")
	if not root or not itemsRoot then return nil end
	local closest = nil
	local closestDistance = math.huge
	for _, tool in ipairs(itemsRoot:GetChildren()) do
		if tool:IsA("Tool") then
			local handle = tool:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				local distance = (handle.Position - root.Position).Magnitude
				if distance < closestDistance then
					closestDistance = distance
					closest = tool
				end
			end
		end
	end
	return closest
end

local function snapToGetAllTool(tool)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local handle = tool and tool:FindFirstChild("Handle")
	if not root or not handle then return false end
	local target = handle.Position + Vector3.new(2, 0, 0)
	root.CFrame = CFrame.lookAt(target, handle.Position)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	return true
end

local function getAllPickup(tool)
	local handle = tool and tool:FindFirstChild("Handle")
	local id = handle and handle:GetAttribute("ItemId")
	if not id then return false end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local itemRemote = remotes and remotes:FindFirstChild("Item")
	if itemRemote then itemRemote:FireServer(id) end
	local itemGui = handle:FindFirstChild("ItemGui")
	if itemGui then itemGui.Enabled = false end
	return true
end

function Items.SetGetAllItems(state, silent)
	Items.GetAllItemsEnabled = state == true
	if Items.GetAllItemsEnabled then
		setGetAllItemsNoclip(true)
		if not getAllItemsRunning then
			getAllItemsRunning = true
			task.spawn(function()
				while Items.GetAllItemsEnabled do
					local countdown = Main.FindSlapRoyaleTimer()
					if countdown and countdown >= 1 and countdown <= 3 then
						local tool = findClosestGetAllTool()
						if tool and snapToGetAllTool(tool) then
							task.wait(0.2)
							if Items.GetAllItemsEnabled and tool.Parent then
								getAllPickup(tool)
								task.wait(2)
							end
						else
							task.wait(0.1)
						end
					else
						task.wait(0.1)
					end
				end
				getAllItemsRunning = false
			end)
		end
		if not silent then createNotification("Get all items", "Get all items enabled.", "Success") end
	else
		setGetAllItemsNoclip(false)
		if not silent then createNotification("Get all items", "Get all items disabled.") end
	end
end

player.CharacterAdded:Connect(function()
	task.wait(0.2)
	if Items.GetAllItemsEnabled then setGetAllItemsNoclip(true) end
end)

--=========================================================================
-- MAIN: TIMER / CODE
--=========================================================================
Main.CodeKeywords = { "math", "equation", "problem", "code", "puzzle", "question", "solve", "answer", "number" }
Main.CodeSearchOrigin = Vector3.new(464, 29, 323)
Main.CodeSearchRadius = 180
Main.KeypadSearchRadius = 170

function Main.IsCodeRelevantName(text)
	local lower = string.lower(tostring(text))
	for _, word in ipairs(Main.CodeKeywords) do
		if string.find(lower, word, 1, true) then return true end
	end
	return string.find(lower, "barn", 1, true) ~= nil
end

function Main.GetPuzzleSearchRoots()
	local roots = {}
	local seen = {}
	local function addRoot(object)
		if object and not seen[object] then
			seen[object] = true
			table.insert(roots, object)
		end
	end
	local map = workspace:FindFirstChild("Map")
	if map then
		for _, object in ipairs(map:GetChildren()) do
			if Main.IsCodeRelevantName(object.Name) then addRoot(object) end
		end
	end
	local success, parts = pcall(function() return workspace:GetPartBoundsInRadius(Main.CodeSearchOrigin, Main.CodeSearchRadius) end)
	if success and parts then
		for _, part in ipairs(parts) do
			local object = part
			local chosen = nil
			while object and object ~= workspace do
				if (object:IsA("Folder") or object:IsA("Model")) and Main.IsCodeRelevantName(object.Name) then
					chosen = object
					break
				end
				object = object.Parent
			end
			addRoot(chosen or part)
		end
	end
	return roots
end

function Main.GetCodePieceFromAssetName(name)
	local text = tostring(name)
	local exactNumber = string.match(text, "^%s*(%d+)%s*$")
	if exactNumber and #exactNumber <= 4 then return exactNumber end
	return string.match(text, "^%s*[Nn]umber%s*(%d)%s*$") or string.match(text, "^%s*[Dd]igit%s*(%d)%s*$")
end

function Main.GetPuzzleCode()
	local found = {}
	local ids = {}
	local function isRelevant(object)
		local full = string.lower(object:GetFullName())
		local name = string.lower(object.Name)
		for _, word in ipairs(Main.CodeKeywords) do
			if string.find(full, word) or string.find(name, word) then return true end
		end
		return false
	end
	for _, root in ipairs(Main.GetPuzzleSearchRoots()) do
		for _, object in ipairs(root:GetDescendants()) do
			local image = nil
			if object:IsA("ImageLabel") or object:IsA("ImageButton") then
				image = object.Image
			elseif object:IsA("Decal") or object:IsA("Texture") then
				image = object.Texture
			end
			if image and image ~= "" and isRelevant(object) then
				local id = tonumber(string.match(image, "%d+"))
				if id and not found[id] then
					found[id] = true
					table.insert(ids, id)
				end
			end
		end
	end
	local code = ""
	for _, id in ipairs(ids) do
		local success, info = pcall(function() return MarketplaceService:GetProductInfo(id) end)
		if success and info and info.Name then
			local piece = Main.GetCodePieceFromAssetName(info.Name)
			if piece then code = code .. piece end
		end
	end
	return code
end

function Main.GetBarnKeypadButtonText(object)
	local text = tostring(object.Name or "")
	local scanned = 0
	for _, descendant in ipairs(object:GetDescendants()) do
		if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
			text ..= " " .. tostring(descendant.Text)
		end
		scanned += 1
		if scanned >= 120 then break end
	end
	return string.lower(text)
end

function Main.TextMatchesDigit(text, digit)
	text = string.lower(tostring(text or ""))
	digit = tostring(digit)
	return text == digit
		or string.find(text, "number%s*" .. digit) ~= nil
		or string.find(text, "digit%s*" .. digit) ~= nil
		or string.find(text, "button%s*" .. digit) ~= nil
		or string.find(text, "key%s*" .. digit) ~= nil
		or string.find(text, "%f[%d]" .. digit .. "%f[%D]") ~= nil
end

function Main.IsBarnSubmitButton(object, text)
	text = string.lower(tostring(text or object.Name or ""))
	if string.find(text, "green", 1, true) or string.find(text, "enter", 1, true) or string.find(text, "submit", 1, true)
		or string.find(text, "confirm", 1, true) or string.find(text, "accept", 1, true) or string.find(text, "check", 1, true) then
		return true
	end
	if object:IsA("BasePart") then
		local color = object.Color
		return color.G > 0.45 and color.G > color.R * 1.3 and color.G > color.B * 1.3
	end
	return false
end

function Main.GetBarnKeypadSearchObjects()
	local objects = {}
	local seen = {}
	local function add(object)
		if object and object.Parent and not seen[object] then
			seen[object] = true
			table.insert(objects, object)
		end
	end
	local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(Main.CodeSearchOrigin, Main.KeypadSearchRadius) end)
	if ok and parts then
		for _, part in ipairs(parts) do
			add(part)
			local current = part.Parent
			local depth = 0
			while current and current ~= workspace and depth < 4 do
				add(current)
				current = current.Parent
				depth += 1
			end
		end
	end
	return objects
end

function Main.FindBarnKeypadButton(target, isSubmit)
	local bestObject = nil
	local bestScore = -1
	for _, object in ipairs(Main.GetBarnKeypadSearchObjects()) do
		local text = Main.GetBarnKeypadButtonText(object)
		local full = string.lower(object:GetFullName())
		local score = -1
		if isSubmit then
			if Main.IsBarnSubmitButton(object, text) then score = 25 end
		elseif Main.TextMatchesDigit(text, target) then
			score = 25
		end
		if score > 0 then
			if string.find(full, "keypad", 1, true) then score += 8 end
			if string.find(full, "button", 1, true) then score += 5 end
			if string.find(full, "barn", 1, true) then score += 4 end
			if object:IsA("BasePart") then score += 2 end
			if score > bestScore then
				bestScore = score
				bestObject = object
			end
		end
	end
	return bestObject
end

function Main.ActivateBarnKeypadButton(button)
	if not button or not button.Parent then return false end
	local clicked = false
	for _, descendant in ipairs(button:GetDescendants()) do
		if descendant:IsA("ClickDetector") and type(fireclickdetector) == "function" then
			pcall(function() fireclickdetector(descendant) clicked = true end)
		elseif descendant:IsA("ProximityPrompt") then
			pcall(function()
				if type(fireproximityprompt) == "function" then
					fireproximityprompt(descendant)
				else
					descendant:InputHoldBegin()
					task.wait(math.max(descendant.HoldDuration, 0.05))
					descendant:InputHoldEnd()
				end
				clicked = true
			end)
		end
	end
	if button:IsA("ClickDetector") and type(fireclickdetector) == "function" then
		pcall(function() fireclickdetector(button) clicked = true end)
	elseif button:IsA("ProximityPrompt") then
		pcall(function()
			if type(fireproximityprompt) == "function" then
				fireproximityprompt(button)
			else
				button:InputHoldBegin()
				task.wait(math.max(button.HoldDuration, 0.05))
				button:InputHoldEnd()
			end
			clicked = true
		end)
	elseif button:IsA("BasePart") and type(firetouchinterest) == "function" then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root then
			pcall(function()
				firetouchinterest(root, button, 0)
				task.wait(0.04)
				firetouchinterest(root, button, 1)
				clicked = true
			end)
		end
	end
	return clicked
end

function Main.EnterBarnKeypadCode(code)
	code = tostring(code or ""):gsub("%D", "")
	if code == "" then return false end
	local pressed = 0
	for digit in string.gmatch(code, "%d") do
		local button = Main.FindBarnKeypadButton(digit, false)
		if not Main.ActivateBarnKeypadButton(button) then return false end
		pressed += 1
		task.wait(0.09)
	end
	if not Main.ActivateBarnKeypadButton(Main.FindBarnKeypadButton(nil, true)) then return false end
	return pressed == #code
end

function Main.GetCountdownNumber(text)
	text = tostring(text or "")
	local exact = string.match(text, "^%s*(%d+)%s*$")
	if exact then return tonumber(exact) end
	local minutes, seconds = string.match(text, "^%s*(%d+)%s*:%s*(%d+)%s*$")
	if minutes and seconds then return tonumber(minutes) * 60 + tonumber(seconds) end
	return nil
end

function Main.GetTimerCandidateScore(object, number)
	if not number or number < 0 or number > 600 then return -1 end
	local score = 0
	local fullName = string.lower(object:GetFullName())
	local text = string.lower(tostring(object.Text))
	for _, word in ipairs({ "timer", "time", "countdown", "count", "start", "starting", "bus", "round", "match" }) do
		if string.find(fullName, word, 1, true) then score += 10 end
		if string.find(text, word, 1, true) then score += 8 end
	end
	if object.Visible then score += 2 end
	if string.match(tostring(object.Text), "^%s*%d+%s*$") then score += 3 end
	return score
end

function Main.FindSlapRoyaleTimer()
	local now = os.clock()
	local cachedObject = Main.TimerCachedObject
	if cachedObject and cachedObject.Parent
		and (cachedObject:IsA("TextLabel") or cachedObject:IsA("TextButton") or cachedObject:IsA("TextBox")) then
		local number = Main.GetCountdownNumber(cachedObject.Text)
		if number then
			Main.TimerLastScanAt = now
			Main.TimerCachedNumber = number
			return number, cachedObject
		end
	end
	if Main.TimerLastScanAt and now - Main.TimerLastScanAt < 0.4 then
		return Main.TimerCachedNumber, Main.TimerCachedObject
	end
	Main.TimerLastScanAt = now
	local bestObject, bestNumber, bestScore = nil, nil, -1
	local playerGui = player:FindFirstChild("PlayerGui")
	if not playerGui then return nil, nil end
	for _, object in ipairs(playerGui:GetDescendants()) do
		if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
			local number = Main.GetCountdownNumber(object.Text)
			local score = Main.GetTimerCandidateScore(object, number)
			if score > bestScore then
				bestObject = object
				bestNumber = number
				bestScore = score
			end
		end
	end
	Main.TimerCachedObject = bestObject
	Main.TimerCachedNumber = bestNumber
	return bestNumber, bestObject
end

function Main.GetCodeGoBarn()
	Teleport.ToLocation("Bunker", Main.CodeSearchOrigin, true)
	notify("Code", "Searching...", "Info", 2.2)
	task.spawn(function()
		local code = Wait.For(function()
			local found = Main.GetPuzzleCode()
			return found ~= "" and found
		end, 3) or ""
		notify("Code Found", code ~= "" and code or "No code found.", "Info", 4)
		if code ~= "" then
			Wait.Sleep(0.2)
			if Main.EnterBarnKeypadCode(code) then
				notify("Barn Keypad", "Entered and submitted " .. code .. ".", "Success", 3.5)
			else
				notify("Barn Keypad", "Found code, could not press every key.", "Warning", 4)
			end
		end
	end)
end

--=========================================================================
-- LAB / BUNKER CODE
--=========================================================================
local LabAssetCodes = {
	["9648755440"] = "8", ["9648765536"] = "2", ["9648723237"] = "3", ["9648718450"] = "6",
	["9648769161"] = "4", ["9648730082"] = "6", ["9648734698"] = "2", ["9648712563"] = "2",
	["9648742013"] = "7", ["9648745618"] = "3", ["9648715920"] = "6", ["9648752438"] = "2",
	["9648749145"] = "8", ["9648759883"] = "9", ["9648738553"] = "8"
}

local function labGetCode()
	local map = workspace:FindFirstChild("Map")
	local codeBrick = map and map:FindFirstChild("CodeBrick")
	local surfaceGui = codeBrick and codeBrick:FindFirstChild("SurfaceGui")
	if not surfaceGui then return nil, "CodeBrick/SurfaceGui not found." end
	local templates = {}
	for _, object in ipairs(surfaceGui:GetChildren()) do
		if object.Name == "IMGTemplate" then table.insert(templates, object) end
	end
	if #templates ~= 4 then return nil, "Found " .. #templates .. " images instead of 4." end
	table.sort(templates, function(a, b)
		if math.abs(a.AbsolutePosition.X - b.AbsolutePosition.X) > 1 then
			return a.AbsolutePosition.X < b.AbsolutePosition.X
		end
		return a.AbsolutePosition.Y < b.AbsolutePosition.Y
	end)
	local result = {}
	for index, imageObject in ipairs(templates) do
		local image = tostring(imageObject.Image)
		local assetId = image:match("[?&]id=(%d+)") or image:match("rbxassetid://(%d+)") or image:match("(%d+)$")
		local digit = assetId and LabAssetCodes[assetId]
		if not digit then return nil, "Unknown image at position " .. index end
		result[index] = digit
	end
	return table.concat(result), nil
end

local function labGetKeypadButtons()
	local map = workspace:FindFirstChild("Map")
	local originOffice = map and map:FindFirstChild("OriginOffice")
	local codeDoor = originOffice and originOffice:FindFirstChild("CodeDoor")
	local door = codeDoor and codeDoor:FindFirstChild("Door")
	local keypad = door and door:FindFirstChild("Keypad")
	local buttonsFolder = keypad and keypad:FindFirstChild("Buttons")
	if not buttonsFolder then return nil, "Keypad Buttons not found." end
	return buttonsFolder, nil, door
end

local function labFireClick(detector)
	if not detector or type(fireclickdetector) ~= "function" then return false end
	return (pcall(fireclickdetector, detector))
end

local function labResetKeypad(buttonsFolder)
	local resetButton = buttonsFolder:FindFirstChild("Reset")
	return labFireClick(resetButton and resetButton:FindFirstChildOfClass("ClickDetector"))
end

local function labEnterCode(buttonsFolder, code)
	for index = 1, #code do
		local digit = code:sub(index, index)
		local button = buttonsFolder:FindFirstChild(digit)
		if not labFireClick(button and button:FindFirstChildOfClass("ClickDetector")) then
			return false, "ClickDetector missing from button " .. digit .. "."
		end
		task.wait(0.15)
	end
	local enterButton = buttonsFolder:FindFirstChild("Enter")
	if not labFireClick(enterButton and enterButton:FindFirstChildOfClass("ClickDetector")) then
		return false, "ClickDetector missing from Enter."
	end
	return true, nil
end

function Main.OpenLabAndTeleport()
	local code, codeError = labGetCode()
	if not code then
		createNotification("Open Lab + Teleport", codeError or "Could not read the code.", "Warning")
		return
	end
	local buttonsFolder, keypadError, door = labGetKeypadButtons()
	if not buttonsFolder then
		createNotification("Open Lab + Teleport", keypadError or "Keypad not found.", "Warning")
		return
	end
	local doorPart = door:IsA("BasePart") and door or door:FindFirstChildWhichIsA("BasePart", true)
	local character, root = Wait.ForCharacter(player, 6)
	if not doorPart or not character or not root then
		createNotification("Open Lab + Teleport", "No door part or character root.", "Warning")
		return
	end
	Net.Teleport(root, CFrame.new(doorPart.Position + (-doorPart.CFrame.RightVector * 20)) * (root.CFrame - root.CFrame.Position))
	if not labResetKeypad(buttonsFolder) then
		createNotification("Open Lab + Teleport", "Reset button or ClickDetector missing.", "Warning")
		return
	end
	task.wait(0.2)
	local entered, enterError = labEnterCode(buttonsFolder, code)
	if not entered then
		createNotification("Open Lab + Teleport", enterError or "Could not enter the code.", "Warning")
		return
	end
	createNotification("Code Entered [ " .. code .. " ]", "Teleported to door and entered code.", "Success")
end

function Main.OpenBunker()
	local code, codeError = labGetCode()
	if not code then
		createNotification("Open Bunker", codeError or "Could not read the code.", "Warning")
		return
	end
	local buttonsFolder, keypadError = labGetKeypadButtons()
	if not buttonsFolder then
		createNotification("Open Bunker", keypadError or "Keypad not found.", "Warning")
		return
	end
	if not labResetKeypad(buttonsFolder) then
		createNotification("Open Bunker", "Reset button or ClickDetector missing.", "Warning")
		return
	end
	task.wait(0.2)
	local entered, enterError = labEnterCode(buttonsFolder, code)
	if not entered then
		createNotification("Open Bunker", enterError or "Could not enter the code.", "Warning")
		return
	end
	createNotification("Bunker Code Entered [ " .. code .. " ]", "Keypad reset and code entered.", "Success")
end

function Main.ShowLabCode()
	local code, codeError = labGetCode()
	if not code then
		createNotification("Show Lab Code", codeError or "Could not read the code.", "Warning")
		return
	end
	createNotification("Lab Code: " .. code, "Code will disappear in 10 seconds.", "Info", 10)
end

function UI.SetMaxZoomOut(value)
	pcall(function() player.CameraMaxZoomDistance = tonumber(value) or 128 end)
end

--=========================================================================
-- COMBAT
--=========================================================================
Combat.HitboxSize = 10
Combat.HitboxMinSize = 10
Combat.HitboxMaxSize = 20
Combat.HitboxTransparency = 0.7
Combat.HitboxColor = Color3.fromRGB(0, 170, 255)
Combat.HitboxExpanded = false
Combat.HitboxVisible = true
Combat.SavedHitboxes = {}
Combat.HitboxConnection = nil
Combat.HitboxRefreshInterval = 0.5
Combat.LastHitboxRefresh = 0
Combat.AutoGloveTapEnabled = false
Combat.AutoGloveTapThread = nil
Combat.AutoGloveTapDebounce = 0.24
Combat.AutoGloveTapScanInterval = 0.35
Combat.LastAutoGloveTap = 0
Combat.SlapAuraEnabled = false
Combat.SlapAuraThread = nil
Combat.SlapAuraRange = 20
Combat.SlapAuraInterval = 0.6
Combat.SlapAuraRangePart = nil
Combat.AutoWinEnabled = false
Combat.AutoWinMode = "One at a time"
Combat.KillTargetPlayer = nil
Combat.KillTeleportEnabled = false
Combat.KillTargetDropdown = nil
Combat.AntiSlapEnabled = false
Combat.AntiSlapConnections = {}
Combat.AntiSlapBoxFolder = nil
Combat.AntiSlapWasRagdolled = false
Combat.AntiSlapEnabledAt = 0
Combat.AntiSlapActiveUntil = 0
Combat.LastAntiSlapBoxAt = 0
Combat.LastAntiSlapCheckAt = 0
Combat.AntiSlapCheckInterval = 0.35

Combat.KnownItemToolLookup = {}
for _, itemName in ipairs({
	"Apple", "Bandage", "Boba", "Bomb", "Bull's Essence", "Bull's essence", "Cube of Ice", "First Aid Kit",
	"Forcefield Crystal", "Frog Potion", "Gravitation Shard", "Healing Potion", "Lightning Potion",
	"Potion of Strength", "Speed Potion", "Sphere of Fury", "Sphere of fury", "Tomahawk", "True Power", "Bombs"
}) do
	Combat.KnownItemToolLookup[Utility.NormalizeName(itemName)] = true
end

function Combat.IsKnownItemToolName(toolName)
	if not toolName then return false end
	return Combat.KnownItemToolLookup[Utility.NormalizeName(toolName)] == true
end

function Combat.GetEquippedTool()
	local character = player.Character
	if not character then return nil end
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then return child end
	end
	return nil
end

function Combat.GetPlayerHumanoid(targetPlayer)
	local character = targetPlayer.Character
	if not character then return nil end
	return character:FindFirstChildOfClass("Humanoid")
end

function Combat.HasTruthyStatus(object, statusNames)
	if not object then return false end
	for _, statusName in ipairs(statusNames) do
		if object:GetAttribute(statusName) == true then return true end
		local statusObject = object:FindFirstChild(statusName)
		if statusObject then
			if statusObject:IsA("BoolValue") then
				if statusObject.Value == true then return true end
			else
				return true
			end
		end
	end
	return false
end

function Combat.IsRagdolledTarget(character, humanoid, targetPlayer)
	local statuses = { "Ragdoll", "Ragdolled", "IsRagdolled", "IsInRagdoll", "Ragdolling", "Knocked", "KnockedDown", "Downed", "Stunned" }
	if Combat.HasTruthyStatus(targetPlayer, statuses) or Combat.HasTruthyStatus(character, statuses)
		or Combat.HasTruthyStatus(humanoid, statuses) then
		return true
	end
	if humanoid.PlatformStand or humanoid:GetState() == Enum.HumanoidStateType.Ragdoll then return true end
	local state = humanoid:GetState()
	return state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.Physics
		or state == Enum.HumanoidStateType.GettingUp
end

function Combat.GetValidPlayerTarget(targetPlayer)
	if not targetPlayer or targetPlayer == player then return nil, nil, nil end
	local character = targetPlayer.Character
	if not character then return nil, nil, nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or humanoid.Health <= 0 then return nil, nil, nil end
	if Combat.IsRagdolledTarget(character, humanoid, targetPlayer) then return nil, nil, nil end
	return character, humanoid, root
end

function Combat.GetEnemyRoot(otherPlayer)
	if otherPlayer == player then return nil end
	local character = otherPlayer.Character
	if not character then return nil end
	return character:FindFirstChild("HumanoidRootPart")
end

function Combat.SaveOriginalHitbox(otherPlayer, root)
	if Combat.SavedHitboxes[otherPlayer] then return end
	Combat.SavedHitboxes[otherPlayer] = {
		Size = root.Size, Transparency = root.Transparency, Color = root.Color,
		Material = root.Material, CanCollide = root.CanCollide
	}
end

function Combat.ResetHitbox(otherPlayer)
	local root = Combat.GetEnemyRoot(otherPlayer)
	local saved = Combat.SavedHitboxes[otherPlayer]
	if root and saved then
		root.Size = saved.Size
		root.Transparency = saved.Transparency
		root.Color = saved.Color
		root.Material = saved.Material
		root.CanCollide = saved.CanCollide
	end
	Combat.SavedHitboxes[otherPlayer] = nil
end

function Combat.ApplyHitbox(otherPlayer)
	local root = Combat.GetEnemyRoot(otherPlayer)
	if not root then return end
	local humanoid = Combat.GetPlayerHumanoid(otherPlayer)
	if not humanoid or humanoid.Health <= 0 then
		Combat.ResetHitbox(otherPlayer)
		return
	end
	if Combat.IsRagdolledTarget(otherPlayer.Character, humanoid, otherPlayer) then
		Combat.ResetHitbox(otherPlayer)
		return
	end
	Combat.SaveOriginalHitbox(otherPlayer, root)
	local size = Vector3.new(Combat.HitboxSize, Combat.HitboxSize, Combat.HitboxSize)
	if root.Size ~= size then root.Size = size end
	if Combat.HitboxVisible then
		if root.Transparency ~= Combat.HitboxTransparency then root.Transparency = Combat.HitboxTransparency end
		if root.Material ~= Enum.Material.Neon then
			root.Material = Enum.Material.Neon
			root.Color = Combat.HitboxColor
		end
	elseif root.Transparency ~= 1 then
		root.Transparency = 1
	end
	if root.CanCollide then root.CanCollide = false end
end

function Combat.StartHitboxLoop()
	if Combat.HitboxConnection then return end
	Combat.HitboxConnection = RunService.Heartbeat:Connect(function()
		if not Combat.HitboxExpanded then return end
		local now = os.clock()
		if now - Combat.LastHitboxRefresh < Combat.HitboxRefreshInterval then return end
		Combat.LastHitboxRefresh = now
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			local humanoid = Combat.GetPlayerHumanoid(otherPlayer)
			if humanoid and humanoid.Health > 0 then
				Combat.ApplyHitbox(otherPlayer)
			else
				Combat.ResetHitbox(otherPlayer)
			end
		end
	end)
end

function Combat.StopHitboxLoop()
	if Combat.HitboxConnection then
		Combat.HitboxConnection:Disconnect()
		Combat.HitboxConnection = nil
	end
	for _, otherPlayer in ipairs(Players:GetPlayers()) do Combat.ResetHitbox(otherPlayer) end
end

function Combat.RefreshHitboxes()
	if Combat.HitboxExpanded then
		Combat.StartHitboxLoop()
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			local humanoid = Combat.GetPlayerHumanoid(otherPlayer)
			if humanoid and humanoid.Health > 0 then
				Combat.ApplyHitbox(otherPlayer)
			else
				Combat.ResetHitbox(otherPlayer)
			end
		end
	else
		Combat.StopHitboxLoop()
	end
end

function Combat.SetHitboxSize(newSize)
	Combat.HitboxSize = math.clamp(newSize, Combat.HitboxMinSize, Combat.HitboxMaxSize)
	if Combat.HitboxExpanded then Combat.RefreshHitboxes() end
end

function Combat.SetHitboxExpanded(state)
	Combat.HitboxExpanded = state == true
	Combat.RefreshHitboxes()
end

function Combat.SetHitboxVisible(state)
	Combat.HitboxVisible = state == true
	Combat.RefreshHitboxes()
end

function Combat.IsEquippedGloveTool(tool)
	local character = player.Character
	if not character or not tool or not tool:IsA("Tool") or tool.Parent ~= character then return false end
	if Combat.IsKnownItemToolName(tool.Name) then return false end
	local toolName = Utility.NormalizeName(tool.Name)
	if string.find(toolName, "glove") or string.find(toolName, "slap") then return true end
	for _, object in ipairs(tool:GetDescendants()) do
		local objectName = Utility.NormalizeName(object.Name)
		if string.find(objectName, "glove") or string.find(objectName, "slap") then return true end
	end
	for _, object in ipairs(tool:GetDescendants()) do
		if object:IsA("BasePart") then return true end
	end
	return false
end

function Combat.GetEquippedGloveParts(tool)
	local parts = {}
	if not Combat.IsEquippedGloveTool(tool) then return parts end
	for _, object in ipairs(tool:GetDescendants()) do
		if object:IsA("BasePart") then table.insert(parts, object) end
	end
	return parts
end

function Combat.GetAutoTapHitboxSize(root)
	if not root then return Vector3.new(Combat.HitboxSize, Combat.HitboxSize, Combat.HitboxSize) end
	return Vector3.new(
		math.max(root.Size.X, Combat.HitboxSize),
		math.max(root.Size.Y, Combat.HitboxSize),
		math.max(root.Size.Z, Combat.HitboxSize)
	)
end

function Combat.GetAutoTapOverlapParams(parts)
	local params = OverlapParams.new()
	params.FilterDescendantsInstances = parts
	pcall(function() params.FilterType = Enum.RaycastFilterType.Include end)
	return params
end

function Combat.GetAutoTapGlovePadding(parts)
	local padding = 2
	for _, part in ipairs(parts) do
		if part and part.Parent then
			local size = part.Size
			padding = math.max(padding, math.max(size.X, size.Y, size.Z) * 0.5)
		end
	end
	return padding
end

function Combat.IsPartInsideHitbox(part, hitboxRoot, hitboxSize, padding)
	if not part or not part.Parent or not hitboxRoot or not hitboxRoot.Parent then return false end
	local localPosition = hitboxRoot.CFrame:PointToObjectSpace(part.Position)
	local halfSize = hitboxSize * 0.5
	local partPadding = padding or (math.max(part.Size.X, part.Size.Y, part.Size.Z) * 0.5)
	return math.abs(localPosition.X) <= halfSize.X + partPadding
		and math.abs(localPosition.Y) <= halfSize.Y + partPadding
		and math.abs(localPosition.Z) <= halfSize.Z + partPadding
end

function Combat.ArePartsInsideHitbox(parts, hitboxRoot)
	if #parts == 0 or not hitboxRoot then return false end
	local hitboxSize = Combat.GetAutoTapHitboxSize(hitboxRoot)
	local padding = Combat.GetAutoTapGlovePadding(parts)
	local ok, touchingParts = pcall(function()
		return workspace:GetPartBoundsInBox(hitboxRoot.CFrame, hitboxSize + Vector3.new(padding * 2, padding * 2, padding * 2), Combat.GetAutoTapOverlapParams(parts))
	end)
	if ok and touchingParts and #touchingParts > 0 then return true end
	for _, part in ipairs(parts) do
		if Combat.IsPartInsideHitbox(part, hitboxRoot, hitboxSize, padding) then return true end
	end
	return false
end

function Combat.IsTargetInAutoTapRange(root, targetRoot)
	if not root or not targetRoot then return false end
	local targetSize = Combat.GetAutoTapHitboxSize(targetRoot)
	local targetRadius = math.max(targetSize.X, targetSize.Y, targetSize.Z) * 0.5
	local localRadius = math.max(root.Size.X, root.Size.Y, root.Size.Z) * 0.5
	local triggerDistance = targetRadius + localRadius + 6
	local offset = root.Position - targetRoot.Position
	return offset:Dot(offset) <= triggerDistance * triggerDistance
end

function Combat.FindAutoGloveTapTarget()
	local tool = Combat.GetEquippedTool()
	local equippedGloveParts = Combat.GetEquippedGloveParts(tool)
	if #equippedGloveParts == 0 then return nil end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local _, _, targetRoot = Combat.GetValidPlayerTarget(targetPlayer)
		if targetRoot and (Combat.ArePartsInsideHitbox(equippedGloveParts, targetRoot) or Combat.IsTargetInAutoTapRange(root, targetRoot)) then
			return targetPlayer
		end
	end
	return nil
end

function Combat.TapEquippedGlove()
	local now = os.clock()
	if now - Combat.LastAutoGloveTap < Combat.AutoGloveTapDebounce then return false end
	if Net.Tokens < 1 then return false end
	local tool = Combat.GetEquippedTool()
	if not Combat.IsEquippedGloveTool(tool) then return false end
	Net.Tokens -= 1
	Combat.LastAutoGloveTap = now
	return pcall(function() tool:Activate() end)
end

function Combat.StartAutoGloveTap()
	if Combat.AutoGloveTapThread then return end
	Combat.AutoGloveTapThread = task.spawn(function()
		while Combat.AutoGloveTapEnabled do
			if Combat.FindAutoGloveTapTarget() then Combat.TapEquippedGlove() end
			task.wait(Combat.AutoGloveTapScanInterval)
		end
		Combat.AutoGloveTapThread = nil
	end)
end

function Combat.SetAutoGloveTap(state, silent)
	Combat.AutoGloveTapEnabled = state == true
	if Combat.AutoGloveTapEnabled then
		Combat.StartAutoGloveTap()
		if not silent then createNotification("Auto Slap", "Auto Slap enabled.", "Success") end
	elseif not silent then
		createNotification("Auto Slap", "Auto Slap disabled.")
	end
end

function Combat.CanUseSlapAuraTarget(targetPlayer)
	if targetPlayer == player then return nil end
	local localCharacter = player.Character
	local localRoot = localCharacter and localCharacter:FindFirstChild("HumanoidRootPart")
	local targetCharacter = targetPlayer.Character
	local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
	if not localCharacter or not localRoot or not targetCharacter or not targetRoot then return nil end
	if targetCharacter:FindFirstChild("Dead") then return nil end
	if targetCharacter:GetAttribute("inBus") == true or localCharacter:GetAttribute("inBus") == true then return nil end
	if targetCharacter:GetAttribute("inMatch") ~= true or localCharacter:GetAttribute("inMatch") ~= true then return nil end
	if localCharacter:GetAttribute("Ragdolled") ~= false then return nil end
	if (localRoot.Position - targetRoot.Position).Magnitude > Combat.SlapAuraRange then return nil end
	return targetRoot
end

function Combat.StartSlapAura()
	if Combat.SlapAuraThread then return end
	Combat.SlapAuraThread = task.spawn(function()
		while Combat.SlapAuraEnabled do
			for _, targetPlayer in ipairs(Players:GetPlayers()) do
				local targetRoot = Combat.CanUseSlapAuraTarget(targetPlayer)
				if targetRoot then Net.QueueSlap(targetRoot) end
			end
			task.wait(Combat.SlapAuraInterval)
		end
		Combat.SlapAuraThread = nil
	end)
end

function Combat.SetSlapAura(state, silent)
	Combat.SlapAuraEnabled = state == true
	if Combat.SlapAuraEnabled then
		Combat.StartSlapAura()
		if not silent then createNotification("Slap Aura", "Slap Aura enabled.", "Success") end
	elseif not silent then
		createNotification("Slap Aura", "Slap Aura disabled.")
	end
end

function Combat.SetSlapAuraSpeed(mode)
	Combat.SlapAuraInterval = mode == "Fast (May get you kicked)" and 0.35 or 0.6
end

local function removeSlapAuraRange()
	if Combat.SlapAuraRangePart then
		Combat.SlapAuraRangePart:Destroy()
		Combat.SlapAuraRangePart = nil
	end
end

function Combat.SetSlapAuraRange(state, silent)
	if state then
		removeSlapAuraRange()
		local _, root = Wait.ForCharacter(player, 10)
		if root then
			local diameter = Combat.SlapAuraRange * 2
			local ball = Instance.new("Part")
			ball.Shape = Enum.PartType.Ball
			ball.Size = Vector3.new(diameter, diameter, diameter)
			ball.Color = Color3.fromRGB(0, 255, 0)
			ball.Transparency = 0.7
			ball.Material = Enum.Material.Neon
			ball.CanCollide = false
			ball.CanTouch = false
			ball.CanQuery = false
			ball.CastShadow = false
			ball.Massless = true
			ball.CFrame = root.CFrame
			ball.Parent = workspace
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = ball
			weld.Parent = ball
			Combat.SlapAuraRangePart = ball
			if not silent then createNotification("Slap Aura Range", "Range sphere shown.", "Success") end
			return
		end
		if not silent then createNotification("Slap Aura Range", "Spawn in first.", "Warning") end
	else
		removeSlapAuraRange()
		if not silent then createNotification("Slap Aura Range", "Range sphere removed.") end
	end
end

function Combat.GetGroundCFrameForTarget(targetRoot, character, targetCharacter)
	local excludeInstances = { character }
	if targetCharacter then table.insert(excludeInstances, targetCharacter) end
	local lookVector = targetRoot.CFrame.LookVector
	local rightVector = targetRoot.CFrame.RightVector
	local velocity = targetRoot.AssemblyLinearVelocity or Vector3.zero
	local horizontalVelocity = Vector3.new(velocity.X, 0, velocity.Z)
	local predictedPosition = targetRoot.Position
	if horizontalVelocity.Magnitude > 1 then
		predictedPosition += horizontalVelocity.Unit * math.min(horizontalVelocity.Magnitude * 0.25, 5)
	end
	local candidates = {
		predictedPosition + (rightVector * 2.2), predictedPosition - (rightVector * 2.2),
		predictedPosition - (lookVector * 2), predictedPosition + (lookVector * 1.5), predictedPosition,
		targetRoot.Position + (rightVector * 2), targetRoot.Position - (rightVector * 2), targetRoot.Position
	}
	for _, candidatePosition in ipairs(candidates) do
		local groundCFrame = Teleport.GetGroundCFrame(candidatePosition, excludeInstances, true)
		if (groundCFrame.Position - targetRoot.Position).Magnitude <= 7 then return groundCFrame end
	end
	return Teleport.GetGroundCFrame(targetRoot.Position, excludeInstances, true)
end

function Combat.StabilizeCharacter(character, root)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
	if humanoid then
		humanoid.PlatformStand = false
		humanoid.Sit = false
		if humanoid:GetState() ~= Enum.HumanoidStateType.Running then
			humanoid:ChangeState(Enum.HumanoidStateType.Running)
		end
	end
end

function Combat.TeleportToPlayer(targetPlayer)
	if not Teleport.CanTeleport() then return false end
	local character, root = Wait.ForCharacter(player, 5)
	local targetCharacter, _, targetRoot = Combat.GetValidPlayerTarget(targetPlayer)
	if not character or not root then
		createNotification("Players", "Could not find your character.", "Error")
		return false
	end
	if not targetRoot then
		createNotification("Players", "Target unavailable or ragdolled.", "Warning")
		return false
	end
	Teleport.MoveRoot(root, Combat.GetGroundCFrameForTarget(targetRoot, character, targetCharacter))
	Combat.StabilizeCharacter(character, root)
	Teleport.AddStrike()
	Teleport.StartFBlock()
	createNotification("Players", "Teleported to " .. targetPlayer.Name)
	return true
end

function Combat.TeleportToLowestHealthPlayer()
	local lowestPlayer = nil
	local lowestHealth = math.huge
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local _, humanoid, targetRoot = Combat.GetValidPlayerTarget(targetPlayer)
		if humanoid and targetRoot and humanoid.Health < lowestHealth then
			lowestHealth = humanoid.Health
			lowestPlayer = targetPlayer
		end
	end
	if lowestPlayer then
		Combat.TeleportToPlayer(lowestPlayer)
	else
		createNotification("Players", "No valid lowest health player found.")
	end
end

function Combat.TeleportToNearestPlayer()
	local _, root = Wait.ForCharacter(player, 5)
	if not root then
		createNotification("Players", "Could not find your character.", "Error")
		return false
	end
	local nearestPlayer = nil
	local nearestDistance = math.huge
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local _, humanoid, targetRoot = Combat.GetValidPlayerTarget(targetPlayer)
		if humanoid and targetRoot then
			local distance = (root.Position - targetRoot.Position).Magnitude
			if distance < nearestDistance then
				nearestDistance = distance
				nearestPlayer = targetPlayer
			end
		end
	end
	if nearestPlayer then return Combat.TeleportToPlayer(nearestPlayer) end
	createNotification("Players", "No valid nearest player found.")
	return false
end

local autoWinTarget = nil
local autoWinHitCount = 0
local autoWinPauseUntil = 0
local AUTO_WIN_INTERVAL = 3
local AUTO_WIN_TARGETS_BEFORE_PAUSE = 5
local AUTO_WIN_PAUSE_DURATION = 10

local function autoWinGetRoot(targetPlayer)
	local character = targetPlayer and targetPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then return nil end
	return root
end

local function autoWinIsRagdolled(targetPlayer)
	local character = targetPlayer and targetPlayer.Character
	if not character then return true end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then return true end
	local ragdollValue = character:FindFirstChild("Ragdolled", true)
	if ragdollValue and ragdollValue:IsA("BoolValue") then return ragdollValue.Value end
	return humanoid.PlatformStand
end

local function autoWinGetClosestPlayer(skipRagdolled)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then return nil end
	local closestPlayer = nil
	local closestDistance = math.huge
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local targetRoot = targetPlayer ~= player and autoWinGetRoot(targetPlayer)
		if targetRoot and not (skipRagdolled and autoWinIsRagdolled(targetPlayer)) then
			local distance = (root.Position - targetRoot.Position).Magnitude
			if distance < closestDistance then
				closestDistance = distance
				closestPlayer = targetPlayer
			end
		end
	end
	return closestPlayer
end

task.spawn(function()
	while true do
		task.wait(AUTO_WIN_INTERVAL)
		if Combat.AutoWinEnabled and os.clock() >= autoWinPauseUntil then
			local ok, err = pcall(function()
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not humanoid or humanoid.Health <= 0 or not root then return end
				if Combat.AutoWinMode == "One at a time" then
					if not autoWinTarget or not autoWinGetRoot(autoWinTarget) then
						autoWinTarget = autoWinGetClosestPlayer(false)
					end
					local targetRoot = autoWinGetRoot(autoWinTarget)
					if targetRoot then Net.Teleport(root, targetRoot.CFrame * CFrame.new(3, 0, 0)) end
				else
					autoWinTarget = autoWinGetClosestPlayer(true)
					local targetRoot = autoWinGetRoot(autoWinTarget)
					if targetRoot and not autoWinIsRagdolled(autoWinTarget) then
						Net.Teleport(root, targetRoot.CFrame * CFrame.new(3, 0, 0))
						autoWinHitCount += 1
						if autoWinHitCount >= AUTO_WIN_TARGETS_BEFORE_PAUSE then
							autoWinHitCount = 0
							autoWinPauseUntil = os.clock() + AUTO_WIN_PAUSE_DURATION
							autoWinTarget = nil
						end
					end
				end
			end)
			if not ok then warn("[Auto Win] " .. tostring(err)) end
		end
	end
end)

function Combat.SetAutoWin(state, silent)
	Combat.AutoWinEnabled = state == true
	if not Combat.AutoWinEnabled then
		autoWinTarget = nil
		autoWinHitCount = 0
		autoWinPauseUntil = 0
	end
	if not silent then
		createNotification("Auto Win", Combat.AutoWinEnabled and "Auto Win enabled." or "Auto Win disabled.", "Info")
	end
end

function Combat.SetAutoWinMode(mode)
	Combat.AutoWinMode = mode or "One at a time"
	autoWinTarget = nil
	autoWinHitCount = 0
	autoWinPauseUntil = 0
end

local killLoopRunning = false
local killRagdollWaitCount = 0
local KILL_MAX_RAGDOLL_WAITS = 5
local KILL_RAGDOLL_COOLDOWN = 15
local killTargetCharacterConnection = nil
local killTargetDeathConnection = nil

local function killDisconnectTargetConnections()
	if killTargetCharacterConnection then
		killTargetCharacterConnection:Disconnect()
		killTargetCharacterConnection = nil
	end
	if killTargetDeathConnection then
		killTargetDeathConnection:Disconnect()
		killTargetDeathConnection = nil
	end
end

local function killGetLocalRoot()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function killGetTargetRoot()
	local character = Combat.KillTargetPlayer and Combat.KillTargetPlayer.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function killIsTargetRagdolled()
	local character = Combat.KillTargetPlayer and Combat.KillTargetPlayer.Character
	if not character then return false end
	if character:GetAttribute("Ragdolled") == true then return true end
	local ragdolledValue = character:FindFirstChild("Ragdolled", true)
	if ragdolledValue and ragdolledValue:IsA("BoolValue") and ragdolledValue.Value then return true end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local state = humanoid:GetState()
		if state == Enum.HumanoidStateType.Ragdoll or state == Enum.HumanoidStateType.Physics then return true end
	end
	return false
end

local function killIsTargetDead()
	local targetPlayer = Combat.KillTargetPlayer
	if not targetPlayer then return true end
	local character = targetPlayer.Character
	if not character then return false end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

local function killSetupCharacter(character)
	if not character then return end
	if killTargetDeathConnection then
		killTargetDeathConnection:Disconnect()
		killTargetDeathConnection = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 5)
	if not humanoid then return end
	killTargetDeathConnection = humanoid.Died:Connect(function()
		Combat.KillTeleportEnabled = false
		killRagdollWaitCount = 0
		createNotification("Kill Player", (Combat.KillTargetPlayer and Combat.KillTargetPlayer.Name or "Target") .. " died. Teleport disabled.")
	end)
end

local function killSetupTarget()
	killDisconnectTargetConnections()
	local targetPlayer = Combat.KillTargetPlayer
	if not targetPlayer then return end
	if targetPlayer.Character then task.spawn(function() killSetupCharacter(targetPlayer.Character) end) end
	killTargetCharacterConnection = targetPlayer.CharacterAdded:Connect(function(character)
		task.spawn(function() killSetupCharacter(character) end)
	end)
end

local function killWaitUntilUnragdolled()
	local deadline = os.clock() + 45
	while Combat.KillTeleportEnabled do
		if os.clock() > deadline then return false end
		if not Combat.KillTargetPlayer or not Combat.KillTargetPlayer.Parent then return false end
		if killIsTargetDead() then
			Combat.KillTeleportEnabled = false
			killRagdollWaitCount = 0
			return false
		end
		if not killGetTargetRoot() then
			task.wait(0.1)
		elseif not killIsTargetRagdolled() then
			return true
		else
			killRagdollWaitCount += 1
			if killRagdollWaitCount >= KILL_MAX_RAGDOLL_WAITS then
				createNotification("Kill Player", "Ragdoll limit reached. Waiting 15 seconds.")
				Wait.Sleep(KILL_RAGDOLL_COOLDOWN, function() return Combat.KillTeleportEnabled end)
				killRagdollWaitCount = 0
			else
				repeat
					task.wait(0.1)
				until not Combat.KillTeleportEnabled or killIsTargetDead() or not killIsTargetRagdolled()
			end
		end
	end
	return false
end

local function killStartLoop()
	if killLoopRunning then return end
	killLoopRunning = true
	task.spawn(function()
		while Combat.KillTeleportEnabled do
			if not Combat.KillTargetPlayer or not Combat.KillTargetPlayer.Parent or killIsTargetDead() then
				Combat.KillTeleportEnabled = false
				killRagdollWaitCount = 0
				break
			end
			if not killWaitUntilUnragdolled() then break end
			local localRoot = killGetLocalRoot()
			local targetRoot = killGetTargetRoot()
			if not localRoot or not targetRoot then
				task.wait(0.1)
			else
				local originalCFrame = localRoot.CFrame
				Net.Teleport(localRoot, targetRoot.CFrame)
				task.wait(0.6)
				if Combat.KillTeleportEnabled then
					local currentRoot = killGetLocalRoot()
					if currentRoot then Net.Teleport(currentRoot, originalCFrame) end
				end
				task.wait(0.6)
			end
		end
		killLoopRunning = false
	end)
end

function Combat.SetKillPlayer(state)
	Combat.KillTeleportEnabled = state == true
	if not Combat.KillTeleportEnabled then
		killRagdollWaitCount = 0
		return
	end
	if not Combat.KillTargetPlayer or not Combat.KillTargetPlayer.Parent then
		Combat.KillTeleportEnabled = false
		createNotification("Kill Player", "Select a target first.")
		if UI.ToggleRefs.KillPlayer then UI.ToggleRefs.KillPlayer.Set(false, false) end
		return
	end
	if killIsTargetDead() then
		Combat.KillTeleportEnabled = false
		createNotification("Kill Player", "Target is dead.")
		if UI.ToggleRefs.KillPlayer then UI.ToggleRefs.KillPlayer.Set(false, false) end
		return
	end
	killRagdollWaitCount = 0
	killStartLoop()
end

function Combat.SetKillTarget(selectedName)
	killDisconnectTargetConnections()
	Combat.KillTargetPlayer = selectedName and Players:FindFirstChild(selectedName) or nil
	killRagdollWaitCount = 0
	if Combat.KillTargetPlayer then
		killSetupTarget()
		createNotification("Target", "Selected: " .. Combat.KillTargetPlayer.Name)
	else
		createNotification("Target", "Target cleared.")
	end
end

function Combat.GetKillTargetNames()
	local names = {}
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		if targetPlayer ~= player then table.insert(names, targetPlayer.Name) end
	end
	table.sort(names)
	if #names == 0 then table.insert(names, "(none)") end
	return names
end

function Combat.RefreshKillTargetList()
	if not Combat.KillTargetDropdown then return end
	pcall(function() Combat.KillTargetDropdown:Refresh(Combat.GetKillTargetNames()) end)
	if Combat.KillTargetPlayer and not Combat.KillTargetPlayer.Parent then
		killDisconnectTargetConnections()
		Combat.KillTargetPlayer = nil
		Combat.KillTeleportEnabled = false
		killRagdollWaitCount = 0
	end
end

Players.PlayerAdded:Connect(function() task.wait(0.2) Combat.RefreshKillTargetList() end)
Players.PlayerRemoving:Connect(function() task.wait(0.2) Combat.RefreshKillTargetList() end)

function Combat.CreateAntiSlapPart(folder, cframe, size)
	local part = Instance.new("Part")
	part.Name = "Part"
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = true
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.Parent = folder
	return part
end

function Combat.SpawnAntiSlapBox()
	if Combat.AntiSlapBoxFolder and not Combat.AntiSlapBoxFolder.Parent then Combat.AntiSlapBoxFolder = nil end
	if not Combat.AntiSlapEnabled or Combat.AntiSlapBoxFolder or os.clock() - Combat.LastAntiSlapBoxAt < 0.2 then return end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return end
	Combat.LastAntiSlapBoxAt = os.clock()
	local folder = Instance.new("Folder")
	folder.Name = "Part"
	folder.Parent = workspace
	Combat.AntiSlapBoxFolder = folder
	local center = root.CFrame
	local innerWidth, innerHeight, innerDepth, thickness = 8, 8, 8, 40
	local outerWidth = innerWidth + thickness * 2
	local outerHeight = innerHeight + thickness * 2
	local outerDepth = innerDepth + thickness * 2
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(0, -(innerHeight / 2 + thickness / 2), 0), Vector3.new(outerWidth, thickness, outerDepth))
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(0, innerHeight / 2 + thickness / 2, 0), Vector3.new(outerWidth, thickness, outerDepth))
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(innerWidth / 2 + thickness / 2, 0, 0), Vector3.new(thickness, outerHeight, outerDepth))
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(-(innerWidth / 2 + thickness / 2), 0, 0), Vector3.new(thickness, outerHeight, outerDepth))
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(0, 0, innerDepth / 2 + thickness / 2), Vector3.new(outerWidth, outerHeight, thickness))
	Combat.CreateAntiSlapPart(folder, center * CFrame.new(0, 0, -(innerDepth / 2 + thickness / 2)), Vector3.new(outerWidth, outerHeight, thickness))
end

function Combat.ClearAntiSlapBox()
	if Combat.AntiSlapBoxFolder then
		Combat.AntiSlapBoxFolder:Destroy()
		Combat.AntiSlapBoxFolder = nil
	end
end

function Combat.IsLocalAntiSlapRagdolled(character, humanoid)
	if not character or not humanoid or humanoid.Health <= 0 then return false end
	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Running or state == Enum.HumanoidStateType.RunningNoPhysics
		or state == Enum.HumanoidStateType.Landed or state == Enum.HumanoidStateType.Climbing
		or state == Enum.HumanoidStateType.Swimming or state == Enum.HumanoidStateType.Seated then
		return false
	end
	local statuses = { "Ragdoll", "Ragdolled", "IsRagdolled", "IsInRagdoll", "Ragdolling" }
	if Combat.HasTruthyStatus(player, statuses) or Combat.HasTruthyStatus(character, statuses)
		or Combat.HasTruthyStatus(humanoid, statuses) then
		return true
	end
	if state == Enum.HumanoidStateType.Ragdoll then return true end
	if state == Enum.HumanoidStateType.Physics or state == Enum.HumanoidStateType.FallingDown then
		for _, object in ipairs(character:GetDescendants()) do
			if string.find(string.lower(object.Name), "ragdoll", 1, true) then return true end
		end
	end
	return false
end

function Combat.IsLocalAntiSlapKnockbacked(character, humanoid, root)
	if not character or not humanoid or not root or humanoid.Health <= 0 then return false end
	if os.clock() - Combat.AntiSlapEnabledAt < 0.75 then return false end
	local state = humanoid:GetState()
	local slapState = humanoid.PlatformStand or state == Enum.HumanoidStateType.Ragdoll
		or state == Enum.HumanoidStateType.Physics or state == Enum.HumanoidStateType.FallingDown
		or state == Enum.HumanoidStateType.GettingUp
	if not slapState then return false end
	local velocity = root.AssemblyLinearVelocity or Vector3.zero
	local horizontalVelocity = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	return horizontalVelocity >= 38 or math.abs(velocity.Y) >= 50
end

function Combat.UpdateAntiSlapBox(character, humanoid)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local isRagdolled = Combat.AntiSlapEnabled and Combat.IsLocalAntiSlapRagdolled(character, humanoid)
	local isKnockbacked = Combat.AntiSlapEnabled and Combat.IsLocalAntiSlapKnockbacked(character, humanoid, root)
	local now = os.clock()
	local state = humanoid and humanoid:GetState()
	local recovered = state == Enum.HumanoidStateType.Running or state == Enum.HumanoidStateType.RunningNoPhysics
		or state == Enum.HumanoidStateType.Landed or state == Enum.HumanoidStateType.Climbing
		or state == Enum.HumanoidStateType.Swimming or state == Enum.HumanoidStateType.Seated
	if recovered then Combat.AntiSlapActiveUntil = 0 end
	if not recovered and (isRagdolled or isKnockbacked) then
		Combat.AntiSlapActiveUntil = math.max(Combat.AntiSlapActiveUntil, now + 1)
	end
	local shouldBox = not recovered and (isRagdolled or isKnockbacked or now < Combat.AntiSlapActiveUntil)
	if shouldBox and (not Combat.AntiSlapWasRagdolled or (isKnockbacked and not Combat.AntiSlapBoxFolder)) then
		Combat.SpawnAntiSlapBox()
	elseif not shouldBox then
		Combat.ClearAntiSlapBox()
		Combat.AntiSlapActiveUntil = 0
	end
	Combat.AntiSlapWasRagdolled = shouldBox
end

function Combat.ClearAntiSlapConnections()
	for _, connection in ipairs(Combat.AntiSlapConnections) do connection:Disconnect() end
	Combat.AntiSlapConnections = {}
end

function Combat.HookAntiSlapCharacter()
	Combat.ClearAntiSlapConnections()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root then return end
	Combat.ClearAntiSlapBox()
	Combat.AntiSlapWasRagdolled = Combat.IsLocalAntiSlapRagdolled(character, humanoid)
	Combat.AntiSlapActiveUntil = 0
	table.insert(Combat.AntiSlapConnections, humanoid.StateChanged:Connect(function()
		Combat.UpdateAntiSlapBox(character, humanoid)
	end))
	for _, statusName in ipairs({ "Ragdoll", "Ragdolled", "IsRagdolled", "IsInRagdoll", "Ragdolling" }) do
		table.insert(Combat.AntiSlapConnections, character:GetAttributeChangedSignal(statusName):Connect(function()
			Combat.UpdateAntiSlapBox(character, humanoid)
		end))
		table.insert(Combat.AntiSlapConnections, humanoid:GetAttributeChangedSignal(statusName):Connect(function()
			Combat.UpdateAntiSlapBox(character, humanoid)
		end))
		table.insert(Combat.AntiSlapConnections, player:GetAttributeChangedSignal(statusName):Connect(function()
			Combat.UpdateAntiSlapBox(character, humanoid)
		end))
	end
	table.insert(Combat.AntiSlapConnections, character.DescendantAdded:Connect(function()
		Combat.UpdateAntiSlapBox(character, humanoid)
	end))
	table.insert(Combat.AntiSlapConnections, RunService.Heartbeat:Connect(function()
		if not Combat.AntiSlapEnabled or not root.Parent then
			Combat.ClearAntiSlapBox()
			return
		end
		local now = os.clock()
		if now - Combat.LastAntiSlapCheckAt < Combat.AntiSlapCheckInterval then return end
		Combat.LastAntiSlapCheckAt = now
		Combat.UpdateAntiSlapBox(character, humanoid)
	end))
end

function Combat.SetAntiSlap(state, silent)
	Combat.AntiSlapEnabled = state == true
	if Combat.AntiSlapEnabled then
		Combat.AntiSlapWasRagdolled = false
		Combat.AntiSlapEnabledAt = os.clock()
		Combat.AntiSlapActiveUntil = 0
		Combat.HookAntiSlapCharacter()
		if not silent then createNotification("Anti-Ragdoll", "Anti-Ragdoll enabled.", "Success") end
	else
		Combat.ClearAntiSlapConnections()
		Combat.ClearAntiSlapBox()
		Combat.AntiSlapWasRagdolled = false
		Combat.AntiSlapActiveUntil = 0
		if not silent then createNotification("Anti-Ragdoll", "Anti-Ragdoll disabled.") end
	end
end

player.CharacterAdded:Connect(function()
	task.wait(0.35)
	if Combat.AntiSlapEnabled then Combat.HookAntiSlapCharacter() end
end)

--=========================================================================
-- ANTI
--=========================================================================
Anti.HideUnderMapEnabled = false
Anti.StaffEnabled = false
Anti.AntiAcidEnabled = false
Anti.AntiLavaEnabled = false
Anti.AntiAcidLavaEnabled = false
Anti.AntiAcidLavaParts = {}
Anti.AntiCubeOfDeathEnabled = false
Anti.RemoveZoneEffectEnabled = false
Anti.DeleteAllSeatsEnabled = false
Anti.ZoneCenterPushEnabled = false
Anti.ZoneCenterPushForce = 1
Anti.StaffConnections = {}
Anti.StaffKeywords = {
	"record", "recording", "rec", "clip", "proof", "evidence", "caught", "exposed", "screen record",
	"screenrec", "screenshot", "screen shot", "ss", "video", "vid", "obs", "shadowplay", "geforce",
	"nvidia", "stream", "streaming", "live", "staff", "admin", "mod", "moderator", "report", "reported",
	"ticket", "discord", "grava", "gravando", "prova", "print", "aufnahme", "beweis", "enregistrer",
	"preuve", "filmer", "registrare", "录制", "录像", "録画", "証拠"
}

function Anti.EnableAcidLava()
	local covers = {
		{ CFrame = CFrame.new(-113, 16, -625), Size = Vector3.new(155, 1, 155) },
		{ CFrame = CFrame.new(-304, -21, 379), Size = Vector3.new(190, 1, 190) }
	}
	Anti.AntiAcidLavaEnabled = true
	for index, cover in ipairs(covers) do
		local part = Anti.AntiAcidLavaParts[index]
		if not part or not part.Parent then
			part = Instance.new("Part")
			part.Name = "Part"
			part.Anchored = true
			part.Transparency = 1
			part.CanTouch = false
			part.CanQuery = false
			part.Material = Enum.Material.SmoothPlastic
			part.Parent = workspace
			Anti.AntiAcidLavaParts[index] = part
		end
		part.Size = cover.Size
		part.CFrame = cover.CFrame
		part.CanCollide = true
	end
	return #covers
end

function Anti.DisableAcidLava()
	Anti.AntiAcidLavaEnabled = false
	for _, part in ipairs(Anti.AntiAcidLavaParts) do
		if part and part.Parent then
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Transparency = 1
		end
	end
end

function Anti.SetAcidLava(state, silent)
	if state then
		local count = Anti.EnableAcidLava()
		if not silent then createNotification("Anti-Acid & Lava", "Enabled " .. tostring(count) .. " safety covers.", "Success") end
	else
		Anti.DisableAcidLava()
		if not silent then createNotification("Anti-Acid & Lava", "Disabled.") end
	end
end

function Anti.ClearStaffConnections()
	for _, connection in ipairs(Anti.StaffConnections) do connection:Disconnect() end
	Anti.StaffConnections = {}
end

function Anti.GetStaffKeyword(message)
	local lowerMessage = string.lower(tostring(message or ""))
	for _, keyword in ipairs(Anti.StaffKeywords) do
		if string.find(lowerMessage, string.lower(tostring(keyword)), 1, true) then return keyword end
	end
	return nil
end

function Anti.SafeKick(message)
	local environment = type(getgenv) == "function" and getgenv() or nil
	local movementState = environment and environment.SVC
	local previous = movementState and movementState.antiKick
	if movementState then movementState.antiKick = false end
	pcall(function() player:Kick(message) end)
	if movementState then
		task.delay(0.5, function()
			if movementState then movementState.antiKick = previous end
		end)
	end
end

function Anti.HandleStaffChat(speaker, message)
	if not Anti.StaffEnabled or speaker == player then return end
	local keyword = Anti.GetStaffKeyword(message)
	if not keyword then return end
	Anti.SafeKick("Anti-Staff: " .. (speaker and speaker.Name or "Unknown") .. ": " .. tostring(message) .. " [" .. tostring(keyword) .. "]")
end

function Anti.HookStaffPlayer(targetPlayer)
	if not targetPlayer or targetPlayer == player then return end
	table.insert(Anti.StaffConnections, targetPlayer.Chatted:Connect(function(message)
		Anti.HandleStaffChat(targetPlayer, message)
	end))
end

function Anti.SetStaffEnabled(state, silent)
	Anti.StaffEnabled = state == true
	Anti.ClearStaffConnections()
	if Anti.StaffEnabled then
		for _, targetPlayer in ipairs(Players:GetPlayers()) do Anti.HookStaffPlayer(targetPlayer) end
		table.insert(Anti.StaffConnections, Players.PlayerAdded:Connect(function(targetPlayer) Anti.HookStaffPlayer(targetPlayer) end))
		if not silent then createNotification("Anti-Staff", "Anti-Staff enabled.", "Success") end
	elseif not silent then
		createNotification("Anti-Staff", "Anti-Staff disabled.")
	end
end

local AntiVoteKick = { Enabled = false, Connections = {}, ClickThread = nil, LastTriggerAt = 0 }
local VOTE_KEYWORDS = { "votekick", "vote kick", "vote-kick", "!votekick", "votekicking", "votekicked", "kick vote" }

function AntiVoteKick.IsVoteMessage(message)
	local text = string.lower(tostring(message or ""))
	for _, keyword in ipairs(VOTE_KEYWORDS) do
		if string.find(text, keyword, 1, true) then return true end
	end
	return false
end

local function inVoteContainer(object)
	local current = object.Parent
	local depth = 0
	while current and depth < 4 do
		if string.find(string.lower(tostring(current.Name)), "vote") then return true end
		current = current.Parent
		depth += 1
	end
	return false
end

function AntiVoteKick.FindVoteButtons()
	local buttons = {}
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return buttons end
	for _, object in ipairs(playerGui:GetDescendants()) do
		if object:IsA("GuiButton") and object.Visible and object.AbsoluteSize.Magnitude > 0 then
			local text = string.lower(tostring(object.Text or ""))
			local name = string.lower(tostring(object.Name))
			local isVote = string.find(text, "vote") or string.find(name, "vote")
				or string.find(text, "yes") or string.find(name, "yes")
				or string.find(text, "accept") or string.find(name, "accept")
			if isVote and (inVoteContainer(object) or string.find(text, "vote") or string.find(name, "vote") or string.find(text, "yes")) then
				table.insert(buttons, object)
			end
		end
	end
	return buttons
end

function AntiVoteKick.Click(button)
	if not button or not button.Parent then return end
	local center = button.AbsolutePosition + (button.AbsoluteSize / 2)
	pcall(function()
		VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 0)
		task.wait(0.03)
		VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 0)
	end)
end

function AntiVoteKick.ClickLoop(duration)
	if AntiVoteKick.ClickThread then return end
	AntiVoteKick.ClickThread = task.spawn(function()
		local deadline = os.clock() + (duration or 14)
		while AntiVoteKick.Enabled and os.clock() < deadline do
			for _, button in ipairs(AntiVoteKick.FindVoteButtons()) do
				if not AntiVoteKick.Enabled then break end
				if button.Parent then
					AntiVoteKick.Click(button)
					task.wait(0.05)
				end
			end
			task.wait(0.25)
		end
		AntiVoteKick.ClickThread = nil
	end)
end

function AntiVoteKick.Trigger(source)
	local now = os.clock()
	if AntiVoteKick.ClickThread and now - AntiVoteKick.LastTriggerAt < 2 then return end
	AntiVoteKick.LastTriggerAt = now
	createNotification("Anti-VoteKick", "Votekick detected" .. (source and (" (" .. tostring(source) .. ")") or "") .. ". Voting.", "Warning")
	AntiVoteKick.ClickLoop(14)
end

function AntiVoteKick.HandleChat(speaker, message)
	if not AntiVoteKick.Enabled or speaker == player then return end
	if not AntiVoteKick.IsVoteMessage(message) then return end
	AntiVoteKick.Trigger(speaker and speaker.Name or "chat")
end

function AntiVoteKick.ClearConnections()
	for _, connection in ipairs(AntiVoteKick.Connections) do
		pcall(function() connection:Disconnect() end)
	end
	AntiVoteKick.Connections = {}
end

function AntiVoteKick.SetEnabled(state, silent)
	AntiVoteKick.Enabled = state == true
	AntiVoteKick.ClearConnections()
	if AntiVoteKick.Enabled then
		for _, targetPlayer in ipairs(Players:GetPlayers()) do
			if targetPlayer ~= player then
				table.insert(AntiVoteKick.Connections, targetPlayer.Chatted:Connect(function(message)
					AntiVoteKick.HandleChat(targetPlayer, message)
				end))
			end
		end
		table.insert(AntiVoteKick.Connections, Players.PlayerAdded:Connect(function(targetPlayer)
			if targetPlayer == player then return end
			table.insert(AntiVoteKick.Connections, targetPlayer.Chatted:Connect(function(message)
				AntiVoteKick.HandleChat(targetPlayer, message)
			end))
		end))
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		if playerGui then
			table.insert(AntiVoteKick.Connections, playerGui.DescendantAdded:Connect(function(object)
				if not AntiVoteKick.Enabled then return end
				if object:IsA("GuiButton") or object:IsA("ScreenGui") or object:IsA("Frame") then
					if string.find(string.lower(tostring(object.Name)), "vote") then
						AntiVoteKick.Trigger("gui")
					end
				end
			end))
		end
		if not silent then createNotification("Anti-VoteKick", "Anti-VoteKick enabled.", "Success") end
	elseif not silent then
		createNotification("Anti-VoteKick", "Anti-VoteKick disabled.")
	end
end

function Anti.GetLocalRoot()
	local _, root = Wait.ForCharacter(player, 5)
	return root
end

function Anti.GetGroundReturnCFrame(root)
	local platform = UnderMapPlatform
	local character = player.Character
	local returnX = root.Position.X
	local returnZ = root.Position.Z
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excludeInstances = {}
	if character then table.insert(excludeInstances, character) end
	if platform then table.insert(excludeInstances, platform) end
	params.FilterDescendantsInstances = excludeInstances
	local result = workspace:Raycast(Vector3.new(returnX, 320, returnZ), Vector3.new(0, -520, 0), params)
	if result and result.Position.Y > -80 and result.Position.Y < 260 then
		return CFrame.new(returnX, result.Position.Y + UNDER_MAP_OFFSET, returnZ)
	end
	return CFrame.new(returnX, 30 + UNDER_MAP_OFFSET, returnZ)
end

function Anti.SetHideUnderMap(state, silent)
	local root = Anti.GetLocalRoot()
	if not root then
		if not silent then createNotification("Hide under map", "Could not find your character.", "Error") end
		return
	end
	if state and movementSave then
		if not silent then createNotification("Hide under map", "Wait until the auto collect lock ends.", "Warning") end
		task.defer(function() if UI.ToggleRefs.HideUnderMap then UI.ToggleRefs.HideUnderMap.Set(false, false) end end)
		return
	end
	local targetCFrame = nil
	if state then
		local platform = ensureUnderMapPlatform()
		platform.CanCollide = true
		platform.CanTouch = false
		platform.CanQuery = false
		Anti.HideUnderMapEnabled = true
		targetCFrame = CFrame.new(root.Position.X, platform.Position.Y + (platform.Size.Y * 0.5) + UNDER_MAP_OFFSET, root.Position.Z)
		if not silent then createNotification("Hide under map", "Moved under the map.", "Success") end
	else
		local platform = UnderMapPlatform
		Anti.HideUnderMapEnabled = false
		targetCFrame = Anti.GetGroundReturnCFrame(root)
		if not silent then createNotification("Hide under map", "Moved back above ground.", "Info") end
		if platform and platform.Parent then
			platform.CanCollide = false
			platform.CanTouch = false
			platform.CanQuery = false
		end
	end
	Teleport.MoveRoot(root, targetCFrame)
end

task.spawn(function()
	while true do
		if Anti.AntiAcidEnabled then
			local whitelist = {
				Colliders = true, Effects = true, IgnoreList = true, InteractableEvents = true, Items = true,
				Map = true, MapBounds = true, ["Rubbled Remains"] = true, Shipments = true, Lobby = true,
				Halloween = true, SoundRegions = true, Part = true
			}
			for _, object in ipairs(workspace:GetChildren()) do
				if object:IsA("Folder") and not whitelist[object.Name] and object ~= Combat.AntiSlapBoxFolder then
					for _, child in ipairs(object:GetChildren()) do child:Destroy() end
					object:Destroy()
				end
			end
		end
		task.wait(0.5)
	end
end)

function Anti.SetAntiAcid(state, silent)
	Anti.AntiAcidEnabled = state == true
	if not silent then
		createNotification("Anti Acid", Anti.AntiAcidEnabled and "Anti Acid enabled." or "Anti Acid disabled.", "Info")
	end
end

task.spawn(function()
	while true do
		if Anti.AntiLavaEnabled then
			local map = workspace:FindFirstChild("Map")
			local pool = map or workspace
			for _, object in ipairs(pool:GetDescendants()) do
				if object:IsA("BasePart") and object.Name == "Lava" then object:Destroy() end
			end
		end
		task.wait(0.8)
	end
end)

function Anti.SetAntiLava(state, silent)
	Anti.AntiLavaEnabled = state == true
	if not silent then
		createNotification("Anti Lava", Anti.AntiLavaEnabled and "Anti Lava enabled." or "Anti Lava disabled.", "Info")
	end
end

task.spawn(function()
	while true do
		if Anti.AntiCubeOfDeathEnabled then
			local rubble = workspace:FindFirstChild("Rubbled Remains")
			if rubble then
				for _, object in ipairs(rubble:GetDescendants()) do
					if object.Name == "Cube of Death" or object.Name == "Death" then object:Destroy() end
				end
			end
		end
		task.wait(0.5)
	end
end)

function Anti.SetAntiCubeOfDeath(state, silent)
	Anti.AntiCubeOfDeathEnabled = state == true
	if not silent then
		createNotification("Anti Cube of Death", Anti.AntiCubeOfDeathEnabled and "Enabled." or "Disabled.", "Info")
	end
end

task.spawn(function()
	while true do
		if Anti.RemoveZoneEffectEnabled then
			for _, object in ipairs(workspace:GetDescendants()) do
				if object.Name == "ZoneEffects" then object:Destroy() end
			end
		end
		task.wait(2)
	end
end)

function Anti.SetRemoveZoneEffect(state, silent)
	Anti.RemoveZoneEffectEnabled = state == true
	if not silent then
		createNotification("Remove Zone Effect", Anti.RemoveZoneEffectEnabled and "Enabled." or "Disabled.", "Info")
	end
end

task.spawn(function()
	while true do
		if Anti.DeleteAllSeatsEnabled then
			for _, object in ipairs(workspace:GetDescendants()) do
				if object:IsA("Seat") or object:IsA("VehicleSeat") then object:Destroy() end
			end
		end
		task.wait(3)
	end
end)

function Anti.SetDeleteAllSeats(state, silent)
	Anti.DeleteAllSeatsEnabled = state == true
	if not silent then
		createNotification("Delete All Seats", Anti.DeleteAllSeatsEnabled and "Enabled." or "Disabled.", "Info")
	end
end

local zoneCenterPushConnection = nil
local zoneCenterPushElapsed = 0
local zoneCenterPushWasPushing = false
local zoneCenterPushLastWarning = 0
local ZONE_PUSH_CHECK_INTERVAL = 0.15
local ZONE_PUSH_MAX_SPEED = 70

local function zoneCenterPushGetZone()
	local zone = workspace:FindFirstChild("Zone1", true)
	return zone and zone:IsA("BasePart") and zone or nil
end

local function zoneCenterPushStopLoop()
	if zoneCenterPushConnection then
		zoneCenterPushConnection:Disconnect()
		zoneCenterPushConnection = nil
	end
	zoneCenterPushElapsed = 0
	zoneCenterPushWasPushing = false
end

local function zoneCenterPushStartLoop()
	zoneCenterPushStopLoop()
	zoneCenterPushConnection = RunService.Heartbeat:Connect(function(dt)
		if not Anti.ZoneCenterPushEnabled then return end
		zoneCenterPushElapsed += dt
		if zoneCenterPushElapsed < ZONE_PUSH_CHECK_INTERVAL then return end
		zoneCenterPushElapsed = 0
		local zone = zoneCenterPushGetZone()
		if not zone then
			if os.clock() - zoneCenterPushLastWarning > 3 then
				zoneCenterPushLastWarning = os.clock()
				createNotification("Zone Center Push", "Zone1 wasn't found in Workspace.")
			end
			return
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root or humanoid.Health <= 0 then return end
		if character:GetAttribute("inZone") == true then
			local offset = zone.Position - root.Position
			local direction = Vector3.new(offset.X, 0, offset.Z)
			if direction.Magnitude >= 0.1 then
				direction = direction.Unit
				local speed = math.min(Anti.ZoneCenterPushForce * 0.5, ZONE_PUSH_MAX_SPEED)
				local velocity = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = Vector3.new(direction.X * speed, velocity.Y, direction.Z * speed)
			end
			if not zoneCenterPushWasPushing then
				createNotification("Zone Center Push", "Pushing toward Zone1's center.")
			end
			zoneCenterPushWasPushing = true
		else
			if zoneCenterPushWasPushing then createNotification("Zone Center Push", "Outside the zone. Push stopped.") end
			zoneCenterPushWasPushing = false
		end
	end)
end

function Anti.SetZoneCenterPush(state, silent)
	Anti.ZoneCenterPushEnabled = state == true
	if Anti.ZoneCenterPushEnabled then
		if not zoneCenterPushGetZone() then
			Anti.ZoneCenterPushEnabled = false
			createNotification("Zone Center Push", "Couldn't find Zone1 in Workspace.")
			if UI.ToggleRefs.ZoneCenterPush then UI.ToggleRefs.ZoneCenterPush.Set(false, false) end
			return
		end
		zoneCenterPushStartLoop()
		if not silent then createNotification("Zone Center Push", "Enabled.", "Success") end
	else
		zoneCenterPushStopLoop()
		if not silent then createNotification("Zone Center Push", "Disabled.") end
	end
end

function Anti.SetZoneCenterPushForce(value)
	Anti.ZoneCenterPushForce = tonumber(value) or 1
end

player.CharacterAdded:Connect(function()
	task.wait(1)
	if Anti.ZoneCenterPushEnabled then zoneCenterPushStartLoop() end
end)

--=========================================================================
-- ESP
--=========================================================================
local ESP = { Enabled = false, Connections = {}, Folder = nil, Rows = {}, Interval = 0.9, Elapsed = 0 }
local ESP_GREEN = Color3.fromRGB(57, 255, 20)

local function ensureGuiFolder(folder, name)
	if folder and folder.Parent then return folder end
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
	local newFolder = Instance.new("Folder")
	newFolder.Name = name or "Part"
	newFolder.Parent = playerGui or game:GetService("CoreGui")
	return newFolder
end

function ESP.EnsureFolder() return ensureGuiFolder(ESP.Folder, "Part") end

function ESP.GetStat(targetPlayer, statNames)
	local leaderstats = targetPlayer:FindFirstChild("leaderstats")
	if leaderstats then
		for _, statName in ipairs(statNames) do
			local stat = leaderstats:FindFirstChild(statName)
			if stat and stat:IsA("ValueBase") then return stat.Value end
		end
	end
	for _, statName in ipairs(statNames) do
		local attribute = targetPlayer:GetAttribute(statName)
		if attribute ~= nil then return attribute end
	end
	return "?"
end

function ESP.Remove(targetPlayer)
	local row = ESP.Rows[targetPlayer]
	if not row then return end
	if row.Highlight then row.Highlight:Destroy() end
	if row.Billboard then row.Billboard:Destroy() end
	ESP.Rows[targetPlayer] = nil
end

function ESP.Create(targetPlayer, head, character)
	local folder = ESP.EnsureFolder()
	local row = {}
	row.Highlight = Instance.new("Highlight")
	row.Highlight.FillColor = ESP_GREEN
	row.Highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
	row.Highlight.FillTransparency = 0.8
	row.Highlight.OutlineTransparency = 0
	row.Highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	row.Highlight.Parent = character
	row.Billboard = Instance.new("BillboardGui")
	row.Billboard.Size = UDim2.fromOffset(240, 76)
	row.Billboard.StudsOffset = Vector3.new(0, 5, 0)
	row.Billboard.AlwaysOnTop = true
	row.Billboard.MaxDistance = 10000
	row.Billboard.Adornee = head
	row.Billboard.Parent = folder
	row.Label = Instance.new("TextLabel")
	row.Label.Size = UDim2.fromScale(1, 1)
	row.Label.BackgroundTransparency = 1
	row.Label.TextColor3 = ESP_GREEN
	row.Label.TextStrokeTransparency = 0.2
	row.Label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	row.Label.Font = Enum.Font.GothamBold
	row.Label.TextSize = 20
	row.Label.TextWrapped = true
	row.Label.RichText = true
	row.Label.Parent = row.Billboard
	ESP.Rows[targetPlayer] = row
	return row
end

function ESP.Refresh()
	if not ESP.Enabled then return end
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		if targetPlayer ~= player then
			local character = targetPlayer.Character
			local head = character and character:FindFirstChild("Head")
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if head and humanoid and humanoid.Health > 0 then
				local row = ESP.Rows[targetPlayer]
				if not row or not row.Billboard.Parent or row.Billboard.Adornee ~= head then
					ESP.Remove(targetPlayer)
					row = ESP.Create(targetPlayer, head, character)
				end
				if row then
					row.Label.Text = targetPlayer.Name
						.. '\n<font color="rgb(255,255,255)">HP ' .. tostring(math.floor(humanoid.Health))
						.. " / " .. tostring(math.floor(humanoid.MaxHealth)) .. "</font>"
						.. '\n<font color="rgb(160,255,120)">STR ' .. tostring(ESP.GetStat(targetPlayer, { "Power", "Strength", "Slaps" })) .. "</font>"
				end
			else
				ESP.Remove(targetPlayer)
			end
		end
	end
	for targetPlayer in pairs(ESP.Rows) do
		if not targetPlayer.Parent or not targetPlayer.Character then ESP.Remove(targetPlayer) end
	end
end

function ESP.ClearConnections()
	for _, connection in ipairs(ESP.Connections) do connection:Disconnect() end
	ESP.Connections = {}
end

function ESP.Enable()
	if ESP.Enabled then return end
	ESP.Enabled = true
	ESP.EnsureFolder()
	ESP.Refresh()
	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		table.insert(ESP.Connections, targetPlayer.CharacterAdded:Connect(function()
			task.wait(0.5)
			if ESP.Enabled then ESP.Refresh() end
		end))
	end
	table.insert(ESP.Connections, Players.PlayerAdded:Connect(function(targetPlayer)
		table.insert(ESP.Connections, targetPlayer.CharacterAdded:Connect(function()
			task.wait(0.5)
			if ESP.Enabled then ESP.Refresh() end
		end))
	end))
	table.insert(ESP.Connections, Players.PlayerRemoving:Connect(function(targetPlayer) ESP.Remove(targetPlayer) end))
	ESP.Elapsed = 0
	table.insert(ESP.Connections, RunService.Heartbeat:Connect(function(dt)
		ESP.Elapsed += dt
		if ESP.Elapsed < ESP.Interval then return end
		ESP.Elapsed = 0
		ESP.Refresh()
	end))
end

function ESP.Disable()
	ESP.Enabled = false
	ESP.ClearConnections()
	for targetPlayer in pairs(ESP.Rows) do ESP.Remove(targetPlayer) end
	if ESP.Folder then
		for _, item in ipairs(ESP.Folder:GetChildren()) do item:Destroy() end
	end
end

function UI.SetPlayerStatsESP(state, silent)
	if state then
		ESP.Enable()
		if not silent then createNotification("ESP", "Player ESP enabled.", "Success") end
	else
		ESP.Disable()
		if not silent then createNotification("ESP", "Player ESP disabled.") end
	end
end

local ItemESP = { Enabled = false, Folder = nil, Rows = {}, Thread = nil, RefreshDelay = 3, MaxDistance = 700, KnownNameLookup = {} }
for _, itemName in ipairs(itemNames) do ItemESP.KnownNameLookup[normalizeName(itemName)] = itemName end

function ItemESP.GetKnownName(object)
	if not object or not (object:IsA("Model") or object:IsA("Tool") or object:IsA("BasePart")) then return nil end
	return ItemESP.KnownNameLookup[normalizeName(getItemDisplayName(object))]
end

function ItemESP.ClearObject(object)
	local row = ItemESP.Rows[object]
	if not row then return end
	if row.Highlight then row.Highlight:Destroy() end
	if row.Billboard then row.Billboard:Destroy() end
	ItemESP.Rows[object] = nil
end

function ItemESP.Clear()
	for object in pairs(ItemESP.Rows) do ItemESP.ClearObject(object) end
	if ItemESP.Folder then
		ItemESP.Folder:Destroy()
		ItemESP.Folder = nil
	end
end

function ItemESP.Refresh()
	if not ItemESP.Enabled then return end
	ItemESP.Folder = ensureGuiFolder(ItemESP.Folder, "Part")
	local seen = {}
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local origin = root and root.Position or nil
	for _, object in ipairs(getFullCollectibleSearchPool()) do
		local itemName = ItemESP.GetKnownName(object)
		if itemName then
			local part = getLiveItemPart(object)
			if part and (not origin or (part.Position - origin).Magnitude <= ItemESP.MaxDistance) then
				seen[object] = true
				local row = ItemESP.Rows[object]
				if not row or not row.Billboard.Parent then
					ItemESP.ClearObject(object)
					row = {}
					ItemESP.Rows[object] = row
					row.Highlight = Instance.new("Highlight")
					row.Highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
					row.Highlight.FillColor = ESP_GREEN
					row.Highlight.OutlineColor = ESP_GREEN
					row.Highlight.FillTransparency = 0.8
					row.Highlight.OutlineTransparency = 0
					row.Highlight.Parent = ItemESP.Folder
					row.Billboard = Instance.new("BillboardGui")
					row.Billboard.Size = UDim2.fromOffset(200, 30)
					row.Billboard.StudsOffset = Vector3.new(0, 3, 0)
					row.Billboard.AlwaysOnTop = true
					row.Billboard.MaxDistance = ItemESP.MaxDistance
					row.Billboard.Parent = ItemESP.Folder
					row.Label = Instance.new("TextLabel")
					row.Label.Size = UDim2.fromScale(1, 1)
					row.Label.BackgroundTransparency = 1
					row.Label.Font = Enum.Font.GothamBold
					row.Label.TextSize = 16
					row.Label.TextColor3 = ESP_GREEN
					row.Label.TextStrokeTransparency = 0.15
					row.Label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
					row.Label.Text = itemName
					row.Label.Parent = row.Billboard
				end
				row.Highlight.Adornee = object
				row.Billboard.Adornee = part
			end
		end
	end
	for object in pairs(ItemESP.Rows) do
		if not seen[object] then ItemESP.ClearObject(object) end
	end
end

function ItemESP.Start()
	if ItemESP.Thread then return end
	ItemESP.Thread = task.spawn(function()
		while ItemESP.Enabled do
			ItemESP.Refresh()
			task.wait(ItemESP.RefreshDelay)
		end
		ItemESP.Thread = nil
	end)
end

function ItemESP.SetEnabled(state)
	ItemESP.Enabled = state == true
	if ItemESP.Enabled then
		ItemESP.Start()
		ItemESP.Refresh()
	else
		ItemESP.Clear()
	end
end

function UI.SetItemESP(state, silent)
	ItemESP.SetEnabled(state == true)
	if not silent then
		createNotification("Item ESP", state and "Item ESP enabled." or "Item ESP disabled.", "Info")
	end
end

--=========================================================================
-- AUTO REJOIN / INFINITE JUMP / INSTANT LAND
--=========================================================================
function UI.DisconnectAutoRejoin()
	for _, connection in ipairs(UI.AutoRejoinConnections) do
		if connection then pcall(function() connection:Disconnect() end) end
	end
	table.clear(UI.AutoRejoinConnections)
end

function UI.FetchAutoRejoinServers(placeId, cursor)
	local url = "https://games.roblox.com/v1/games/" .. tostring(placeId) .. "/servers/Public?sortOrder=Desc&limit=100"
	if type(cursor) == "string" and cursor ~= "" then
		local encodedCursor = cursor
		pcall(function() encodedCursor = HttpService:UrlEncode(cursor) end)
		url = url .. "&cursor=" .. tostring(encodedCursor)
	end
	local body = nil
	local ok, result = pcall(function() return game:HttpGet(url) end)
	if ok and type(result) == "string" and result ~= "" then
		body = result
	else
		local requestFunction = nil
		if type(syn) == "table" and type(syn.request) == "function" then
			requestFunction = syn.request
		elseif type(http) == "table" and type(http.request) == "function" then
			requestFunction = http.request
		elseif type(http_request) == "function" then
			requestFunction = http_request
		elseif type(request) == "function" then
			requestFunction = request
		end
		if type(requestFunction) == "function" then
			local requestOk, response = pcall(function()
				return requestFunction({ Url = url, Method = "GET" })
			end)
			if requestOk and type(response) == "table" then body = response.Body or response.body end
		end
	end
	if type(body) ~= "string" or body == "" then return nil end
	local decodeOk, decoded = pcall(function() return HttpService:JSONDecode(body) end)
	if decodeOk and type(decoded) == "table" then return decoded end
	return nil
end

function UI.GetHighestPlayerAutoRejoinServer(placeId)
	local bestServerId = nil
	local bestPlaying = -1
	local bestMaxPlayers = 0
	local cursor = nil
	for _ = 1, 4 do
		local decoded = UI.FetchAutoRejoinServers(placeId, cursor)
		if type(decoded) ~= "table" then break end
		for _, server in ipairs(decoded.data or {}) do
			local serverId = tostring(server.id or "")
			local playing = tonumber(server.playing) or 0
			local maxPlayers = tonumber(server.maxPlayers) or 0
			if serverId ~= "" and serverId ~= game.JobId and playing < 30
				and (maxPlayers <= 0 or playing < maxPlayers) and playing > bestPlaying then
				bestServerId = serverId
				bestPlaying = playing
				bestMaxPlayers = maxPlayers
			end
		end
		if bestServerId then break end
		cursor = decoded.nextPageCursor
		if type(cursor) ~= "string" or cursor == "" then break end
	end
	return bestServerId, bestPlaying, bestMaxPlayers
end

function UI.TeleportAutoRejoin(reason)
	if UI.AutoRejoinBusy then return end
	UI.AutoRejoinBusy = true
	createNotification("Auto Rejoin", "Finding fullest server after " .. tostring(reason) .. ".", "Info")
	task.spawn(function()
		local ok, err = pcall(function()
			local placeId = tonumber(UI.AutoRejoinPlaceId) or game.PlaceId
			local serverId, playing, maxPlayers = UI.GetHighestPlayerAutoRejoinServer(placeId)
			local joinedServer = false
			if serverId then
				createNotification("Auto Rejoin", "Joining fullest server (" .. tostring(playing) .. "/" .. tostring(maxPlayers) .. ").", "Info")
				joinedServer = pcall(function()
					Services.TeleportService:TeleportToPlaceInstance(placeId, serverId, player)
				end)
			end
			if not joinedServer then
				createNotification("Auto Rejoin", "Joining place " .. tostring(placeId) .. ".", "Info")
				pcall(function() Services.TeleportService:Teleport(placeId, player) end)
			end
			task.wait(3)
		end)
		UI.AutoRejoinBusy = false
		if not ok then warn("[SVCLUTCHER HUB] auto rejoin: " .. tostring(err)) end
	end)
end

function UI.HookAutoRejoinCharacter(character)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end
	table.insert(UI.AutoRejoinConnections, humanoid.Died:Connect(function()
		if UI.AutoRejoinEnabled then UI.TeleportAutoRejoin("death") end
	end))
end

function UI.SetAutoRejoin(state, silent)
	UI.AutoRejoinEnabled = state == true
	UI.DisconnectAutoRejoin()
	if UI.AutoRejoinEnabled then
		UI.AutoRejoinBusy = false
		UI.HookAutoRejoinCharacter(player.Character)
		table.insert(UI.AutoRejoinConnections, player.CharacterAdded:Connect(function(character)
			task.wait(0.3)
			if UI.AutoRejoinEnabled then UI.HookAutoRejoinCharacter(character) end
		end))
		pcall(function()
			table.insert(UI.AutoRejoinConnections, Services.GuiService.ErrorMessageChanged:Connect(function()
				if UI.AutoRejoinEnabled then UI.TeleportAutoRejoin("disconnect") end
			end))
		end)
		if not silent then createNotification("Auto Rejoin", "Auto rejoin enabled.", "Success") end
	else
		UI.AutoRejoinBusy = false
		if not silent then createNotification("Auto Rejoin", "Auto rejoin disabled.") end
	end
end

function UI.DoInfiniteJump()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then return end
	pcall(function()
		humanoid.Jump = true
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	end)
end

function UI.SetInfiniteJump(state, silent)
	UI.InfiniteJumpEnabled = state == true
	if UI.InfiniteJumpEnabled then
		if not UI.InfiniteJumpConnection then
			UI.InfiniteJumpConnection = UserInputService.JumpRequest:Connect(function()
				if UI.InfiniteJumpEnabled then UI.DoInfiniteJump() end
			end)
		end
		if not silent then createNotification("Infinite Jump", "Infinite Jump enabled.", "Success") end
	else
		if UI.InfiniteJumpConnection then
			UI.InfiniteJumpConnection:Disconnect()
			UI.InfiniteJumpConnection = nil
		end
		if not silent then createNotification("Infinite Jump", "Infinite Jump disabled.") end
	end
end

local instantLandTeleportCount = 0
local instantLandLastTransparency = 1
local instantLandCanCount = false

local function instantLandGround(position)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character }
	local result = workspace:Raycast(position + Vector3.new(0, 40, 0), Vector3.new(0, -500, 0), params)
	return result and (result.Position + Vector3.new(0, 3, 0)) or (position + Vector3.new(0, 3, 0))
end

local function instantLandNow()
	if instantLandTeleportCount >= 1 then return end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local crystal = workspace:FindFirstChild("CrystalBlue", true)
	if not root or not crystal then return end
	root.CFrame = CFrame.new(instantLandGround(crystal.Position), root.Position + root.CFrame.LookVector)
	root.AssemblyLinearVelocity = Vector3.zero
	instantLandTeleportCount += 1
	instantLandCanCount = false
	UI.InstantLandEnabled = false
	if UI.ToggleRefs.InstantLand then UI.ToggleRefs.InstantLand.Set(false, false) end
end

function UI.SetInstantLand(state, silent)
	UI.InstantLandEnabled = state == true
	if UI.InstantLandEnabled then
		instantLandTeleportCount = 0
		instantLandCanCount = false
		instantLandLastTransparency = 1
		if not silent then createNotification("Instant Landing", "Instant Landing enabled.", "Success") end
	elseif not silent then
		createNotification("Instant Landing", "Instant Landing disabled.")
	end
end

task.spawn(function()
	while true do
		if not UI.InstantLandEnabled then
			instantLandLastTransparency = 1
			task.wait(0.2)
			continue
		end
		local character = player.Character
		if instantLandTeleportCount < 1 and character then
			local head = character:FindFirstChild("Head")
			if head then
				local transparency = head.Transparency
				if transparency == 1 then instantLandCanCount = true end
				if transparency == 0 and instantLandLastTransparency ~= 0 and instantLandCanCount then instantLandNow() end
				instantLandLastTransparency = transparency
			else
				instantLandLastTransparency = 1
			end
		else
			instantLandLastTransparency = 1
		end
		task.wait(0.1)
	end
end)

player.CharacterAdded:Connect(function()
	instantLandTeleportCount = 0
	instantLandLastTransparency = 1
	instantLandCanCount = false
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 20)
	local busJumping = remotes and remotes:WaitForChild("BusJumping", 20)
	if busJumping then
		busJumping.OnClientEvent:Connect(function()
			if UI.InstantLandEnabled then instantLandNow() end
		end)
	end
end)

--=========================================================================
-- EARLY BUS JUMP
--=========================================================================
function UI.FireEarlyBusJump()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("BusJumping")
	if not remote or not remote:IsA("RemoteEvent") then return false end
	local ok = pcall(function() remote:FireServer(true) end)
	if not ok then return false end
	UI.JumpBusExitSent = true
	UI.LastAutoEarlyBusJumpAt = os.clock()
	local earlyUnlockAt = os.clock() + 10
	Items.EarlyBusFBlockActive = true
	Teleport.BlockFUntil = math.max(Teleport.BlockFUntil or 0, earlyUnlockAt)
	Teleport.RefreshPickupLock()
	task.delay(math.max(0.05, earlyUnlockAt - os.clock()), function()
		if Teleport.BlockFUntil <= earlyUnlockAt + 0.02 then
			Items.EarlyBusFBlockActive = false
			Teleport.RefreshPickupLock()
		end
	end)
	return true
end

function UI.RefreshJumpBusTimerWindow()
	local timerNumber = Main.FindSlapRoyaleTimer()
	local now = os.clock()
	if timerNumber then
		UI.JumpBusTimerSeen = true
		if timerNumber <= 5 or (UI.LastSlapRoyaleTimerNumber and UI.LastSlapRoyaleTimerNumber > 0 and timerNumber <= 0) then
			UI.LastSlapRoyaleTimerZeroAt = now
		end
		UI.LastSlapRoyaleTimerNumber = timerNumber
	elseif UI.LastSlapRoyaleTimerNumber and UI.LastSlapRoyaleTimerNumber <= 5 then
		UI.LastSlapRoyaleTimerZeroAt = now
		UI.LastSlapRoyaleTimerNumber = nil
	else
		UI.LastSlapRoyaleTimerNumber = nil
	end
end

function UI.IsJumpBusDetectionActive()
	UI.RefreshJumpBusTimerWindow()
	if UI.JumpBusExitSent then return true end
	if UI.JumpBusSearchActive ~= true then return false end
	local now = os.clock()
	if now - (UI.LastSlapRoyaleTimerZeroAt or -math.huge) <= 7 then return true end
	return not UI.JumpBusTimerSeen and now - (UI.JumpBusSearchStartedAt or 0) <= 12
end

function UI.IsPointNearObjectBounds(point, object)
	if object:IsA("BasePart") then
		local localPoint = object.CFrame:PointToObjectSpace(point)
		local halfSize = (object.Size * 0.5) + Vector3.new(14, 14, 14)
		return math.abs(localPoint.X) <= halfSize.X and math.abs(localPoint.Y) <= halfSize.Y and math.abs(localPoint.Z) <= halfSize.Z
	end
	if object:IsA("Model") then
		local ok, cframe, size = pcall(function() return object:GetBoundingBox() end)
		if ok then
			local localPoint = cframe:PointToObjectSpace(point)
			local halfSize = (size * 0.5) + Vector3.new(18, 18, 18)
			return math.abs(localPoint.X) <= halfSize.X and math.abs(localPoint.Y) <= halfSize.Y and math.abs(localPoint.Z) <= halfSize.Z
		end
	end
	return false
end

function UI.GetBusCandidates(rootPosition)
	if os.clock() - (UI.LastBusSearchAt or 0) < 0.65 then return UI.BusSearchCache or {} end
	local results = {}
	if UI.IsJumpBusDetectionActive() and rootPosition then
		local seen = {}
		local ok, nearbyParts = pcall(function()
			return workspace:GetPartBoundsInBox(CFrame.new(rootPosition), Vector3.new(180, 130, 180))
		end)
		if ok then
			for _, part in ipairs(nearbyParts) do
				local candidate = Teleport.GetBusCandidateFromObject(part)
				if candidate and not seen[candidate] then
					seen[candidate] = true
					table.insert(results, candidate)
				end
			end
		end
	end
	UI.BusSearchCache = results
	UI.LastBusSearchAt = os.clock()
	return results
end

function UI.IsLocalPlayerInBus()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return false end
	if UI.JumpBusTrackedObject and UI.JumpBusTrackedObject.Parent then
		if UI.IsPointNearObjectBounds(root.Position, UI.JumpBusTrackedObject) then return true end
		if UI.JumpBusExitSent then return false end
	end
	for _, busObject in ipairs(UI.GetBusCandidates(root.Position)) do
		if busObject.Parent and UI.IsPointNearObjectBounds(root.Position, busObject) then
			UI.JumpBusTrackedObject = busObject
			return true
		end
	end
	return false
end

function UI.RunAutoEarlyBusJump()
	if UI.AutoEarlyBusJumpThread then return end
	UI.JumpBusSearchActive = true
	UI.JumpBusExitSent = false
	UI.JumpBusTrackedObject = nil
	UI.JumpBusSearchStartedAt = os.clock()
	UI.JumpBusTimerSeen = false
	UI.LastSlapRoyaleTimerNumber = nil
	UI.LastSlapRoyaleTimerZeroAt = -math.huge
	UI.BusSearchCache = {}
	UI.LastBusSearchAt = 0
	UI.AutoEarlyBusJumpThread = task.spawn(function()
		while UI.AutoEarlyBusJumpEnabled do
			local inBus = UI.IsLocalPlayerInBus()
			if inBus and not UI.AutoEarlyBusJumpFiredInBus and os.clock() - (UI.LastAutoEarlyBusJumpAt or 0) >= 1 then
				if UI.FireEarlyBusJump() then UI.AutoEarlyBusJumpFiredInBus = true end
			elseif not inBus and not UI.JumpBusExitSent then
				UI.AutoEarlyBusJumpFiredInBus = false
			end
			task.wait(0.15)
		end
		UI.AutoEarlyBusJumpThread = nil
		UI.AutoEarlyBusJumpFiredInBus = false
		UI.JumpBusSearchActive = false
		UI.JumpBusTimerSeen = false
	end)
end

function UI.SetAutoEarlyBusJump(state, silent)
	UI.AutoEarlyBusJumpEnabled = state == true
	if UI.AutoEarlyBusJumpEnabled then
		UI.JumpBusSearchActive = true
		UI.JumpBusExitSent = false
		UI.JumpBusTrackedObject = nil
		UI.AutoEarlyBusJumpFiredInBus = false
		UI.JumpBusSearchStartedAt = os.clock()
		UI.JumpBusTimerSeen = false
		UI.LastSlapRoyaleTimerNumber = nil
		UI.LastSlapRoyaleTimerZeroAt = -math.huge
		UI.BusSearchCache = {}
		UI.LastBusSearchAt = 0
		UI.RunAutoEarlyBusJump()
		if not silent then createNotification("Early Bus Jump", "Auto bus jump enabled.", "Success") end
	else
		UI.JumpBusSearchActive = false
		UI.JumpBusExitSent = false
		UI.JumpBusTrackedObject = nil
		UI.AutoEarlyBusJumpFiredInBus = false
		UI.JumpBusTimerSeen = false
		if not silent then createNotification("Early Bus Jump", "Auto bus jump disabled.") end
	end
end

--=========================================================================
-- HIDE USERNAME
--=========================================================================
local hideUsernameOriginalTexts = {}
local hideUsernameConnections = {}
local hideUsernameLoopRunning = false

local function hideUsernameReplace(instance)
	if not UI.HideUsernameEnabled or not (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")) then return end
	local success, currentText = pcall(function() return instance.Text end)
	if not success or type(currentText) ~= "string" or not string.find(currentText, player.Name, 1, true) then return end
	if hideUsernameOriginalTexts[instance] == nil then hideUsernameOriginalTexts[instance] = currentText end
	pcall(function() instance.Text = string.gsub(currentText, player.Name, "...") end)
end

local function hideUsernameScan(container)
	local success, descendants = pcall(function() return container:GetDescendants() end)
	if success then
		for _, instance in ipairs(descendants) do hideUsernameReplace(instance) end
	end
end

function UI.SetHideUsername(state, silent)
	UI.HideUsernameEnabled = state == true
	if UI.HideUsernameEnabled then
		if not hideUsernameLoopRunning then
			hideUsernameLoopRunning = true
			local playerGui = player:WaitForChild("PlayerGui")
			local coreGui = game:GetService("CoreGui")
			for _, container in ipairs({ playerGui, coreGui }) do
				if not hideUsernameConnections[container] then
					local success, connection = pcall(function()
						return container.DescendantAdded:Connect(function(instance)
							task.defer(function() hideUsernameReplace(instance) end)
						end)
					end)
					if success then hideUsernameConnections[container] = connection end
				end
			end
			task.spawn(function()
				while UI.HideUsernameEnabled do
					hideUsernameScan(playerGui)
					hideUsernameScan(coreGui)
					task.wait(0.15)
				end
				hideUsernameLoopRunning = false
			end)
		end
		if not silent then createNotification("Hide Username", "Hide Username enabled.", "Success") end
	else
		hideUsernameLoopRunning = false
		for container, connection in pairs(hideUsernameConnections) do
			connection:Disconnect()
			hideUsernameConnections[container] = nil
		end
		for instance, originalText in pairs(hideUsernameOriginalTexts) do
			if instance and instance.Parent then
				pcall(function() instance.Text = originalText end)
			end
		end
		table.clear(hideUsernameOriginalTexts)
		if not silent then createNotification("Hide Username", "Hide Username disabled.") end
	end
end

--=========================================================================
-- AUTO GOTO CRATE
--=========================================================================
local autoGotoCrateRunning = false

function Items.SetAutoGotoCrate(state, silent)
	Items.AutoGotoCrateEnabled = state == true
	if not Items.AutoGotoCrateEnabled then
		if not silent then createNotification("Auto goto crate", "Disabled.") end
		return
	end
	local shipments = workspace:FindFirstChild("Shipments")
	local cratesFolder = shipments and shipments:FindFirstChild("Crates")
	if not cratesFolder then
		Items.AutoGotoCrateEnabled = false
		createNotification("Auto goto crate", "Shipments.Crates not found.")
		if UI.ToggleRefs.AutoGotoCrate then UI.ToggleRefs.AutoGotoCrate.Set(false, false) end
		return
	end
	if not autoGotoCrateRunning then
		autoGotoCrateRunning = true
		task.spawn(function()
			local targetCrate = nil
			while Items.AutoGotoCrateEnabled and cratesFolder.Parent do
				if not targetCrate or not targetCrate.Parent or Items.IsCrateUsedUp(targetCrate) then
					local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
					local closest, closestDistance = nil, math.huge
					for _, crate in ipairs(cratesFolder:GetChildren()) do
						if crate.Name == "Crate" then
							local part = Items.GetCratePart(crate)
							if part and root then
								local distance = (root.Position - part.Position).Magnitude
								if distance < closestDistance then
									closestDistance = distance
									closest = crate
								end
							end
						end
					end
					targetCrate = closest
					local part = targetCrate and Items.GetCratePart(targetCrate)
					if root and part then
						root.CFrame = CFrame.new(part.Position + Vector3.new(0, 10, 0))
						root.AssemblyLinearVelocity = Vector3.zero
					end
				end
				task.wait(0.15)
			end
			autoGotoCrateRunning = false
		end)
	end
	if not silent then createNotification("Auto goto crate", "Enabled.", "Success") end
end

task.spawn(function()
	while true do
		if UI.SpeedBoostEnabled then
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid and root then
				local direction = humanoid.MoveDirection
				if direction.Magnitude > 0 then root.CFrame = root.CFrame + (direction * 0.5) end
			end
		end
		task.wait(0.12)
	end
end)

--=========================================================================
-- WINDOW
--=========================================================================
pcall(function()
	WindUI:AddTheme({ Name = "Matrix", Toggle = "#33C759", Accent = "#00FF41", Outline = "#33FF66", Text = "#E0FFE8", PlaceholderText = "#66CC77", Background = "#000A02", Dialog = "#001405", Icon = "#00FF41" })
	WindUI:AddTheme({ Name = "Neon Green", Toggle = "#39FF14", Accent = "#39FF14", Outline = "#7CFF66", Text = "#F0FFF0", PlaceholderText = "#88CC88", Background = "#020A02", Dialog = "#041404", Icon = "#39FF14" })
end)

if not WindUI then
	warn("[SVCLUTCHER HUB] aborting build: WindUI missing")
	return
end

local WindUIWindow = WindUI:CreateWindow({
	Title = "SVCLUTCHER_HUB",
	Icon = "terminal",
	Author = "FIXED BUILD",
	Folder = "SVCLUTCHER_HUB",
	Size = UDim2.fromOffset(580, 460),
	ToggleKey = Enum.KeyCode.T,
	Transparent = true,
	Theme = Preferences.Theme,
	SideBarWidth = 200
})

local TabMain = WindUIWindow:Tab({ Title = "MAIN", Icon = "terminal" })
local TabItems = WindUIWindow:Tab({ Title = "ITEMS", Icon = "box" })
local TabTeleports = WindUIWindow:Tab({ Title = "GOTO", Icon = "map-pin" })
local TabCombat = WindUIWindow:Tab({ Title = "COMBAT", Icon = "swords" })
local TabBETA = WindUIWindow:Tab({ Title = "BETA", Icon = "bug" })
local TabSafety = WindUIWindow:Tab({ Title = "SECURITY", Icon = "shield" })
local TabSettings = WindUIWindow:Tab({ Title = "SETTINGS", Icon = "wrench" })

local _windToggles = {}
local TOGGLE_ON_COLOR = Color3.fromRGB(57, 255, 20)

local function safeTask(fn, ...)
	if type(fn) ~= "function" then return end
	local args = table.pack(...)
	task.spawn(function()
		local ok, err = pcall(function() fn(table.unpack(args, 1, args.n)) end)
		if not ok then createNotification("SVCLUTCHER HUB", tostring(err), "Error", 5) end
	end)
end

local function normalizeToggleValue(value, fallback)
	if type(value) == "table" then
		local nested = value.Value
		if nested == nil then nested = value.State end
		if nested ~= nil then return normalizeToggleValue(nested, fallback) end
		return fallback == true
	end
	if type(value) == "string" then
		local lowered = string.lower(value)
		if lowered == "true" or lowered == "on" or lowered == "enabled" then return true end
		if lowered == "false" or lowered == "off" or lowered == "disabled" then return false end
	end
	if value == nil then return fallback == true end
	return value == true
end

local function trySetControl(control, value)
	if not control then return end
	local desired = value == true
	if type(control.Set) == "function" then pcall(control.Set, control, desired) end
	pcall(function() if type(control.Value) ~= "function" then control.Value = desired end end)
	pcall(function() if type(control.State) ~= "function" then control.State = desired end end)
end

local function AddButton(tab, title, desc, icon, callback)
	return tab:Button({
		Title = title,
		Desc = desc,
		Icon = icon or "",
		Callback = function() safeTask(callback) end
	})
end

local function AddToggle(tab, title, desc, default, callback, key)
	local prefKey = key or title
	local ref = { Value = getSavedToggle(prefKey, default), Control = nil }
	local suppress = false
	local suppressUntil = 0
	local ready = false
	local syncVisual
	local toggle = tab:Toggle({
		Title = title,
		Desc = desc,
		Color = TOGGLE_ON_COLOR,
		Value = ref.Value,
		Default = ref.Value,
		Callback = function(value)
			if suppress or not ready then return end
			local nextValue = normalizeToggleValue(value, ref.Value)
			if os.clock() < suppressUntil and nextValue == ref.Value then return end
			ref.Value = nextValue
			Preferences.Toggles[prefKey] = ref.Value
			queueSavePreferences()
			if syncVisual then syncVisual() end
			safeTask(callback, ref.Value)
		end
	})
	ref.Control = toggle
	local function applyVisual()
		suppress = true
		suppressUntil = os.clock() + 0.12
		trySetControl(toggle, ref.Value)
		suppress = false
	end
	syncVisual = function()
		applyVisual()
		for _, delaySeconds in ipairs({ 0.05, 0.2, 0.5 }) do
			task.delay(delaySeconds, applyVisual)
		end
	end
	task.defer(function()
		ready = true
		syncVisual()
		if ref.Value then safeTask(callback, true, true) end
	end)
	function ref.Set(value, fireCallback, ...)
		ref.Value = normalizeToggleValue(value, ref.Value)
		Preferences.Toggles[prefKey] = ref.Value
		queueSavePreferences()
		syncVisual()
		if fireCallback ~= false then safeTask(callback, ref.Value, ...) end
	end
	function ref.Get() return ref.Value end
	function ref.Sync() syncVisual() end
	_windToggles[title] = ref
	if key then UI.ToggleRefs[key] = ref end
	return toggle, ref
end

local function AddSlider(tab, title, desc, minValue, maxValue, defaultValue, step, callback, key)
	local prefKey = key or title
	local savedDefault = math.clamp(getSavedSlider(prefKey, defaultValue), minValue, maxValue)
	local ready = false
	local slider = tab:Slider({
		Title = title,
		Desc = desc,
		Step = step or 1,
		Value = { Min = minValue, Max = maxValue, Default = savedDefault },
		Callback = function(value)
			if not ready then return end
			local numericValue = tonumber(value) or savedDefault
			Preferences.Sliders[prefKey] = numericValue
			queueSavePreferences()
			safeTask(callback, numericValue)
		end
	})
	task.defer(function()
		ready = true
		if Preferences.Sliders[prefKey] ~= nil then safeTask(callback, savedDefault, true) end
	end)
	return slider
end

function UI.SetInputVisual(input, value)
	if input and type(input.Set) == "function" then pcall(function() input:Set(tostring(value or "")) end) end
end

function UI.AddInput(tab, title, desc, placeholder, callback, key)
	local prefKey = key or title
	local savedValue = Preferences.Inputs[prefKey]
	local ready = false
	local input = tab:Input({
		Title = title,
		Desc = desc,
		Value = savedValue ~= nil and tostring(savedValue) or "",
		InputIcon = "hash",
		Type = "Input",
		Placeholder = tostring(placeholder or ""),
		Callback = function(value)
			if not ready then return end
			safeTask(callback, value)
		end
	})
	task.defer(function() ready = true end)
	UI.InputRefs[prefKey] = input
	return input
end

function UI.SyncCustomSettingInputVisuals()
	UI.SetInputVisual(UI.InputRefs.CustomStrikes, Preferences.Inputs.CustomStrikes)
	UI.SetInputVisual(UI.InputRefs.CustomTPDebounce, Preferences.Inputs.CustomTPDebounce)
	UI.SetInputVisual(UI.InputRefs.CustomFLock, Preferences.Inputs.CustomFLock)
end

local function AddDropdown(tab, title, desc, values, defaultValue, callback, key)
	local prefKey = key or title
	local savedDefault = getSavedDropdown(prefKey, defaultValue, values)
	local ready = false
	local dropdown = tab:Dropdown({
		Title = title,
		Desc = desc,
		Values = values,
		Value = savedDefault,
		Callback = function(value)
			if not ready then return end
			local selected = type(value) == "table" and (value.Value or value.Title or value[1]) or value
			Preferences.Dropdowns[prefKey] = selected
			queueSavePreferences()
			safeTask(callback, selected)
		end
	})
	task.defer(function() ready = true end)
	return dropdown
end

function UI.SetRecommendedSettings(state, silent)
	local enabled = state == true
	local function setToggle(key, value, fireCallback)
		local toggle = UI.ToggleRefs[key]
		if toggle and toggle.Set then toggle.Set(value, fireCallback ~= false, silent == true) end
	end
	setToggle("SlapAura", enabled)
	setToggle("AutoHeal", enabled)
	setToggle("AntiRagdoll", enabled)
	setToggle("PlayerESP", enabled)
	setToggle("ItemESP", enabled)
	setToggle("AutoRejoin", enabled)
	setToggle("AutoPickup", enabled)
	setToggle("EarlyBusJump", enabled, false)
	UI.SetAutoEarlyBusJump(enabled, true)
	if enabled then
		UI.OpenTeleportMenu()
	else
		UI.CloseTeleportSideMenu(false)
	end
end

--=========================================================================
-- TELEPORT SIDE MENU
--=========================================================================
local function getViewportSize()
	local camera = workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(660, 430)
end

local gui = nil
local HubGuiObjects = {}

local function registerHubGui(object)
	if not object then return end
	gui = object
	if not HubGuiObjects[object] then
		HubGuiObjects[object] = true
		if object.Destroying then
			object.Destroying:Connect(function()
				HubGuiObjects[object] = nil
				if gui == object then gui = nil end
			end)
		end
	end
end

local ItemTeleportNames = {
	"True Power", "Potion of Strength", "Bull's Essence", "Boba", "Speed Potion", "Frog Potion",
	"Sphere of Fury", "Tomahawk", "Gravitation Shard", "Healing Potion", "First Aid Kit", "Cube of Ice",
	"Bomb", "Bombs", "Bandage", "Apple", "Forcefield Crystal", "Lightning Potion", "Meteor Crate"
}

local GenericTeleportItemNames = {
	[""] = true, part = true, meshpart = true, union = true, handle = true, root = true,
	primarypart = true, humanoidrootpart = true, hitbox = true, touch = true, prompt = true,
	pickup = true, collectible = true, item = true, items = true, drops = true, loot = true
}

local function getCanonicalTeleportItemName(candidateName)
	for _, itemName in ipairs(ItemTeleportNames) do
		if strictItemNameMatches(candidateName, itemName) then return itemName end
	end
	for _, itemName in ipairs(itemNames) do
		if strictItemNameMatches(candidateName, itemName) then return itemName end
	end
	return nil
end

local function isGoodDynamicTeleportItemName(itemName)
	local normalized = Utility.NormalizeName(itemName)
	return not GenericTeleportItemNames[normalized] and normalized ~= ""
end

local function getDynamicTeleportItemName(object)
	local current = object
	while current and current ~= workspace do
		local canonical = getCanonicalTeleportItemName(current.Name)
		if canonical then return canonical end
		current = current.Parent
	end
	local searchRoot = Items.GetSearchRoot()
	if searchRoot then
		current = object
		local topUnderRoot = nil
		while current and current ~= workspace and current ~= searchRoot do
			topUnderRoot = current
			current = current.Parent
		end
		if current == searchRoot and topUnderRoot and isGoodDynamicTeleportItemName(topUnderRoot.Name) then
			return topUnderRoot.Name
		end
	end
	current = object
	while current and current ~= workspace do
		if isGoodDynamicTeleportItemName(current.Name) then return current.Name end
		current = current.Parent
	end
	return nil
end

function getItemTeleportDiscoveryPool() return Items.GetSearchChildren() end

local function buildItemTeleportMenuNames()
	local ordered = {}
	local seen = {}
	local extra = {}
	local extraSeen = {}
	local liveNames = {}
	for _, itemName in ipairs(ItemTeleportNames) do
		local key = Utility.NormalizeName(itemName)
		if not seen[key] then
			seen[key] = true
			table.insert(ordered, itemName)
		end
	end
	for _, object in ipairs(getItemTeleportDiscoveryPool()) do
		local itemName = getDynamicTeleportItemName(object)
		if itemName then
			local key = Utility.NormalizeName(itemName)
			local matchObject = getStrictItemMatchObject(object, itemName) or object
			if getLiveItemPart(matchObject) or getLiveItemPart(object) then
				liveNames[key] = true
				if not seen[key] and not extraSeen[key] then
					extraSeen[key] = true
					table.insert(extra, itemName)
				end
			end
		end
	end
	Items.RefreshCrates()
	if #Items.Crates > 0 then liveNames[Utility.NormalizeName("Meteor Crate")] = true end
	table.sort(extra, function(left, right) return string.lower(tostring(left)) < string.lower(tostring(right)) end)
	for _, itemName in ipairs(extra) do
		local key = Utility.NormalizeName(itemName)
		if not seen[key] then
			seen[key] = true
			table.insert(ordered, itemName)
		end
	end
	return ordered, liveNames
end

local function getPlayerTeleportLabel(targetPlayer)
	if targetPlayer.DisplayName ~= targetPlayer.Name then
		return targetPlayer.DisplayName .. " (@" .. targetPlayer.Name .. ")"
	end
	return targetPlayer.Name
end

local TeleportMenu = {
	Gui = nil, Window = nil, Rows = nil, TabButtons = {},
	ActiveTab = Preferences.TeleportMenuTab,
	PlayerAddedConnection = nil, PlayerRemovingConnection = nil, Status = nil,
	LastRowsSignature = nil
}

local renderTeleportMenuRows

local function refreshToolsRows()
	TeleportMenu.LastRowsSignature = nil
	if TeleportMenu.ActiveTab == "Tools" then renderTeleportMenuRows() end
end

local function toggleFromGreenUi(key, getter, direct)
	local ref = UI.ToggleRefs[key]
	if ref and ref.Set then
		ref.Set(not getter(), true)
	elseif direct then
		direct()
	end
	refreshToolsRows()
end

local function getTeleportRows(tabName)
	local rows = {}
	if tabName == "Items" then
		local itemOrder, liveNames = buildItemTeleportMenuNames()
		for _, itemName in ipairs(itemOrder) do
			if liveNames[Utility.NormalizeName(itemName)] then
				table.insert(rows, {
					Title = itemName,
					Callback = function()
						if itemName == "Meteor Crate" then
							Items.TeleportToCrate()
						else
							Items.TeleportTo(itemName)
						end
						task.delay(0.6, function()
							if TeleportMenu.ActiveTab == "Items" then
								TeleportMenu.LastRowsSignature = nil
								renderTeleportMenuRows()
							end
						end)
					end
				})
			end
		end
	elseif tabName == "Players" then
		table.insert(rows, { Title = "TELEPORT TO NEAREST", Callback = Combat.TeleportToNearestPlayer })
		table.insert(rows, { Title = "TELEPORT TO LOWEST HP", Callback = Combat.TeleportToLowestHealthPlayer })
		for _, targetPlayer in ipairs(Players:GetPlayers()) do
			if targetPlayer ~= player then
				table.insert(rows, {
					Title = getPlayerTeleportLabel(targetPlayer),
					Callback = function() Combat.TeleportToPlayer(targetPlayer) end
				})
			end
		end
	elseif tabName == "Locations" then
		for _, location in ipairs(Teleport.Locations) do
			table.insert(rows, {
				Title = location.Name,
				Callback = function() Teleport.ToLocation(location.Name, location.Position) end
			})
		end
	elseif tabName == "Tools" then
		table.insert(rows, {
			Title = "FLY [" .. (Fly.Enabled and "ON" or "OFF") .. "]",
			Callback = function()
				toggleFromGreenUi("Fly", function() return Fly.Enabled end, function() Fly.SetEnabled(not Fly.Enabled) end)
			end
		})
		table.insert(rows, {
			Title = "FLY SPEED - " .. tostring(Fly.Speed),
			Callback = function()
				Fly.SetSpeed(Fly.Speed >= Fly.Max and Fly.Min or (Fly.Speed + 10))
				refreshToolsRows()
			end
		})
		table.insert(rows, {
			Title = "ANTI-VOTEKICK [" .. (AntiVoteKick.Enabled and "ON" or "OFF") .. "]",
			Callback = function()
				toggleFromGreenUi("AntiVoteKick", function() return AntiVoteKick.Enabled end, function() AntiVoteKick.SetEnabled(not AntiVoteKick.Enabled) end)
			end
		})
	end
	return rows
end

local function styleCorner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or 8)
	corner.Parent = parent
	return corner
end

local TERM_BG = Color3.fromRGB(3, 9, 5)
local TERM_PANEL = Color3.fromRGB(7, 18, 11)
local TERM_ROW = Color3.fromRGB(10, 24, 15)
local TERM_ROW_HOVER = Color3.fromRGB(0, 44, 20)
local TERM_ACCENT = Color3.fromRGB(57, 255, 20)
local TERM_ACCENT_TEXT = Color3.fromRGB(0, 12, 4)
local TERM_DIM = Color3.fromRGB(0, 150, 45)
local TERM_TEXT = Color3.fromRGB(190, 255, 205)
local TERM_FONT = Enum.Font.Code

local TELEPORT_TAB_LABELS = { Items = "ITEMS", Players = "PLAYERS", Locations = "LOCATIONS", Tools = "TOOLS" }
local TELEPORT_TABS = { "Items", "Players", "Locations", "Tools" }

local function addTermStroke(parent, color, transparency)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 1
	stroke.Transparency = transparency or 0.2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function updateTeleportMenuTabs()
	for tabName, button in pairs(TeleportMenu.TabButtons) do
		local active = tabName == TeleportMenu.ActiveTab
		button.BackgroundColor3 = active and TERM_ACCENT or TERM_PANEL
		button.TextColor3 = active and TERM_ACCENT_TEXT or TERM_DIM
		local stroke = button:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = active and TERM_ACCENT or TERM_DIM
			stroke.Transparency = active and 0.05 or 0.6
		end
	end
end

function renderTeleportMenuRows()
	if not TeleportMenu.Rows then return end
	updateTeleportMenuTabs()
	local rows = getTeleportRows(TeleportMenu.ActiveTab)
	local signatureParts = { TeleportMenu.ActiveTab }
	for _, row in ipairs(rows) do table.insert(signatureParts, tostring(row.Title)) end
	local signature = table.concat(signatureParts, "|")
	if TeleportMenu.Status then
		TeleportMenu.Status.Text = string.format("> %s // %02d TARGETS", string.upper(TeleportMenu.ActiveTab), #rows)
	end
	if TeleportMenu.LastRowsSignature == signature then return end
	TeleportMenu.LastRowsSignature = signature
	for _, child in ipairs(TeleportMenu.Rows:GetChildren()) do
		if child:IsA("TextButton") then child:Destroy() end
	end
	for index, row in ipairs(rows) do
		local button = Instance.new("TextButton")
		button.LayoutOrder = index
		button.Size = UDim2.new(1, 0, 0, isTouchDevice and 44 or 36)
		button.BackgroundColor3 = TERM_ROW
		button.BackgroundTransparency = 0.15
		button.BorderSizePixel = 0
		button.AutoButtonColor = false
		button.Font = TERM_FONT
		button.Text = string.format("> [%02d] %s", index, string.upper(tostring(row.Title or "TELEPORT")))
		button.TextColor3 = TERM_TEXT
		button.TextSize = isTouchDevice and 13 or 12
		button.TextXAlignment = Enum.TextXAlignment.Left
		button.TextTruncate = Enum.TextTruncate.AtEnd
		button.Parent = TeleportMenu.Rows
		styleCorner(button, 4)
		addTermStroke(button, TERM_DIM, 0.7)
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 10)
		padding.Parent = button
		button.MouseEnter:Connect(function()
			button.BackgroundColor3 = TERM_ROW_HOVER
			button.BackgroundTransparency = 0
			button.TextColor3 = TERM_ACCENT
		end)
		button.MouseLeave:Connect(function()
			button.BackgroundColor3 = TERM_ROW
			button.BackgroundTransparency = 0.15
			button.TextColor3 = TERM_TEXT
		end)
		button.Activated:Connect(function() safeTask(row.Callback) end)
	end
end

local function closeTeleportSideMenu(skipPreferenceSave)
	if not skipPreferenceSave then
		Preferences.TeleportMenuOpen = false
		queueSavePreferences()
	end
	if TeleportMenu.PlayerAddedConnection then
		TeleportMenu.PlayerAddedConnection:Disconnect()
		TeleportMenu.PlayerAddedConnection = nil
	end
	if TeleportMenu.PlayerRemovingConnection then
		TeleportMenu.PlayerRemovingConnection:Disconnect()
		TeleportMenu.PlayerRemovingConnection = nil
	end
	if TeleportMenu.Gui then TeleportMenu.Gui:Destroy() end
	TeleportMenu.Gui = nil
	TeleportMenu.Window = nil
	TeleportMenu.Rows = nil
	TeleportMenu.Status = nil
	TeleportMenu.TabButtons = {}
	TeleportMenu.LastRowsSignature = nil
end

local function openTeleportSideMenu()
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return end
	if TeleportMenu.Gui and TeleportMenu.Gui.Parent then
		TeleportMenu.Gui.Enabled = true
		Preferences.TeleportMenuOpen = true
		queueSavePreferences()
		renderTeleportMenuRows()
		return
	end
	closeTeleportSideMenu(true)
	local viewport = getViewportSize()
	local width = isTouchDevice and 290 or 322
	local height = math.clamp(viewport.Y - (isTouchDevice and 112 or 148), 320, isTouchDevice and 430 or 460)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SVCLUTCHER_T3LEP0RT"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui
	local window = Instance.new("Frame")
	window.AnchorPoint = Vector2.new(1, 0.5)
	window.Position = UDim2.new(1, (isTouchDevice and -8 or -14) + 60, 0.5, 0)
	window.Size = UDim2.fromOffset(width, height)
	window.BackgroundColor3 = TERM_BG
	window.BackgroundTransparency = 0.06
	window.BorderSizePixel = 0
	window.Parent = screenGui
	styleCorner(window, 6)
	addTermStroke(window, TERM_ACCENT, 0.45)
	local header = Instance.new("Frame")
	header.Size = UDim2.new(1, 0, 0, 44)
	header.BackgroundColor3 = TERM_PANEL
	header.BackgroundTransparency = 0.1
	header.BorderSizePixel = 0
	header.Parent = window
	styleCorner(header, 6)
	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(10, 0)
	title.Size = UDim2.new(1, -50, 1, 0)
	title.BackgroundTransparency = 1
	title.Font = TERM_FONT
	title.Text = "T3LEP0RT_T3RM1N@L"
	title.TextColor3 = TERM_ACCENT
	title.TextSize = isTouchDevice and 15 or 14
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = header
	local closeButton = Instance.new("TextButton")
	closeButton.AnchorPoint = Vector2.new(1, 0.5)
	closeButton.Position = UDim2.new(1, -8, 0.5, 0)
	closeButton.Size = UDim2.fromOffset(34, 28)
	closeButton.BackgroundColor3 = TERM_PANEL
	closeButton.BorderSizePixel = 0
	closeButton.AutoButtonColor = false
	closeButton.Font = TERM_FONT
	closeButton.Text = "[X]"
	closeButton.TextColor3 = TERM_DIM
	closeButton.TextSize = 13
	closeButton.Parent = header
	styleCorner(closeButton, 4)
	addTermStroke(closeButton, TERM_DIM, 0.6)
	local tabBar = Instance.new("Frame")
	tabBar.Position = UDim2.fromOffset(10, 50)
	tabBar.Size = UDim2.new(1, -20, 0, 28)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = window
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Padding = UDim.new(0, 5)
	tabLayout.Parent = tabBar
	TeleportMenu.TabButtons = {}
	for index, tabName in ipairs(TELEPORT_TABS) do
		local tabButton = Instance.new("TextButton")
		tabButton.LayoutOrder = index
		tabButton.Size = UDim2.new(1 / 4, -4, 1, 0)
		tabButton.BackgroundColor3 = TERM_PANEL
		tabButton.BorderSizePixel = 0
		tabButton.AutoButtonColor = false
		tabButton.Font = TERM_FONT
		tabButton.Text = TELEPORT_TAB_LABELS[tabName]
		tabButton.TextColor3 = TERM_DIM
		tabButton.TextSize = isTouchDevice and 11 or 10
		tabButton.TextTruncate = Enum.TextTruncate.AtEnd
		tabButton.Parent = tabBar
		styleCorner(tabButton, 4)
		addTermStroke(tabButton, TERM_DIM, 0.6)
		TeleportMenu.TabButtons[tabName] = tabButton
		tabButton.Activated:Connect(function()
			TeleportMenu.ActiveTab = tabName
			Preferences.TeleportMenuTab = tabName
			TeleportMenu.LastRowsSignature = nil
			queueSavePreferences()
			renderTeleportMenuRows()
		end)
	end
	local rows = Instance.new("ScrollingFrame")
	rows.Position = UDim2.fromOffset(10, 84)
	rows.Size = UDim2.new(1, -20, 1, -118)
	rows.BackgroundTransparency = 1
	rows.BorderSizePixel = 0
	rows.ScrollBarThickness = isTouchDevice and 6 or 4
	rows.ScrollBarImageColor3 = TERM_ACCENT
	rows.AutomaticCanvasSize = Enum.AutomaticSize.Y
	rows.CanvasSize = UDim2.fromOffset(0, 0)
	rows.Parent = window
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Padding = UDim.new(0, 5)
	rowLayout.Parent = rows
	local footer = Instance.new("Frame")
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 10, 1, -8)
	footer.Size = UDim2.new(1, -20, 0, 18)
	footer.BackgroundTransparency = 1
	footer.Parent = window
	local status = Instance.new("TextLabel")
	status.Size = UDim2.fromScale(1, 1)
	status.BackgroundTransparency = 1
	status.Font = TERM_FONT
	status.Text = "> BOOTING..."
	status.TextColor3 = TERM_DIM
	status.TextSize = isTouchDevice and 12 or 11
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Parent = footer
	closeButton.Activated:Connect(function() closeTeleportSideMenu(false) end)
	TeleportMenu.Gui = screenGui
	TeleportMenu.Window = window
	TeleportMenu.Rows = rows
	TeleportMenu.Status = status
	TeleportMenu.ActiveTab = Preferences.TeleportMenuTab or "Items"
	TeleportMenu.LastRowsSignature = nil
	Preferences.TeleportMenuOpen = true
	queueSavePreferences()
	registerHubGui(screenGui)
	renderTeleportMenuRows()
	TweenService:Create(window, TweenInfo.new(0.26, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Position = UDim2.new(1, isTouchDevice and -8 or -14, 0.5, 0)
	}):Play()
	TeleportMenu.PlayerAddedConnection = Players.PlayerAdded:Connect(function()
		if TeleportMenu.ActiveTab == "Players" then task.defer(renderTeleportMenuRows) end
	end)
	TeleportMenu.PlayerRemovingConnection = Players.PlayerRemoving:Connect(function()
		if TeleportMenu.ActiveTab == "Players" then task.defer(renderTeleportMenuRows) end
	end)
	task.spawn(function()
		while TeleportMenu.Gui == screenGui and screenGui.Parent do
			if TeleportMenu.ActiveTab == "Items" then renderTeleportMenuRows() end
			task.wait(3)
		end
	end)
end

UI.OpenTeleportMenu = openTeleportSideMenu
UI.CloseTeleportSideMenu = closeTeleportSideMenu

--=========================================================================
-- BUILD TABS
--=========================================================================
AddButton(TabMain, "Open Teleport Menu", "Items / players / locations / tools", "map", function() UI.OpenTeleportMenu() end)
AddToggle(TabMain, "Early Bus YEET", "Jumps out of the bus the moment it moves", false, UI.SetAutoEarlyBusJump, "EarlyBusJump")
AddToggle(TabMain, "Infinite Jump", "Unlimited jumps", false, UI.SetInfiniteJump, "InfiniteJump")
AddToggle(TabMain, "Instant Landing", "Snaps to the crystal the second you land", false, UI.SetInstantLand, "InstantLand")
AddToggle(TabMain, "Walk Speed", "Velocity speed, WalkSpeed stays 16", false, Speed.SetEnabled, "WalkSpeed")
AddSlider(TabMain, "Walk Speed Value", "Capped at 40 so nothing flags", Speed.Min, Speed.Max, Speed.Value, Speed.Step, Speed.SetValue, "WalkSpeedValue")
AddToggle(TabMain, "Fly", "Align fly. WASD, Space up, Ctrl down", false, Fly.SetEnabled, "Fly")
AddSlider(TabMain, "Fly Speed", "Keep under 80 if it kicks", Fly.Min, Fly.Max, Fly.Speed, Fly.Step, Fly.SetSpeed, "FlySpeed")
AddToggle(TabMain, "mr duck settings", "Slap aura, ESP, anti-ragdoll, rejoin, early yeet, item menu", false, UI.SetRecommendedSettings, "RecommendedSettings")

local _, autoCollectRef = AddToggle(TabItems, "Auto collect", "Priority pickup after the round starts", false, Items.SetAutoCollect, "AutoCollect")
Items.AutoCollectToggle = autoCollectRef
local _, autoPickupRef = AddToggle(TabItems, "Auto pick up", "Presses F automatically", true, Items.SetAutoPickup, "AutoPickup")
Items.AutoPickupToggle = autoPickupRef
AddToggle(TabItems, "Auto Heal", "Uses healing items when low", false, Items.SetAutoHeal, "AutoHeal")
local _, permanentRef = AddToggle(TabItems, "Auto Use Permanent Items", "Uses permanent items when idle", true, Items.SetAutoPermanentItems, "AutoPermanentItems")
autoPermanentToggle = permanentRef
AddButton(TabItems, "Use Spheres", "Uses every Sphere of Fury", "circle", Items.UseSpheres)
AddButton(TabItems, "Use Cubes", "Uses every Cube of Ice", "box", Items.UseCubes)
AddButton(TabItems, "Use All Items", "Uses everything usable", "zap", Items.UseAllItems)
AddButton(TabItems, "Drop All Items", "Drops every held item", "trash-2", Items.DropAllItems)
AddButton(TabItems, "Drop Permanent Items", "Drops permanents", "trash-2", Items.DropAllPermanents)
AddButton(TabItems, "Drop Temp Items", "Drops non-permanents", "trash", Items.DropTempItems)
AddButton(TabItems, "Meteor Crate", "Teleports to nearest crate", "box", Items.TeleportToCrate)
AddToggle(TabItems, "Auto goto crate", "Sits on the closest crate until it breaks", false, Items.SetAutoGotoCrate, "AutoGotoCrate")
AddToggle(TabItems, "Get all items", "Snaps to every item at the 3s mark", false, Items.SetGetAllItems, "GetAllItems")

AddButton(TabTeleports, "Get Code + Go Barn", "Reads the code and enters it", "hash", Main.GetCodeGoBarn)
AddButton(TabTeleports, "Open Lab + Teleport", "Reads code, teleports to door, enters it", "door-open", Main.OpenLabAndTeleport)
AddButton(TabTeleports, "Open Bunker", "Reads code and enters it, no teleport", "door-closed", Main.OpenBunker)
AddButton(TabTeleports, "Show Lab Code", "Shows the code for 10 seconds", "eye", Main.ShowLabCode)
AddButton(TabTeleports, "Teleport On School Bus", "Puts you on top of the bus", "bus-front", Teleport.ToSchoolBusTop)
AddButton(TabTeleports, "Lobby Hider", "Above the lobby ceiling", "home", Teleport.ToLobbyHider)

AddSlider(TabCombat, "Hitbox Size", "10-20", Combat.HitboxMinSize, Combat.HitboxMaxSize, Combat.HitboxSize, 1, Combat.SetHitboxSize)
AddToggle(TabCombat, "Expand Hitbox", "Bigger hitboxes on players", false, Combat.SetHitboxExpanded, "ExpandHitbox")
AddToggle(TabCombat, "Visualize Hitboxes", "Neon hitbox preview", Combat.HitboxVisible, Combat.SetHitboxVisible, "VisualizeHitboxes")
AddToggle(TabCombat, "Slap Aura", "Slaps everyone in range", false, Combat.SetSlapAura, "SlapAura")
AddToggle(TabCombat, "Slap Aura Range", "Green sphere showing the range", false, Combat.SetSlapAuraRange, "SlapAuraRange")
AddDropdown(TabCombat, "Slap Aura Speed", "Fast may get you kicked", { "Safe", "Fast (May get you kicked)" }, "Safe", Combat.SetSlapAuraSpeed, "SlapAuraSpeed")
AddToggle(TabCombat, "Auto Slap", "Auto taps when a glove is in range", false, Combat.SetAutoGloveTap, "AutoSlap")
AddButton(TabCombat, "Teleport To Lowest Health", "Lowest HP player", "heart-pulse", Combat.TeleportToLowestHealthPlayer)
AddButton(TabCombat, "Teleport To Nearest", "Nearest player", "crosshair", Combat.TeleportToNearestPlayer)
AddToggle(TabCombat, "Auto Win", "Sits on players and slaps for you", false, Combat.SetAutoWin, "AutoWin")
AddDropdown(TabCombat, "Auto Win Mode", "One at a time or slap all", { "One at a time", "Slap All" }, "One at a time", Combat.SetAutoWinMode, "AutoWinMode")
Combat.KillTargetDropdown = AddDropdown(TabCombat, "Target", "Who kill player chases", Combat.GetKillTargetNames(), "(none)", Combat.SetKillTarget, "KillTarget")
AddToggle(TabCombat, "Kill Player (can kick)", "Teleports on the target repeatedly", false, Combat.SetKillPlayer, "KillPlayer")

AddButton(TabBETA, "Collect Crates", "Teleports under every crate and breaks them", "box", Items.CollectCrates)
AddToggle(TabBETA, "Auto collect crates", "Auto runs the crate collector", false, Items.SetFastCollectCrates, "FastCollectCrates")
AddToggle(TabBETA, "Crate Aura", "Slaps nearby crates without teleporting", false, Items.SetCrateAura, "CrateAura")
local _, earlyCollectRef = AddToggle(TabBETA, "Early Auto Collect", "Bombs first, then priority items, then bombs the bus", false, Items.SetEarlyAutoCollect, "EarlyAutoCollect")
Items.EarlyAutoCollectToggle = earlyCollectRef

AddButton(TabSafety, "Auto optimize cooldown settings", "Sets cooldowns from your ping", "gauge", function() Teleport.RunAutoOptimizeCooldownSettings() end)
AddToggle(TabSafety, "Anti-Staff", "Leaves when recording words are seen", false, Anti.SetStaffEnabled, "AntiStaff")
AddToggle(TabSafety, "Anti-VoteKick", "Auto-votes before the kick lands", false, AntiVoteKick.SetEnabled, "AntiVoteKick")
AddToggle(TabSafety, "Hide under map", "Hides below the map", false, Anti.SetHideUnderMap, "HideUnderMap")
AddToggle(TabSafety, "Anti-Ragdoll / Anti-Slap", "Invisible cage on knockback", false, Combat.SetAntiSlap, "AntiRagdoll")
AddToggle(TabSafety, "Anti Acid", "Deletes acid folders", false, Anti.SetAntiAcid, "AntiAcid")
AddToggle(TabSafety, "Anti Lava", "Deletes lava parts", false, Anti.SetAntiLava, "AntiLava")
AddToggle(TabSafety, "Anti-Acid & Lava covers", "Invisible floor over acid and volcano", false, Anti.SetAcidLava, "AntiAcidLava")
AddToggle(TabSafety, "Anti Cube of Death", "Deletes cube of death parts", false, Anti.SetAntiCubeOfDeath, "AntiCubeOfDeath")
AddToggle(TabSafety, "Remove Zone Effect", "Deletes zone effects", false, Anti.SetRemoveZoneEffect, "RemoveZoneEffect")
AddToggle(TabSafety, "Delete All Seats", "Deletes every seat", false, Anti.SetDeleteAllSeats, "DeleteAllSeats")
AddToggle(TabSafety, "Speed Boost", "Extra push while walking", false, function(state)
	UI.SpeedBoostEnabled = state == true
end, "SpeedBoost")
AddToggle(TabSafety, "Zone Center Push", "Pushes you to Zone1 after the storm", false, Anti.SetZoneCenterPush, "ZoneCenterPush")
AddSlider(TabSafety, "Center Push Force", "How hard it pushes", 1, 100, 1, 1, Anti.SetZoneCenterPushForce, "CenterPushForce")
AddToggle(TabSafety, "Hide Username", "Replaces your name with ... in GUIs", false, UI.SetHideUsername, "HideUsername")

AddButton(TabSettings, "Reset to default settings?", "Resets strikes, debounce, F lock", "rotate-ccw", function()
	Teleport.ResetCustomSettings()
	UI.SyncCustomSettingInputVisuals()
	createNotification("Settings", "Custom teleport settings reset.", "Success")
end)
UI.AddInput(TabSettings, "Custom strikes", "Teleports before the strike cooldown", Teleport.DefaultMaxStrikes, function(value)
	if not Teleport.SetCustomSetting("CustomStrikes", value) then
		createNotification("Settings", "Custom strikes needs a number.", "Warning")
	end
end, "CustomStrikes")
UI.AddInput(TabSettings, "Custom TP Debounce", "Seconds before the next teleport", Teleport.DefaultDebounce, function(value)
	if not Teleport.SetCustomSetting("CustomTPDebounce", value) then
		createNotification("Settings", "Custom TP Debounce needs a number.", "Warning")
	end
end, "CustomTPDebounce")
UI.AddInput(TabSettings, "Custom F Lock", "Seconds before F works again", Teleport.DefaultPostFLock, function(value)
	if not Teleport.SetCustomSetting("CustomFLock", value) then
		createNotification("Settings", "Custom F Lock needs a number.", "Warning")
	end
end, "CustomFLock")
AddToggle(TabSettings, "Disable Notifications", "Silences hub notifications", false, function(state)
	NotificationsDisabled = state == true
end, "DisableNotifications")
AddSlider(TabSettings, "Max Zoom Out", "How far you can zoom", 1, 2000, 128, 100, UI.SetMaxZoomOut, "MaxZoomOutDistance")
AddDropdown(TabSettings, "Theme", "Colour theme", THEME_LIST, Preferences.Theme, function(themeName)
	local themeToUse = tostring(themeName or "Matrix")
	if not isValidTheme(themeToUse) then themeToUse = "Matrix" end
	local ok = pcall(function() WindUIWindow:SetTheme(themeToUse) end)
	if ok then
		Preferences.Theme = themeToUse
		queueSavePreferences()
	end
end, "Theme")

task.defer(UI.SyncCustomSettingInputVisuals)
task.delay(0.35, UI.SyncCustomSettingInputVisuals)

task.defer(function()
	Anti.SetHideUnderMap(false, true)
	if UI.ToggleRefs.HideUnderMap then UI.ToggleRefs.HideUnderMap.Set(false, false) end
end)

if Preferences.TeleportMenuOpen then
	task.defer(function() UI.OpenTeleportMenu() end)
end

--=========================================================================
-- CLEANUP EXPORT
--=========================================================================
if sharedEnvironment then
	sharedEnvironment.SVCLUTCHER_HUBCleanup = function()
		pcall(function() Items.SetAutoCollect(false, true) end)
		pcall(function() Items.SetEarlyAutoCollect(false, true) end)
		pcall(function() Items.SetAutoPickup(false, true) end)
		pcall(function() Items.SetAutoHeal(false, true) end)
		pcall(function() Items.SetAutoPermanentItems(false, true) end)
		pcall(function() Items.SetFastCollectCrates(false, true) end)
		pcall(function() Items.SetCrateAura(false, true) end)
		pcall(function() Items.SetGetAllItems(false, true) end)
		pcall(function() Items.SetAutoGotoCrate(false, true) end)
		pcall(function() Combat.SetAutoGloveTap(false, true) end)
		pcall(function() Combat.SetSlapAura(false, true) end)
		pcall(function() Combat.SetSlapAuraRange(false, true) end)
		pcall(function() Combat.SetHitboxExpanded(false) end)
		pcall(function() Combat.SetAntiSlap(false, true) end)
		pcall(function() Combat.SetAutoWin(false, true) end)
		pcall(function() Combat.SetKillPlayer(false) end)
		pcall(function() UI.SetPlayerStatsESP(false, true) end)
		pcall(function() UI.SetItemESP(false, true) end)
		pcall(function() UI.SetAutoRejoin(false, true) end)
		pcall(function() UI.SetInfiniteJump(false, true) end)
		pcall(function() UI.SetInstantLand(false, true) end)
		pcall(function() UI.SetAutoEarlyBusJump(false, true) end)
		pcall(function() UI.SetHideUsername(false, true) end)
		pcall(function() Speed.SetEnabled(false, true) end)
		pcall(function() Fly.SetEnabled(false, true) end)
		pcall(function() Anti.SetStaffEnabled(false, true) end)
		pcall(function() AntiVoteKick.SetEnabled(false, true) end)
		pcall(function() Anti.SetAcidLava(false, true) end)
		pcall(function() Anti.SetHideUnderMap(false, true) end)
		pcall(function() Anti.SetAntiAcid(false, true) end)
		pcall(function() Anti.SetAntiLava(false, true) end)
		pcall(function() Anti.SetAntiCubeOfDeath(false, true) end)
		pcall(function() Anti.SetRemoveZoneEffect(false, true) end)
		pcall(function() Anti.SetDeleteAllSeats(false, true) end)
		pcall(function() Anti.SetZoneCenterPush(false, true) end)
		pcall(function() Teleport.ClearBusTopRidePlatform() end)
		pcall(function() UI.CloseTeleportSideMenu(true) end)
		pcall(function() clearUnderMapPlatform() end)
		pcall(function()
			if WindUIWindow and type(WindUIWindow.Destroy) == "function" then WindUIWindow:Destroy() end
		end)
		pcall(nukeStrayHubGuis)
	end

	sharedEnvironment.SVCLUTCHER_HUB = {
		Window = WindUIWindow, UI = UI, Main = Main, Items = Items,
		Teleport = Teleport, Combat = Combat, Anti = Anti, AntiVoteKick = AntiVoteKick,
		Speed = Speed, Fly = Fly, Net = Net, Preferences = Preferences
	}
end

print("[SVCLUTCHER HUB] ready. T toggles the menu.")
