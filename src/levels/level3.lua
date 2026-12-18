-- Level 3: the shogun.
--
-- The last level is one duel on one screen's worth of snow, in five steps:
--   1. Uta walks in from the left and stops a couple of paces from the
--      shogun, who is standing with his back to her. The player has no
--      control; she walks in on the auto run the runner level uses.
--   2. The conversation. Ten pausing lines, alternating between the two, each
--      with the speaker's name on the dialogue box.
--   3. On her last line he turns round and draws at once: the fight opens
--      with his quick draw, and the player gets control back in the middle of
--      its wind up. Standing still there costs her a health point, so the
--      first thing the duel teaches is that his swing has to be read.
--   4. The fight. He taunts her as his health falls, in lines that do not
--      stop the game.
--   5. He tips over, she says her piece, the epilogue runs and the level ends.
--      In story mode that finishes the game and rolls the credits.
--
-- If she dies with half of him or less left standing, she gets back up once:
-- she lies there, pale motes gather around her, her family tells her to stand,
-- her death animation runs backwards into a rise, and she comes back with a
-- health bar seven tenths longer than her own and a combo meter that fills on
-- a three second clock instead of from landed hits. The shogun has two lines
-- about it and the duel goes on. It happens once per attempt, and only from
-- that halfway point, so it is a reward for having fought him down rather than
-- a free extra life.
--
-- If she dies before that, or a second time, he gets the last word, said
-- straight away so the line is read while the death plays out, before the
-- death menu comes up.
--
-- A retry skips the walk in and the conversation and opens on the duel, the
-- way the runner skips its opening line: the fight is the part being retried,
-- and ten lines in front of it would be read once and then suffered through.
--
-- The art: the snowbound temple background is one painting, scaled to cover
-- the screen and left still, the way level 2's is. The ground strip is drawn
-- at its own size and tiled along the arena; its snow surface is row 160 of
-- the image, and the pine trees above that row stand behind the duel.
--
-- The snow line is 20 px higher here than in the other levels. The dialogue
-- box takes the bottom 50 px of the screen, and at the usual height the two
-- of them stood behind it for the whole conversation, which is the one scene
-- in the game where watching them matters. At 130 they stand clear of it. The
-- strip runs out 10 px above the bottom of the screen, so the near black its
-- own lowest rows fade to is carried on underneath it.

local Level = require("src.level")
local Boss = require("src.boss")
local physics = require("src.physics")
local sound = require("src.sound")

local Level3 = {}
Level3.__index = Level3
setmetatable(Level3, { __index = Level })

local L3 = "assets/level_3/"

-- The arena. It is wider than the screen, so backing away from the shogun
-- moves the camera a little and the duel does not feel boxed in, but it is
-- narrow enough that he can never be run away from for long.
local GROUND_Y = 130
local ARENA_LEFT = 180
local ARENA_RIGHT = 580

local SHOGUN_X = 400
local UTA_START_X = 190
-- Where she stops: her 14 px body ends 38 px short of him, which is inside
-- the 44 px reach of his draw. Standing still through the opening swing is a
-- hit, so the fight starts by asking the player to move.
local UTA_STOP_X = 348
local WALK_IN_SPEED = 60       -- a walk, not her 120 px/s run

-- The ground strip is 800x200 and drawn at its own size. Its snow surface is
-- row 160, and the pines above it reach up to row 56.
local GROUND_FILE = L3 .. "01_ground_pines.png"
local GROUND_SURFACE_ROW = 160
local GROUND_TOP = GROUND_Y - GROUND_SURFACE_ROW
-- What the strip's own lowest rows fade to, measured from the image
local DEEP_SNOW = { 0.035, 0.07, 0.075 }

-- Snow drifting past, drawn in front of the background and behind everyone.
-- The duel is the only thing happening on screen, so a little movement keeps
-- the scene from looking like a still image.
local SNOWFLAKES = 40
local SNOW_FALL_SPEED = 14
local SNOW_DRIFT_SPEED = 9

local SHAKE_ON_TURN = 2

