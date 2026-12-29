local _, ns = ...
local L = ns.L

ns.Scanner = {}
local Scanner = ns.Scanner

ns.Bags = ns.Bags or {}
local Bags = ns.Bags

--[[
	The item IDs the last full scan rejected as NOT_CACHED: the only items whose arriving info can
	change what a scan returns. Features/Match-List.lua rescans on GET_ITEM_INFO_RECEIVED for these
	alone, since that event fires for every item the client loads, from any source.
]]
local pendingItems = {}

function Scanner:IsPending(itemID)
	return itemID ~= nil and pendingItems[itemID] == true
end

local BOE_BINDTYPES = { [0] = true, [2] = true } -- 0 = no bind, 2 = Bind on Equip
local NUM_BAGS = 4 -- 0..4 (Classic Era: backpack + 4 bags, no reagent bag)
local CONSUMABLE_CLASS, WEAPON_CLASS, ARMOR_CLASS = 0, 2, 4 -- GetItemInfo classID

--[[
	Why a slot was passed over. Diagnostic identifiers for the Bag Scan export: never shown to a
	player, never localized, and always the actual reason rather than a code that is merely true.
]]
local REJECT = {
	EMPTY_SLOT = "EMPTY_SLOT",
	NOT_CACHED = "NOT_CACHED",
	CONSUMABLES_DISABLED = "CONSUMABLES_DISABLED",
	KIND_DISABLED = "KIND_DISABLED",
	CONSUMABLE_NOT_LISTED = "CONSUMABLE_NOT_LISTED",
	NO_USE_LEVEL = "NO_USE_LEVEL",
	LEVEL_GAP = "LEVEL_GAP",
	GEAR_DISABLED = "GEAR_DISABLED",
	WRONG_CLASS = "WRONG_CLASS",
	BELOW_MIN_RARITY = "BELOW_MIN_RARITY",
	ABOVE_MAX_RARITY = "ABOVE_MAX_RARITY",
	NOT_EQUIPPABLE = "NOT_EQUIPPABLE",
	BIND_ON_PICKUP = "BIND_ON_PICKUP",
	BIND_ON_USE = "BIND_ON_USE",
	QUEST_ITEM = "QUEST_ITEM",
	SOULBOUND = "SOULBOUND",
	REPUTATION_LOCKED = "REPUTATION_LOCKED",
	NEVER_GIVE = "NEVER_GIVE",
	KEEP_IN_BAGS = "KEEP_IN_BAGS",
}
Scanner.REJECT = REJECT

--[[
	Bind on use gets its own code because those items are still fully tradeable: excluding them is
	this add-on's policy rather than the client's rule.
]]
local BIND_REJECT = {
	[1] = REJECT.BIND_ON_PICKUP,
	[3] = REJECT.BIND_ON_USE,
	[4] = REJECT.QUEST_ITEM,
}

--[[
	One itemID -> definition lookup across every consumable table, turning the data files'
	positional rows into named fields. Form travels with each row because what a consumable
	restores is not enough to say what it is: forty-odd Scan-Food rows restore mana and every
	one is water, so "restores mana" alone would put mages behind priests for a bottle of water.
	A scroll's fourth field is the stat it buffs rather than anything it restores, and an oil or
	stone's is who it enhances a weapon for, so each table names the field its fourth column fills.

	KINDS ARE NOT FORM. Form is the table a row came from, and Features/Match-Derivations.lua
	matches its rules on it. Kinds are the player's switches in ns.CONSUMABLE_KIND_ORDER, and
	the food table splits across two of them: what restores mana is drink, and what restores both
	is food and drink at once, offered while either switch is on.
]]
local FOOD_KINDS = { MANA = { "DRINK" }, BOTH = { "FOOD", "DRINK" } }

-- kinds is a list, or for food a lookup by what the row restores, with the list beside it as the fallback.
local CONSUMABLE_TABLES = {
	{ table = "FOOD_AND_WATER", form = "FOOD", effect = "restores", kinds = { "FOOD" }, kindsBy = FOOD_KINDS },
	{ table = "POTIONS", form = "POTION", effect = "restores", kinds = { "POTION" } },
	{ table = "SCROLLS", form = "SCROLL", effect = "buffs", kinds = { "SCROLL" } },
	{ table = "OILS_AND_STONES", form = "OIL_STONE", effect = "enhances", kinds = { "OIL_STONE" } },
}

local consumableByID
local function ConsumableIndex()
	if consumableByID then
		return consumableByID
	end
	consumableByID = {}
	for _, source in ipairs(CONSUMABLE_TABLES) do
		for _, row in ipairs(ns.Data[source.table]) do
			consumableByID[row[1]] = {
				id = row[1],
				quality = row[2],
				useLevel = row[3],
				[source.effect] = row[4],
				form = source.form,
				kinds = (source.kindsBy and source.kindsBy[row[4]]) or source.kinds,
			}
		end
	end
	return consumableByID
