local _, ns = ...
local L = ns.L

local GetColor = ns.GetColor

--[[
	Renders a player's Given Away totals at the bottom of their unit tooltip: your own live tally on
	your own tooltip, and a peer's cached totals on theirs. The block is added from a
	TooltipDataProcessor unit post-call where GameTooltip runs on tooltip data (WoW Forever has no
	OnTooltipSetUnit script to hook), and from OnTooltipSetUnit on the Classic clients.

	PROXIMITY MODEL, WITH ACCEPTED LATENCY. A player you have never heard from shows nothing on the
	first hover; that hover fires a throttled ping, the clients in reach answer, and the block is
	present on the next hover. Broadcasts reach only players near you, so a distant friend never
	appears; on WoW Forever they reach only your party or raid.

	TOWN ONLY. The whole block is gated on ns.AtRest(), so nothing renders and nothing is sent
	outside a city or an inn. Both halves of the loop live in the same place anyway: the people
	whose totals you can receive are the resting players standing around you.
]]

local Generosity = ns.Generosity

local HOVER_PING_INTERVAL = 10
local lastPing = 0

-- When a hover last pinged, GetTime() or 0 for never. For the diagnostics sharing report.
function Generosity:LastHoverPing()
	return lastPing
end

local function HoverPing()
	local now = GetTime()
	if now - lastPing < HOVER_PING_INTERVAL then
		return
	end
	-- A ping with nowhere to go (solo on WoW Forever) leaves the interval unspent.
	if Generosity:Ping() then
		lastPing = now
	end
end

--[[
	A blank line, the header, then the four rows: labels left and values right. The blank line
	separates the block from whatever the client and other add-ons put above it, so ours never
	reads as another line of theirs.

	THE VALUES CANNOT BE ANY OTHER COLOR. The money row comes from GetCoinTextureString, which
	carries the client's own markup and ignores a color prefix, so it renders white whatever it is
	given. Coloring the other three anything else leaves that row visibly out of step with them.
	Show() once at the end so the frame resizes to fit.
]]
local ROW_INDENT = " "

--[[
	The block's header and its four rows, colored and ready to draw, each row a left and right
	string. The Badge of Generosity panel draws its preview from this too, so the panel and the tooltip
	cannot show the totals two ways.
]]
function Generosity:BlockLines(gifts, items, itemLevels, value)
	local labelColor, valueColor = GetColor("BODY"), GetColor("TEXT")
	local function Row(label, shown)
		return { ROW_INDENT .. labelColor .. label .. "|r", valueColor .. shown .. "|r" }
	end
	return {
		GetColor("TITLE") .. L["BADGE_OF_GENEROSITY"] .. "|r",
		GetColor("MUTED") .. L["ADDON_SHORT_NAME"] .. "|r",
	}, {
		Row(L["OPTIONS_GENEROSITY_GIFTS"], ns.CommaNumber(gifts)),
		Row(L["OPTIONS_GENEROSITY_ITEMS"], ns.CommaNumber(items)),
		Row(L["OPTIONS_GENEROSITY_ITEM_LEVELS"], ns.CommaNumber(itemLevels)),
		Row(L["OPTIONS_GENEROSITY_VALUE"], ns.MoneyString(value)),
	}
end

local function AppendBlock(tooltip, gifts, items, itemLevels, value)
	local header, rows = Generosity:BlockLines(gifts, items, itemLevels, value)
	tooltip:AddLine(" ")
	tooltip:AddDoubleLine(header[1], header[2])
	for _, row in ipairs(rows) do
		tooltip:AddDoubleLine(row[1], row[2])
	end
	tooltip:Show()
end

local function OnTooltipSetUnit(tooltip)
	--[[
		TOWN ONLY, and checked first so a hover costs nothing anywhere else. Outside a rest area the
		block does not render and no ping is fired: no tooltip clutter while a player is fighting, and
		no traffic during a raid. Your own tooltip is gated the same way, for the same reason.
	]]
	if not ns.AtRest() then
		return
	end
	-- The unit token is the second return; the first is the display name we already have on the tip.
	local _, unit = tooltip:GetUnit()
	if not unit then
		return
	end
	-- On WoW Forever a unit's name reads as a secret value in combat, which cannot be compared.
	if C_Secrets.ShouldUnitIdentityBeSecret(unit) then
		return
	end
	if not UnitIsPlayer(unit) then
		return
	end

	-- The second return is a realm, for somebody from another one, or the surname on WoW Forever.
	local name, second = UnitName(unit)
	if not name then
		return
	end
	local key = Generosity:PlayerKey(name, second)

	local gifts, items, itemLevels, value
	if key == Generosity:OwnKey() then
		-- Our own tooltip shows the live tally, always present even at all zeros.
		gifts, items, itemLevels, value = Generosity:Get()
	else
		local peer = Generosity:Peer(key)
		if peer then
			gifts, items, itemLevels, value = peer.gifts, peer.items, peer.itemLevels, peer.value
		end
	end

	if not gifts then
		-- Never heard from this player: ping so their client answers and the next hover has it.
		HoverPing()
		return
	end

	AppendBlock(tooltip, gifts, items, itemLevels, value)
end

--[[
	Picked by which pipeline GameTooltip actually runs on. The Classic clients (TBC Anniversary
	among them) expose TooltipDataProcessor, but their native tooltips still fire only the legacy
	scripts, so a post-call registered there never runs. GetPrimaryTooltipData on the frame is the
	tell that it is driven by tooltip data. The post-call fires for every tooltip showing a unit,
	so only GameTooltip is drawn on. Which one this client took is recorded for the diagnostics
	sharing report.
]]
local usesTooltipData = type(GameTooltip.GetPrimaryTooltipData) == "function"
	and type(TooltipDataProcessor) == "table"
	and type(TooltipDataProcessor.AddTooltipPostCall) == "function"

if usesTooltipData then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
		if tooltip == GameTooltip then
			OnTooltipSetUnit(tooltip)
		end
	end)
	Generosity.tooltipHook = "TooltipDataProcessor unit post-call"
elseif GameTooltip:HasScript("OnTooltipSetUnit") then
	GameTooltip:HookScript("OnTooltipSetUnit", OnTooltipSetUnit)
	Generosity.tooltipHook = "GameTooltip OnTooltipSetUnit"
else
	Generosity.tooltipHook = "none"
end
