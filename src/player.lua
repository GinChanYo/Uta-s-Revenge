-- Uta, the player character.
--
-- Walks, jumps, swings her sword and, when her combo meter is full, performs a
-- three hit combo. The class owns its own attack timing so that one swing can
-- only damage each enemy once, and so the level can ask where the sword is.

local physics = require("src.physics")

local Player = {}
Player.__index = Player

-- Tuning values, all in canvas pixels and seconds
-- Speeds are multiples of 60 on purpose: at 60 fps that is a whole number of
-- pixels per frame, so a walking character advances evenly instead of stepping
-- 1, 1, 2, 1, 1, 2 pixels once the drawing is snapped to the pixel grid.
local WALK_SPEED = 60
local ATTACK_MOVE_FACTOR = 0.35   -- Uta can still step while swinging, but not run
local JUMP_SPEED = 210
local WALL_JUMP_X = 70         -- push away from the wall
local WALL_JUMP_Y = 200        -- lift off the wall
local WALL_JUMP_LOCK = 0.22    -- input is ignored for this long after pushing off,
                               -- otherwise the next frame of input would cancel the push
local CLIMB_TIME = 0.35        -- how long pulling up over a ledge takes
local INVULN_AFTER_HIT = 0.8

-- A single swing: wind up, the sword is live, then a recovery she can be punished in
local SWING_WINDUP = 0.07
local SWING_ACTIVE = 0.12
local SWING_RECOVER = 0.14
local SWING_TOTAL = SWING_WINDUP + SWING_ACTIVE + SWING_RECOVER

-- The combo is three swings in a row. Each pair is the time window in which
-- that swing's hitbox is live, measured from the start of the combo.
local COMBO_WINDOWS = {
    { 0.10, 0.22 },
    { 0.38, 0.50 },
    { 0.70, 0.86 },
}
local COMBO_TOTAL = 1.05
local COMBO_CHARGE_TIME = 5.0     -- seconds to refill the meter in "time" mode
local COMBO_CHARGE_PER_HIT = 0.2  -- five landed hits fill the meter in "hits" mode

function Player.new(x, y)
    local self = setmetatable({}, Player)

    self.x = x or 0
    self.y = y or 0
    self.w = 12
    self.h = 22
    self.vx = 0
    self.vy = 0
    self.onGround = false
    self.facing = 1               -- 1 = right, -1 = left

    self.maxHp = 5
    self.hp = 5
    self.alive = true
    self.invulnTime = 0
    self.flashTime = 0

    self.attacking = false
    self.attackKind = nil         -- "swing" or "combo"
    self.attackTimer = 0
    self.attackWindow = 0         -- which combo swing is live right now
    self.attackHits = {}          -- enemies already hit by the current swing

    self.comboCharge = 1          -- 0 to 1, the combo needs a full meter
    -- How the meter refills. "time" is used against the satyrs, "hits" in the
    -- boss fight, where the duel is supposed to reward landing hits rather than
    -- waiting around. The level sets this.
    self.comboChargeMode = "time"
    -- Parkour. She grabs a ledge or a wall on her own, because missing a jump
    -- by two pixels is not interesting; getting off them is the player's call.
    self.grip = nil               -- nil / "ledge" / "wall"
    self.gripSide = 1             -- which way she is facing while holding on
    self.climbTimer = 0           -- counts down while pulling up over a ledge
    self.climbToX = 0
    self.climbToY = 0
    self.gripCooldown = 0         -- stops her from re-grabbing what she just left
    self.wallJumpLock = 0         -- input is ignored while this runs
    -- The wall she just pushed off. She may not grab the same one again until
    -- she lands or reaches another wall, otherwise one wall could be climbed
    -- forever by jumping and re-grabbing it.
    self.lastWall = nil

    self.state = "idle"           -- idle / walk / jump / attack / dead
                                  -- / ledge / wall / climb

    -- The level switches this off during scripted moments, when control is
    -- taken away from the player but Uta is still simulated
    self.inputEnabled = true

    self.autoRun = false          -- level 2 switches this on
    self.autoRunSpeed = 120
    self.oneHitDeath = false      -- level 2 switches this on

    return self
end

-- Where the swing is in its timeline: "none", "windup", "active" or "recover"
function Player:attackPhase()
    if not self.attacking then
        return "none"
    end

    if self.attackKind == "combo" then
        for _, window in ipairs(COMBO_WINDOWS) do
            if self.attackTimer >= window[1] and self.attackTimer < window[2] then
                return "active"
            end
        end
        return self.attackTimer < COMBO_WINDOWS[1][1] and "windup" or "recover"
    end

    if self.attackTimer < SWING_WINDUP then
        return "windup"
    elseif self.attackTimer < SWING_WINDUP + SWING_ACTIVE then
        return "active"
    end
    return "recover"
end

function Player:canAct()
    return self.alive and not self.attacking
end