end

--[[
	Whether a consumable needs a faction standing, by item ID. The requirement belongs to the item,
	so one tooltip read answers it for the session; a read that rendered nothing is not kept, since
	an item still loading would otherwise pass for one with no requirement.
]]
local reputationLocked = {}

local function IsReputationLocked(itemID, link)
	local known = reputationLocked[itemID]
	if known ~= nil then
		return known
	end
	local line, rendered = ns.Tooltip:RequiredReputation(link)
	if rendered then
		reputationLocked[itemID] = line ~= nil
	end
	return line ~= nil
end

-- Any one switch on is enough: a food that restores mana too is listed under Food or Drink.
local function AnyKindOn(kinds)
	local switches = ns.db.profile.consumableKinds
	for _, kind in ipairs(kinds) do
		if switches[kind] then
			return true
		end
	end
	return false
end

--[[
	GetItemStats first, then the tooltip overlaid: GetItemStats ignores an item's random suffix, so
	a rolled green comes back statless from it. Merged by max per stat, never sum -- both report
	the same stat on a fixed-stat item and summing would double it. Each source's answer also comes
	back separately, since the merge is lossy.
]]
local function NormalizedStats(link)
	local api = {}
	for key, value in pairs(ns.GetItemStats(link) or {}) do
		local token = ns.Data.STAT_MAP[key]
		if token then
			api[token] = (api[token] or 0) + value
		end
	end

	local tooltip, source, lines, unread = ns.Tooltip:Stats(link)

	local out = {}
	for token, value in pairs(api) do
		out[token] = value
	end
	for token, value in pairs(tooltip) do
		if value > (out[token] or 0) then
			out[token] = value
		end
	end

	-- Raw lines only when nothing parsed: the one case where read failure and no stats look alike.
	local unparsed = next(tooltip) == nil and lines or nil

	--[[
		unread travels always: a line that looked like a stat and resolved to no token is a gap in
		the name table, and an item can have that gap on one line while reading three cleanly.
	]]
	return out, { source = source, api = api, tooltip = tooltip, lines = unparsed, unread = unread }
end

--[[
	Which item this is, not what it is called: two "Ivycloth Robe" in different slots are two items.
	Slot and link together, because neither alone holds -- a slot is reused the moment its item is
	mailed, and a link is shared by every copy of a plain item. Stable across a rescan, which is
	how a pairing survives one.
]]
local function ItemUID(bag, slot, link)
	return ("%d:%d:%s"):format(bag or -1, slot or -1, link or "")
end

