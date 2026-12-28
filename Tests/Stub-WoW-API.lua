--[[
	Enough of the WoW client to load the add-on outside the game.

	This is deliberately not a mock framework. It is the smallest set of globals that
	lets the real files run unmodified, because a test that exercises a paraphrase of
	the code proves nothing about the code. Every stub here answers in the shape the
	real API answers in: C_Item.GetItemInfo returns its 14 positional values in the client's
	order, C_Container.GetContainerItemInfo returns a table, and an item link carries
	a real suffix field so ns.ItemSuffixID has something to parse.
]]

local Stub = {}

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

--[[
	One stub object answers to anything, because a frame key is either a method or a
	child widget and there is no way to tell which from the name. Returning a callable
	table covers both: f:SetPoint() calls it, f.CloseButton:SetScript() indexes it.

	Methods that feed arithmetic have to answer with a number rather than a table, so
	the few the add-on does that with are named here. A missing name shows up as an
	"attempt to perform arithmetic" the moment it is used, never as a wrong result.
]]
local NUMERIC = {
	GetStringWidth = true,
	GetWidth = true,
	GetHeight = true,
	GetScale = true,
	GetTop = true,
	GetLeft = true,
	GetRight = true,
	GetBottom = true,
	GetCenter = true,
	GetEffectiveScale = true,
	GetStringHeight = true,
	GetFrameLevel = true,
}

local function newStub(numeric)
	local t = {}
	return setmetatable(t, {
		__index = function(self, key)
			--[[
				SetText is the one call that is kept rather than swallowed. The status line
				is half of what the window says for itself, so a test that could only see
				whether the frame is up would pass on a window reporting the wrong count.
			]]
			if key == "SetText" then
				local setter = function(this, text)
					rawset(this, "shownText", text)
					return this
				end
				rawset(self, key, setter)
				return setter
			end
			-- Reads back what SetText kept, so code that reads a box sees what was written to it.
			if key == "GetText" then
				local getter = function(this)
					return rawget(this, "shownText") or ""
				end
				rawset(self, key, getter)
				return getter
			end
			local child = newStub(NUMERIC[key])
			rawset(self, key, child)
			return child
		end,
		__call = function()
			if numeric then
				return 0
			end
			return newStub()
		end,
	})
end

--[[
	Shown state is real. It is the single thing every test in Tests/Mailbox-Gate.lua
	asserts on, so it cannot come from the catch-all above: a stub that answers every
	call truthily would report the window open.
]]
local function newFrame()
	local f = newStub()
	local shown = false

	--[[
		OnShow and OnHide are real, and they have to be: Escape closes a window through
		UISpecialFrames, which only calls Hide, so a stub swallowing SetScript would report a
		closed window that never ran a line of its closing work. Only on a genuine change of
		state, as the client does -- hiding an already-hidden frame fires nothing.

		HookScript is deliberately left alone. MailFrame's hooks are fired by name from the
		cases that want them, and driving them from Show would fire a mailbox open twice.
	]]
	local scripts = {}
	rawset(f, "SetScript", function(self, name, fn)
		scripts[name] = fn
		return self
	end)
	rawset(f, "GetScript", function(_, name)
		return scripts[name]
	end)
	local function runScript(name)
		if scripts[name] then
			scripts[name](f)
		end
	end

	rawset(f, "Show", function()
		if shown then
			return
		end
		shown = true
		runScript("OnShow")
	end)
	rawset(f, "Hide", function()
		if not shown then
			return
		end
		shown = false
		runScript("OnHide")
	end)
	rawset(f, "IsShown", function()
		return shown
	end)
	rawset(f, "IsVisible", function()
		return shown
	end)

	--[[
		Enabled state is real for the same reason shown state is: the Find Recipients
		button locking itself for the length of the /who throttle is a thing a case
		asserts on, and the catch-all above would report every button as live.
	]]
	local enabled = true
	rawset(f, "Enable", function()
		enabled = true
	end)
	rawset(f, "Disable", function()
		enabled = false
	end)
	rawset(f, "IsEnabled", function()
		return enabled
	end)
	-- Checked state is real: the mailbox tab is lit by it while the window is up.
	local checked = false
	rawset(f, "SetChecked", function(_, value)
		checked = value and true or false
	end)
	rawset(f, "GetChecked", function()
		return checked
	end)
	rawset(f, "hooks", {})
	rawset(f, "HookScript", function(self, script, fn)
		self.hooks[script] = fn
		return self
	end)

	--[[
		Event registration is real rather than swallowed: the /who code unregisters
		WHO_LIST_UPDATE from the Blizzard frames for the life of a query, and a catch-all
		IsEventRegistered answering truthily would hide both halves of that contract.
	]]
	local registered = {}
	rawset(f, "RegisterEvent", function(_, event)
		if not registered[event] then
			Stub.listeners[event] = Stub.listeners[event] or {}
			table.insert(Stub.listeners[event], f)
		end
		registered[event] = true
	end)
	rawset(f, "UnregisterEvent", function(_, event)
		registered[event] = nil
		for index, frame in ipairs(Stub.listeners[event] or {}) do
			if frame == f then
				table.remove(Stub.listeners[event], index)
				break
			end
		end
	end)
	rawset(f, "IsEventRegistered", function(_, event)
		return registered[event] == true
	end)
	-- Real for the same reason: the catch-all would call every listener forbidden and every name a table.
	rawset(f, "IsForbidden", function()
		return false
	end)
	rawset(f, "GetName", function()
		return rawget(f, "_name")
	end)
	-- Real too: Menu-Kit walks a frame's parents until there are none, and a catch-all never ends.
	rawset(f, "GetParent", function()
		return rawget(f, "_parent")
	end)
	return f