function Player:comboReady()
    return self.comboCharge >= 1
end

-- A normal sword swing
function Player:attack()
    if not self:canAct() then
        return false
    end

    self.attacking = true
    self.attackKind = "swing"
    self.attackTimer = 0
    self.attackWindow = 0
    self.attackHits = {}
    return true
end

-- The three hit combo, only while the meter is full
function Player:combo()
    if not self:canAct() or not self:comboReady() then
        return false
    end

    self.attacking = true
    self.attackKind = "combo"
    self.attackTimer = 0
    self.attackWindow = 0
    self.attackHits = {}
    self.comboCharge = 0
    return true
end

-- Grab a ledge or a wall if one is within reach. A ledge wins over a wall,
-- since reaching the top of something is what the player was aiming for.
function Player:tryGrab(level)
    if self.onGround or self.attacking or self.vy < 0 then
        return
    end

    local ledgeX, ledgeY = physics.findLedge(self, level, self.facing)
    if ledgeX then
        self.grip = "ledge"
        self.gripSide = self.facing
        -- Hang with her hands at the edge
        self.x = self.facing > 0 and (ledgeX - self.w) or ledgeX
        self.y = ledgeY - 4
        self.vx = 0
        self.vy = 0
        return
    end

    local wallX, side, wall = physics.findWall(self, level, self.facing)
    if wallX and wall ~= self.lastWall then
        self.grip = "wall"
        self.gripSide = side
        self.gripWall = wall
        self.x = wallX
        self.vx = 0
        self.vy = 0
    end
end

-- Pull up over the ledge she is holding
function Player:climbUp()
    if self.grip ~= "ledge" then
        return false
    end

    self.climbTimer = CLIMB_TIME
    self.climbToX = self.x + self.gripSide * 6
    self.climbToY = self.y - self.h + 2
    self.grip = nil
    return true
end

-- Let go of a ledge or a wall and drop
function Player:releaseGrip()
    if not self.grip then
        return false
    end

    self.grip = nil
    self.gripCooldown = 0.25
    self.vy = 20
    return true
end

-- Called by the level when one of her hits lands, for the "hits" refill mode
function Player:onHitLanded()
    if self.comboChargeMode == "hits" then
        self.comboCharge = math.min(1, self.comboCharge + COMBO_CHARGE_PER_HIT)
    end
end

function Player:jump()
    if not self.alive then
        return false
    end

    -- On a ledge, jumping means pulling up
    if self.grip == "ledge" then
        return self:climbUp()
    end

    -- On a wall, jumping pushes her away from it
    if self.grip == "wall" then
        self.lastWall = self.gripWall
        self.grip = nil
        self.gripCooldown = 0.25
        self.facing = -self.gripSide
        self.vx = -self.gripSide * WALL_JUMP_X
        self.vy = -WALL_JUMP_Y
        self.wallJumpLock = WALL_JUMP_LOCK
        return true
    end

    if self.onGround then
        self.vy = -JUMP_SPEED
        return true
    end
    return false
end

-- The box that damages enemies, or nil when no hitbox is live.
-- Returns x, y, w, h.
function Player:getAttackBox()
    if self:attackPhase() ~= "active" then
        return nil
    end

    local reach = self.attackKind == "combo" and 20 or 16
    local height = self.attackKind == "combo" and 16 or 14
    local boxX = self.facing > 0 and (self.x + self.w) or (self.x - reach)
    return boxX, self.y + 4, reach, height
end

-- A combo hit is lethal to a satyr (5 HP) on purpose: the combo is gated by a
-- meter that takes 5 seconds to refill, so it is a rare crowd clearing move.
function Player:attackDamage()
    return self.attackKind == "combo" and 5 or 1
end

-- One enemy can only be hit once per swing, so the level marks them off here
function Player:hasHit(enemy)
    return self.attackHits[enemy] == true
end

function Player:markHit(enemy)
    self.attackHits[enemy] = true
end

-- Keeps the combo swings separate: each new live window clears the hit list
function Player:updateAttack(dt)
    self.attackTimer = self.attackTimer + dt

    if self.attackKind == "combo" then
        local window = 0
        for index, range in ipairs(COMBO_WINDOWS) do
            if self.attackTimer >= range[1] and self.attackTimer < range[2] then
                window = index
            end
        end
        if window ~= 0 and window ~= self.attackWindow then
            self.attackWindow = window
            self.attackHits = {}
        end

        if self.attackTimer >= COMBO_TOTAL then
            self:endAttack()
        end
    elseif self.attackTimer >= SWING_TOTAL then
        self:endAttack()
    end
end

function Player:endAttack()
    self.attacking = false
    self.attackKind = nil
    self.attackTimer = 0
    self.attackWindow = 0
end

