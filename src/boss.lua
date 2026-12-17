-- The final boss: the shogun's samurai.
--
-- There is only one attack animation in the asset, so the boss does not have
-- several different moves. Its thinking process is about when and how to use
-- that one attack: it weighs the distance to Uta, how long it has been waiting
-- and whether her sword is live, then picks between closing in, striking,
-- holding its guard and backing off. The weights make it read as a duellist
-- rather than as a satyr with more health.
--
-- Health is counted in percent: 100 units, a normal swing takes 3 and a full
-- combo hit takes 20. Its health bar is drawn three times longer than Uta's.

local physics = require("src.physics")

local Boss = {}
Boss.__index = Boss

-- Tuning values, all in canvas pixels and seconds
local WALK_SPEED = 60
local RETREAT_SPEED = 30
local AWARENESS = 220
local STRIKE_RANGE = 26        -- its reach is longer than a satyr's
local THINK_INTERVAL = 0.35

local SWING_WINDUP = 0.40      -- a clear telegraph, the fight is about reading it
local SWING_ACTIVE = 0.16
local SWING_RECOVER = 0.50     -- the window Uta is supposed to punish
local SWING_TOTAL = SWING_WINDUP + SWING_ACTIVE + SWING_RECOVER

-- Damage taken, in percent of its maximum health
local DAMAGE_FROM_SWING = 3
local DAMAGE_FROM_COMBO = 20

function Boss.new(x, y)
    local self = setmetatable({}, Boss)

    self.x = x or 0
    self.y = y or 0
    self.w = 20
    self.h = 30
    self.vx = 0
    self.vy = 0
    self.onGround = false
    self.facing = -1

    self.maxHp = 100           -- percent
    self.hp = 100
    self.alive = true
    self.flashTime = 0
    self.damage = 2            -- Uta has 5 HP, so three hits kill her

    self.awake = false         -- the level wakes it after the dialogue
    self.behaviour = "idle"    -- idle / approach / strike / guard / retreat
    self.thinkTimer = 0
    self.behaviourTimer = 0

    self.attackTimer = 0
    self.attackDidHit = false  -- one hit per swing
    self.patience = 0          -- grows while it waits, pushes it to attack

    return self
end

-- The level calls this when the pre fight dialogue is over
function Boss:alert()
    self.awake = true
    self.behaviour = "approach"
    self.thinkTimer = 0
end

function Boss:attackPhase()
    if self.behaviour ~= "strike" then
        return "none"
    elseif self.attackTimer < SWING_WINDUP then
        return "windup"
    elseif self.attackTimer < SWING_WINDUP + SWING_ACTIVE then
        return "active"
    end
    return "recover"
end

-- The box that damages Uta, or nil when no hitbox is live
function Boss:getAttackBox()
    if self:attackPhase() ~= "active" then
        return nil
    end

    local reach = 22
    local boxX = self.facing > 0 and (self.x + self.w) or (self.x - reach)
    return boxX, self.y + 6, reach, 16
end

function Boss:healthFraction()
    return self.hp / self.maxHp
end

-- The decision. Called a few times per second, never every frame.
-- Each option gets a weight from the situation and one is drawn at random, so
-- the boss is readable but not predictable.
function Boss:think(player)
    -- A strike is always finished before a new decision is made
    if self.behaviour == "strike" then
        return
    end

    if not self.awake or not player or not player.alive then
        self.behaviour = "idle"
        return
    end

    local distance = physics.distanceX(self, player)
    if distance > AWARENESS then
        self.behaviour = "approach"
        return
    end

    -- Always square up to her
    self.facing = physics.centerX(player) < physics.centerX(self) and -1 or 1

    local swordIsLive = player.attackPhase and player:attackPhase() ~= "none"
    local inRange = distance <= STRIKE_RANGE

    -- Start from a neutral set of weights and bend them with the situation
    local weights = {
        approach = 1,
        strike = 0,
        guard = 0.4,
        retreat = 0.2,
    }

    if inRange then
        weights.approach = 0.2
        weights.strike = 2.5
        weights.guard = 1
    else
        -- Too far to hit, so closing in is the main option
        weights.approach = 3
        weights.strike = 0
    end

    -- It refuses to walk into a live sword and prefers to wait it out
    if swordIsLive and distance < STRIKE_RANGE + 12 then
        weights.approach = 0.2
        weights.strike = 0.6
        weights.guard = 2
        weights.retreat = 1.5
    end

    -- Waiting too long makes it impatient, so it cannot be stalled forever
    if self.patience > 2 then
        weights.strike = weights.strike + 2
        weights.guard = 0.1
    end

    -- Hurt and cornered, it gives ground to reset the distance
    if self:healthFraction() < 0.3 and inRange then
        weights.retreat = weights.retreat + 1
    end

    self:chooseBehaviour(weights)
