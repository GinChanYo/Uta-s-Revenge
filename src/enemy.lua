-- Satyr enemy.
--
-- The satyr has a thinking process instead of reacting frame by frame. A few
-- times per second it looks at the situation (distance to Uta, its own health,
-- whether Uta's sword is live) and picks a behaviour. Between those moments it
-- simply carries out the behaviour it chose, so the player can read what it is
-- about to do.
--
-- It starts in "patrol", which ignores Uta completely. The level wakes it up
-- with alert(), which is what makes the level 1 ambush work: the satyrs walk
-- their patrol first, then notice her and attack.
--
-- Satyrs can jump after Uta when she leaves the ground, so jumping is not a
-- free escape. They do not decide that alone: a satyr asks the level for
-- permission first, and the level only lets a couple of them be in the air at
-- the same time, so a jump is never answered by the whole group at once.

local physics = require("src.physics")

local Enemy = {}
Enemy.__index = Enemy

-- Tuning values, all in canvas pixels and seconds
-- Multiples of 30, for the same even stepping reason as Uta's walk speed
local PATROL_SPEED = 30
local CHASE_SPEED = 60
local RETREAT_SPEED = 30
local AWARENESS = 130          -- how far it keeps paying attention once awake
local ATTACK_RANGE = 20        -- preferred distance for swinging
local THINK_INTERVAL = 0.3     -- how often it makes a decision

local JUMP_SPEED = 190
local JUMP_COOLDOWN = 1.2      -- per satyr, on top of the level's limit
local JUMP_RANGE = 70          -- how close Uta has to be to be worth jumping at

local SWING_WINDUP = 0.35      -- long telegraph so the attack can be dodged
local SWING_ACTIVE = 0.14
local SWING_RECOVER = 0.45     -- the window where it can be punished
local SWING_TOTAL = SWING_WINDUP + SWING_ACTIVE + SWING_RECOVER

function Enemy.new(x, y, patrolLeft, patrolRight)
    local self = setmetatable({}, Enemy)

    self.x = x or 0
    self.y = y or 0
    self.w = 14
    self.h = 20
    self.vx = 0
    self.vy = 0
    self.onGround = false
    self.facing = -1

    self.maxHp = 5             -- five normal swings, or one full combo
    self.hp = 5
    self.alive = true
    self.flashTime = 0
    self.invulnTime = 0
    self.damage = 1            -- damage dealt to Uta

    -- Patrol area, defaults to a small stretch around the spawn point
    self.patrolLeft = patrolLeft or (x - 40)
    self.patrolRight = patrolRight or (x + 40)

    self.awake = false         -- false until the level calls alert()
    self.behaviour = "patrol"  -- patrol / chase / attack / retreat
    self.thinkTimer = 0
    self.retreatTimer = 0

    self.attackTimer = 0
    self.attackDidHit = false  -- one hit per swing

    self.jumpCooldown = 0      -- time until this satyr may jump again
    self.jumping = false       -- true while it is in a jump it started itself

    self.oneHitDeath = false   -- level 2 switches this on

    return self
end

-- The level calls this to make the satyr notice Uta
function Enemy:alert()
    self.awake = true
    self.thinkTimer = 0
end

function Enemy:attackPhase()
    if self.behaviour ~= "attack" then
        return "none"
    elseif self.attackTimer < SWING_WINDUP then
        return "windup"
    elseif self.attackTimer < SWING_WINDUP + SWING_ACTIVE then
        return "active"
    end
    return "recover"
end

-- The box that damages Uta, or nil when no hitbox is live
function Enemy:getAttackBox()
    if self:attackPhase() ~= "active" then
        return nil
    end

    local reach = 14
    local boxX = self.facing > 0 and (self.x + self.w) or (self.x - reach)
    return boxX, self.y + 4, reach, 12
end

-- The decision itself. Called a few times per second, never every frame.
function Enemy:think(player, level)
    -- A swing is always finished before a new decision is made
    if self.behaviour == "attack" then
        return
    end

    if not self.awake or not player or not player.alive then
        self.behaviour = "patrol"
        return
    end

    local distance = physics.distanceX(self, player)

    -- Lost her: go back to patrolling the area
    if distance > AWARENESS then
        self.behaviour = "patrol"
        return
    end

    -- Face her once she is noticed
    self.facing = physics.centerX(player) < physics.centerX(self) and -1 or 1

    local healthLeft = self.hp / self.maxHp
    local swordIsLive = player.attackPhase and player:attackPhase() ~= "none"

    -- Badly hurt satyrs are more careful
    if healthLeft <= 0.4 and distance < ATTACK_RANGE + 14 and math.random() < 0.6 then
        self.behaviour = "retreat"
        self.retreatTimer = 0.5 + math.random() * 0.4
        return
    end

    -- Walking into a live sword is a bad idea, but sometimes it trades anyway
    if swordIsLive and distance < ATTACK_RANGE + 10 then
        if math.random() < 0.5 then
            self.behaviour = "retreat"
            self.retreatTimer = 0.35
        else
            self:startSwing()
        end
        return
    end

    -- She is above it: jumping is the only way to reach her, but only if the
    -- level allows another satyr in the air right now
    local playerIsAbove = (player.y + player.h) < (self.y + 4)
    if playerIsAbove and distance < JUMP_RANGE and self.onGround and self.jumpCooldown <= 0 then
        if level and level.requestJump and level:requestJump(self) then
            self:jump()
            self.behaviour = "chase"
            return
        end
    end

    -- Close enough to swing
    if distance <= ATTACK_RANGE then
        self:startSwing()
        return
    end

    self.behaviour = "chase"
end

function Enemy:jump()
    if not self.onGround then
        return false
    end

    self.vy = -JUMP_SPEED
    self.jumping = true
    self.jumpCooldown = JUMP_COOLDOWN
    return true
end

function Enemy:startSwing()
    self.behaviour = "attack"
    self.attackTimer = 0
    self.attackDidHit = false
end

function Enemy:update(dt, level, player)
    if not self.alive then
        return
    end

    if self.jumpCooldown > 0 then
        self.jumpCooldown = self.jumpCooldown - dt
    end

    -- Think on a timer, not every frame
    self.thinkTimer = self.thinkTimer - dt
    if self.thinkTimer <= 0 then
        self.thinkTimer = THINK_INTERVAL
        self:think(player, level)
    end

    -- Carry out the chosen behaviour
    if self.behaviour == "patrol" then
        if self.x <= self.patrolLeft then
            self.facing = 1
        elseif self.x + self.w >= self.patrolRight then
            self.facing = -1
        end
        self.vx = PATROL_SPEED * self.facing

    elseif self.behaviour == "chase" then
        self.vx = CHASE_SPEED * self.facing

    elseif self.behaviour == "attack" then
        self.vx = self.vx * 0.7   -- plant the feet for the swing
        self.attackTimer = self.attackTimer + dt
        if self.attackTimer >= SWING_TOTAL then
            self.behaviour = "chase"
            self.attackTimer = 0
        end

    elseif self.behaviour == "retreat" then
        self.vx = -RETREAT_SPEED * self.facing
        self.retreatTimer = self.retreatTimer - dt
        if self.retreatTimer <= 0 then
            self.behaviour = "chase"
        end
    end

    physics.update(self, dt, level)

    -- Landing ends the jump and frees the level's jump slot
    if self.jumping and self.onGround then
        self.jumping = false
    end

    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end
end

-- Returns true when the hit actually landed
function Enemy:takeDamage(amount, fromX)
    if not self.alive then
        return false
    end

    if self.oneHitDeath then
        amount = self.maxHp
    end

    self.hp = self.hp - (amount or 1)
    self.flashTime = 0.12

    -- Being hit always wakes it up and interrupts whatever it was doing
    self.awake = true

    if fromX then
        local away = physics.centerX(self) < fromX and -1 or 1
        self.vx = away * 50
        self.vy = -60
    end

    if self.hp <= 0 then
        self.hp = 0
        self:die()
    else
        -- Flinch, then rethink almost immediately
        self.behaviour = "retreat"
        self.retreatTimer = 0.3
        self.thinkTimer = 0.25
        self.attackTimer = 0
    end
    return true
end

function Enemy:die()
    self.alive = false
    self.behaviour = "dead"
end

-- Greybox drawing, replaced by sprites once the assets are in
function Enemy:draw()
    if not self.alive then
        return
    end

    -- Whole pixels only, so the sprite does not jitter against the camera
    local drawX = math.floor(self.x)
    local drawY = math.floor(self.y)

    if self.flashTime > 0 then
        love.graphics.setColor(1, 1, 1)
    else
        love.graphics.setColor(0.45, 0.65, 0.4)
    end
    love.graphics.rectangle("fill", drawX, drawY, self.w, self.h)

    love.graphics.setColor(0, 0, 0)
    local notchX = self.facing > 0 and (drawX + self.w - 3) or (drawX + 1)
    love.graphics.rectangle("fill", notchX, drawY + 4, 2, 2)

    -- Telegraph, so the player can read the incoming attack
    if self:attackPhase() == "windup" then
        love.graphics.setColor(1, 0.8, 0.2)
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

return Enemy
