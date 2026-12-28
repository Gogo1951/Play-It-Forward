local _, ns = ...

--[[
	Shares this account's Given Away totals with other Play It Forward users and caches what theirs
	report, so Features/Generosity-Tooltip.lua can show a peer's totals on their unit tooltip.

	THESE ARE ADDON MESSAGES, NEVER PLAYER-VISIBLE CHAT. Nothing here goes through SendChatMessage,
	so the player-only chat rule and the target-marker convention do not apply -- there is no target
	marker to add. Blizzard removed custom addon channels in 1.13.3 and does not deliver addon
	whispers to non-social strangers, so SAY/YELL is the only sanctioned reach to nearby strangers.
	That is why the feature is proximity-scoped by design: a peer sees your totals only when near you.
	WoW Forever refuses YELL (SendAddonMessage answers 4, InvalidChatType), so there the reach is
	your party or raid instead, and nothing is sent while solo.

	AND TOWN-SCOPED: every send is gated on ns.AtRest(), so this add-on puts nothing on the wire
	outside a city or an inn. Resting is the cheap, reliable proxy for "somewhere nobody is fighting",
	which keeps the feature clear of raids, dungeons and open-world combat entirely.
]]

local Generosity = ns.Generosity

local RegisterPrefix = C_ChatInfo.RegisterAddonMessagePrefix
local SendAddonMessage = C_ChatInfo.SendAddonMessage

local PREFIX = ns.ADDON_MESSAGE_PREFIX
local PAYLOAD_VERSION = "1"

--[[
	Two throttles, both seconds against GetTime(). BROADCAST_MIN_INTERVAL caps how often our own
	totals go out, a ping's answer included, so a crowd of pings cannot make us storm the channel.
	The hover-ping throttle is the tooltip's, since that is where a hover happens.
]]
local BROADCAST_MIN_INTERVAL = 60

--[[
	How long a cached peer stays good, seconds like the throttles above. Generous rather than tight:
	an expired entry reads as never-heard-from, and the only thing that refills it is
	Features/Generosity-Tooltip.lua firing a presence ping on a hover that found nothing -- which
	happens in a rest area alone, since the town gate returns before the lookup. Too short and a
	peer standing beside you flickers out between hovers with no way back until you are both in town.
]]
local PEER_MAX_AGE = 1800

-- Exposed so the diagnostics sharing report measures against the same numbers this file does.
Generosity.BROADCAST_MIN_INTERVAL = BROADCAST_MIN_INTERVAL
Generosity.PEER_MAX_AGE = PEER_MAX_AGE

--[[
	Registered so CHAT_MSG_ADDON delivers messages carrying this prefix. Guarded and remembered:
	a missing API just means no sharing, and the diagnostics report prints whether it took. Treats
	"the call existed and did not throw" as registered, since the return shape varies across clients.
]]
Generosity.prefixRegistered = false
if RegisterPrefix then
	local ok = pcall(RegisterPrefix, PREFIX)
	Generosity.prefixRegistered = ok and true or false
end

--[[
	One player's key for the badge, the same from a message's sender, a hovered unit or our own name.
	second is UnitName's second return, where the caller has one: a realm, or the surname on WoW
	Forever. There the key is "First Last" and never a realm, as a sender arrives. Everywhere else it
	is ns.QualifyPlayerName's "Name-Realm".

	Its own key rather than a change to ns.QualifyPlayerName, because that one also keys saved
	characters and ignored guild members, which a new spelling would orphan.
]]
function Generosity:PlayerKey(name, second)
	if not name or name == "" then
		return nil
	end
	local hasSecond = second and second ~= ""
	if ns.UsesSurnames() then
		return hasSecond and (name .. " " .. second) or (name:gsub("-", " ", 1))
	end
	return hasSecond and (name .. "-" .. second) or ns.QualifyPlayerName(name)
end

