-- The final boss: the shogun's samurai.
--
-- There is only one attack animation in the asset, so the boss does not have
-- several different moves. Its thinking process is about when and how to use
-- that one attack: it weighs the distance to Uta, how long it has been waiting
-- and whether her sword is live, then picks between closing in, striking,
-- holding its guard and backing off. The weights make it read as a duellist
-- rather than as a satyr with more health.
--
-- Health is counted in percent: 100 units. Its health bar is drawn three
-- times longer than Uta's.
--
-- His guard is the fight's one rule. He raises it the moment her sword is
-- live within reach, between frames rather than on his thinking tick, because
-- a duellist does not take a third of a second to see a blade coming; while he
-- holds it a normal swing is turned away and does nothing, and only the combo
-- goes through it. The one thing he cannot do is guard in the middle of his
-- own draw, so his recovery is the opening, and the combo is the way through a
-- guard he has already raised.
--
-- Without that rule he could simply be stood next to and out swung: a bot beat
-- the first version of the duel in nine seconds without being touched. With it
-- the same bot needs about half a minute and has to pick its moments.
--
-- The art (assets/Shogun) is one horizontal strip of 96x96 frames per
-- animation, drawn at 1.5x so he towers over Uta. His one attack is a quick
-- draw: four frames crouched with his hand on the hilt, then one huge slash
-- that reaches far in front of him. Its hitbox follows the drawn slash, so his
-- reach is much longer than a satyr's. There is no guard or death animation:
-- the guard holds that first crouched frame, and the death plays HURT and
-- then tips him over backwards.

local physics = require("src.physics")
local Animation = require("src.animation")
local sound = require("src.sound")

local Boss = {}
Boss.__index = Boss

-- Tuning values, all in canvas pixels and seconds
local WALK_SPEED = 60
local RETREAT_SPEED = 30
local AWARENESS = 220
local STRIKE_RANGE = 40        -- starts the draw from this far away
local THINK_INTERVAL = 0.3

local SWING_WINDUP = 0.40      -- a clear telegraph, the fight is about reading it
local SWING_ACTIVE = 0.16
local SWING_RECOVER = 0.42     -- the window Uta is supposed to punish
local SWING_TOTAL = SWING_WINDUP + SWING_ACTIVE + SWING_RECOVER
-- He steps into the slash: a quick draw that covers ground, so simply backing
-- out of his reach when the wind up starts is not enough on its own. Over the
-- active window this carries him about 18 px forward.
local LUNGE_SPEED = 115

-- Damage taken, in percent of its maximum health. A combo lands up to three
-- times, once per live window, so a full combo takes about a sixth of him and
-- a single swing one fiftieth: the 3 and 20 these started as let a bot cut him
-- down in a quarter of a minute. The numbers were set from the bot runs in
-- DECISIONS.md, aiming at a duel of about half a minute.
local DAMAGE_FROM_SWING = 2
local DAMAGE_FROM_COMBO = 6

-- A blocked swing leaves him impatient, so a guard is usually followed by
-- the counter rather than by another wait
local PATIENCE_FROM_BLOCK = 1.2

local HURT_TIME = 0.25
-- He is hit fifty times in a duel, so he does not grunt at every one of them:
-- a flurry gets one voice, and a combo always gets its own, since that is the
-- hit worth hearing him feel
local HURT_VOICE_COOLDOWN = 1.2
local DEATH_HURT_TIME = 0.6    -- the HURT frames, then he falls
local DEATH_FALL_TIME = 0.5

-- Drawing. originX is the middle of his body in the 96x96 frame, measured
-- per sheet from the images: the run and the attack are drawn further right
-- in their frames than the idle. His feet are at y 81 in every sheet.
local SCALE = 1.5
local ORIGIN_Y = 81
local ANIMATIONS = {
    idle = { file = "IDLE.png", count = 10, fps = 8, originX = 46 },
    run = { file = "RUN.png", count = 16, fps = 16, originX = 54 },
    attack = { file = "ATTACK 1.png", count = 7, fps = 1, originX = 54 },
    hurt = { file = "HURT.png", count = 4, fps = 14, loop = false, originX = 47 },
}
local sheets = {}