end

-- Every frame registered for an event, in registration order: what GetFramesRegisteredForEvent reads.
Stub.listeners = {}

Stub.NewFrame = newFrame

--------------------------------------------------------------------------------
-- Items and bags
--------------------------------------------------------------------------------

Stub.itemsByLink = {}
Stub.bags = {}

--[[
	An id is not just a number to a fixture: Features/Scan-Bags.lua looks every scanned
	item up in the consumable index, so a generated id that collides with a real row in
	a flavor folder's Scan-Food, Scan-Potions or Scan-Scrolls file turns a green chest into a bottle of
	water, and only once enough earlier cases have pushed the counter that far. A test whose
	result depends on how many tests ran before it is worse than a failing one.

	Nothing in this add-on's data comes near seven figures, so nothing here can collide
	with a real row however long the suite runs.

	The counter deliberately does NOT reset per Install. Fixtures are built as arguments
	-- readyToDistribute({ cloak() }, ...) -- so they exist before the load inside that
	call, and a counter that restarted would hand a later fixture the same id, the same
	link, and overwrite the earlier one in the registry. Ids that only ever go up
	are what makes a link a stable key.
]]
local ID_BASE = 9000000
local nextItemID = ID_BASE

--[[
	One item, in the shape the client would report it. Defaults describe a plain
	bind-on-equip green so a fixture only states the fields it is actually about.

	tooltipLines is separate from stats on purpose: stats is what GetItemStats answers,
	tooltipLines is what the item renders as, and a random-suffix roll has all of its
	stats in the second and none in the first. That split is the difference between an
	item with no stats and one whose stats could not be read, which is a distinction the
	matcher makes and the reason Features/Scan-Tooltip.lua exists.
]]
function Stub.Item(fields)
	nextItemID = nextItemID + 1
	local def = {
		id = fields.id or nextItemID,
		name = fields.name or ("Test Item " .. nextItemID),
		quality = fields.quality or 2,
		reqLevel = fields.reqLevel or 1,
		equipLoc = fields.equipLoc or "",
		classID = fields.classID or 4, -- Armor
		subclassID = fields.subclassID or 1, -- Cloth
		bindType = fields.bindType or 2, -- Bind on Equip
		isBound = fields.isBound or false,
		count = fields.count or 1,
		sellPrice = fields.sellPrice or 0, -- copper; C_Item.GetItemInfo's 11th value
		stats = fields.stats or {},
		tooltipLines = fields.tooltipLines,
		suffix = fields.suffix,
	}
	def.itemLevel = fields.itemLevel or def.reqLevel
	def.link = ("|cff1eff00|Hitem:%d::::::%s|h[%s]|h|r"):format(
		def.id,
		def.suffix and tostring(def.suffix) or "",
		def.name
	)
	Stub.itemsByLink[def.link] = def
	-- The live client resolves "item:ID" strings too; the verdict report leans on that for pasted ids.
	Stub.itemsByLink["item:" .. def.id] = def
	return def
end

-- Bags 1-4 stay empty, as on an unbagged alt.
function Stub.SetBackpack(defs)
	Stub.bags = { [0] = { slots = 16, items = {} } }
	for index, def in ipairs(defs) do
		Stub.bags[0].items[index] = def
	end
end

local function slotItem(bag, slot)
	local container = Stub.bags[bag]
	return container and container.items[slot]
end

--------------------------------------------------------------------------------
-- Globals
--------------------------------------------------------------------------------