-- Our own key, to tell our own messages and tooltip from a peer's.
function Generosity:OwnKey()
	local name = ns.PlayerName()
	return self:PlayerKey(name)
end

--[[
	Where our messages go: YELL, or on WoW Forever the raid or party we are in, nil when solo. The
	home group alone, since a group made for an instance hears neither.
]]
function Generosity:Channel()
	if not ns.UsesSurnames() then
		return "YELL"
	end
	if IsInRaid(LE_PARTY_CATEGORY_HOME) then
		return "RAID"
	end
	return IsInGroup(LE_PARTY_CATEGORY_HOME) and "PARTY" or nil
end

--[[
	Peers we have heard from, keyed by PlayerKey: { gifts, items, itemLevels, value, t }, t from
	GetTime() and what PEER_MAX_AGE is measured against. On realm clients CHAT_MSG_ADDON's sender
	carries a realm from a connected realm and none from your own, which is exactly the gap that key
	closes. The tooltip reads this; the diagnostics report prints the age.
]]
local peers = {}

--[[
	A peer's cached totals, or nil once the entry is past PEER_MAX_AGE -- an expired peer is reported
	as one we have never heard from, which is what puts the tooltip back on its ping-and-refresh path.
	The key is normalized the same way the handler stores it. Reads only; the sweep is on the write.
]]
function Generosity:Peer(name)
	local key = self:PlayerKey(name)
	local peer = key and peers[key]
	if not peer or GetTime() - (peer.t or 0) > PEER_MAX_AGE then
		return nil
	end
	return peer
end

--[[
	The raw peers cache, for the diagnostics report only. Not for the tooltip, which asks by name.
	Expired entries are still in it until the next message sweeps them; the report marks them
	against PEER_MAX_AGE.
]]
function Generosity:AllPeers()
	return peers
end

local lastBroadcast = 0

-- When our totals last went out, a ping's answer included, GetTime() or 0 for never. For the diagnostics report.
function Generosity:LastSends()
	return lastBroadcast
end

--[[
	What the last send answered: the pcall's ok, then the API's own first return as text, or
	nil before any send. A refused channel comes back as a result here rather than an error, and
	nothing else would show it, since the send is otherwise fire-and-forget.
]]
Generosity.lastSendResult = nil

local function Send(payload, channel)
	if not SendAddonMessage then
		return
	end
	local ok, result = pcall(SendAddonMessage, PREFIX, payload, channel)
	Generosity.lastSendResult = { ok = ok, result = tostring(result) }
end

--[[
	Send our totals, if sharing is on. Versioned payload "1|S|gifts|items|itemLevels|value" from
	Get. A share-on user with zero gifts still broadcasts, so presence shows before their first gift.
	Throttled so nothing that calls this can exceed one send per BROADCAST_MIN_INTERVAL.
]]
function Generosity:Broadcast()
	if not (ns.db and ns.db.profile.shareStats) then
		return
	end
	--[[
		TOWN ONLY. Nothing goes over the wire outside a rest area, so a raid, a dungeon or a fight in
		the open world never carries this add-on's traffic. Checked before the throttle, so a run that
		finishes out in the world does not burn the interval on a send that never happens.
	]]
	if not ns.AtRest() then
		return
	end
	-- Solo on WoW Forever reaches nobody, and is checked before the throttle for the same reason.
	local channel = self:Channel()
	if not channel then
		return
	end
	local now = GetTime()
	if now - lastBroadcast < BROADCAST_MIN_INTERVAL then
		return
	end
	lastBroadcast = now
	local gifts, items, itemLevels, value = self:Get()
	Send(table.concat({ PAYLOAD_VERSION, "S", gifts, items, itemLevels, value }, "|"), channel)
end