-- How much one landed hit fills the combo meter here. The usual 0.2 (five
-- hits) made the combo the whole fight: it goes through his guard, so with
-- the meter back every five hits there was never a reason to do anything
-- else. At 0.09 it takes eleven hits, which is two of his openings' worth.
local COMBO_PER_HIT = 0.09

-- The lines, in order. Each one stops the game until it has been read.
local CONVERSATION = {
    { "Shigeshige", "So... You've finally come." },
    { "Uta", "You bastard! Why? Why did you do this?" },
    { "Shigeshige", "This had to be done. Your family bit off more than it could chew." },
    { "Shigeshige", "Your clan was becoming a threat to the shogunate. Your kind brings nothing but destruction." },
    { "Uta", "What are you talking about? Us? A threat? We've done more for this country than any of your ancestors ever did!" },
    { "Shigeshige", "Exactly. The people had lost all respect for the shogunate. They had forgotten what fear is." },
    { "Shigeshige", "No matter. When I am done with you, this land will remember who its god is." },
    { "Shigeshige", "I am the almighty shogun Shigeshige! And I have never known defeat." },
    { "Uta", "Then let me teach you something new..." },
}

-- What he says as his health falls, in the order he runs out of it. These do
-- not stop the game: the fight carries on while the box types them out.
local TAUNTS = {
    { 0.75, "That's all you've got?" },
    { 0.5, "You fight like your father did. He begged, too." },
    { 0.25, "Impossible... A child of a dead clan!" },
}

local DEFEAT_LINE = "You were nothing special after all. Such a disappointment."

-- Getting back up. It is offered from this much of him left or less.
local REVIVE_AT = 0.5
-- Her 5 points become 8: seven tenths more, rounded down to a whole point.
local REVIVE_MAX_HP = 8
local REVIVE_COMBO_TIME = 3.0      -- seconds to refill the meter afterwards
-- Granted when control comes back, not when she stands: see Player:revive
local REVIVE_MERCY = 1.0           -- seconds she cannot be hit afterwards
local DOWN_TIME = 1.2              -- lying there before the motes gather
local GATHER_TIME = 1.0            -- the motes, before her first line
local RISE_TIME = 0.9              -- the death animation, played backwards
local SPIRIT_INTERVAL = 0.12       -- how often a new handful of motes appears
-- He gives ground while it happens. It reads as a duellist backing warily out
-- of something he does not understand, and it is also the only way to see her:
-- she goes down at his feet, and he is half again her size, so standing where
-- he killed her he covers the whole thing.
local STEP_BACK = 34
local STEP_BACK_SPEED = 26

local REVIVE_WAKING = {
    { "Uta", "What is this feeling?" },
    { "???", "Stand up, sweetheart. It's not over yet..." },
}
local REVIVE_RISEN = {
    { "Shigeshige", "I see. That's why I hate your clan. This ancient magic of yours makes me sick." },
    { "Shigeshige", "I must end this quickly." },
    { "Uta", "You can try, but you will never succeed!" },
}

-- Her last words and the epilogue, after he goes down
local VICTORY = {
    "This is for my family. Finally, this country will breathe freely.",
    "...The snow will cover all of this by morning.",
    "Time to go home. Even if there is nothing left to go back to.",
}

-- Loaded once and shared, a restart builds the level again but not these
local background, ground, groundQuad
local function loadArt()
    if background then
        return
    end

    -- The painting is scaled far down; mipmaps keep it from shimmering
    background = love.graphics.newImage(L3 .. "background.png", { mipmaps = true })
    background:setFilter("linear", "linear")
    background:setMipmapFilter("linear")

    ground = love.graphics.newImage(GROUND_FILE)
    ground:setWrap("repeat", "clamp")
    groundQuad = love.graphics.newQuad(0, 0, 1, 1, ground:getWidth(), ground:getHeight())
end