function Player:update(dt, level)
    if not self.alive then
        return
    end

    -- Refill the combo meter over time
    if self.comboChargeMode == "time" and self.comboCharge < 1 then
        self.comboCharge = math.min(1, self.comboCharge + dt / COMBO_CHARGE_TIME)
    end

    if self.gripCooldown > 0 then
        self.gripCooldown = self.gripCooldown - dt
    end
    if self.wallJumpLock > 0 then
        self.wallJumpLock = self.wallJumpLock - dt
    end

    -- Pulling up over a ledge: she is moved to the top, nothing else runs
    if self.climbTimer > 0 then
        self.climbTimer = self.climbTimer - dt
        if self.climbTimer <= 0 then
            self.x = self.climbToX
            self.y = self.climbToY
            self.vx = 0
            self.vy = 0
            self.gripCooldown = 0.2
        end
        self.state = "climb"
        return
    end

    -- Holding on: gravity is off and she waits for the player
    if self.grip then
        self.vx = 0
        self.vy = 0
        self.state = self.grip
        return
    end

    -- Look for something to grab while falling
    if self.inputEnabled and not self.autoRun and self.gripCooldown <= 0 then
        self:tryGrab(level)
        if self.grip then
            return
        end
    end

    -- Horizontal input
    if self.wallJumpLock > 0 and not self.autoRun then
        -- Keep the push off the wall, the player steers again in a moment
    elseif not self.inputEnabled and not self.autoRun then
        self.vx = 0
    elseif self.autoRun then
        self.vx = self.autoRunSpeed
        self.facing = 1
    else
        local direction = 0
        if love.keyboard.isDown("left") or love.keyboard.isDown("a") then
            direction = direction - 1
        end
        if love.keyboard.isDown("right") or love.keyboard.isDown("d") then
            direction = direction + 1
        end

        local speed = WALK_SPEED
        if self.attacking then
            -- She can still shift her weight during a swing, but not run
            speed = WALK_SPEED * ATTACK_MOVE_FACTOR
        elseif direction ~= 0 then
            self.facing = direction
        end

        self.vx = direction * speed
    end

    if self.attacking then
        self:updateAttack(dt)
    end

    physics.update(self, dt, level)

    if self.onGround then
        self.lastWall = nil
    end

    if self.invulnTime > 0 then
        self.invulnTime = self.invulnTime - dt
    end
    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end

    -- State used later by the animation and the HUD
    if self.attacking then
        self.state = "attack"
    elseif not self.onGround then
        self.state = "jump"
    elseif math.abs(self.vx) > 1 then
        self.state = "walk"
    else
        self.state = "idle"
    end
end

-- Returns true when the hit actually landed
function Player:takeDamage(amount, fromX)
    if not self.alive or self.invulnTime > 0 then
        return false
    end

    if self.oneHitDeath then
        amount = self.maxHp
    end

    self.hp = self.hp - (amount or 1)
    self.flashTime = 0.12
    self:endAttack()
    self.grip = nil
    self.climbTimer = 0

    -- Knock her away from whatever hit her
    if fromX then
        local away = physics.centerX(self) < fromX and -1 or 1
        self.vx = away * 60
        self.vy = -80
    end

    if self.hp <= 0 then
        self.hp = 0
        self:die()
    else
        self.invulnTime = INVULN_AFTER_HIT
    end
    return true
end

function Player:die()
    self.alive = false
    self.state = "dead"
end

function Player:isInvulnerable()
    return self.invulnTime > 0
end

-- Greybox drawing, replaced by sprites once the assets are in
function Player:draw()
    if not self.alive then
        return
    end

    -- Blink while invulnerable
    if self.invulnTime > 0 and math.floor(self.invulnTime * 20) % 2 == 0 then
        return
    end

    -- Drawing is snapped to whole pixels. The simulation runs on fractional
    -- positions, but the camera is floored to whole pixels, so an unrounded
    -- sprite jitters by a pixel as the two drift against each other.
    local drawX = math.floor(self.x)
    local drawY = math.floor(self.y)

    if self.flashTime > 0 then
        love.graphics.setColor(1, 1, 1)
    else
        love.graphics.setColor(0.9, 0.3, 0.35)
    end
    love.graphics.rectangle("fill", drawX, drawY, self.w, self.h)

    -- A notch showing which way she faces
    love.graphics.setColor(0, 0, 0)
    local notchX = self.facing > 0 and (drawX + self.w - 3) or (drawX + 1)
    love.graphics.rectangle("fill", notchX, drawY + 4, 2, 2)

    -- The sword
    local boxX, boxY, boxW, boxH = self:getAttackBox()
    if boxX then
        boxX, boxY = math.floor(boxX), math.floor(boxY)
        if self.attackKind == "combo" then
            love.graphics.setColor(1, 0.5, 0.9)
        else
            love.graphics.setColor(1, 1, 0.6)
        end
        love.graphics.rectangle("fill", boxX, boxY, boxW, boxH)
    end

    love.graphics.setColor(1, 1, 1)
end

return Player