function Boss.new(x, y)
    local self = setmetatable({}, Boss)

    self.x = x or 0
    self.y = y or 0
    -- His body at 1.5x; the art is about 35x51 including hair and sword
    self.w = 24
    self.h = 48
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
    self.slashPlayed = false   -- the slash is heard once per draw
    self.hurtVoiceTimer = 0    -- keeps him from grunting at every single hit
    self.patience = 0          -- grows while it waits, pushes it to attack
    self.blockedTime = 0       -- flashes white for a moment after a block

    self.animations = {}
    for name, info in pairs(ANIMATIONS) do
        if not sheets[info.file] then
            sheets[info.file] = love.graphics.newImage("assets/Shogun/" .. info.file)
        end
        self.animations[name] = Animation.new(sheets[info.file], 96, 96,
            { count = info.count, fps = info.fps, loop = info.loop })
    end
    self.animationName = "idle"
    self.hurtTimer = 0
    self.deathTimer = 0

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

    -- The slash in the art reaches about 57 px past his body at 1.5x; the box
    -- is a little shorter, so a hit never lands on empty air
    local reach = 44
    local boxX = self.facing > 0 and (self.x + self.w) or (self.x - reach)
    return boxX, self.y + 10, reach, 26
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
        -- Up close he keeps his hand on the hilt a good deal of the time,
        -- which is what makes a blind swing a bad idea
        weights.guard = 1.6
    else
        -- Too far to hit, so closing in is the main option
        weights.approach = 3
        weights.strike = 0
    end

    -- It refuses to walk into a live sword and prefers to turn it away
    if swordIsLive and distance < STRIKE_RANGE + 12 then
        weights.approach = 0.2
        weights.strike = 0.6
        weights.guard = 3
        weights.retreat = 1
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
        -- The unsheathe is the telegraph the whole duel is read from, so it
        -- starts with the wind up rather than with the slash
        sound:play("shogun_unsheathe")
        self.attackTimer = 0
        self.attackDidHit = false
        self.slashPlayed = false
        self.patience = 0
    elseif name == "guard" then
        self.behaviourTimer = 0.3 + math.random() * 0.4
    elseif name == "retreat" then
        self.behaviourTimer = 0.3 + math.random() * 0.3
    end
end

function Boss:update(dt, level, player)
    self:simulate(dt, level, player)
    self:updateAnimation(dt)
end

-- Thinking and moving; returns early once he is dead
function Boss:simulate(dt, level, player)
    if not self.alive then
        return
    end

    -- Her sword is answered at once, outside the thinking tick. A strike
    -- already under way cannot be taken back: that is what makes his recovery
    -- the window she is meant to punish.
    if self.awake and self.behaviour ~= "strike" and player and player.alive
            and player.attackPhase and player:attackPhase() ~= "none"
            and physics.distanceX(self, player) <= STRIKE_RANGE + 12 then
        if self.behaviour ~= "guard" then
            self:setBehaviour("guard")
        end
        self.facing = physics.centerX(player) < physics.centerX(self) and -1 or 1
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
        -- Planted through the wind up, then carried forward by the slash
        if self:attackPhase() == "active" then
            if not self.slashPlayed then
                self.slashPlayed = true
                sound:play("shogun_slash")
            end
            self.vx = LUNGE_SPEED * self.facing
        else
            self.vx = self.vx * 0.6
        end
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

    -- The guard turns a normal swing away completely. The combo is three
    -- swings with her whole weight behind them and goes through it, so the
    -- answer to a guard is either to wait it out or to spend the meter.
    if self.behaviour == "guard" and attackKind ~= "combo" then
        sound:play("sword_block")
        self.blockedTime = 0.15
        self.patience = self.patience + PATIENCE_FROM_BLOCK
        if fromX then
            self.facing = physics.centerX(self) < fromX and 1 or -1
        end
        return false
    end

    -- The raw amount is replaced rather than shadowed by a second local of
    -- the same name: his damage is in percent and is decided by which attack
    -- landed, which is what the comment above says
    amount = attackKind == "combo" and DAMAGE_FROM_COMBO or DAMAGE_FROM_SWING
    self.hp = self.hp - amount

    -- His own voice, unless this is the hit that kills him: the boom under
    -- the kanji flash is what marks that
    if self.hp > 0 and (attackKind == "combo" or self.hurtVoiceTimer <= 0) then
        self.hurtVoiceTimer = HURT_VOICE_COOLDOWN
        sound:play("shogun_hurt")
    end

    self.flashTime = 0.12
    self.hurtTimer = HURT_TIME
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

