local _, ns = ...

ns.Fairness = {}
local Fairness = ns.Fairness

--[[
	Spreads gifts out: a recipient is on cooldown until next seen at a higher level. Recipient name
	-> { level }, this session only, so every login makes everybody eligible again.
]]
local given = {}

function Fairness:IsFresh(name, currentLevel)
	local record = given[name]
	if not record then
		return true
	end
	return (currentLevel or 0) > (record.level or 0)
end

function Fairness:Record(name, level)
	given[name] = { level = level }
end

--[[
	Names the server refused a mail to, this session only: a deleted character, a rename and a bad
	server minute are indistinguishable here. Not the cooldown -- a cooled-down player has had a
	gift, one of these never received anything.
]]
local unreachable = {}

function Fairness:MarkUnreachable(name)
	if name then
		unreachable[name] = true
	end
end

function Fairness:IsReachable(name)
	return not unreachable[name or ""]
end

--[[
	First candidate both free this pass and off cooldown, falling back to the first merely free, so
	an item is never stuck for want of a fresh face. Ordering belongs to RankCandidates.
]]
function Fairness:PickFrom(ranked, isTaken)
	for _, person in ipairs(ranked) do
		--[[
			Your own alt is never on cooldown: a second item for them is not a stranger's second parcel.
			Delivery records alts like anyone; this is the only thing keeping them off the cooldown.
		]]
		local fresh = person.alt or self:IsFresh(person.name, person.level)
		if not isTaken(person) and self:IsReachable(person.name) and fresh then
			return person
		end
	end
	for _, person in ipairs(ranked) do
		if not isTaken(person) and self:IsReachable(person.name) then
			return person
		end
	end
	return nil
end