--[[
	Ask the clients in reach to broadcast. Independent of shareStats: a ping reveals presence, not
	totals, and turning sharing off must still let you see theirs. The tooltip throttles how often it fires,
	so this answers true when a ping went out and false when there was nowhere to send one.
]]
function Generosity:Ping()
	-- Town only, for the same reason Broadcast is: a ping is wire traffic like any other.
	local channel = ns.AtRest() and self:Channel()
	if not channel then
		return false
	end
	Send(PAYLOAD_VERSION .. "|?", channel)
	return true
end

--[[
	Split "a|b|c" into fields. A trailing separator is appended so gmatch yields the last field, and
	an empty field comes back as "" rather than being skipped, so positions stay aligned.
]]
local function Split(message)
	local parts = {}
	for field in (message .. "|"):gmatch("([^|]*)|") do
		parts[#parts + 1] = field
	end
	return parts
end

--[[
	A peer's totals arrive from anyone in reach, so only plain non-negative integers up to
	PEER_TOTAL_MAX are believed; "-1", "nan", "1e999" or "0x10" would otherwise reach the tooltip.
]]
local PEER_TOTAL_MAX = 1e12
local STATS_FIELDS = 6

local function ReadTotal(field)
	if type(field) ~= "string" or not field:match("^%d+$") then
		return nil
	end
	local value = tonumber(field)
	return (value and value <= PEER_TOTAL_MAX) and value or nil
end

local function OnChatMsgAddon(prefix, message, _, sender)
	-- On WoW Forever a payload can arrive secret, and comparing one throws. Other clients lack the check.
	local IsSecretValue = rawget(_G, "issecretvalue")
	if IsSecretValue and (IsSecretValue(prefix) or IsSecretValue(message) or IsSecretValue(sender)) then
		return
	end
	if prefix ~= PREFIX or not message then
		return
	end
	local parts = Split(message)
	if parts[1] ~= PAYLOAD_VERSION then
		return
	end
	--[[
		Our own message comes back to us. Answering our own ping would spend the broadcast interval
		on nobody, leaving a real ping later that minute unanswered.
	]]
	local key = Generosity:PlayerKey(sender)
	if key and key == Generosity:OwnKey() then
		return
	end
	local kind = parts[2]
	if kind == "S" then
		local gifts, items, itemLevels, value =
			ReadTotal(parts[3]), ReadTotal(parts[4]), ReadTotal(parts[5]), ReadTotal(parts[6])
		if #parts ~= STATS_FIELDS or not (gifts and items and itemLevels and value) then
			return
		end
		if key then
			--[[
				Swept here because this is the only place the table grows, so nothing needs a timer.
				Clearing fields of a table being traversed with pairs is defined behavior; adding
				would not be, and this only ever clears.
			]]
			local now = GetTime()
			for name, peer in pairs(peers) do
				if now - (peer.t or 0) > PEER_MAX_AGE then
					peers[name] = nil
				end
			end
			peers[key] = {
				gifts = gifts,
				items = items,
				itemLevels = itemLevels,
				value = value,
				t = now,
			}
		end
	elseif kind == "?" then
		--[[
			Answered through Broadcast, whose own interval, town gate and Share switch decide whether
			the answer goes out: a crowd of pings draws at most one broadcast a minute, and a ping
			heard out in the world is not answered from there.
		]]
		Generosity:Broadcast()
	end
end
ns.On("CHAT_MSG_ADDON", OnChatMsgAddon)

-- Presence on entering the world; the throttle in Broadcast absorbs the refire on every load screen.
local function OnPlayerEnteringWorld()
	Generosity:Broadcast()
end
ns.On("PLAYER_ENTERING_WORLD", OnPlayerEnteringWorld)

--[[
	The moment the town gate opens. Walking from a field into a city fires no loading screen, so
	PLAYER_ENTERING_WORLD alone would leave a player silent until something else happened to send.
	This fires on leaving a rest area too, where Broadcast simply returns on the gate.
]]
local function OnPlayerUpdateResting()
	Generosity:Broadcast()
end
ns.On("PLAYER_UPDATE_RESTING", OnPlayerUpdateResting)
