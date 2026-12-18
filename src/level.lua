-- Base level.
--
-- A level owns the floor pieces, Uta, the enemies and the camera, and it is
-- the only place where they're allowed to affect each other: it resolves the
-- hits, handles falling into a pit, runs the scripted moments and decides when
-- the level is won or lost. The level files in src/levels build on this one by
-- filling in the floors, the spawns and the script.
--
-- Scripted moments are kept deliberately simple: a trigger is "when Uta passes
-- this x, run this function, once". Anything that isn't about her position,
-- such as the last satyr dying, is a named callback instead.
--
-- The level is also the referee for the satyrs' jumps. A satyr asks before it
-- jumps and the level only allows a couple of them in the air at once, so
-- jumping over the group is risky without being an instant death.

local physics = require("src.physics")
local Camera = require("src.camera")
local Particles = require("src.particles")
local Kanji = require("src.kanji")
local sound = require("src.sound")

local Level = {}
Level.__index = Level

-- Hit stop: the world holds still for a moment when something lands, so a
-- blow has weight behind it instead of passing straight through. The lengths
-- are in seconds and are the whole of the tuning.
--
-- A boss going down gets much the longest of them; a satyr dying doesn't,
-- because five of them die in a few seconds on the arena and the screen would
-- stutter its way through the whole fight.
local HIT_STOP = {
    swing = 0.04,       -- a normal swing landing
    combo = 0.07,       -- a combo swing landing
    blocked = 0.05,     -- the shogun turning a swing away
    hurt = 0.08,        -- Uta being hit
    death = 0.18,       -- a boss going down
}

function Level.new(player)
    local self = setmetatable({}, Level)

    self.player = player
    self.enemies = {}
    self.boss = nil

    -- Geometry. Level files overwrite these.
    self.width = 320
    self.floors = {}
    self.leftLimit = 0
    self.rightLimit = 320
    self.pitY = 240            -- below this a body counts as fallen

    self.camera = Camera.new()
    self.camera.restY = 0
    -- How high the camera may rise. 0 keeps the screen's top as the world's
    -- top; a level with something high up (the level 1 arena) lowers it.
    self.cameraTop = 0

    -- Effects live in the level and are drawn in world coordinates
    self.particles = Particles.new()
    -- The kanji flashes are drawn in screen coordinates on top of everything
    self.kanji = Kanji.new()

    -- Set by whoever creates the level. Lines are queued through say().
    self.dialogue = nil
    self.playerWasOnGround = true

    -- Scripted moments: { x = , action = function(level) end }
    self.triggers = {}
    -- Called once, the moment the last enemy dies
    self.onAllEnemiesDead = nil
    self.enemiesWereAlive = false

    -- While this is true Uta ignores the keyboard, for scripted moments
    self.controlLocked = false

    -- How many satyrs may be in the air at the same time, and how long the
    -- group waits between jumps
    self.maxJumpers = 2
    self.jumpGroupCooldown = 0

    -- Counts down while the world is held still after an impact, and a
    -- level's own multiplier for it: the runner turns its stops down,
    -- because that level is forty seconds of unbroken momentum.
    self.hitStopTimer = 0
    self.hitStopScale = 1

    self.state = "playing"     -- playing / won / lost
    self.finishX = nil         -- walking past this x wins the level

    self.safeX = player and player.x or 0   -- last spot she stood on solid ground
    self.safeY = player and player.y or 0

    return self
end

-- Hold the world still for a moment. Stops never add up: a combo lands three
-- times and would otherwise freeze the screen for a fifth of a second, so the
-- longest one asked for wins and the rest are ignored.
function Level:hitStop(kind)
    local seconds = (HIT_STOP[kind] or 0) * self.hitStopScale
    if seconds > self.hitStopTimer then
        self.hitStopTimer = seconds
    end
end

-- Level files ask this before running their own scripts, timers and scenery,
-- which belong to the world and have to hold still with it. A pausing line of
-- dialogue is deliberately not folded in here: level 1's ambush timer is
-- meant to run while its line is being read, and sweeping the two together
-- would change when the satyrs notice her.
function Level:isHitStopped()
    return self.hitStopTimer > 0
end

-- Say a line. A pausing line holds the game still until the player reads it.
-- speaker is the name on the box's tab; without one the box has no tab, which
-- is what the first two levels want, since Uta is the only one talking there.
function Level:say(text, pause, speaker)
    if self.dialogue then
        self.dialogue:say(text, { pause = pause, speaker = speaker })
    else
        print("[" .. (speaker or "Uta") .. "] " .. text)
    end
end

-- Levels 2 and 3 are each set in one big painting behind everything. Loading
-- and drawing it is the same job in both, so it lives here: scaled up until
-- it covers the screen, centred, and left still.
--
-- Mipmaps matter: the paintings are about 1350x768 being squeezed into 320x180,
-- and without them the downscale crawls with shimmer as the camera moves.
function Level.loadPainting(path)
    local image = love.graphics.newImage(path, { mipmaps = true })
    image:setFilter("linear", "linear")
    image:setMipmapFilter("linear")
    return image
