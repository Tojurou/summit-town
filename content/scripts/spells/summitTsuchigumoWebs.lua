local Base = require("core:spells/spellEffect")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

local function around(hex)
	return {
		hex:copyToEast(),
		hex:copyToSouthEast(),
		hex:copyToSouthWest(),
		hex:copyToWest(),
		hex:copyToNorthWest(),
		hex:copyToNorthEast()
	}
end

local function isFree(battle, hex)
	if not hex:isValid() or not hex:isAvailable() then return false end
	if battle:getUnitByPos(hex, false) ~= nil then return false end
	if #battle:getObstaclesOnPos(hex, false) > 0 then return false end
	if battle:hasFortifications() and battle:hexToWallPart(hex) ~= ENUM.WallPart.invalid then return false end
	return true
end

local function targetUnit(battle, target)
	for _, dest in ipairs(target) do
		if dest.unit then return dest.unit end
		if dest.hex and dest.hex:isValid() then
			local u = battle:getUnitByPos(dest.hex, true)
			if u ~= nil then return u end
		end
	end
	return nil
end

function Script:apply(mechanics, server, target)
	local battle = mechanics:getBattle()
	local unit = targetUnit(battle, target)
	if unit == nil or not unit:isAlive() then return end

	local turns = math.max(mechanics:getEffectDuration() or 1, 1)
	if self.maxTurns ~= nil and self.maxTurns > 0 then turns = math.min(turns, self.maxTurns) end

	local spellKey = mechanics:getSpell():getJsonKey()
	local old = unit:getBonuses({}):filter(function(b) return b:getStacking() == spellKey end)
	if old:size() > 0 then server:removeUnitBonuses(battle, unit, old) end
	local function bind(bonus)
		bonus.duration = "N_TURNS"
		bonus.turns = turns
		bonus.sourceType = "SPELL_EFFECT"
		bonus.sourceID = spellKey
		bonus.sourceSecondaryID = mechanics:getEffectLevel()
		bonus.stacking = spellKey
		server:addUnitBonus(battle, unit, bonus, false)
	end
	if self.bindAnimation ~= nil and self.bindAnimation ~= "" then
		server:showBattleAnimation(battle, { { unit = unit, hex = unit:getPosition() } }, self.bindAnimation, "", 1.0, true)
	end
	bind({ type = "BIND_EFFECT", val = 0, addInfo = -1 })
	bind({ type = "STACKS_SPEED", val = -100, valueType = "PERCENT_TO_ALL" })

	local own = {}
	local hexes = unit:getHexes()
	for i = 1, hexes:size() do
		local h = hexes:at(i)
		own[h:getY() * 17 + h:getX()] = true
	end

	local seen = {}
	local spots = {}
	for i = 1, hexes:size() do
		for _, h in ipairs(around(hexes:at(i))) do
			if h:isValid() then
				local key = h:getY() * 17 + h:getX()
				if not own[key] and not seen[key] and isFree(battle, h) then
					seen[key] = true
					spots[#spots + 1] = h
				end
			end
		end
	end

	if #spots > 0 and self.appearAnimation ~= nil and self.appearAnimation ~= "" then
		local fx = {}
		for _, h in ipairs(spots) do fx[#fx + 1] = { hex = h } end
		server:showBattleAnimation(battle, fx, self.appearAnimation, self.appearSound or "", 1.0, false)
	end

	for _, h in ipairs(spots) do
		server:addObstacle(battle, {
			pos              = h,
			obstacleType     = ENUM.ObstacleType.spellCreated,
			spell            = mechanics:getSpell(),
			casterSpellPower = mechanics:getEffectPower(),
			spellLevel       = mechanics:getEffectLevel(),
			casterSide       = mechanics:getCasterSide(),
			turnsRemaining   = turns,
			hidden           = false,
			passable         = true,
			nativeVisible    = true,
			trap             = true,
			removeOnTrigger  = false,
			trigger          = "",
			appearSound      = "",
			appearAnimation  = "summit/effects/wait",
			animation        = self.animation or "",
			removalAnimation = "",
			customSize       = { h },
		})
	end
end

return Script
