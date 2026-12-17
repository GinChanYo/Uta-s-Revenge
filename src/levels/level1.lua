-- Level 1: the road home.
--
-- Three parts, in this order:
--   1. A parkour stretch the player controls: a plain jump, a gap that ends in
--      a ledge grab, a gap that needs a wall hold on the way across, and a
--      climb up a shaft between two walls, which leads onto the arena.
--   2. A scripted moment on the arena: control is taken away, the satyrs walk
--      in on patrol and then notice her.
--   3. The fight: three waves (2, 3, 5) entering from both sides, with the
--      walkable area clamped to the arena until the last one is dead.
--
-- Coordinates are canvas pixels. The screen is 320x180, so the level is about
-- 4.5 screens wide and everything fits in one screen of height.

local Level = require("src.level")
local Enemy = require("src.enemy")

local Level1 = {}
Level1.__index = Level1
setmetatable(Level1, { __index = Level })

-- Heights of the floors, from the start to the arena
local GROUND_Y = 150
local LEDGE_Y = 118
local PILLAR_TOP_Y = 96
local ARENA_Y = 56

local ARENA_LEFT = 1048
local ARENA_RIGHT = 1400

local WAVE_PAUSE = 1.5

function Level1.new(player, dialogue)
    -- Start from a plain level and then fill it in
    local self = Level.new(player)
    setmetatable(self, Level1)

    -- The script says its first line straight away, so the box has to exist
    -- before the level is built
    self.dialogue = dialogue

    self.width = 1400
    self.pitY = 200              -- below the screen counts as fallen
    self.camera.restY = 0
    self:setLimits(0, 1400)

    player.x = 40
    player.y = GROUND_Y - player.h
    self.safeX = player.x
    self.safeY = player.y

    self:buildGeometry()
    self:buildScript()

    self.wave = 0
    self.wavePauseTimer = 0
    self.fightStarted = false

    return self
end

function Level1:buildGeometry()
    -- 1. Starting stretch
    self:addFloor(0, GROUND_Y, 300)

    -- 2. A plain jump over a small gap. A running jump covers 41 px, so the
    --    gaps are 30 to 32 px: clearly jumpable without being free.
    self:addFloor(330, GROUND_Y, 238)

    -- 3. A gap that lands just too high, so she catches the edge instead
    self:addFloor(600, LEDGE_Y, 200)   -- the gap is 32 px, the floor 32 px higher

    -- 4. A gap too wide to clear: she grabs the pillar on the way across,
    --    pushes off it and lands on top of it
    self.walls = {
        { x = 844, y = PILLAR_TOP_Y, w = 6, h = GROUND_Y - PILLAR_TOP_Y },
    }
    self:addFloor(844, PILLAR_TOP_Y, 26)
    self:addFloor(902, PILLAR_TOP_Y, 98)

    -- 5. The shaft: two facing walls to climb up onto the arena
    table.insert(self.walls, { x = 1000, y = ARENA_Y, w = 6, h = PILLAR_TOP_Y - ARENA_Y + 10 })
    table.insert(self.walls, { x = 1042, y = ARENA_Y, w = 6, h = PILLAR_TOP_Y - ARENA_Y + 10 })

    -- 6. The arena
    self:addFloor(ARENA_LEFT, ARENA_Y, ARENA_RIGHT - ARENA_LEFT)
end

function Level1:buildScript()
    -- The opening line stops everything: it is the first thing the player sees
    self:say("My family... My home... That damn shogun, it's all his fault. I won't forget it...", true)

    -- Reaching the arena starts the ambush
    self:addTrigger(ARENA_LEFT + 30, function(level)
        level:startAmbush()
    end)

    -- Every wave cleared either sends in the next one or ends the fight
    self.onAllEnemiesDead = function(level)
        if level.wave < 3 then
            level.wavePauseTimer = WAVE_PAUSE
        else
            level:say("That was quite a workout.", false)
            level:setLimits(0, level.width)
            level.finishX = ARENA_RIGHT - 20
        end
    end
end

-- Control is taken away while the satyrs walk in and notice her
function Level1:startAmbush()
    if self.fightStarted then
        return
    end

    self.fightStarted = true
    self.controlLocked = true
    self:setLimits(ARENA_LEFT, ARENA_RIGHT)
    self:spawnWave(1)
    self:say("What the hell are those things? Gross. But they would be a good punching bag for sure.", true)

    -- They patrol for a moment before they see her
    self.ambushTimer = 1.6
end

-- Waves come from both sides, so the player cannot hold one corner
function Level1:spawnWave(number)
    self.wave = number

    local spawns
    if number == 1 then
        spawns = { ARENA_LEFT + 40, ARENA_RIGHT - 40 }
    elseif number == 2 then
        spawns = { ARENA_LEFT + 30, ARENA_RIGHT - 30, ARENA_RIGHT - 80 }
    else
        spawns = {
            ARENA_LEFT + 20, ARENA_LEFT + 70,
            ARENA_RIGHT - 20, ARENA_RIGHT - 70,
            ARENA_RIGHT - 120,
        }
    end

    for _, spawnX in ipairs(spawns) do
        local enemy = Enemy.new(spawnX, ARENA_Y - 20, ARENA_LEFT + 10, ARENA_RIGHT - 10)
        if number > 1 then
            -- Later waves run in already angry
            enemy:alert()
        end
        self:addEnemy(enemy)
    end
end

function Level1:update(dt)
    -- The satyrs patrol for a moment, then spot her and the player gets control back
    if self.ambushTimer then
        self.ambushTimer = self.ambushTimer - dt
        if self.ambushTimer <= 0 then
            self.ambushTimer = nil
            self.controlLocked = false
            self:alertAllEnemies()
        end
    end

    -- Pause between waves, long enough to breathe and see where they come from
    if self.wavePauseTimer > 0 then
        self.wavePauseTimer = self.wavePauseTimer - dt
        if self.wavePauseTimer <= 0 then
            self:spawnWave(self.wave + 1)
        end
    end

    Level.update(self, dt)
end

-- Greybox drawing. The parallax layers are added in the asset step.
function Level1:draw()
    love.graphics.clear(0.55, 0.72, 0.78)

    self.camera:apply()

    -- Walls are surfaces to grab, not obstacles, so they are drawn thin
    love.graphics.setColor(0.4, 0.35, 0.45)
    for _, wall in ipairs(self.walls) do
        love.graphics.rectangle("fill", wall.x, wall.y, wall.w, wall.h)
    end

    self.camera:clear()

    Level.draw(self)
end

return Level1