function Stub.Install()
	Stub.printed = {}
	Stub.listeners = {}
	GetFramesRegisteredForEvent = function(event)
		return (table.unpack or unpack)(Stub.listeners[event] or {})
	end

	--[[
		Bags start empty every load, so a case that never lays one out sees an empty
		backpack rather than whatever the case before it left behind.

		itemsByLink is deliberately not cleared. Fixtures are built as arguments, before
		the load they are passed into, so wiping the registry here would orphan the very
		items the case is about -- their links would resolve to nothing and every one
		would scan as NOT_CACHED.
	]]
	Stub.bags = {}

	-- Each mail is { sender, subject, hasItem, wasRead, wasReturned, link }.
	Stub.inbox = {}
	GetInboxNumItems = function()
		return #Stub.inbox, #Stub.inbox
	end
	GetInboxHeaderInfo = function(index)
		local mail = Stub.inbox[index]
		if not mail then
			return nil
		end
		return nil, nil, mail.sender, mail.subject, 0, 0, 30, mail.hasItem, mail.wasRead, mail.wasReturned
	end
	GetInboxItemLink = function(index)
		local mail = Stub.inbox[index]
		return mail and mail.link
	end
	Ambiguate = function(name)
		return (name:gsub("%-.*$", ""))
	end

	--[[
		The TOC's own fields, which is where Data/Flavor.lua reads the flavor. Classic Era by
		default; a case wanting another client sets Stub.flavor before it loads. No Version
		field, so the add-on reads itself as a dev copy.
	]]
	Stub.flavor = Stub.flavor or "Vanilla"
	C_AddOns = {
		GetAddOnMetadata = function(_, field)
			if field == "X-Flavor" then
				return Stub.flavor
			end
			return nil
		end,
	}
	Enum = {
		SeasonID = { SeasonOfDiscovery = 2 },
		TooltipDataType = { Unit = 2 },
		PlayerInteractionType = { MailInfo = 17 },
	}

	--[[
		The unit tooltip has two hooks. With no processor the add-on hooks OnTooltipSetUnit, the
		older shape; a case wanting the processor sets Stub.useTooltipProcessor before it loads and
		reads the registered post-call back from Stub.tooltipPostCalls.
	]]
	Stub.tooltipPostCalls = {}
	if Stub.useTooltipProcessor then
		TooltipDataProcessor = {
			AddTooltipPostCall = function(dataType, fn)
				Stub.tooltipPostCalls[dataType] = fn
			end,
		}
	else
		TooltipDataProcessor = nil
	end

	-- Unit identity reads as secret on WoW Forever in combat; a case wanting that sets the flag.
	Stub.identitySecret = false
	C_Secrets = {
		ShouldUnitIdentityBeSecret = function()
			return Stub.identitySecret
		end,
	}
	C_Seasons = {
		GetActiveSeason = function()
			return Stub.season or 0
		end,
	}

	UISpecialFrames = {}
	tinsert = table.insert
	wipe = function(t)
		for key in pairs(t) do
			t[key] = nil
		end
		return t
	end
	strtrim = function(s)
		return (s:gsub("^%s+", ""):gsub("%s+$", ""))
	end
	-- WoW exposes this as a bare global; standalone Lua keeps it behind os.
	time = os.time
	-- What the add-on hands the client's error handler, read back by the cases that break something on purpose.
	Stub.errors = {}
	geterrorhandler = function()
		return function(message)
			table.insert(Stub.errors, message)
		end
	end

	--[[
		A clock the tests drive. It starts well past zero so the /who throttle, which
		compares against a lastSent of 0, does not reject the very first query of a case
		as too soon. Advance it to get a second query out.
	]]
	Stub.now = 100000
	GetTime = function()
		return Stub.now
	end

	LOCALIZED_CLASS_NAMES_MALE = {
		WARRIOR = "Warrior",
		PALADIN = "Paladin",
		HUNTER = "Hunter",
		ROGUE = "Rogue",
		PRIEST = "Priest",
		SHAMAN = "Shaman",
		MAGE = "Mage",
		WARLOCK = "Warlock",
		DRUID = "Druid",
		DEATHKNIGHT = "Death Knight",
		MONK = "Monk",
	}
	LOCALIZED_CLASS_NAMES_FEMALE = LOCALIZED_CLASS_NAMES_MALE

	--[[
		Alliance, so the absent-class filter has something to do: on Classic Era data it
		drops shamans for this faction and death knights for the whole client. A stub that
		reported no faction would memoize nothing and quietly test the unfiltered list.
	]]
	UnitFactionGroup = function()
		return "Alliance"
	end
	UnitClass = function()
		return "Mage", "MAGE"
	end
	Stub.playerLevel = 60
	UnitLevel = function()
		return Stub.playerLevel
	end

	--[[
		Resting gates the Given Away broadcast and its tooltip block, so it starts true: the sharing
		cases are about sharing, not about standing in the right place. A case that wants the gate
		shut sets Stub.resting = false, which is the raid and open-world state.
	]]
	Stub.resting = true
	IsResting = function()
		return Stub.resting
	end
	-- Combat is player state the way resting is: a case that wants the lockdown sets it.
	Stub.inCombat = false
	InCombatLockdown = function()
		return Stub.inCombat
	end
	GetRealmName = function()
		return "Test"
	end
	GetNormalizedRealmName = GetRealmName
	-- The Americas, so the data files pick the US realm clusters. "Test" is in none of them.
	GetCurrentRegion = function()
		return 1
	end

	--[[
		A named frame lands in _G, because that is how the scanning tooltip is read back: it
		indexes _G["PlayItForwardScanTooltipTextLeft"..i] rather than holding the font strings. A
		GameTooltip additionally renders a fixture's tooltipLines, so the suffix-parsing path can
		be driven end to end instead of stubbed at the answer.
	]]
	CreateFrame = function(kind, name, parent, _)
		local frame = newFrame()
		rawset(frame, "_parent", parent)
		if name then
			_G[name] = frame
			rawset(frame, "_name", name)
		end
		if kind == "GameTooltip" then
			local rendered = {}
			rawset(frame, "ClearLines", function()
				rendered = {}
			end)
			rawset(frame, "SetHyperlink", function(_, link)
				local def = Stub.itemsByLink[link]
				rendered = (def and def.tooltipLines) or {}
				for index, text in ipairs(rendered) do
					_G[(name or "") .. "TextLeft" .. index] = {
						GetText = function()
							return text
						end,
					}
				end
			end)
			rawset(frame, "NumLines", function()
				return #rendered
			end)
		end
		return frame
	end
	UIParent = newFrame()
	-- The shared kits call these at load and on hover: Options-Kit hooks a tooltip, Menu-Kit reads the cursor.
	hooksecurefunc = function() end
	GetCursorPosition = function()
		return 0, 0
	end
	MailFrame = newFrame()
	GameTooltip = newFrame()
	-- Its owner is real, so a menu closing can ask whether the tooltip is one of its own.
	rawset(GameTooltip, "SetOwner", function(self, owner)
		rawset(self, "_owner", owner)
	end)
	rawset(GameTooltip, "GetOwner", function(self)
		return rawget(self, "_owner")
	end)
	--[[
		WoW Forever's GameTooltip runs on tooltip data; the Classic clients expose the processor
		but keep the legacy scripts. A case wanting the Classic shape sets Stub.legacyTooltipFrames.
	]]
	if Stub.useTooltipProcessor and not Stub.legacyTooltipFrames then
		rawset(GameTooltip, "GetPrimaryTooltipData", function()
			return {}
		end)
	end

	GetLocale = function()
		return "enUS"
	end
	-- The header every diagnostics report opens with, in the client's four-value shape.
	GetBuildInfo = function()
		return "1.15.8", "67156", "Jan 1 2026", 11508
	end

	-- The game's quality names, which the gear cap's dropdown reads.
	ITEM_QUALITY2_DESC = "Uncommon"
	ITEM_QUALITY3_DESC = "Rare"
	ITEM_QUALITY4_DESC = "Epic"
	-- The prefixes the stat reader skips: a use, a proc or a set bonus is not a stat.
	ITEM_SPELL_TRIGGER_ONUSE = "Use:"
	ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
	ITEM_SET_BONUS = "Set: %s"
	-- The faction-standing line Features/Scan-Tooltip.lua holds a consumable back on.
	ITEM_REQ_REPUTATION = "Requires %s - %s"

	--[[
		The client's own stat names. Features/Scan-Tooltip.lua reads a "+N Something"
		line by looking Something up against these, which is what keeps it locale-safe,
		so a stub that defined only a few would test a name table narrower than the real
		one. Every key the Scan-Stats files use is here.
	]]
	ITEM_MOD_STRENGTH_SHORT = "Strength"
	ITEM_MOD_AGILITY_SHORT = "Agility"
	ITEM_MOD_INTELLECT_SHORT = "Intellect"
	ITEM_MOD_SPIRIT_SHORT = "Spirit"
	ITEM_MOD_STAMINA_SHORT = "Stamina"
	ITEM_MOD_ATTACK_POWER_SHORT = "Attack Power"
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "Ranged Attack Power"
	ITEM_MOD_SPELL_POWER_SHORT = "Spell Power"
	ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "Spell Damage"
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = "Healing"
	ITEM_MOD_HEALING_DONE_SHORT = "Healing"
	ITEM_MOD_HIT_RATING_SHORT = "Hit Rating"
	ITEM_MOD_HIT_SPELL_RATING_SHORT = "Spell Hit Rating"
	ITEM_MOD_CRIT_RATING_SHORT = "Critical Strike Rating"
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "Spell Critical Strike Rating"
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "Defense Rating"
	ITEM_MOD_DODGE_RATING_SHORT = "Dodge Rating"
	ITEM_MOD_BLOCK_RATING_SHORT = "Block Rating"
	ITEM_MOD_MANA_REGENERATION_SHORT = "Mana Regen"
	-- Mists' own wording: the short names lost "Rating" in Cataclysm.
	ITEM_MOD_HASTE_RATING_SHORT = "Haste"
	ITEM_MOD_EXPERTISE_RATING_SHORT = "Expertise"
	ITEM_MOD_MASTERY_RATING_SHORT = "Mastery"
	ITEM_MOD_PARRY_RATING_SHORT = "Parry"
	ITEM_MOD_RESILIENCE_RATING_SHORT = "PvP Resilience"
	ITEM_MOD_PVP_POWER_SHORT = "PvP Power"

	--[[
		The client's mail refusals, as UI_ERROR_MESSAGE delivers them. Real strings, so
		Features/Mail-Sender.lua matches against the same text the client sends rather
		than a paraphrase.
	]]
	ERR_MAIL_DATABASE_ERROR = "Internal mail database error!"
	ERR_MAIL_TARGET_NOT_FOUND = "Player not found."
	ERR_MAIL_TO_SELF = "You cannot send mail to yourself."
	ERR_MAIL_RECEPIENT_CANT_RECEIVE_MAIL = "Recipient cannot receive mail."
	-- No ERR_MAIL prefix, but a mail refusal all the same: observed on Forever 1.60.1.
	ERR_PLAYER_WRONG_FACTION = "Target is unfriendly."

	--[[
		The race table, enough of it for the faction filter on /who results: the client's own IDs,
		names and faction tags. Pandaren is listed under both factions, as the client lists it.
	]]
	local RACES = {
		[1] = { "Human", "Alliance" },
		[2] = { "Orc", "Horde" },
		[3] = { "Dwarf", "Alliance" },
		[4] = { "Night Elf", "Alliance" },
		[5] = { "Undead", "Horde" },
		[6] = { "Tauren", "Horde" },
		[25] = { "Pandaren", "Alliance" },
		[26] = { "Pandaren", "Horde" },
	}
	C_CreatureInfo = {
		GetRaceInfo = function(raceID)
			local race = RACES[raceID]
			return race and { raceName = race[1], raceID = raceID } or nil
		end,
		GetFactionInfo = function(raceID)
			local race = RACES[raceID]
			return race and { name = race[2], groupTag = race[2] } or nil
		end,
	}

	--[[
		A cold item cache answers nil, exactly as the client does for an item it has not
		resolved yet. Setting cached = false on a fixture is how a test reaches the
		scanner's NOT_CACHED branch, which is otherwise unreachable outside the game.
	]]
	local function getItemInfo(link)
		local def = Stub.itemsByLink[link]
		if not def or def.cached == false then
			return nil
		end
		return def.name,
			def.link,
			def.quality,
			def.itemLevel,
			def.reqLevel,
			"",
			"",
			1,
			def.equipLoc,
			"",
			def.sellPrice or 0,
			def.classID,
			def.subclassID,
			def.bindType
	end

	--[[
		True when the item has an equip slot, the way the client answers it. Generosity:RecordSend
		leans on this to count item level for gear only, so a consumable (equipLoc "") must come
		back false rather than being told apart some other way.
	]]
	local function isEquippableItem(link)
		local def = Stub.itemsByLink[link]
		return def ~= nil and def.equipLoc ~= nil and def.equipLoc ~= ""
	end

	-- The Classic Era shape: the stats reader is a bare global, and C_Item has no GetItemStats.
	GetItemStats = function(link)
		local def = Stub.itemsByLink[link]
		return def and def.stats or {}
	end

	-- The Diagnostics validator resolves its spell and quest readers at load; absent ones leave blank cells.
	-- The one spell the add-on names, by the ID in each flavor folder's Game-IDs file.
	C_Spell = {
		GetSpellName = function(spellID)
			return ({ [13262] = "Disenchant" })[spellID]
		end,
	}
	C_QuestLog = {}

	C_Item = {
		GetItemInfo = getItemInfo,
		IsEquippableItem = isEquippableItem,
		GetItemInfoInstant = function(link)
			local def = Stub.itemsByLink[link]
			return def and def.id
		end,
	}

	C_Container = {
		GetContainerNumSlots = function(bag)
			local container = Stub.bags[bag]
			return container and container.slots or 0
		end,
		GetContainerItemLink = function(bag, slot)
			local def = slotItem(bag, slot)
			return def and def.link
		end,
		GetContainerItemInfo = function(bag, slot)
			local def = slotItem(bag, slot)
			if not def then
				return nil
			end
			return { stackCount = def.count, isBound = def.isBound }
		end,
		--[[
			Attaches to the letter. Two things the real call does that matter here.

			It does not empty the slot: the item is reserved by the open mail and the bag
			only reports it gone once the server confirms the send.

			And it writes the item's name into an empty subject box. Anything filling that box
			has to do it after this, and modelling it here is what lets a case prove the
			ordering rather than assume it.
		]]
		UseContainerItem = function(bag, slot)
			local def = slotItem(bag, slot)
			Stub.attached = def and def.link
			if def and SendMailSubjectEditBox and (SendMailSubjectEditBox.shownText or "") == "" then
				SendMailSubjectEditBox:SetText(def.name)
			end
		end,
	}

	--------------------------------------------------------------------------------
	-- Outgoing mail
	--------------------------------------------------------------------------------

	Stub.sent = {}
	Stub.attached = nil

	GetMoney = function()
		return 10000
	end
	MailFrameTab_OnClick = function() end
	SendMailFrame = newFrame()
	SendMailFrame:Show()
	--[[
		The panel's own boxes, which the sender fills so the player can see what is going.

		The body is deliberately the CLASSIC shape and only that. On 1.15.8 there is no
		SendMailBodyEditBox -- that name arrives with Dragonflight -- and the body lives
		behind MailEditBox:GetEditBox(). Defining both here would let a resolver that only
		knows the retail name pass a test it fails in the game: To and Subject filled, the
		body empty.
	]]
	SendMailNameEditBox = newFrame()
	SendMailSubjectEditBox = newFrame()
	SendMailBodyEditBox = nil

	local bodyBox = newFrame()
	MailEditBox = newFrame()
	rawset(MailEditBox, "GetEditBox", function()
		return bodyBox
	end)
	Stub.MailBodyBox = bodyBox
	ClearSendMail = function()
		Stub.attached = nil
	end
	GetSendMailItem = function(index)
		return index == 1 and Stub.attached or nil
	end

	--[[
		THE ITEM STAYS IN THE BAG, AND THAT IS THE POINT.

		The client removes it only when the server confirms, which lands after
		MAIL_SUCCESS -- Features/Mail-Sender.lua depends on that ordering. So a test firing
		MAIL_SUCCESS sees exactly what the add-on sees at that instant: a delivered item still
		sitting in its slot. Emptying the slot here would quietly repair the race the
		post-delivery refresh has to survive.

		Tests/Mailbox-Gate.lua drives the bag catching up by hand, with SetBackpack and a
		BAG_UPDATE, which is the client's real second step.
	]]
	SendMail = function(recipient, subject, body)
		table.insert(Stub.sent, { recipient = recipient, subject = subject, body = body, link = Stub.attached })
		Stub.attached = nil
	end

	--[[
		Timers never fire on their own. Every one the add-on sets is a deadline for
		something a test drives directly, so a timer that ran would race the case rather
		than support it; Stub.FireTimers is there for a case that wants them run.
	]]
	Stub.timers = {}
	--[[
		Runs every timer waiting, once. Taken off the list first, so a timer that sets
		another -- the Find Recipients lock does, on every press -- does not run inside
		this call and spin.
	]]
	Stub.FireTimers = function()
		local pending = Stub.timers
		Stub.timers = {}
		for _, timer in ipairs(pending) do
			if timer.fn and not timer.canceled then
				timer.fn()
				-- A ticker fires once per call and stays queued until it cancels itself.
				if timer.repeating and not timer.canceled then
					table.insert(Stub.timers, timer)
				end
			end
		end
	end
	C_Timer = {
		NewTimer = function(delay, fn)
			local timer = { delay = delay, fn = fn, canceled = false }
			timer.Cancel = function()
				timer.canceled = true
			end
			table.insert(Stub.timers, timer)
			return timer
		end,
		After = function(delay, fn)
			table.insert(Stub.timers, { delay = delay, fn = fn, Cancel = function() end })
		end,
		NewTicker = function(delay, fn)
			local timer = { delay = delay, fn = fn, canceled = false, repeating = true }
			timer.Cancel = function()
				timer.canceled = true
			end
			table.insert(Stub.timers, timer)
			return timer
		end,
	}

	--------------------------------------------------------------------------------
	-- /who
	--------------------------------------------------------------------------------

	--[[
		Queries go in, seeded results come out. SendWho only records: the answer arrives
		on WHO_LIST_UPDATE, which the case fires when it is ready, because that is the
		shape of the real thing and the add-on's stepper is built around the gap.

		Stub.whoResults is what the *next* answer will contain, whatever was asked. A
		case that cares which zone was queried reads Stub.whoQueries. Stub.whoTotal is
		how many the server says matched, nil for "exactly what was sent": set it above
		the count to answer as a capped query, which leaves the rest of the plan standing.
	]]
	Stub.whoQueries = {}
	Stub.whoResults = {}
	Stub.whoTotal = nil
	FriendsFrame = newFrame()
	rawset(FriendsFrame, "_name", "FriendsFrame")
	-- FrameXML's FriendsFrame_OnLoad registers this; opening on an answer is what the add-on suppresses.
	FriendsFrame:RegisterEvent("WHO_LIST_UPDATE")
	--[[
		On Forever's Retail-based UI the panel opened over the mailbox with both named frames deaf,
		so something else hears the answer there. Anonymous on purpose -- no name to look it up by.
	]]
	Stub.otherWhoListener = newFrame()
	Stub.otherWhoListener:RegisterEvent("WHO_LIST_UPDATE")
	HideUIPanel = function(panel)
		panel:Hide()
	end

	--[[
		Addon messaging for the Given Away broadcast. RegisterAddonMessagePrefix answers true, as the
		client does when the prefix table has room; SendAddonMessage records rather than sends, so a
		case can read Stub.addonMessages to see what went over YELL and with which prefix.
	]]
	Stub.addonMessages = {}
	C_ChatInfo = {
		RegisterAddonMessagePrefix = function()
			return true
		end,
		SendAddonMessage = function(prefix, message, channel, target)
			table.insert(Stub.addonMessages, {
				prefix = prefix,
				message = message,
				channel = channel,
				target = target,
			})
		end,
	}

	--[[
		Unit reads for the tooltip block. The player is "Tester" on realm "Test"; other units are
		looked up in Stub.unitsByToken, which a tooltip case seeds. Absent that table, only "player"
		resolves, which is all the loaded files touch at load time.
	]]
	UnitName = function(unit)
		if unit == "player" then
			return "Tester"
		end
		local person = Stub.unitsByToken and Stub.unitsByToken[unit]
		if person then
			return person.name, person.realm
		end
		return nil
	end
	UnitIsPlayer = function(unit)
		if unit == "player" then
			return true
		end
		local person = Stub.unitsByToken and Stub.unitsByToken[unit]
		return person ~= nil and person.isPlayer ~= false
	end

	--[[
		Area names as an enUS client answers them, for every area the zone tables name. The search
		asks the client for each one, so a case reads zones by their English names.
	]]
	local AREA_NAMES = {
		[1] = "Dun Morogh",
		[3] = "Badlands",
		[4] = "Blasted Lands",
		[8] = "Swamp of Sorrows",
		[10] = "Duskwood",
		[11] = "Wetlands",
		[12] = "Elwynn Forest",
		[14] = "Durotar",
		[15] = "Dustwallow Marsh",
		[16] = "Azshara",
		[17] = "The Barrens",
		[28] = "Western Plaguelands",
		[33] = "Stranglethorn Vale",
		[36] = "Alterac Mountains",
		[38] = "Loch Modan",
		[40] = "Westfall",
		[41] = "Deadwind Pass",
		[44] = "Redridge Mountains",
		[45] = "Arathi Highlands",
		[46] = "Burning Steppes",
		[47] = "The Hinterlands",
		[51] = "Searing Gorge",
		[65] = "Dragonblight",
		[66] = "Zul'Drak",
		[67] = "The Storm Peaks",
		[85] = "Tirisfal Glades",
		[130] = "Silverpine Forest",
		[139] = "Eastern Plaguelands",
		[141] = "Teldrassil",
		[148] = "Darkshore",
		[210] = "Icecrown",
		[215] = "Mulgore",
		[267] = "Hillsbrad Foothills",
		[331] = "Ashenvale",
		[357] = "Feralas",
		[361] = "Felwood",
		[394] = "Grizzly Hills",
		[400] = "Thousand Needles",
		[405] = "Desolace",
		[406] = "Stonetalon Mountains",
		[440] = "Tanaris",
		[490] = "Un'Goro Crater",
		[495] = "Howling Fjord",
		[618] = "Winterspring",
		[1377] = "Silithus",
		[3430] = "Eversong Woods",
		[3433] = "Ghostlands",
		[3483] = "Hellfire Peninsula",
		[3518] = "Nagrand",
		[3519] = "Terokkar Forest",
		[3520] = "Shadowmoon Valley",
		[3521] = "Zangarmarsh",
		[3522] = "Blade's Edge Mountains",
		[3523] = "Netherstorm",
		[3524] = "Azuremyst Isle",
		[3525] = "Bloodmyst Isle",
		[3537] = "Borean Tundra",
		[3711] = "Sholazar Basin",
		[16004] = "Mount Hyjal",
		[16591] = "Riverglades",
		[16593] = "Zephras Isle",
		-- Two instances from the flavor folders' INSTANCE_AREAS, enough for Who:Placement to tell a dungeon from a capital.
		[1581] = "The Deadmines",
		[718] = "Wailing Caverns",
	}
	C_Map = {
		GetAreaInfo = function(areaID)
			return AREA_NAMES[areaID]
		end,
	}

	C_FriendList = {
		SendWho = function(filter)
			table.insert(Stub.whoQueries, filter)
		end,
		SetWhoToUi = function() end,
		GetNumWhoResults = function()
			return #Stub.whoResults, Stub.whoTotal or #Stub.whoResults
		end,
		GetWhoInfo = function(index)
			local person = Stub.whoResults[index]
			if not person then
				return nil
			end
			return {
				fullName = person.name,
				level = person.level,
				filename = person.class,
				classStr = person.class,
				raceStr = person.race,
				--[[
					Unset unless the case sets it: an area the zone table does not list ranks as a
					capital or a dungeon (Who:PlacementRank), and keeps the search going for anybody
					holding an item, which only the placement cases want.
				]]
				area = person.area,
				fullGuildName = person.guild,
			}
		end,
	}

	--[[
		The guild roster, the second recipient source. A case seeds Stub.guild with rows; absent
		one the player is in no guild, which is what every case that never mentions a guild wants.

		GetGuildRosterInfo's eleventh return is the class TOKEN and its fifth the localized name,
		so a row carrying no class models the one gap the reader treats as unreadable.
		GetGuildRosterLastOnline answers the way the client does: nothing at all for somebody
		online, and four duration components otherwise, never a total.
	]]
	Stub.guild = nil
	Stub.guildRosterRequests = 0
	IsInGuild = function()
		return Stub.guild ~= nil
	end
	-- The guild's name, for the saved guild list; a case can rename it with Stub.guildName.
	Stub.guildName = nil
	GetGuildInfo = function(unit)
		if unit ~= "player" or Stub.guild == nil then
			return nil
		end
		return Stub.guildName or "Test Guild", "Member", 1
	end
	GetNumGuildMembers = function()
		return Stub.guild and #Stub.guild or 0
	end
	GetGuildRosterInfo = function(index)
		local member = Stub.guild and Stub.guild[index]
		if not member then
			return nil
		end
		return member.name,
			"Member",
			1,
			member.level,
			member.class and member.class:lower():gsub("^%l", string.upper) or "Warrior",
			member.zone, -- unset unless the case sets it, as /who's area above
			"",
			"",
			member.online or false,
			0,
			member.class
	end
	GetGuildRosterLastOnline = function(index)
		local member = Stub.guild and Stub.guild[index]
		if not member or member.online then
			return nil
		end
		return member.years or 0, member.months or 0, member.daysAgo or 0, member.hours or 0
	end
	C_GuildInfo = {
		GuildRoster = function()
			Stub.guildRosterRequests = Stub.guildRosterRequests + 1
		end,
	}

	-- The slash registry is just a table the client reads; a case types /pif by calling into it.
	SlashCmdList = {}

	--[[
		The modern Settings panel, down to its one sharp edge: OpenToCategory reaches the
		protected OpenSettingsPanel(), which the client blocks from add-on code in combat.
		The stub raises the block as an error so a case that trips it fails the way the
		game does -- ADDON_ACTION_BLOCKED in the player's face -- rather than recording
		an open that the client would never have performed.
	]]
	Stub.settingsOpened = {}
	Settings = {
		OpenToCategory = function(categoryID)
			if Stub.inCombat then
				error("ADDON_ACTION_BLOCKED: OpenSettingsPanel()")
			end
			table.insert(Stub.settingsOpened, categoryID)
		end,
	}

	--[[
		AceLocale, reduced to what the add-on asks of it. GetLocale hands back a table
		that errors on an unknown key rather than answering nil, so a status line
		referring to a string nobody added fails in the test that renders it instead of
		printing "nil" in the game.
	]]
	local locales = {}
	LibStub = function(name)
		if name == "AceLocale-3.0" then
			return {
				NewLocale = function(_, addon)
					locales[addon] = locales[addon] or {}
					return locales[addon]
				end,
				GetLocale = function(_, addon)
					return setmetatable({}, {
						__index = function(_, key)
							local value = locales[addon] and locales[addon][key]
							if value == nil then
								error(("no locale string for %q"):format(tostring(key)), 2)
							end
							return value
						end,
					})
				end,
			}
		end
		--[[
			The config libraries, answered with catch-alls: registering tables and building
			panels is Ace's business and no case asserts on it. The options files only
			need their file-scope LibStub calls to land somewhere.
		]]

		if
			name == "AceConfig-3.0"
			or name == "AceConfigDialog-3.0"
			or name == "AceConfigRegistry-3.0"
			or name == "AceGUI-3.0"
		then
			return newFrame()
		end
		error("no stub for LibStub library " .. tostring(name), 2)
	end
end

return Stub
