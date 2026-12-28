--[[
	Sharing the Given Away tally with nearby players. The wire is addon messages, over YELL
	except on WoW Forever: a
	crafted CHAT_MSG_ADDON is fed through the real handler and the peers cache read back, and the
	shareStats gate is checked from both sides -- off suppresses our own broadcast, on lets it out,
	and a ping is answered either way subject to sharing. GetTime is the stub clock, so the throttles
	are quiet on a first call.
]]

local Harness = require("Harness")
local test, check, equal = Harness.test, Harness.check, Harness.equal
local Stub = Harness.Stub

local function load()
	return Harness.LoadAddon(ADDON_ROOT)
end

-- The peers cache is keyed, not an array, so its size is a count rather than a length.
local function count(peers)
	local n = 0
	for _ in pairs(peers) do
		n = n + 1
	end
	return n
end

--------------------------------------------------------------------------------

test("a stats broadcast from a peer lands in the peers cache", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|12|340|560|78900", "YELL", "Robin-Grobbulus")

	local peer = ns.Generosity:Peer("Robin-Grobbulus")
	check(peer ~= nil, "the peer was cached")
	equal(peer.gifts, 12, "gifts parsed")
	equal(peer.items, 340, "items parsed")
	equal(peer.itemLevels, 560, "item levels parsed")
	equal(peer.value, 78900, "value parsed")
end)

--[[
	A realm-less sender is keyed to our own realm, and reachable by either form of the key: Classic
	realms are all connected, so the suffix is never a filter.
]]
test("a realm-less sender is keyed to our realm", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|1|2|3|4", "YELL", "Keefe")

	check(ns.Generosity:Peer("Keefe") ~= nil, "found by the bare name")
	check(ns.Generosity:Peer("Keefe-Test") ~= nil, "and by the fully-qualified key")
end)

test("another add-on's prefix is ignored", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", "SomeoneElse", "1|S|9|9|9|9", "YELL", "Robin-Grobbulus")

	check(ns.Generosity:Peer("Robin-Grobbulus") == nil, "not cached")
end)

--[[
	WoW Forever can hand over a secret payload, which throws when compared. The handler checks
	issecretvalue first and skips the message whole.
]]
test("a secret payload is skipped without an error", function()
	local ns = load()
	local secret = {}
	rawset(_G, "issecretvalue", function(value)
		return value == secret
	end)

	local ok = pcall(ns.fire, "CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, secret, "YELL", "Robin-Grobbulus")
	rawset(_G, "issecretvalue", nil)

	check(ok, "no error")
	check(ns.Generosity:Peer("Robin-Grobbulus") == nil, "nothing cached")
end)

test("an unknown payload version is ignored", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "9|S|1|2|3|4", "YELL", "Robin-Grobbulus")

	check(ns.Generosity:Peer("Robin-Grobbulus") == nil, "a future version is not force-parsed")
end)