--[[
	The hard filter for one bag slot, everything except reading stats. Local on purpose: a statless
	gear record reaching the matcher reads as a parse failure, so Scanner:Classify is the way in.

	The player's own rules come last, Never Give Away and then the level rule, so either reason
	means the item would be offered without it. The window's Held back line counts on that.
]]
local function FilterSlot(bag, slot)
	local link = ns.GetItemLink(bag, slot)
	if not link then
		return nil, REJECT.EMPTY_SLOT
	end

	local slotInfo = ns.GetItemInfoC(bag, slot)
	local count = slotInfo and slotInfo.stackCount
	local isBound = slotInfo and slotInfo.isBound

	local name, _, quality, itemLevel, reqLevel, _, _, _, equipLoc, _, _, classID, subclassID, bindType =
		C_Item.GetItemInfo(link)
	if not name then
		-- Not in the client's item cache yet; GET_ITEM_INFO_RECEIVED rescans while the window is open (Features/Match-List.lua).
		local itemID = ns.GetInfoInstant(link)
		if itemID then
			pendingItems[itemID] = true
		end
		return nil, REJECT.NOT_CACHED
	end

	local itemID = ns.GetInfoInstant(link)

	local consumable = ConsumableIndex()[itemID]
	if consumable then
		if not ns.db.profile.includeConsumables then
			return nil, REJECT.CONSUMABLES_DISABLED
		end
		if not AnyKindOn(consumable.kinds) then
			return nil, REJECT.KIND_DISABLED
		end
		--[[
			A useLevel of 0 is the database's RequiredLevel, not the level the consumable is
			worth having: Bountiful Feast and Delicious Chocolate Cake both carry it. Banding on
			it gives levels 1 to 3, which sits entirely below the recipient floor of 5 that
			MIN_RECIPIENT_LEVEL sets, so no pooled player can ever fall inside it and the item
			sits on the list forever. Held back until a real level is sourced for those rows,
			rather than offered to nobody.
		]]
		if (consumable.useLevel or 0) <= 0 then
			return nil, REJECT.NO_USE_LEVEL
		end
		if isBound then
			return nil, REJECT.SOULBOUND
		end
		--[[
			"Requires Argent Dawn - Friendly": most recipients lack the standing, so the mail would
			deliver food they can't eat.
		]]
		if IsReputationLocked(itemID, link) then
			return nil, REJECT.REPUTATION_LOCKED
		end
		if Bags:IsNeverGive(itemID) then
			return nil, REJECT.NEVER_GIVE
		end
		--[[
			A gap of zero is the "All Consumables" stop, and it lifts the level rule outright
			rather than tightening it to nothing: tested as a gap it would still demand the player
			be at or above the item's own level, so a low character could never pass on the
			high-level potions they have least use for. Every other stop reads "at least this far
			past it", so an item less than the gap past its level is held back.
		]]
		local gap = ns.db.profile.consumableLevelGap
		if gap > 0 and (UnitLevel("player") or 1) - consumable.useLevel < gap then
			return nil, REJECT.LEVEL_GAP
		end
		return {
			kind = "consumable",
			link = link,
			bag = bag,
			slot = slot,
			uid = ItemUID(bag, slot, link),
			itemID = itemID,
			name = name,
			count = count or 1,
			def = consumable,
		}
	end

	-- Before the gear toggle, or a bandage scanned with gear off comes back GEAR_DISABLED.
	if classID == CONSUMABLE_CLASS then
		return nil, REJECT.CONSUMABLE_NOT_LISTED
	end

	--[[
		Weapons and armor only, as a positive check on classID. Do not relax to "has an equip slot"
		-- recipes carry one on this client, which puts crafting plans in the giftable list.
	]]
	if not ns.db.profile.includeGear then
		return nil, REJECT.GEAR_DISABLED
	end
	if classID ~= WEAPON_CLASS and classID ~= ARMOR_CLASS then
		return nil, REJECT.WRONG_CLASS
	end
	if quality < ns.Data.MIN_RARITY then
		return nil, REJECT.BELOW_MIN_RARITY
	end
	if quality > ns.db.profile.maxRarity then
		return nil, REJECT.ABOVE_MAX_RARITY
	end
	if not equipLoc or equipLoc == "" then
		return nil, REJECT.NOT_EQUIPPABLE
	end
	if not BOE_BINDTYPES[bindType or 0] then
		-- The fallback covers a bindType this table does not know, which we cannot vouch for.
		return nil, BIND_REJECT[bindType] or REJECT.BIND_ON_PICKUP
	end
	if isBound then
		return nil, REJECT.SOULBOUND
	end
	if Bags:IsNeverGive(itemID) then
		return nil, REJECT.NEVER_GIVE
	end

	return {
		kind = "gear",
		link = link,
		bag = bag,
		slot = slot,
		uid = ItemUID(bag, slot, link),
		itemID = itemID,
		name = name,
		count = 1,
		quality = quality,
		reqLevel = reqLevel or 1,
		-- Read here rather than per eligible class: Matcher:Score adds it to weapon-matrix items' scores.
		itemLevel = itemLevel,
		equipLoc = equipLoc,
		classID = classID,
		subclassID = subclassID,
	}
end

--[[
	The filter above with the item's stats read and attached. Returns nil plus a reject code, not a
	bare nil: "consumables are switched off" and "already soulbound" is what a player actually asks.
]]
function Scanner:Classify(bag, slot)
	local record, reason = FilterSlot(bag, slot)
	if not record then
		return nil, reason
	end
	if record.kind == "gear" then
		-- The expensive half: one tooltip per item, bounded by what cleared the filter.
		record.stats, record.statRead = NormalizedStats(record.link)
	end
	return record
end

-- A gear record straight from a link, with no bag slot behind it. Used by the Item Verdict report.
function Scanner:Describe(link)
	local name, _, quality, itemLevel, reqLevel, _, _, _, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
	if not name then
		return nil
	end
	local stats, statRead = NormalizedStats(link)
	return {
		kind = "gear",
		link = link,
		name = name,
		itemID = ns.GetInfoInstant(link),
		quality = quality,
		reqLevel = reqLevel or 1,
		itemLevel = itemLevel,
		equipLoc = equipLoc,
		classID = classID,
		subclassID = subclassID,
		stats = stats,
		statRead = statRead,
	}
end

local function EachSlot(fn)
	for bag = 0, NUM_BAGS do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			fn(bag, slot, Scanner:Classify(bag, slot))
		end
	end
end

--------------------------------------------------------------------------------
-- Keep in Bags
--------------------------------------------------------------------------------

Bags.KEEP_ORDER = { 0, 5, 10, 20 }

