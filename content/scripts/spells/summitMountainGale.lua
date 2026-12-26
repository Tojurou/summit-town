local Base = require("core:spells/damage")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

local ANIMATION_RIGHT = "summit/effects/mountainGale_r"
local ANIMATION_LEFT = "summit/effects/mountainGale_l"
local SOUND = "TAILWIND"
local OPACITY = 0.85
local WAIT_ANIMATION = "summit/effects/wait"

local function aimHex(target)
	for _, dest in ipairs(target) do
		if dest.hex and dest.hex:isValid() then return dest.hex end
		if dest.unit then return dest.unit:getPosition() end
	end
	return nil
end

local function vertical(hex, up, x0)
	local a = up and hex:copyToNorthWest() or hex:copyToSouthWest()
	local b = up and hex:copyToNorthEast() or hex:copyToSouthEast()
	if a:isValid() and a:getX() == x0 then return a end
	if b:isValid() and b:getX() == x0 then return b end
	if a:isValid() then return a end
	return b
end

function Script:column(hex)
	local result = {}
	if hex == nil or not hex:isValid() then return result end
	local x0 = hex:getX()
	local half = math.floor(((self.columnLength or 3) - 1) / 2)
	result[#result + 1] = hex
	for _, up in ipairs({ true, false }) do
		local h = hex
		for _ = 1, half do
			h = vertical(h, up, x0)
			if not h:isValid() then break end
			result[#result + 1] = h
		end
	end
	return result
end

function Script:unitsInColumn(mechanics, hex)
	local battle = mechanics:getBattle()
	local seen = {}
	local result = {}
	local cells = self:column(hex)
	for _, h in ipairs(cells) do
		result[#result + 1] = { hex = h }
	end
	for _, h in ipairs(cells) do
		if h:isAvailable() then
			for _, unit in ipairs(battle:getUnitsIf(function(u) return u:isAlive() and u:coversPos(h) end)) do
				local id = unit:unitID()
				if not seen[id] and self:isValidTarget(mechanics, unit) and self:isReceptive(mechanics, unit) then
					seen[id] = true
					result[#result + 1] = { unit = unit, hex = unit:getPosition() }
				end
			end
		end
	end
	return result
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	return self:unitsInColumn(mechanics, aimHex(aimPoint) or aimHex(spellTarget))
end

function Script:filterTarget(mechanics, target)
	local result = {}
	for _, dest in ipairs(target) do
		if dest.unit == nil or (self:isValidTarget(mechanics, dest.unit) and self:isReceptive(mechanics, dest.unit)) then
			result[#result + 1] = dest
		end
	end
	return result
end

function Script:applicableTarget(mechanics, problem, target)
	local hex = aimHex(target)
	if hex == nil then
		problem:addStandard(mechanics, ENUM.SpellCastProblem.wrongSpellTarget)
		return false
	end
	return true
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	for _, h in ipairs(self:column(aimHex(spellTarget))) do
		hexes:insert(h)
	end
	return hexes
end

local function pushable(unit)
	if not unit:isAlive() then return false end
	if unit:isTurret() or unit:isInvincible() then return false end
	if not unit:canMove() then return false end
	if unit:hasBonuses({ type = "SIEGE_WEAPON" }) then return false end
	return true
end

local function key(h)
	return h:getY() * 17 + h:getX()
end

local function canStand(battle, unit, hex, vacated, taken)
	if not hex:isValid() or not hex:isAvailable() then return false end
	local hexes = unit:getHexes(hex)
	local throughVacated = false
	for i = 1, hexes:size() do
		local h = hexes:at(i)
		if not h:isValid() or not h:isAvailable() then return false end
		if taken[key(h)] then return false end
		local other = battle:getUnitByPos(h, true)
		if other ~= nil and other:unitID() ~= unit:unitID() then
			if not vacated[other:unitID()] then return false end
			throughVacated = true
		end
		if #battle:getObstaclesOnPos(h, false) > 0 then return false end
		if battle:hasFortifications() and battle:hexToWallPart(h) ~= ENUM.WallPart.invalid then return false end
	end
	if not throughVacated and not battle:isAccessibleForUnit(unit, hex) then return false end
	return true
end

function Script:apply(mechanics, server, target)
	local battle = mechanics:getBattle()
	local east = (mechanics:getCasterSide() == ENUM.BattleSide.attacker)
	local distance = self.pushDistance or 2

	local units = {}
	for _, dest in ipairs(target) do
		if dest.unit and pushable(dest.unit) then units[#units + 1] = dest.unit end
	end
	table.sort(units, function(a, b)
		if east then return a:getPosition():getX() > b:getPosition():getX() end
		return a:getPosition():getX() < b:getPosition():getX()
	end)

	local vacated = {}
	local taken = {}
	local plans = {}
	local done = {}
	for _, unit in ipairs(units) do
		local at = unit:getPosition()
		local to = nil
		for _ = 1, distance do
			local nextHex = east and at:copyToEast() or at:copyToWest()
			if not canStand(battle, unit, nextHex, vacated, taken) then break end
			at = nextHex
			to = nextHex
		end
		local final = to or unit:getPosition()
		local hs = unit:getHexes(final)
		for i = 1, hs:size() do taken[key(hs:at(i))] = true end
		if to ~= nil then
			vacated[unit:unitID()] = true
			done[key(unit:getPosition())] = true
			plans[#plans + 1] = { unit = unit, hex = to }
		end
	end

	local fx = {}
	for _, m in ipairs(plans) do
		fx[#fx + 1] = { unit = m.unit, hex = m.hex }
	end
	for _, dest in ipairs(target) do
		if dest.unit == nil and dest.hex and dest.hex:isValid() and dest.hex:isAvailable() then
			if not done[key(dest.hex)] then
				fx[#fx + 1] = { hex = dest.hex }
			end
		end
	end
	local animation = east and ANIMATION_RIGHT or ANIMATION_LEFT

	if #plans > 0 then
		server:showBattleAnimation(battle, fx, animation, SOUND, OPACITY, true)
		for _, m in ipairs(plans) do
			server:moveUnit(battle, m.unit, m.hex, true)
		end
		server:showBattleAnimation(battle, { { hex = plans[1].hex } }, WAIT_ANIMATION, "", 0.0, false)
	end

	local ids = {}
	for _, dest in ipairs(target) do
		if dest.unit then ids[dest.unit:unitID()] = true end
	end
	local after = {}
	for _, unit in ipairs(battle:getUnitsIf(function(u) return u:isAlive() and ids[u:unitID()] == true end)) do
		after[#after + 1] = { unit = unit, hex = unit:getPosition() }
	end
	if #plans == 0 and #fx > 0 then
		server:showBattleAnimation(battle, fx, animation, SOUND, OPACITY, #after > 0)
	end
	Base.apply(self, mechanics, server, after)
end

return Script
