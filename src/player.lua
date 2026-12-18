-- Uta, the player character.
--
-- Walks, jumps, swings her sword and, when her combo meter is full, performs a
-- three hit combo. The class owns its own attack timing so that one swing can
-- only damage each enemy once, and so the level can ask where the sword is.
--
-- She is drawn from the sprite sheets in assets/Uta/Spritesheets, one vertical
-- strip of 160x160 frames per animation. The art only fills the middle of each
-- frame, so every animation names the point in the frame that sits on the
-- middle of her feet (or, while hanging, the point that lines her hands up
-- with the edge she holds).

local physics = require("src.physics")
local Animation = require("src.animation")
local sound = require("src.sound")

local Player = {}
Player.__index = Player

-- Tuning values, all in canvas pixels and seconds
-- Speeds are multiples of 60 on purpose: at 60 fps that is a whole number of
-- pixels per frame, so a walking character advances evenly instead of stepping
-- 1, 1, 2, 1, 1, 2 pixels once the drawing is snapped to the pixel grid.
-- She runs rather than walks: at 60 she looked like she was out for a stroll.
-- The level 1 gaps were widened to match (a running jump now covers 84 px).
local RUN_SPEED = 120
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
-- The art is Attack 1, Attack 2 and Wide Attack 3 played back to back, 26
-- frames over COMBO_TOTAL, and the windows are where the slashes are drawn:
-- frames 3-5, 13-14 and 20-24.
local COMBO_WINDOWS = {
    { 0.08, 0.20 },
    { 0.48, 0.57 },
    { 0.77, 0.96 },
}
local COMBO_TOTAL = 1.05
local COMBO_CHARGE_TIME = 5.0     -- seconds to refill the meter in "time" mode,
                                  -- the default; a level may set its own
local COMBO_CHARGE_PER_HIT = 0.2  -- five landed hits fill the meter in "hits" mode,
                                  -- the default; a level may set its own rate
local HURT_TIME = 0.3             -- how long the knockback pose is shown

-- Footsteps are counted in distance, not in time, so they land with her
-- stride whatever she is running at. 26 px at 120 px/s is about four and a
-- half steps a second, which is the pace of the run animation. The level
-- names the surface she is on; level 2 leaves it empty and loops its own
-- planks instead. A little pitch either way keeps a long run from sounding
-- like a machine.
local STEP_DISTANCE = 26
local STEP_PITCH = 0.08

-- The animations. origin is the point in the 160x160 frame that is drawn on
-- the middle of the bottom of her body; it was measured from the images
-- (body centre at x 79, feet at y 96). The hanging poses use their own
-- origin so her hand lands on the edge: on a ledge the hand is at (85, 62),
-- on a wall it reaches x 95.
local SHEETS = "assets/Uta/Spritesheets/"
local STANDING = { 79, 96 }
local ANIMATIONS = {
    idle = { file = "01.Idle.png", fps = 8 },
    run = { file = "03.Run.png", fps = 16 },
    jump = { file = "04.Jump.png", fps = 12, loop = false },
    fall = { file = "05.Fall.png", fps = 10, loop = false },
    wall = { file = "07.Wall hold idle.png", fps = 8, origin = { 88, 100 } },
    ledge = { file = "08.Ledge hold.png", fps = 6, origin = { 78, 89 } },
    climb = { file = "Transitions/09.(Ledge hold ) climb up.png", fps = 1 },
    attack1 = { file = "09.Attack 1.png", fps = 1 },
    attack2 = { file = "10.Attack 2.png", fps = 1 },
    attack3 = { file = "11.Wide Attack 3.png", fps = 1 },
    hurt = { file = "16.Knockback.png", fps = 16, loop = false },
    dead = { file = "17.Death.png", fps = 12, loop = false },
}
-- Frames per part of the combo, used to split its timeline between the three
local COMBO_PARTS = { { "attack1", 8 }, { "attack2", 8 }, { "attack3", 10 } }
local COMBO_FRAMES = 26

-- The sheets are loaded once and shared by every Player, so restarting a
-- level does not load them again
local images = {}
local function sheet(file)
    if not images[file] then
        images[file] = love.graphics.newImage(SHEETS .. file)
    end
    return images[file]
