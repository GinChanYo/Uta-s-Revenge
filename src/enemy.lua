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
--
-- It is drawn from assets/Enemies/SPRITE_SHEET.png, one grid of 32x32 frames
-- with one animation per row. The attack in the art is a slam that throws an
-- arc along the ground, so its hitbox sits low, at the satyr's feet: Uta can
-- jump over it, which is also how the player is meant to read it.
--
-- The same class makes the big satyr at the end of level 1: Enemy.new takes
-- options for its size, health, damage and how sluggish it is, and every
-- distance and timing below scales with them.

local physics = require("src.physics")
local Animation = require("src.animation")
local sound = require("src.sound")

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
local HURT_TIME = 0.25         -- how long the hurt flash is shown

-- Rows of the sprite sheet, counted from 0, and how many frames each has.
-- Row 3, the slam: frames 1-2 gather, 3-5 throw the arc, 6-7 settle.
local SHEET_FILE = "assets/Enemies/SPRITE_SHEET.png"
local ANIMATIONS = {
    idle = { row = 0, count = 6, fps = 8 },
    walk = { row = 1, count = 8, fps = 12 },
    jump = { row = 2, count = 4, fps = 10, loop = false },
    attack = { row = 3, count = 7, fps = 1 },
    dead = { row = 6, count = 10, fps = 14, loop = false },
    hurt = { row = 7, count = 4, fps = 16, loop = false },
}
local COLUMNS = 10
-- The point in the frame drawn on the middle of the satyr's feet. The art
-- faces right; the antlers stick out to the left of the body.
local ORIGIN_X = 16
local ORIGIN_Y = 27

-- One sheet shared by every satyr
local sheet

-- options, all optional:
--   scale   size of the art and the body (default 1); whole numbers keep the
--           pixels even
--   hp      health (default 5)
--   damage  damage dealt to Uta (default 1)
--   slow    1 is a normal satyr; 1.3 moves at 1 / 1.3 of the speed and takes
--           1.3 times as long over each part of its swing
function Enemy.new(x, y, patrolLeft, patrolRight, options)
    local self = setmetatable({}, Enemy)
    options = options or {}

    self.scale = options.scale or 1
    self.slow = options.slow or 1
    self.swingWindup = SWING_WINDUP * self.slow
    self.swingActive = SWING_ACTIVE * self.slow
    self.swingRecover = SWING_RECOVER * self.slow
    self.swingTotal = self.swingWindup + self.swingActive + self.swingRecover

    self.x = x or 0
    self.y = y or 0
    self.w = 14 * self.scale
    self.h = 20 * self.scale
    self.vx = 0
    self.vy = 0
    self.onGround = false
    self.facing = -1

    self.maxHp = options.hp or 5   -- five normal swings, or one full combo
    self.hp = self.maxHp
    self.alive = true
    self.flashTime = 0
    self.invulnTime = 0
    self.damage = options.damage or 1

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

    if not sheet then
        sheet = love.graphics.newImage(SHEET_FILE)
    end
    self.animations = {}
    for name, info in pairs(ANIMATIONS) do
        self.animations[name] = Animation.new(sheet, 32, 32, {
            first = info.row * COLUMNS + 1,
            count = info.count,
            fps = info.fps,
            loop = info.loop,
        })
    end
    self.animationName = "idle"
    self.hurtTimer = 0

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
    elseif self.attackTimer < self.swingWindup then
        return "windup"
    elseif self.attackTimer < self.swingWindup + self.swingActive then
        return "active"
    end
    return "recover"
end

