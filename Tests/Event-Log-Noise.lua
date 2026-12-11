--[[
	Keeping the event log readable when a registered event is a firehose.

	UI_ERROR_MESSAGE is registered because a mail refusal sometimes arrives as a red
	error rather than as MAIL_FAILED, and CHAT_MSG_ADDON because that is how a nearby
	player's Generosity totals reach us. Both carry vastly more traffic than that: every
	combat error the client prints, and every other add-on's chatter in a city.

	Logged raw they evict the mailbox and /who entries the log exists to carry, out of a
	buffer that holds 500. Excluded outright, the log can never show a refusal arriving
	or a peer answering, which is exactly what a "why doesn't sharing work" report needs.

	So the filter keeps what the add-on acts on and counts the rest, classifying with the
	live handlers' own tests.
]]

local Harness = require("Harness")
local test, check, equal = Harness.test, Harness.check, Harness.equal

local function load()
	return Harness.LoadAddon(ADDON_ROOT)
end

--------------------------------------------------------------------------------

test("a firehose of uncorrelated errors collapses to one counted row", function()
	local ns = load()
	ns:StartEventLog()

	for _ = 1, 469 do
		ns:LogEvent("UI_ERROR_MESSAGE", 56, "Ability is not ready yet.")
	end
	ns:LogEvent("MAIL_SHOW")

	equal(#ns.diagnostics.log, 1, "only the entry the log exists to carry reached the buffer")
	check(ns.diagnostics.log[1]:find("MAIL_SHOW", 1, true), "and it is that one")

	local report = ns:BuildEventLogReport()
	check(
		report:find("UI_ERROR_MESSAGE%(56, Ability is not ready yet%.%) x469"),
		"the traffic is counted, not deleted: " .. report
	)
end)

--[[
	The half that makes this a filter rather than an exclusion. Features/Mail-Sender.lua
	acts on this exact firing, so the log has to show it.
]]
test("a mail refusal is still logged in full", function()
	local ns = load()
	ns:StartEventLog()

	ns:LogEvent("UI_ERROR_MESSAGE", 449, ERR_MAIL_DATABASE_ERROR)

	equal(#ns.diagnostics.log, 1, "the firing the add-on acts on reached the buffer")
	check(ns.diagnostics.log[1]:find("Internal mail database error!", 1, true), "verbatim")
	equal(next(ns.diagnostics.suppressed), nil, "and nothing was counted")
end)

--[[
	Unclassifiable is signal: with nothing at the id position the thing that would have
	decided is missing, so the firing is kept rather than guessed at.
]]
test("a firing with nothing at the id position is logged verbatim", function()
	local ns = load()
	ns:StartEventLog()

	ns:LogEvent("UI_ERROR_MESSAGE", nil, "Ability is not ready yet.")

	equal(#ns.diagnostics.log, 1, "kept")
	equal(next(ns.diagnostics.suppressed), nil, "and not counted either")
end)

--[[
	A prefix is no numeric id, so this event is gated instead: the live test is the one
	Features/Generosity-Broadcast.lua opens its handler with.
]]
test("another add-on's chatter is counted and ours is kept", function()
	local ns = load()
	ns:StartEventLog()

	ns:LogEvent("CHAT_MSG_ADDON", "DBM", "pull|10", "RAID", "Someone")
	ns:LogEvent("CHAT_MSG_ADDON", "DBM", "pull|10", "RAID", "Someone")
	ns:LogEvent("CHAT_MSG_ADDON", ns.ADDON_MESSAGE_PREFIX, "1|?", "YELL", "Giver")

	equal(#ns.diagnostics.log, 1, "our own prefix reaches the buffer")
	check(
		ns:BuildEventLogReport():find("CHAT_MSG_ADDON%(another add%-on's message%) x2"),
		"the rest is counted under one reason"
	)
end)

--[[
	Bag traffic away from the window only marks the bags stale, so it is counted. The same event
	with the window up arms the rescan that changes the list, so the log has to show it.
]]
test("bag traffic with the window closed is counted, not logged", function()
	local ns = load()
	ns:StartEventLog()

	for _ = 1, 40 do
		ns:LogEvent("BAG_UPDATE", 0)
	end

	equal(#ns.diagnostics.log, 0, "nothing reached the buffer")
	check(
		ns:BuildEventLogReport():find("BAG_UPDATE%(bags marked stale, no rescan%) x40"),
		"the burst is one counted row"
	)
end)

test("a bag update that rescans the open window is logged in full", function()
	local ns = load()
	ns.UI:BuildFrame()
	ns.UI.frame:Show()
	ns:StartEventLog()

	ns:LogEvent("BAG_UPDATE", 2)

	equal(#ns.diagnostics.log, 1, "the firing that armed a rescan reached the buffer")
	check(ns.diagnostics.log[1]:find("BAG_UPDATE(2)", 1, true), "verbatim")
end)

-- Stop keeps what was captured, so it can still be shown; switching the panel off releases it.
test("stopping keeps the log, and switching diagnostics off releases it", function()
	local ns = load()
	ns:StartEventLog()
	ns:LogEvent("UI_ERROR_MESSAGE", 56, "Ability is not ready yet.")
	check(next(ns.diagnostics.suppressed) ~= nil, "something was counted")

	ns:StopEventLog()
	check(ns.diagnostics.log ~= nil, "the buffer survives Stop")
	check(next(ns.diagnostics.suppressed) ~= nil, "and so do the counters")

	ns:SetDiagnosticsEnabled(false)
	equal(ns.diagnostics.log, nil, "switched off, the buffer is gone")
	equal(ns.diagnostics.suppressed, nil, "and so are the counters")
end)

--[[
	WoW Forever hands some arguments over as secret values, which error when compared, joined or
	used as a key. The log runs ahead of the real handlers, so one reaching it must neither throw
	nor turn into text. The stand-in secret is a table the stubbed issecretvalue recognizes.
]]
local SECRET = setmetatable({}, {
	__tostring = function()
		error("a secret value was turned into text")
	end,
})

local function loadWithSecrets()
	return Harness.LoadAddon(ADDON_ROOT, function()
		issecretvalue = function(value)
			return value == SECRET
		end
	end)
end

test("a secret id is counted as one secret row, apart from a real id", function()
	local ns = loadWithSecrets()
	ns:StartEventLog()

	ns:LogEvent("UI_ERROR_MESSAGE", SECRET, "Ability is not ready yet.")
	ns:LogEvent("UI_ERROR_MESSAGE", SECRET, "Ability is not ready yet.")
	ns:LogEvent("UI_ERROR_MESSAGE", 56, "Ability is not ready yet.")
	local report = ns:BuildEventLogReport()
	issecretvalue = nil

	equal(#ns.diagnostics.log, 0, "nothing reached the buffer")
	check(report:find("UI_ERROR_MESSAGE%(<secret>%) x2"), "the secret ids share one row: " .. report)
	check(
		report:find("UI_ERROR_MESSAGE%(56, Ability is not ready yet%.%) x1"),
		"and the real id keeps its own: " .. report
	)
end)

test("a secret argument is logged or counted as <secret>, never as text", function()
	local ns = loadWithSecrets()
	ns:StartEventLog()

	ns:LogEvent("MAIL_FAILED", SECRET)
	ns:LogEvent("UI_ERROR_MESSAGE", 56, SECRET)
	local report = ns:BuildEventLogReport()
	issecretvalue = nil

	equal(#ns.diagnostics.log, 1, "the unfiltered event reached the buffer")
	check(ns.diagnostics.log[1]:find("MAIL_FAILED(<secret>)", 1, true), "its secret reads as <secret>")
	check(report:find("UI_ERROR_MESSAGE%(56, <secret>%) x1"), "the counted one's text too: " .. report)
end)

--[[
	In the game a secret message text throws inside the live test it is handed to. The log runs
	before the real handlers, so a throw there must not escape; the firing is counted instead.
]]
test("a firing the live test cannot read is counted, not thrown", function()
	local ns = load()
	ns.DIAGNOSTIC_MESSAGE_EVENTS.UI_ERROR_MESSAGE.correlates = function()
		error("attempt to index a secret value")
	end
	ns:StartEventLog()

	ns:LogEvent("UI_ERROR_MESSAGE", 56, "Ability is not ready yet.")

	equal(#ns.diagnostics.log, 0, "not logged")
	check(next(ns.diagnostics.suppressed) ~= nil, "but counted")
end)