end

function Level:drawPainting(image)
    local screenWidth, screenHeight = self.camera.viewWidth, self.camera.viewHeight
    local scale = math.max(screenWidth / image:getWidth(), screenHeight / image:getHeight())
    local x = math.floor((screenWidth - image:getWidth() * scale) / 2)
    local y = math.floor((screenHeight - image:getHeight() * scale) / 2)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(image, x, y, 0, scale, scale)
end

-- Level files call this to add ground. A hole is just a missing piece.
function Level:addFloor(x, y, w)
    table.insert(self.floors, { x = x, y = y, w = w })
end

function Level:addEnemy(enemy)
    table.insert(self.enemies, enemy)
    self.enemiesWereAlive = true
end

function Level:addTrigger(x, action)
    table.insert(self.triggers, { x = x, action = action, done = false })
end

-- Narrow or release the walkable area, used to lock Uta into a fight
function Level:setLimits(left, right)
    self.leftLimit = left
    self.rightLimit = right
    self.camera:setBounds(left, right, self.cameraTop, self.camera.viewHeight)
end

function Level:aliveEnemies()
    local count = 0
    for _, enemy in ipairs(self.enemies) do
        if enemy.alive then
            count = count + 1
        end
    end
    return count
end

-- A satyr asks permission before jumping at Uta
function Level:requestJump(enemy)
    if self.jumpGroupCooldown > 0 then
        return false
    end

    local inTheAir = 0
    for _, other in ipairs(self.enemies) do
        if other.alive and other.jumping then
            inTheAir = inTheAir + 1
        end
    end

    if inTheAir >= self.maxJumpers then
        return false
    end

    self.jumpGroupCooldown = 0.5
    return true
end

function Level:alertAllEnemies()
    for _, enemy in ipairs(self.enemies) do
        enemy:alert()
    end
end

-- Every target Uta's sword can reach
function Level:targets()
    local list = {}
    for _, enemy in ipairs(self.enemies) do
        table.insert(list, enemy)
    end
    if self.boss then
        table.insert(list, self.boss)
    end
    return list
end

-- Uta's sword against everything else
function Level:resolvePlayerHits()
    local player = self.player
    local boxX, boxY, boxW, boxH = player:getAttackBox()
    if not boxX then
        return
    end

    for _, target in ipairs(self:targets()) do
        if target.alive and not player:hasHit(target) then
            local overlap = physics.boxesOverlap(
                boxX, boxY, boxW, boxH,
                target.x, target.y, target.w, target.h
            )
            if overlap then
                player:markHit(target)
                local wasAlive = target.alive
                local wasBoss = target == (self.bossBarTarget or self.boss)
                -- A target may turn the hit away, as the shogun's guard does.
                -- A swing that was blocked isn't a landed hit, so it doesn't
                -- feed the combo meter in the "hits" refill mode.
                local landed = target:takeDamage(
                    player:attackDamage(),
                    physics.centerX(player),
                    player.attackKind
                )
                if landed ~= false then
                    player:onHitLanded()
                    sound:play("sword_cut")
                end
                self.camera:shake(target == self.boss and 2 or 1.2, 0.12)

                if wasBoss and wasAlive and not target.alive then
                    self:hitStop("death")
                elseif landed == false then
                    self:hitStop("blocked")
                else
                    self:hitStop(player.attackKind == "combo" and "combo" or "swing")
                end

                -- Sparks fly away from Uta, blood only when something dies
                local hitX = physics.centerX(target)
                local hitY = physics.centerY(target)
                self.particles:sparks(hitX, hitY, player.facing)
                if wasAlive and not target.alive then
                    self.particles:blood(hitX, hitY, player.facing)
                end

                self:flashKanji(player, target, wasAlive, wasBoss, landed)
            end
        end
    end
end

-- The kanji that marks a hit worth marking, if this was one. A combo gets
-- one flash, not one per swing of it, and a boss going down gets the other.
-- A boss death wins over a combo landing in the same moment, since it's the
-- bigger thing and the combo is often what killed it.
function Level:flashKanji(player, target, wasAlive, wasBoss, landed)
    local x, y = self.camera:toScreen(physics.centerX(target), physics.centerY(target))
    -- Kept inside the screen, so a flash at the edge of the arena is whole
    x = math.max(40, math.min(self.camera.viewWidth - 40, x))
    y = math.max(30, math.min(self.camera.viewHeight - 50, y))

    if wasBoss and wasAlive and not target.alive then
        self.kanji:play("metsu", x, y)
        -- The boom under the flash. It's the shogun's own fall for now, and
        -- it stands in for a deeper one; see PLAN.md.
        sound:play("shogun_death")
        player.comboFlashPending = false
    elseif landed ~= false and player.attackKind == "combo" and player.comboFlashPending then
        player.comboFlashPending = false
        self.kanji:play("zan", x, y)
    end