end

-- Weighted random pick between the options
function Boss:chooseBehaviour(weights)
    local total = 0
    for _, weight in pairs(weights) do
        total = total + weight
    end
    if total <= 0 then
        self.behaviour = "approach"
        return
    end

    local roll = math.random() * total
    for name, weight in pairs(weights) do
        roll = roll - weight
        if roll <= 0 then
            self:setBehaviour(name)
            return
        end
    end
    self:setBehaviour("approach")
end

function Boss:setBehaviour(name)
    self.behaviour = name

    if name == "strike" then
        self.attackTimer = 0
        self.attackDidHit = false
        self.patience = 0
    elseif name == "guard" then
        self.behaviourTimer = 0.3 + math.random() * 0.4
    elseif name == "retreat" then
        self.behaviourTimer = 0.3 + math.random() * 0.3
    end
end

function Boss:update(dt, level, player)
    if not self.alive then
        return
    end

    -- Think on a timer, not every frame
    self.thinkTimer = self.thinkTimer - dt
    if self.thinkTimer <= 0 then
        self.thinkTimer = THINK_INTERVAL
        self:think(player)
    end

    -- Patience grows whenever it is not attacking
    if self.behaviour == "strike" then
        self.patience = 0
    else
        self.patience = self.patience + dt
    end

    if self.behaviour == "idle" then
        self.vx = 0

    elseif self.behaviour == "approach" then
        self.vx = WALK_SPEED * self.facing

    elseif self.behaviour == "strike" then
        self.vx = self.vx * 0.6
        self.attackTimer = self.attackTimer + dt
        if self.attackTimer >= SWING_TOTAL then
            self.behaviour = "approach"
            self.attackTimer = 0
        end

    elseif self.behaviour == "guard" then
        -- Stands its ground and waits for an opening
        self.vx = 0
        self.behaviourTimer = self.behaviourTimer - dt
        if self.behaviourTimer <= 0 then
            self.behaviour = "approach"
        end

    elseif self.behaviour == "retreat" then
        self.vx = -RETREAT_SPEED * self.facing
        self.behaviourTimer = self.behaviourTimer - dt
        if self.behaviourTimer <= 0 then
            self.behaviour = "approach"
        end
    end

    physics.update(self, dt, level)

    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end
end

-- Same signature as the satyr's takeDamage, so the level can hit any target the
-- same way. The boss ignores the raw amount: its damage is in percent and is
-- decided by which attack landed. attackKind is "combo" for a combo hit,
-- anything else counts as a normal swing.
-- Returns true when the hit actually landed.
function Boss:takeDamage(amount, fromX, attackKind)
    if not self.alive then
        return false
    end

    local amount = attackKind == "combo" and DAMAGE_FROM_COMBO or DAMAGE_FROM_SWING
    self.hp = self.hp - amount
    self.flashTime = 0.12
    self.awake = true

    -- It is too heavy to be knocked around, it only flinches in place
    if fromX then
        local away = physics.centerX(self) < fromX and -1 or 1
        self.vx = away * 20
    end

    if self.hp <= 0 then
        self.hp = 0
        self:die()
    end
    return true
end

function Boss:die()
    self.alive = false
    self.behaviour = "dead"
end

-- Greybox drawing, replaced by sprites once the assets are in
function Boss:draw()
    if not self.alive then
        return
    end

    -- Whole pixels only, so the sprite does not jitter against the camera
    local drawX = math.floor(self.x)
    local drawY = math.floor(self.y)

    if self.flashTime > 0 then
        love.graphics.setColor(1, 1, 1)
    else
        love.graphics.setColor(0.35, 0.35, 0.6)
    end
    love.graphics.rectangle("fill", drawX, drawY, self.w, self.h)

    love.graphics.setColor(0, 0, 0)
    local notchX = self.facing > 0 and (drawX + self.w - 4) or (drawX + 2)
    love.graphics.rectangle("fill", notchX, drawY + 6, 2, 2)

    -- Telegraphs, so the duel can be read
    local phase = self:attackPhase()
    if phase == "windup" then
        love.graphics.setColor(1, 0.8, 0.2)
        love.graphics.rectangle("line", drawX - 2, drawY - 2, self.w + 4, self.h + 4)
    elseif self.behaviour == "guard" then
        love.graphics.setColor(0.5, 0.7, 1)
        love.graphics.rectangle("line", drawX - 1, drawY - 1, self.w + 2, self.h + 2)
    end

    local boxX, boxY, boxW, boxH = self:getAttackBox()
    if boxX then
        boxX, boxY = math.floor(boxX), math.floor(boxY)
        love.graphics.setColor(1, 0.4, 0.2)
        love.graphics.rectangle("fill", boxX, boxY, boxW, boxH)
    end

    love.graphics.setColor(1, 1, 1)
end

return Boss