local function KeepAmount(def)
	local profile = ns.db.profile
	local keep = 0
	for _, kind in ipairs(def.kinds or {}) do
		if profile.consumableKinds[kind] then
			keep = math.max(keep, (profile.keepInBags or {})[kind] or 0)
		end
	end
	return keep
end

--[[
	Mail attaches a whole slot, so stacks are never split. Largest first, each offered only while
	the rest still covers keep: carrying 5 and 3 with 5 kept offers the 3.
]]
function Bags.OfferedStacks(counts, keep)
	local offered = {}
	local remaining = 0
	local byLargest = {}
	for index, count in ipairs(counts) do
		remaining = remaining + count
		byLargest[#byLargest + 1] = index
	end
	-- Ties keep bag order, so the same bags always offer the same stacks.
	table.sort(byLargest, function(a, b)
		if counts[a] ~= counts[b] then
			return counts[a] > counts[b]
		end
		return a < b
	end)
	for _, index in ipairs(byLargest) do
		if remaining - counts[index] >= keep then
			offered[index] = true
			remaining = remaining - counts[index]
		end
	end
	return offered
end

local function HeldBack(records)
	local byItem, order = {}, {}
	for _, record in ipairs(records) do
		if record.kind == "consumable" then
			local group = byItem[record.itemID]
			if not group then
				group = {}
				byItem[record.itemID] = group
				order[#order + 1] = record.itemID
			end
			group[#group + 1] = record
		end
	end
	local held = {}
	for _, itemID in ipairs(order) do
		local group = byItem[itemID]
		local keep = KeepAmount(group[1].def)
		if keep > 0 then
			local counts = {}
			for index, record in ipairs(group) do
				counts[index] = record.count or 1
			end
			local offered = Bags.OfferedStacks(counts, keep)
			for index, record in ipairs(group) do
				if not offered[index] then
					held[record.uid] = true
				end
			end
		end
	end
	return held
end

--------------------------------------------------------------------------------
-- Scans
--------------------------------------------------------------------------------

-- The giftable items, then how many bag slots each of the player's own rules alone held back, by reject code.
function Scanner:Scan()
	wipe(pendingItems)
	local records = {}
	local counts = { [REJECT.LEVEL_GAP] = 0, [REJECT.KEEP_IN_BAGS] = 0, [REJECT.NEVER_GIVE] = 0 }
	EachSlot(function(_, _, record, reason)
		if record then
			table.insert(records, record)
		elseif counts[reason] then
			counts[reason] = counts[reason] + 1
		end
	end)
	local held = HeldBack(records)
	local items = {}
	for _, record in ipairs(records) do
		if held[record.uid] then
			counts[REJECT.KEEP_IN_BAGS] = counts[REJECT.KEEP_IN_BAGS] + 1
		else
			table.insert(items, record)
		end
	end
	return items, counts
end

--[[
	Every occupied bag slot with its record or its reason code, for the Bag Scan export where the
	rejected rows are the point. Empty slots are left out: not a rejection, only padding.
]]
function Scanner:ScanAll()
	local rows = {}
	local records = {}
	EachSlot(function(bag, slot, record, reason)
		if record or reason ~= REJECT.EMPTY_SLOT then
			table.insert(rows, {
				bag = bag,
				slot = slot,
				link = ns.GetItemLink(bag, slot),
				item = record,
				reason = reason,
			})
			if record then
				records[#records + 1] = record
			end
		end
	end)
	local held = HeldBack(records)
	for _, row in ipairs(rows) do
		if row.item and held[row.item.uid] then
			row.item, row.reason = nil, REJECT.KEEP_IN_BAGS
		end
	end
	return rows
end

--------------------------------------------------------------------------------
-- Never Give Away
--------------------------------------------------------------------------------

function Bags:IsNeverGive(itemID)
	local list = itemID and ns.db and ns.db.profile.neverGive
	return list ~= nil and list[itemID] == true
end

function Bags:NeverGiveList()
	local out = {}
	for itemID in pairs(ns.db and ns.db.profile.neverGive or {}) do
		out[#out + 1] = itemID
	end
	return out
end

local function Changed()
	ns.UI:Rescan()
	if ns.RefreshSettings then
		ns.RefreshSettings()
	end
end

function Bags:NeverGive(itemID, link)
	if not itemID then
		return
	end
	ns.db.profile.neverGive[itemID] = true
	link = link or select(2, C_Item.GetItemInfo(itemID)) or ("item:" .. itemID)
	ns:PrintMessage(L["CHAT_NEVER_GIVE"]:format(link, L["TAB_GIVE_AWAY"]))
	Changed()
end

function Bags:GiveAgain(itemID)
	ns.db.profile.neverGive[itemID] = nil
	Changed()
end