end

-- Everything else against Uta
function Level:resolveEnemyHits()
    local player = self.player
    if not player.alive then
        return
    end

    for _, attacker in ipairs(self:targets()) do
        if attacker.alive and not attacker.attackDidHit then
            local boxX, boxY, boxW, boxH = attacker:getAttackBox()
            if boxX then
                local overlap = physics.boxesOverlap(
                    boxX, boxY, boxW, boxH,
                    player.x, player.y, player.w, player.h
                )
                if overlap then
                    local hit = player:takeDamage(attacker.damage, physics.centerX(attacker))
                    if hit then
                        attacker.attackDidHit = true
                        self:hitStop("hurt")
                        self.camera:shake(2, 0.15)
                        self.particles:sparks(
                            physics.centerX(player),
                            physics.centerY(player),
                            attacker.facing
                        )
                    end
                end
            end
        end
    end
end

-- Falling into a hole costs one health and puts her back on solid ground
function Level:handleFalling()
    local player = self.player
    if not player.alive then
        return
    end

    -- Remember the last safe spot while she is standing on something
    if player.onGround then
        self.safeX = player.x
        self.safeY = player.y
    end

    if physics.hasFallen(player, self) then
        sound:play("character_fall")
        player.x = self.safeX
        player.y = self.safeY
        player.vx = 0
        player.vy = 0
        player:takeDamage(1)
        self.camera:shake(2, 0.2)
        self.particles:smoke(physics.centerX(player), player.y + player.h)
    end
end

function Level:runTriggers()
    local playerX = physics.centerX(self.player)
    for _, trigger in ipairs(self.triggers) do
        if not trigger.done and playerX >= trigger.x then
            trigger.done = true
            trigger.action(self)
        end
    end
end

function Level:checkState()
    if self.state ~= "playing" then
        return
    end

    if not self.player.alive then
        self.state = "lost"
        return
    end

    -- The moment the last enemy falls
    if self.enemiesWereAlive and self:aliveEnemies() == 0 then
        self.enemiesWereAlive = false
        if self.onAllEnemiesDead then
            self.onAllEnemiesDead(self)
        end
    end

    if self.finishX and self.player.x >= self.finishX then
        self.state = "won"
    end
end

function Level:update(dt)
    local player = self.player

    -- A pausing line freezes the world, but the box itself keeps typing
    if self.dialogue then
        self.dialogue:update(dt)
        if self.dialogue:isPausing() then
            return
        end
    end

    -- Nobody moves during a hit stop, but the impact keeps ringing: the
    -- shake is the blow being felt and freezing it would spend it on a still
    -- frame, and sparks hanging in the air are the point of the thing.
    if self.hitStopTimer > 0 then
        self.hitStopTimer = self.hitStopTimer - dt
        self.particles:update(dt)
        self.kanji:update(dt)
        self.camera:update(dt)
        return
    end

    if self.jumpGroupCooldown > 0 then
        self.jumpGroupCooldown = self.jumpGroupCooldown - dt
    end

    -- Scripted moments take the keyboard away from her
    player.inputEnabled = not self.controlLocked
    player:update(dt, self)

    for _, enemy in ipairs(self.enemies) do
        enemy:update(dt, self, player)
    end
    if self.boss then
        self.boss:update(dt, self, player)
    end

    -- Dust and a footfall when she lands after a jump or a drop
    if player.onGround and not self.playerWasOnGround then
        self.particles:dust(physics.centerX(player), player.y + player.h)
        sound:playRandom({ "land_1", "land_2", "land_3" })
    end
    self.playerWasOnGround = player.onGround

    self:resolvePlayerHits()
    self:resolveEnemyHits()
    self:handleFalling()
    self:runTriggers()
    self:checkState()

    self.particles:update(dt)
    self.kanji:update(dt)

    self.camera:follow(player)
    self.camera:update(dt)
end

-- A level that has no art yet is drawn as plain blocks. Level files with
-- art draw their own background and ground, then call drawEntities.
function Level:draw()
    self.camera:apply()
    love.graphics.setColor(0.25, 0.22, 0.2)
    for _, floor in ipairs(self.floors) do
        love.graphics.rectangle("fill", floor.x, floor.y, floor.w, 40)
    end
    self.camera:clear()

    self:drawEntities()
end

-- Everyone in the level and the particles, in world coordinates
function Level:drawEntities()
    self.camera:apply()

    for _, enemy in ipairs(self.enemies) do
        enemy:draw()
    end
    if self.boss then
        self.boss:draw()
    end
    self.player:draw()
    self.particles:draw()

    love.graphics.setColor(1, 1, 1)
    self.camera:clear()

    -- On top of the scene and under the HUD, in screen coordinates
    self.kanji:draw()
end

return Level