function Level3.new(player, dialogue, attempt)
    local self = Level.new(player)
    setmetatable(self, Level3)

    loadArt()

    self.dialogue = dialogue
    self.width = ARENA_RIGHT
    self.pitY = 240                -- the arena is flat, nothing to fall into
    self:setLimits(ARENA_LEFT, ARENA_RIGHT)
    self:addFloor(ARENA_LEFT - 40, GROUND_Y, ARENA_RIGHT - ARENA_LEFT + 80)

    -- In the duel the combo meter fills from landed hits rather than over
    -- time, so pressing him is what earns the move that goes through his
    -- guard. A swing he turns away is not a landed hit and fills nothing.
    player.comboChargeMode = "hits"
    player.comboChargePerHit = COMBO_PER_HIT

    self.firstAttempt = (attempt or 1) == 1

    -- She walks in on the auto run, with the keyboard taken away from her.
    -- On a retry she is already standing where the conversation left her.
    player.y = GROUND_Y - player.h
    player.footstep = "walk_on_grass"
    if self.firstAttempt then
        -- The wind runs under the walk in and the whole conversation, and
        -- hands over to the fight theme on the frame he draws
        sound:playMusic("wind_before_shogun_bossfight", { fade = 1.5 })
        player.x = UTA_START_X
        player.autoRun = true
        player.autoRunSpeed = WALK_IN_SPEED
        self.controlLocked = true
    else
        player.x = UTA_STOP_X
    end
    self.safeX = player.x
    self.safeY = player.y

    -- He is already here, with his back to her, so he is drawn and stands on
    -- the ground from the first frame. His bar stays hidden until he draws.
    self.boss = Boss.new(SHOGUN_X, GROUND_Y - 48)
    self.boss.facing = 1           -- away from her: she comes from the left
    self.hideBossBar = true

    self.camera.restY = 0
    self.camera:jumpTo(physics.centerX(player) + 60, 0)

    self.snow = {}
    for index = 1, SNOWFLAKES do
        self.snow[index] = {
            x = math.random(0, ARENA_RIGHT),
            y = math.random(0, self.camera.viewHeight),
            speed = 0.6 + math.random() * 0.8,
        }
    end

    -- entering / talking / fight / down / waking / rising / risen /
    -- falling / epilogue / over
    self.phase = "entering"
    self.reviveUsed = false
    self.phaseTimer = 0
    self.spiritTimer = 0
    self.taunt = 1
    self.defeatSaid = false

    -- A retry opens on his draw, with the camera already on the duel
    if not self.firstAttempt then
        self.camera:jumpTo(physics.centerX(player) + 30, 0)
        self:startFight()
    end

    return self
end

function Level3:talking()
    return self.dialogue and self.dialogue:isActive()
end

-- Step 3: he turns round and draws in the same moment. think() leaves a
-- strike alone once it has started, so the opening swing always plays out.
function Level3:startFight()
    self.controlLocked = false
    self.hideBossBar = false
    self.camera:shake(SHAKE_ON_TURN, 0.3)
    -- A retry opens here, so this is where the fight theme starts either way
    sound:playMusic("boss_fight", { fade = 1.2 })

    self.boss.facing = -1
    self.boss:alert()
    self.boss:setBehaviour("strike")
    self.phase = "fight"
end

-- The taunts, one for each threshold his health drops past
function Level3:updateTaunts()
    local next = TAUNTS[self.taunt]
    if next and self.boss:healthFraction() <= next[1] then
        self.taunt = self.taunt + 1
        self:say(next[2], false, "Shigeshige")
    end
end