--[[
	shareStats off suppresses our own broadcast; on lets exactly one out, a versioned stats payload
	over YELL carrying our prefix. Suppression is checked first so the throttle is untouched when
	sharing turns on.
]]
test("shareStats off suppresses Broadcast, on sends", function()
	local ns = load()

	ns.db.profile.shareStats = false
	ns.Generosity:Broadcast()
	equal(#Stub.addonMessages, 0, "nothing sent while sharing is off")

	ns.db.profile.shareStats = true
	ns.Generosity:Broadcast()
	equal(#Stub.addonMessages, 1, "one broadcast once sharing is on")

	local msg = Stub.addonMessages[1]
	equal(msg.prefix, ns.ADDON_MESSAGE_PREFIX, "our prefix")
	equal(msg.channel, "YELL", "over YELL")
	check(msg.message:match("^1|S|") ~= nil, "a versioned stats payload")
end)

-- Presence still broadcasts at zero gifts, so a fresh account shows up before its first gift.
test("a share-on account with an empty tally still broadcasts", function()
	local ns = load()
	ns.db.profile.shareStats = true

	ns.Generosity:Broadcast()

	equal(#Stub.addonMessages, 1, "presence went out")
	equal(Stub.addonMessages[1].message, "1|S|0|0|0|0", "all zeros, still sent")
end)

-- A ping is answered by broadcasting our totals, subject to sharing being on.
test("a ping draws a broadcast of our totals", function()
	local ns = load()
	ns.db.profile.shareStats = true

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", "Robin-Grobbulus")

	equal(#Stub.addonMessages, 1, "the ping drew one answer")
	check(Stub.addonMessages[1].message:match("^1|S|") ~= nil, "and it was our stats")
end)

--------------------------------------------------------------------------------
-- The town gate
--------------------------------------------------------------------------------

--[[
	Sharing is town-only: outside a rest area nothing goes on the wire at all, which is what keeps
	the add-on clear of raids and open-world fights. The gate is checked before the throttle, so
	walking into town is not held back by an interval that a blocked send would have consumed.
]]
test("out of a rest area nothing is broadcast", function()
	local ns = load()
	ns.db.profile.shareStats = true
	Stub.resting = false

	ns.Generosity:Broadcast()

	equal(#Stub.addonMessages, 0, "no broadcast outside town")
end)

test("out of a rest area a ping is neither sent nor answered", function()
	local ns = load()
	ns.db.profile.shareStats = true
	Stub.resting = false

	ns.Generosity:Ping()
	equal(#Stub.addonMessages, 0, "we do not ping outside town")

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", "Robin-Grobbulus")
	equal(#Stub.addonMessages, 0, "and we do not answer one outside town")
end)

-- Receiving stays open: caching a peer costs nothing, and the data is ready for when you get back.
test("a peer's broadcast is still cached out of a rest area", function()
	local ns = load()
	Stub.resting = false

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|5|6|7|8", "YELL", "Robin-Grobbulus")

	check(ns.Generosity:Peer("Robin-Grobbulus") ~= nil, "listening is not gated, only sending")
end)

-- The blocked send must not consume the throttle, or arriving in town would start with a dead interval.
test("a blocked send leaves the throttle unspent", function()
	local ns = load()
	ns.db.profile.shareStats = true

	Stub.resting = false
	ns.Generosity:Broadcast()
	equal(#Stub.addonMessages, 0, "nothing went out")

	Stub.resting = true
	ns.Generosity:Broadcast()
	equal(#Stub.addonMessages, 1, "reaching town broadcasts immediately")
end)

--[[
	Same rule on the answering side, and the gate has to come first for the same reason: an answer
	that cannot go out must not spend the broadcast window, or a ping heard just outside an inn leaves the
	next one unanswered after the player has stepped inside. Receiving is ungated, so this path is
	reached out in the world where Broadcast's own is not.
]]
test("a blocked ping answer leaves the throttle unspent", function()
	local ns = load()
	ns.db.profile.shareStats = true

	Stub.resting = false
	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", "Robin-Grobbulus")
	equal(#Stub.addonMessages, 0, "nothing answered outside town")

	Stub.resting = true
	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", "Robin-Grobbulus")
	equal(#Stub.addonMessages, 1, "reaching town answers the next ping immediately")
end)

-- Walking into a city fires no loading screen, so the resting flip is what announces presence.
test("becoming rested broadcasts presence", function()
	local ns = load()
	ns.db.profile.shareStats = true
	Stub.resting = true

	ns.fire("PLAYER_UPDATE_RESTING")

	equal(#Stub.addonMessages, 1, "entering town announced us")
end)

--------------------------------------------------------------------------------
-- Peer cache expiry
--------------------------------------------------------------------------------

--[[
	A cached peer is evidence they are nearby only for as long as PEER_MAX_AGE, 1800s in
	Features/Generosity-Broadcast.lua. Past it Peer answers nil, which is what puts the tooltip back
	on its ping-and-refresh path. The clock is advanced rather than waited on, and the boundary is
	checked from both sides because the comparison is a strict > and an off-by-one there is
	invisible in play. These two cases hardcode the age: a deliberate change to the constant is
	meant to bring someone here.
]]

test("a peer just inside PEER_MAX_AGE still reads", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|12|340|560|78900", "YELL", "Robin-Grobbulus")
	Stub.now = Stub.now + 1799

	check(ns.Generosity:Peer("Robin-Grobbulus") ~= nil, "still nearby one second inside the 1800s age")
end)

test("a peer past PEER_MAX_AGE reads as never heard from", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|12|340|560|78900", "YELL", "Robin-Grobbulus")
	Stub.now = Stub.now + 1801

	check(ns.Generosity:Peer("Robin-Grobbulus") == nil, "one second past the 1800s age, no longer nearby")
end)

--[[
	The sweep rides the only write, which is what bounds the table without a timer: an expired row
	survives until the next stats message arrives, then goes. Counted through AllPeers, since Peer
	answers nil for an expired row either way and would prove nothing about the table's size.
]]
test("a stats message sweeps expired peers out of the cache", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|1|1|1|1", "YELL", "Robin-Grobbulus")
	Stub.now = Stub.now + 1801
	equal(count(ns.Generosity:AllPeers()), 1, "still held while nothing has written")

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|2|2|2|2", "YELL", "Somebody-Else")

	local peers = ns.Generosity:AllPeers()
	equal(count(peers), 1, "the expired row was dropped")
	check(peers["Somebody-Else"] ~= nil, "and the fresh sender is what remains")
end)

-- Expiry is not a ban: the same peer speaking again is cached afresh, with the new totals.
test("a peer heard from again after expiry is cached afresh", function()
	local ns = load()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|1|1|1|1", "YELL", "Robin-Grobbulus")
	Stub.now = Stub.now + 1801
	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|9|9|9|9", "YELL", "Robin-Grobbulus")

	local peer = ns.Generosity:Peer("Robin-Grobbulus")
	check(peer ~= nil, "back in the cache")
	equal(peer.gifts, 9, "carrying the totals from the new message")
end)

-- A YELL comes back to its sender: our own ping draws no answer, and our own totals are not cached.
test("our own echoed messages are ignored", function()
	local ns = load()
	ns.db.profile.shareStats = true
	local me = ns.PlayerName()

	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", me)
	ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|1|2|3|4", "YELL", me)

	equal(#Stub.addonMessages, 0, "our own ping drew no broadcast")
	check(ns.Generosity:Peer(me) == nil, "and our own totals were not cached")
end)

-- Totals come from anyone in range: anything but plain non-negative integers is thrown away whole.
test("malformed totals from a peer are ignored", function()
	local ns = load()
	for _, payload in ipairs({ "1|S|-1|2|3|4", "1|S|nan|2|3|4", "1|S|1|1e999|3|4", "1|S|1|2|0x10|4", "1|S|1|2|3" }) do
		ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, payload, "YELL", "Robin-Grobbulus")
		check(ns.Generosity:Peer("Robin-Grobbulus") == nil, "not cached: " .. payload)
	end
end)

--------------------------------------------------------------------------------
-- WoW Forever
--------------------------------------------------------------------------------

--[[
	WoW Forever refuses YELL, names players "First Last" with no realm, and hands a sender over that
	way. The player is "Tester Gogo" here. Harness clears nothing global, so the two name functions
	are taken away again after each case.
]]
local function onForever(fn)
	local flavor = Stub.flavor
	Stub.flavor = "Camelot"
	local ok, err = pcall(function()
		local ns = Harness.LoadAddon(ADDON_ROOT, function()
			Stub.surname = "Gogo"
			RegionalUniqueNamesEnabled = function()
				return true
			end
			UnitNameUnmodified = UnitName
		end)
		ns.db.profile.shareStats = true
		fn(ns)
	end)
	Stub.flavor = flavor
	RegionalUniqueNamesEnabled, UnitNameUnmodified = nil, nil
	assert(ok, err)
end

-- Point GameTooltip at a unit and count the lines the block adds.
local function hover(token, name, surname)
	local lines = 0
	local function add()
		lines = lines + 1
	end
	rawset(GameTooltip, "AddLine", add)
	rawset(GameTooltip, "AddDoubleLine", add)
	rawset(GameTooltip, "GetUnit", function()
		return name, token
	end)
	if token ~= "player" then
		Stub.unitsByToken = { [token] = { name = name, realm = surname, isPlayer = true } }
	end
	GameTooltip.hooks["OnTooltipSetUnit"](GameTooltip)
	return lines
end

test("on WoW Forever your own tooltip shows your badge", function()
	onForever(function()
		equal(hover("player", "Tester", "Gogo"), 6, "the block is there")
		equal(#Stub.addonMessages, 0, "and you are not pinged for as a stranger")
	end)
end)

test("on WoW Forever a First Last peer's badge shows on hover", function()
	onForever(function(ns)
		ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|7|120|450|9988", "PARTY", "Robin Hood")
		check(ns.Generosity:AllPeers()["Robin Hood"] ~= nil, "keyed First Last, no realm")
		equal(hover("mouseover", "Robin", "Hood"), 6, "the block is there")
		equal(hover("mouseover", "Robin", "Banks"), 0, "but not for another Robin")
	end)
end)

test("on WoW Forever our own echo is ignored", function()
	onForever(function(ns)
		Stub.group = "party"
		ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "PARTY", "Tester Gogo")
		ns.fire("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|S|1|2|3|4", "PARTY", "Tester Gogo")
		equal(#Stub.addonMessages, 0, "our own ping drew no broadcast")
		equal(count(ns.Generosity:AllPeers()), 0, "and our own totals were not cached")
	end)
end)

for group, channel in pairs({ party = "PARTY", raid = "RAID" }) do
	test("on WoW Forever a " .. group .. " shares on " .. channel, function()
		onForever(function(ns)
			Stub.group = group
			ns.Generosity:Broadcast()
			ns.Generosity:Ping()
			equal(#Stub.addonMessages, 2, "the totals and the ping went out")
			equal(Stub.addonMessages[1].channel, channel, "totals on the group's channel")
			equal(Stub.addonMessages[2].channel, channel, "and the ping too")
			check(ns:BuildGenerosityReport():find("channel = " .. channel, 1, true), "the report names it")
		end)
	end)
end

test("on WoW Forever solo sends nothing and spends neither throttle", function()
	onForever(function(ns)
		ns.Generosity:Broadcast()
		hover("mouseover", "Robin", "Hood")
		equal(#Stub.addonMessages, 0, "nothing sent while solo")
		check(ns:BuildGenerosityReport():find("channel = none (solo)", 1, true), "the report says so")

		Stub.group = "party"
		ns.Generosity:Broadcast()
		hover("mouseover", "Robin", "Hood")
		equal(#Stub.addonMessages, 2, "joining a party shares and pings at once")
	end)
end)

test("on WoW Forever the town gate still holds in a group", function()
	onForever(function(ns)
		Stub.group = "raid"
		Stub.resting = false
		ns.Generosity:Broadcast()
		ns.Generosity:Ping()
		equal(#Stub.addonMessages, 0, "nothing outside town")
	end)
end)

test("the sharing switch says party or raid on WoW Forever alone", function()
	local function described(ns)
		return ns.OptionsKit.FeatureSwitch("shareStats", 1).desc
	end
	onForever(function(ns)
		equal(described(ns), ns.L["OPTIONS_SHARE_STATS_DESCRIPTION_GROUP"], "the group wording")
	end)
	local ns = load()
	equal(described(ns), ns.L["OPTIONS_SHARE_STATS_DESCRIPTION"], "the nearby wording elsewhere")
end)
