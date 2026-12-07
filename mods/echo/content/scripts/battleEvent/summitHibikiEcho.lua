local Base = require("core:battleEvent/battleEvent")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

local NOT_ECHOED = { "resurrection", "animateDead", "sacrifice", "clone", "teleport" }

local function isEchoed(spell)
	if spell == nil or not spell:isPositive() then return false end
	local key = spell:getJsonKey()
	for _, name in ipairs(NOT_ECHOED) do
		if key == name or key == "core:" .. name then return false end
	end
	return true
end

local ECHO_ANIMATION = "summit/spells/hibiki_echo"
local ECHO_OPACITY = 0.75

local function casterLevel(unit, spell)
	local schools = spell:getSchools()
	local skills = unit:getBonuses({ type = "MAGIC_SCHOOL_SKILL" }):filter(function(b)
		local sub = b:getSubtype()
		if sub == "any" then return true end
		local school = LIBRARY:getSpellSchoolByName(sub)
		for _, s in ipairs(schools) do
			if school == s then return true end
		end
		return false
	end)
	local level = 0
	for i = 1, skills:size() do
		level = math.max(level, skills:getBonus(i):getVal() or 0)
	end
	return math.min(level, 3)
end

local function hexDistance(a, b)
	local y1, y2 = a:getY(), b:getY()
	local x1 = a:getX() + math.floor(y1 / 2)
	local x2 = b:getX() + math.floor(y2 / 2)
	local dx, dy = x2 - x1, y2 - y1
	if (dx >= 0 and dy >= 0) or (dx < 0 and dy < 0) then
		return math.max(math.abs(dx), math.abs(dy))
	end
	return math.abs(dx) + math.abs(dy)
end

local function unitsDistance(a, b)
	local best = 999
	local ha, hb = a:getHexes(), b:getHexes()
	for i = 1, ha:size() do
		for j = 1, hb:size() do
			best = math.min(best, hexDistance(ha:at(i), hb:at(j)))
		end
	end
	return best
end

function Script:onSpellHit(server, battle, unit, other, payload)
	if other ~= nil then return end
	if not unit:isAlive() then return end
	if #(payload.targets or {}) ~= 1 then return end
	local spell = payload.spell
	if not isEchoed(spell) then return end

	local allies = {}
	local best = nil
	for _, u in ipairs(battle:getUnitsIf(function(u)
		return u:isAlive() and u:unitID() ~= unit:unitID() and not battle:isHostile(unit, u)
			and not u:isTurret() and u:isValidTarget(false)
	end)) do
		local d = unitsDistance(unit, u)
		if best == nil or d < best then
			best = d
			allies = { u }
		elseif d == best then
			allies[#allies + 1] = u
		end
	end
	if #allies == 0 then return end

	local target = allies[server:rngInt(1, #allies)]
	server:showBattleAnimation(battle, { { unit = target, hex = target:getPosition() } }, ECHO_ANIMATION, "", ECHO_OPACITY, true)
	server:applySpellEffects(battle, unit, spell, { target }, casterLevel(unit, spell), self.duration or 1, false)
end

return Script
