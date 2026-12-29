local ADDON_NAME, ns = ...
local L = ns.L

-- Identity, saved-variable lifecycle and the event dispatcher. Nothing else belongs here.
ns.name = ADDON_NAME

--[[
	The TOC's Version field holds the packager's version token until a release build fills it in,
	so a version still carrying an @ is an unpackaged dev copy. Never write the token out here:
	the packager replaces it in every file, comments included.
]]
local function GetVersion()
	local version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
	if not version or version:find("@") then
		return "Dev"
	end
	return version
end

ns.Version = GetVersion()

--------------------------------------------------------------------------------
-- Event dispatch
--------------------------------------------------------------------------------

--[[
	ns.On is the only way in: a feature file registering its own frame would bypass the Diagnostics
	event log. ns.EVENT_NAMES accumulates as events register rather than being a static list,
	because registration is flavor-conditional, so the export is exactly what this client took.
]]
local handlers = {}
local registered = {}
local frame = CreateFrame("Frame")

-- The one frame Features/Recipients-Who.lua must never deafen: it is how the answer gets read.
ns.eventFrame = frame

ns.EVENT_NAMES = {}

function ns.On(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
	if not registered[event] then
		registered[event] = true
		table.insert(ns.EVENT_NAMES, event)
		frame:RegisterEvent(event)
	end
end

frame:SetScript("OnEvent", function(_, event, ...)
	--[[
		One boolean read before any allocation, so diagnostics off costs nothing. Logged before the
		handlers run, so an entry survives a handler error.
	]]
	if ns.diagnostics.logging then
		ns:LogEvent(event, ...)
	end
	local list = handlers[event]
	if not list then
		return
	end
	for _, fn in ipairs(list) do
		fn(...)
	end
end)

--------------------------------------------------------------------------------
-- Saved Variables
--------------------------------------------------------------------------------

--[[
    Characters from another game version, dropped without a word. AceDB keys
    a character "Name - Realm" on realm clients and "First Last" on the
    realm-free ones (WoW Forever), so a saved key shaped the other way from
    the one being played came from a copied WTF folder: its char section,
    its profile choice and, unless someone still uses it, its own profile go.
]]
local REALM_KEY_SEPARATOR = " - "

---@param characterKey any
---@param realmClient boolean
---@return boolean
local function IsOtherClientKey(characterKey, realmClient)
	if type(characterKey) ~= "string" then
		return true
	end
	return (characterKey:find(REALM_KEY_SEPARATOR, 1, true) ~= nil) ~= realmClient
end

---@param sv table # the saved table, or one of its namespaces
---@param realmClient boolean
---@param profilesInUse table<string, boolean>
---@return nil
local function PruneSavedTable(sv, realmClient, profilesInUse)
	local pruned = {}
	for _, section in ipairs({ "char", "profileKeys" }) do
		local characters = sv[section]
		if type(characters) == "table" then
			for characterKey in pairs(characters) do
				if IsOtherClientKey(characterKey, realmClient) then
					characters[characterKey] = nil
					pruned[characterKey] = true
				end
			end
		end
	end
	if type(sv.profiles) == "table" then
		for characterKey in pairs(pruned) do
			if not profilesInUse[characterKey] then
				sv.profiles[characterKey] = nil
			end
		end
	end
end

---@return nil
local function PruneOtherClientCharacters()
	local currentKey = ns.db.keys and ns.db.keys.char
	local sv = ns.db.sv
	if type(currentKey) ~= "string" or type(sv) ~= "table" then
		return
	end
	local realmClient = currentKey:find(REALM_KEY_SEPARATOR, 1, true) ~= nil
	local profilesInUse = { [ns.db.keys.profile or ""] = true }
	for characterKey, profileName in pairs(sv.profileKeys or {}) do
		if not IsOtherClientKey(characterKey, realmClient) then
			profilesInUse[profileName] = true
		end
	end
	PruneSavedTable(sv, realmClient, profilesInUse)
	for _, namespace in pairs(sv.namespaces or {}) do
		if type(namespace) == "table" then
			PruneSavedTable(namespace, realmClient, profilesInUse)
		end
	end
end

--[[
	MIGRATION (remove after 2027-01-27): the window has one size now, so the size each profile saved
	while it could be resized goes.
]]
local function DropSavedWindowSizes()
	local sv = ns.db.sv
	if type(sv) ~= "table" or type(sv.profiles) ~= "table" then
		return
	end
	for _, profile in pairs(sv.profiles) do
		if type(profile) == "table" then
			profile.windowSize = nil
		end
	end
end

--[[
	MIGRATION (remove after 2027-01-27): the Badge of Generosity is gone, so the account's giving
	totals and each profile's sharing switch go.
]]
local function DropBadgeData()
	local sv = ns.db.sv
	if type(sv) ~= "table" then
		return
	end
	if type(sv.global) == "table" then
		sv.global.stats = nil
	end
	if type(sv.profiles) ~= "table" then
		return
	end
	for _, profile in pairs(sv.profiles) do
		if type(profile) == "table" then
			profile.shareStats = nil
		end
	end
end

--[[
	ADDON_LOADED is the first point the client has loaded our saved variables: file scope is too
	early, and PLAYER_ENTERING_WORLD refires on every loading screen. New's third argument is the
	shared "Default" profile -- omit it and every character silently gets its own.
]]
local function OnAddonLoaded(name)
	if name ~= ADDON_NAME then
		return
	end
	ns.db = LibStub("AceDB-3.0"):New("PlayItForwardDB", ns.DATABASE_DEFAULTS, true)
	PruneOtherClientCharacters()
	DropSavedWindowSizes() -- MIGRATION (remove after 2027-01-27)
	DropBadgeData() -- MIGRATION (remove after 2027-01-27)

	-- The weights were built from the spec defaults at load; the player's own choices exist now.
	ns.Data.RebuildStatWeights()

	--[[
		A reset or a profile switch replaces ns.db.profile wholesale. Settings read live off it
		catch up on their own; the built window does not, so it is re-read here -- the same two
		calls the options panel makes when a giftability setting changes. The window's two calls
		mirror ns.RefreshMailWindow: change one, change both.
	]]
	function ns:ApplyProfile()
		ns.Data.RebuildStatWeights()
		if ns.UI.frame then
			ns.UI:SyncControls()
		end
		ns.UI:Rescan()
		ns.RefreshSettings()
	end

	for _, msg in ipairs({ "OnProfileChanged", "OnProfileReset", "OnProfileCopied" }) do
		ns.db.RegisterCallback(ns, msg, "ApplyProfile")
	end

	ns:RegisterOptionsPanels()
end
ns.On("ADDON_LOADED", OnAddonLoaded)

local function OnPlayerLogin()
	if not ns.db.profile.showWelcome then
		return
	end
	ns:PrintMessage(L["CHAT_LOADED"]:format(ns.Version))
end
ns.On("PLAYER_LOGIN", OnPlayerLogin)