function Level3:updatePhase(dt)
    local phase = self.phase

    if phase == "entering" then
        if self.player.x >= UTA_STOP_X then
            self.player.autoRun = false
            self.player.x = UTA_STOP_X
            self.player.vx = 0
            for _, line in ipairs(CONVERSATION) do
                self:say(line[2], true, line[1])
            end
            self.phase = "talking"
        end

    elseif phase == "talking" then
        if not self:talking() then
            self:startFight()
        end

    elseif phase == "fight" then
        self:updateTaunts()
        if not self.boss.alive then
            -- The player watches him go down
            self.controlLocked = true
            self.dialogue:clear()
            self.phase = "falling"
        elseif not self.player.alive and self:canRevive() then
            self:startRevival()
        end

    elseif phase == "down" then
        -- She lies there, and then the motes start to gather
        self.phaseTimer = self.phaseTimer - dt
        if self.phaseTimer <= 0 then
            for _, line in ipairs(REVIVE_WAKING) do
                self:say(line[2], true, line[1])
            end
            self.phase = "waking"
        end

    elseif phase == "waking" then
        if not self:talking() then
            self.phaseTimer = RISE_TIME
            self.phase = "rising"
        end

    elseif phase == "rising" then
        self.phaseTimer = self.phaseTimer - dt
        if self.phaseTimer <= 0 then
            self:finishRevival()
        end

    elseif phase == "risen" then
        if not self:talking() then
            self.controlLocked = false
            self.boss.awake = true
            -- Now that the world is moving again, so that it runs out
            self.player.invulnTime = REVIVE_MERCY
            self.phase = "fight"
        end

    elseif phase == "falling" then
        if self.boss:deathFinished() then
            for _, line in ipairs(VICTORY) do
                self:say(line, true, "Uta")
            end
            self.phase = "epilogue"
        end

    elseif phase == "epilogue" then
        if not self:talking() then
            self.state = "won"
            self.phase = "over"
        end
    end

    -- He gets the last word when she loses for good, typed out during her
    -- death. Going down the first time past the halfway point is not losing.
    if not self.player.alive and not self.defeatSaid and self.phase ~= "over"
            and not self:reviving() then
        self.defeatSaid = true
        self.dialogue:clear()
        self:say(DEFEAT_LINE, false, "Shigeshige")
    end
end

-- True while she is down and on her way back up, which is not a loss
function Level3:reviving()
    local phase = self.phase
    return phase == "down" or phase == "waking" or phase == "rising"
        or phase == "risen"
end

-- She gets back up once per attempt, and only once he is half beaten
function Level3:canRevive()
    return not self.reviveUsed and self.boss.alive
        and self.boss:healthFraction() <= REVIVE_AT
end

function Level3:startRevival()
    self.reviveUsed = true
    self.controlLocked = true
    self.dialogue:clear()

    -- The chime runs under the whole thing: the motes gathering, her family's
    -- line and the rise
    sound:play("resurrection")

    -- He steps back out of it and waits: this is not his moment
    local boss = self.boss
    boss.awake = false
    boss.behaviour = "idle"
    boss.attackTimer = 0
    boss.vx = 0
    local away = physics.centerX(boss) < physics.centerX(self.player) and -1 or 1
    boss.facing = -away
    self.bossStepTarget = math.max(ARENA_LEFT + 10,
        math.min(ARENA_RIGHT - 10 - boss.w, boss.x + away * STEP_BACK))

    self.phaseTimer = DOWN_TIME + GATHER_TIME
    self.phase = "down"
end

-- On her feet, with a longer bar and a meter on a clock
function Level3:finishRevival()
    local player = self.player
    player:revive(REVIVE_MAX_HP)
    player.comboChargeMode = "time"
    player.comboChargeTime = REVIVE_COMBO_TIME
    player.comboCharge = 0
    player.facing = physics.centerX(self.boss) < physics.centerX(player) and -1 or 1

    self.camera:shake(2, 0.3)
    for _ = 1, 4 do
        self.particles:spirit(physics.centerX(player), physics.centerY(player), 12)
    end

    for _, line in ipairs(REVIVE_RISEN) do
        self:say(line[2], true, line[1])
    end
    self.phase = "risen"
end

-- He walks backwards out of it while she is down, then holds his ground
function Level3:updateStepBack(dt)
    if not self.bossStepTarget or not self:reviving() then
        return
    end

    local boss = self.boss
    local left = self.bossStepTarget - boss.x
    if math.abs(left) <= 1 then
        boss.x = self.bossStepTarget
        self.bossStepTarget = nil
        return
    end

    local step = STEP_BACK_SPEED * dt
    boss.x = boss.x + (left > 0 and math.min(step, left) or math.max(-step, left))
end

-- The motes, while she is down and while she rises
function Level3:updateSpirit(dt)
    if self.phase ~= "down" and self.phase ~= "waking" and self.phase ~= "rising" then
        return
    end

    -- Nothing in the first moment: the death plays out before anything odd
    -- starts happening
    if self.phase == "down" and self.phaseTimer > GATHER_TIME then
        return
    end

    self.spiritTimer = self.spiritTimer - dt
    if self.spiritTimer <= 0 then
        self.spiritTimer = SPIRIT_INTERVAL
        local player = self.player
        self.particles:spirit(physics.centerX(player), player.y + player.h - 4, 11)
    end