-- Which animation fits what he is doing, and how far into it when the frame
-- follows a timer instead of the clock
function Boss:pickAnimation()
    if not self.alive then
        return "hurt"
    end

    local phase = self:attackPhase()
    if phase == "windup" then
        -- Frames 1-4, the crouch with his hand on the hilt
        return "attack", self.attackTimer / SWING_WINDUP * 4 / 7
    elseif phase == "active" then
        return "attack", 4 / 7          -- frame 5, the slash itself
    elseif phase == "recover" then
        local into = (self.attackTimer - SWING_WINDUP - SWING_ACTIVE) / SWING_RECOVER
        return "attack", 5 / 7 + into * 2 / 7
    elseif self.behaviour == "guard" then
        return "attack", 0              -- holds the crouch: ready to draw
    elseif self.hurtTimer > 0 then
        return "hurt"
    elseif math.abs(self.vx) > 5 then
        return "run"
    end
    return "idle"
end

function Boss:updateAnimation(dt)
    -- Counted down here rather than in simulate, which stops at his death
    if self.flashTime > 0 then
        self.flashTime = self.flashTime - dt
    end
    if self.blockedTime > 0 then
        self.blockedTime = self.blockedTime - dt
    end
    if self.hurtVoiceTimer > 0 then
        self.hurtVoiceTimer = self.hurtVoiceTimer - dt
    end
    if self.hurtTimer > 0 then
        self.hurtTimer = self.hurtTimer - dt
    end
    if not self.alive then
        self.deathTimer = self.deathTimer + dt
    end

    local name, progress = self:pickAnimation()
    local animation = self.animations[name]
    if name ~= self.animationName then
        self.animationName = name
        animation:reset()
    end

    if progress then
        animation:setProgress(progress)
    elseif not self.alive then
        -- The death plays HURT slowly over its first part, then holds
        animation:setProgress(math.min(1, self.deathTimer / DEATH_HURT_TIME))
    else
        animation:update(dt)
    end
end

-- True once the death has played out, for the level to end the fight
function Boss:deathFinished()
    return not self.alive and self.deathTimer >= DEATH_HURT_TIME + DEATH_FALL_TIME
end

function Boss:draw()
    if self.blockedTime > 0 then
        -- A turned away swing flashes him white, so a block reads differently
        -- from a hit, which flashes him red
        love.graphics.setColor(1, 1, 1.4)
    elseif self.flashTime > 0 then
        love.graphics.setColor(1, 0.5, 0.5)
    else
        love.graphics.setColor(1, 1, 1)
    end

    local footX = self.x + self.w / 2
    local footY = self.y + self.h
    local animation = self.animations[self.animationName]
    local originX = ANIMATIONS[self.animationName].originX

    if self.alive or self.deathTimer < DEATH_HURT_TIME then
        animation:draw(footX, footY, self.facing, originX, ORIGIN_Y, SCALE)
    else
        -- He tips over backwards, turning around his feet, and fades a little
        local fall = math.min(1, (self.deathTimer - DEATH_HURT_TIME) / DEATH_FALL_TIME)
        local angle = -self.facing * fall * math.pi / 2
        love.graphics.setColor(1, 1, 1, 1 - fall * 0.3)
        love.graphics.push()
        love.graphics.translate(math.floor(footX), math.floor(footY))
        love.graphics.rotate(angle)
        animation:draw(0, 0, self.facing, originX, ORIGIN_Y, SCALE)
        love.graphics.pop()
    end

    love.graphics.setColor(1, 1, 1)
end

return Boss