end

function Player.new(x, y)
    local self = setmetatable({}, Player)

    self.x = x or 0
    self.y = y or 0
    -- The size of her body, not of the art: the sprite is about 36x33
    -- including her hair, cape and sword, the body is 14x30
    self.w = 14
    self.h = 30
    self.vx = 0
    self.vy = 0
    self.onGround = false
    self.facing = 1               -- 1 = right, -1 = left

    self.baseMaxHp = 5            -- what the health bar is drawn against; the
                                  -- shogun's duel raises maxHp above it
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
    self.comboChargePerHit = COMBO_CHARGE_PER_HIT
    self.comboChargeTime = COMBO_CHARGE_TIME
    self.comboFlashPending = false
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

    -- The footstep effect for the ground she is on, set by the level, and
    -- how far she has run since the last one
    self.footstep = nil
    self.stepDistance = 0

    -- One Animation per pose, all sharing the loaded sheets
    self.animations = {}
    for name, info in pairs(ANIMATIONS) do
        self.animations[name] = Animation.new(sheet(info.file), 160, 160,
            { fps = info.fps, loop = info.loop })
    end
    self.animationName = "idle"
    self.hurtTimer = 0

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

    sound:play("sword_swing")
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

    -- The whoosh under the three swings, and under the kanji flash they earn
    sound:play("sword_combo")
    self.attacking = true
    self.attackKind = "combo"
    self.attackTimer = 0
    self.attackWindow = 0
    self.attackHits = {}
    self.comboCharge = 0
    -- The level shows the kanji on the first swing of this combo that lands,
    -- and clears the flag, so a combo is marked once rather than three times
    self.comboFlashPending = true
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
    -- She ends up standing fully on top, a couple of pixels past the edge
    self.climbToX = self.x + self.gripSide * (self.w + 2)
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
        self.comboCharge = math.min(1, self.comboCharge + self.comboChargePerHit)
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
        sound:playRandom({ "jump_1", "jump_2" })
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
        sound:playRandom({ "jump_1", "jump_2" })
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
    self:simulate(dt, level)
    self:updateAnimation(dt)
end

-- Movement, input and attacks. Several poses return early from here, which
-- is why the animation is updated outside of it.
function Player:simulate(dt, level)
    if not self.alive then
        return
    end

    -- Refill the combo meter over time
    if self.comboChargeMode == "time" and self.comboCharge < 1 then
        self.comboCharge = math.min(1, self.comboCharge + dt / self.comboChargeTime)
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

        local speed = RUN_SPEED
        if self.attacking then
            -- She can still shift her weight during a swing, but not run
            speed = RUN_SPEED * ATTACK_MOVE_FACTOR
        elseif direction ~= 0 then
            self.facing = direction
        end

        self.vx = direction * speed
    end

    if self.attacking then
        self:updateAttack(dt)
    end

    physics.update(self, dt, level)

    self:updateFootsteps(dt)

    if self.onGround then
        self.lastWall = nil
    end

    if self.invulnTime > 0 then
        self.invulnTime = self.invulnTime - dt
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

-- A step every STEP_DISTANCE pixels of ground covered. Only while she is
-- actually on the ground and actually moving, so standing still, jumping and
-- hanging off a wall are silent.
function Player:updateFootsteps(dt)
    if not self.footstep or not self.onGround or math.abs(self.vx) < 1 then
        self.stepDistance = 0
        return
    end

    self.stepDistance = self.stepDistance + math.abs(self.vx) * dt
    if self.stepDistance >= STEP_DISTANCE then
        self.stepDistance = self.stepDistance - STEP_DISTANCE
        sound:play(self.footstep, {
            pitch = 1 + (math.random() * 2 - 1) * STEP_PITCH,
        })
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
    self.hurtTimer = HURT_TIME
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
        -- die() has her last cry, so the grunt is only for a hit she walks
        -- away from: two voices over each other on the killing blow was one
        -- grunt too many
        self:die()
    else
        sound:play("uta_hurt")
        self.invulnTime = INVULN_AFTER_HIT
    end
    return true