end

-- Her death animation, played backwards, so she rises instead of falling
function Level3:drawRise()
    local animation = self.player.animations.dead
    if animation then
        animation:setProgress(self.phaseTimer / RISE_TIME)
    end
end

function Level3:updateSnow(dt)
    local height = self.camera.viewHeight
    for _, flake in ipairs(self.snow) do
        flake.y = flake.y + SNOW_FALL_SPEED * flake.speed * dt
        flake.x = flake.x - SNOW_DRIFT_SPEED * flake.speed * dt
        if flake.y > height then
            flake.y = flake.y - height
            flake.x = math.random(ARENA_LEFT - 40, ARENA_RIGHT + 40)
        end
    end
end

function Level3:update(dt)
    -- A hit stop holds the whole frame, the two of them included: unlike a
    -- pausing line, which they breathe through, this one is supposed to be a
    -- held still picture of the blow
    local stopped = self:isHitStopped()
    Level.update(self, dt)

    if stopped then
        return
    end

    -- A pausing line stops Level.update before anyone is updated, which left
    -- the two of them frozen mid frame for the whole conversation, Uta stuck
    -- in the stride she walked in on. Their animations are kept running here:
    -- nothing moves, but they breathe while they talk.
    if self.dialogue and self.dialogue:isPausing() then
        self.player:updateAnimation(dt)
        self.boss:updateAnimation(dt)
        -- The motes have to keep moving through the lines they are there for
        self.particles:update(dt)
    end

    self:updateSpirit(dt)
    self:updateStepBack(dt)

    -- The snow keeps drifting even while a pausing line is up, so the scene
    -- never freezes completely during the conversation
    self:updateSnow(dt)
    self:updatePhase(dt)

    -- After the phase machine, so the frame it picks is the one drawn
    if self.phase == "rising" then
        self:drawRise()
    end
end

-- While she is getting back up the level is not lost, whatever the base class
-- would make of a Uta with no health left
function Level3:checkState()
    if self.state == "playing" and not self.player.alive
            and (self:reviving() or self:canRevive()) then
        return
    end
    Level.checkState(self)
end

-- The painting, scaled to cover the screen and kept still
function Level3:drawBackground()
    local screenWidth, screenHeight = self.camera.viewWidth, self.camera.viewHeight
    local scale = math.max(screenWidth / background:getWidth(),
        screenHeight / background:getHeight())
    local x = math.floor((screenWidth - background:getWidth() * scale) / 2)
    local y = math.floor((screenHeight - background:getHeight() * scale) / 2)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(background, x, y, 0, scale, scale)
end

-- Flakes are kept in world coordinates and drawn inside the camera, so they
-- sit in the scene rather than on the screen
function Level3:drawSnow()
    love.graphics.setColor(1, 1, 1, 0.5)
    for _, flake in ipairs(self.snow) do
        love.graphics.rectangle("fill", math.floor(flake.x), math.floor(flake.y), 1, 1)
    end
    love.graphics.setColor(1, 1, 1)
end

function Level3:draw()
    self:drawBackground()

    self.camera:apply()
    self:drawSnow()

    -- The strip tiled along the arena, sampled at world x so the pieces line
    -- up as if cut from one stretch of ground
    local left = ARENA_LEFT - 40
    local width = ARENA_RIGHT - ARENA_LEFT + 80
    groundQuad:setViewport(left, 0, width, ground:getHeight(),
        ground:getWidth(), ground:getHeight())
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(ground, groundQuad, left, GROUND_TOP)

    -- Under the strip, on down past the bottom of the screen
    local stripBottom = GROUND_TOP + ground:getHeight()
    love.graphics.setColor(DEEP_SNOW)
    love.graphics.rectangle("fill", left, stripBottom, width,
        self.camera.y + self.camera.viewHeight - stripBottom + 2)

    self.camera:clear()

    self:drawEntities()
end

return Level3