-- The box that damages Uta, or nil when no hitbox is live
function Enemy:getAttackBox()
    if self:attackPhase() ~= "active" then
        return nil
    end

    -- Low and in front: the arc in the art runs along the ground
    local reach = 14 * self.scale
    local height = 10 * self.scale
    local boxX = self.facing > 0 and (self.x + self.w) or (self.x - reach)
    return boxX, self.y + self.h - height, reach, height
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
    local range = ATTACK_RANGE * self.scale
    if healthLeft <= 0.4 and distance < range + 14 and math.random() < 0.6 then
        self.behaviour = "retreat"
        self.retreatTimer = 0.5 + math.random() * 0.4
        return
    end

    -- Walking into a live sword is a bad idea, but sometimes it trades anyway
    if swordIsLive and distance < range + 10 then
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
    if distance <= range then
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
    sound:play("mobs_attack", { pitch = self:voicePitch() })
    self.behaviour = "attack"
    self.attackTimer = 0
    self.attackDidHit = false
end

-- A bigger satyr is a bigger animal, so it is pitched down. The big one at
-- the end of level 1 is twice the size and sounds it.
function Enemy:voicePitch()
    return self.scale > 1 and 0.75 or 1
end

function Enemy:update(dt, level, player)
    self:simulate(dt, level, player)
    self:updateAnimation(dt)
end

-- Thinking and moving; returns early once it is dead
function Enemy:simulate(dt, level, player)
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
        self.vx = PATROL_SPEED / self.slow * self.facing

    elseif self.behaviour == "chase" then
        self.vx = CHASE_SPEED / self.slow * self.facing

    elseif self.behaviour == "attack" then
        self.vx = self.vx * 0.7   -- plant the feet for the swing
        self.attackTimer = self.attackTimer + dt
        if self.attackTimer >= self.swingTotal then
            self.behaviour = "chase"
            self.attackTimer = 0
        end

    elseif self.behaviour == "retreat" then
        self.vx = -RETREAT_SPEED / self.slow * self.facing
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
    self.hurtTimer = HURT_TIME

    -- Being hit always wakes it up and interrupts whatever it was doing
    self.awake = true

    if fromX then
        -- A bigger satyr is heavier and is pushed back less
        local away = physics.centerX(self) < fromX and -1 or 1
        self.vx = away * 50 / self.scale
        self.vy = -60 / self.scale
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
    sound:play("mob_death", { pitch = self:voicePitch() })
    self.alive = false
    self.behaviour = "dead"
end

-- Which animation fits what it is doing right now
function Enemy:pickAnimation()
    if not self.alive then
        return "dead"
    elseif self.behaviour == "attack" then
        return "attack"
    elseif self.hurtTimer > 0 then
        return "hurt"
    elseif not self.onGround then
        return "jump"
    elseif math.abs(self.vx) > 5 then
        return "walk"
    end
    return "idle"
end

-- How far into the slam's seven frames the swing is. Each phase of the swing
-- gets its own frames, so the arc is drawn exactly while the hitbox is live.
function Enemy:attackProgress()
    local timer = self.attackTimer
    local windup, active = self.swingWindup, self.swingActive
    if timer < windup then
        return timer / windup * 2 / 7
    elseif timer < windup + active then
        return 2 / 7 + (timer - windup) / active * 3 / 7
    end
    return 5 / 7 + (timer - windup - active) / self.swingRecover * 2 / 7
end

function Enemy:updateAnimation(dt)
    -- Counted down here rather than in simulate, which stops at its death
    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end
    if self.hurtTimer > 0 then
        self.hurtTimer = self.hurtTimer - dt
    end

    local name = self:pickAnimation()
    local animation = self.animations[name]
    if name ~= self.animationName then
        self.animationName = name
        animation:reset()
    end

    if name == "attack" then
        animation:setProgress(self:attackProgress())
    else
        animation:update(dt)
    end
end

function Enemy:draw()
    -- A short red tint when it is hit
    if self.flashTime > 0 then
        love.graphics.setColor(1, 0.5, 0.5)
    else
        love.graphics.setColor(1, 1, 1)
    end

    -- Drawn from the middle of its feet; Animation:draw snaps to whole pixels
    self.animations[self.animationName]:draw(self.x + self.w / 2, self.y + self.h,
        self.facing, ORIGIN_X, ORIGIN_Y, self.scale)

    love.graphics.setColor(1, 1, 1)
end

return Enemy