end

function Player:die()
    -- Also the lake in level 2, which kills her without hitting her
    sound:play("uta_death")
    self.alive = false
    self.state = "dead"
end

-- Back on her feet. Only the shogun's duel uses this: when her family's will
-- picks her up, she stands with a longer health bar than she has ever had.
-- newMaxHp is optional and keeps the old maximum when it is left out.
-- She is not made invulnerable here. Her invulnerability blinks her in and
-- out, and it is counted down in simulate(), which a pausing line of dialogue
-- stops: **she vanished for the whole conversation after getting up** and
-- came back when it ended. The level grants it instead, at the moment it
-- hands control back and the world starts moving again.
function Player:revive(newMaxHp)
    self.alive = true
    self.state = "idle"
    self.maxHp = newMaxHp or self.maxHp
    self.hp = self.maxHp
    self.vx = 0
    self.vy = 0
    self.grip = nil
    self.climbTimer = 0
    self.hurtTimer = 0
    self.invulnTime = 0
    self:endAttack()
end

-- Which animation fits what she is doing right now
function Player:pickAnimation()
    if not self.alive then
        return "dead"
    elseif self.state == "climb" then
        return "climb"
    elseif self.grip then
        return self.grip
    elseif self.attacking then
        return "attack"            -- resolved to a sheet in updateAnimation
    elseif self.hurtTimer > 0 then
        return "hurt"
    elseif not self.onGround then
        return self.vy < 0 and "jump" or "fall"
    elseif math.abs(self.vx) > 1 then
        return "run"
    end
    return "idle"
end

-- The part of the combo playing at this moment, and how far into it
local function comboPart(timer)
    local frame = timer / COMBO_TOTAL * COMBO_FRAMES
    local first = 0
    for _, part in ipairs(COMBO_PARTS) do
        local name, count = part[1], part[2]
        if frame < first + count then
            return name, (frame - first) / count
        end
        first = first + count
    end
    return "attack3", 1
end

function Player:updateAnimation(dt)
    -- Counted down here rather than in simulate, which stops at her death
    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end
    if self.hurtTimer > 0 then
        self.hurtTimer = self.hurtTimer - dt
    end

    local name = self:pickAnimation()
    local progress = nil

    -- Swings follow their own timers, so the drawn slash matches the hitbox
    if name == "attack" then
        if self.attackKind == "combo" then
            name, progress = comboPart(self.attackTimer)
        else
            name, progress = "attack1", self.attackTimer / SWING_TOTAL
        end
    elseif name == "climb" then
        progress = 1 - self.climbTimer / CLIMB_TIME
    end

    local animation = self.animations[name]
    if name ~= self.animationName then
        self.animationName = name
        animation:reset()
    end

    if progress then
        animation:setProgress(progress)
    else
        animation:update(dt)
    end
end

function Player:draw()
    -- Blink while invulnerable
    if self.alive and self.invulnTime > 0 and math.floor(self.invulnTime * 20) % 2 == 0 then
        return
    end

    local name = self.animationName
    local origin = ANIMATIONS[name].origin or STANDING

    -- The point under her: the middle of the bottom of her body
    local footX = self.x + self.w / 2
    local footY = self.y + self.h
    local facing = self.facing

    if self.grip then
        facing = self.gripSide
    elseif name == "climb" then
        -- The climb is drawn sliding from where she hangs to where she ends
        -- up, otherwise she would jump up in one frame when it finishes
        local progress = 1 - self.climbTimer / CLIMB_TIME
        footX = footX + (self.climbToX - self.x) * progress
        footY = footY + (self.climbToY - self.y) * progress
        facing = self.gripSide
    end

    -- A short red tint when she is hit
    if self.flashTime > 0 then
        love.graphics.setColor(1, 0.45, 0.45)
    else
        love.graphics.setColor(1, 1, 1)
    end

    -- Animation:draw floors the position, the same pixel snapping as everywhere
    self.animations[name]:draw(footX, footY, facing, origin[1], origin[2])

    love.graphics.setColor(1, 1, 1)
end

return Player
