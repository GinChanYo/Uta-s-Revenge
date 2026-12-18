-- Level 2: the bridge.
--
-- An auto-runner across a long bridge over the lake. Uta runs on her own; the
-- player only jumps and swings. Everything dies in one hit, Uta included, and
-- so does touching a satyr: each one has to be cut down or jumped over. The
-- bridge is broken in places, and falling into the lake is a death too.
--
-- A death restarts the level at once (quickRestart), which is what makes it
-- the game's challenge: about forty seconds that have to be run cleanly.
--
-- The art: the level 2 background is one painting, scaled down to cover the
-- screen and left still; the bridge strip is drawn at half size, tiled along
-- every piece of bridge, with splintered planks at the broken ends.

local Level = require("src.level")
local Enemy = require("src.enemy")
local physics = require("src.physics")
local sound = require("src.sound")

local Level2 = {}
Level2.__index = Level2
setmetatable(Level2, { __index = Level })

local L2 = "assets/level_2/"

local RUN_SPEED = 180              -- a multiple of 60, see player.lua
local DECK_Y = 140                 -- the walking surface
local LEVEL_END = 7400
local FINISH_X = 7200
local CAMERA_LOOK_AHEAD = 80       -- keeps Uta at about a quarter of the screen
local HOME_RANGE = 12              -- how far a satyr may move from its spot

-- The bridge strip is 800x200 and drawn at half size. Its deck is at row 171
-- of the full size image.
local BRIDGE_FILE = L2 .. "01_bridge 800x200.png"
local BRIDGE_SCALE = 0.5
local BRIDGE_DECK_ROW = 171
local BRIDGE_TOP = DECK_Y - math.floor(BRIDGE_DECK_ROW * BRIDGE_SCALE)

-- Splinters at a broken end: plank stubs of different lengths, in the deck's
-- own colours, so the cut does not look like a clean slice
local SPLINTERS = {
    { row = 0, length = 4 }, { row = 1, length = 2 }, { row = 2, length = 5 },
    { row = 3, length = 3 }, { row = 4, length = 1 },
}
local SPLINTER_LIGHT = { 0.33, 0.30, 0.27 }
local SPLINTER_DARK = { 0.17, 0.15, 0.14 }

-- The course, in the order she meets it. Gaps are { start, width }: a running
-- jump at this speed covers 126 px, and her body hangs 14 px over the edge
-- she jumps from, so 60 to 80 px gaps leave room without being free.
-- Satyrs stand on the bridge at these x positions. Difficulty builds up: lone
-- gaps and lone satyrs first, then pairs, a satyr between two gaps, a double
-- gap with a short plank between, and the two mixed together at the end.
local GAPS = {
    { 900, 60 }, { 1500, 70 }, { 2100, 60 }, { 2500, 70 }, { 3200, 80 },
    { 3700, 60 }, { 3950, 60 }, { 4700, 80 }, { 5300, 70 }, { 5560, 70 },
    { 6100, 80 }, { 6500, 60 },
}
local SATYRS = {
    1200, 1800, 2300, 2850, 2950, 3450, 4100, 4400, 4500, 4950,
    5450, 5800, 5900, 6300, 6700, 6800,
}

-- Loaded once and shared, a quick restart builds the level again but not these
local background, bridge, bridgeQuad
local function loadArt()
    if background then
        return
    end

    -- The painting is scaled far down; mipmaps keep it from shimmering
    background = love.graphics.newImage(L2 .. "background.png", { mipmaps = true })
    background:setFilter("linear", "linear")
    background:setMipmapFilter("linear")

    -- At exactly half size a linear filter averages each 2x2 block, which is
    -- a clean downscale; the drawing position is still whole pixels
    bridge = love.graphics.newImage(BRIDGE_FILE)
    bridge:setFilter("linear", "linear")
    bridge:setWrap("repeat", "clamp")
    bridgeQuad = love.graphics.newQuad(0, 0, 1, 1, bridge:getWidth(), bridge:getHeight())
end

function Level2.new(player, dialogue, attempt)
    local self = Level.new(player)
    setmetatable(self, Level2)

    loadArt()

    self.dialogue = dialogue
    self.quickRestart = true
    -- Shorter stops here. The level is forty seconds of unbroken momentum,
    -- and a full length freeze on every satyr she cuts down would be fighting
    -- the one thing the runner is made of.
    self.hitStopScale = 0.75
    self.maxJumpers = 0            -- satyrs stand their ground on the bridge

    self.width = LEVEL_END
    self.pitY = 200                -- below the screen is the lake
    self:setLimits(0, LEVEL_END)
    self.camera.lookAhead = CAMERA_LOOK_AHEAD

    player.autoRun = true
    player.autoRunSpeed = RUN_SPEED
    player.oneHitDeath = true
    player.x = 40
    player.y = DECK_Y - player.h
    -- No single footsteps here: she never stops running, so the planks are
    -- one loop under the whole level instead
    player.footstep = nil
    self.camera:jumpTo(physics.centerX(player), 90)

    self:buildBridge()
    self:buildSatyrs()

    -- The same track across every attempt: playMusic leaves a track that is
    -- already running alone, so a quick restart does not start it again
    sound:playMusic("level_2_background_music", { fade = 0.6 })

    -- The opening line only on the first attempt; a retry goes straight in
    if (attempt or 1) == 1 then
        self:say("More of them? No time to fight them all. Run!", true)
    end
    self:addTrigger(FINISH_X - 250, function(level)
        level:say("Shogun... I'm coming for you.", false)
    end)
    self.finishX = FINISH_X

    return self
end

-- The bridge pieces between the gaps
function Level2:buildBridge()
    self.pieces = {}
    local x = 0
    for _, gap in ipairs(GAPS) do
        table.insert(self.pieces, { x = x, w = gap[1] - x })
        x = gap[1] + gap[2]
    end
    table.insert(self.pieces, { x = x, w = LEVEL_END - x })

    for _, piece in ipairs(self.pieces) do
        self:addFloor(piece.x, DECK_Y, piece.w)
    end
end

-- Which piece of bridge a point is on
function Level2:pieceAt(x)
    for _, piece in ipairs(self.pieces) do
        if x >= piece.x and x < piece.x + piece.w then
            return piece
        end
    end
    return nil
end

function Level2:buildSatyrs()
    for _, x in ipairs(SATYRS) do
        local piece = self:pieceAt(x)
        local enemy = Enemy.new(x, DECK_Y - 20, piece.x, piece.x + piece.w)
        enemy.oneHitDeath = true
        enemy.facing = -1
        enemy:alert()
        -- Kept close to where it was placed: a satyr that ran to meet her
        -- could park itself right where she lands after a gap, which no
        -- player could avoid. It still turns and swings, it just holds its
        -- spot, so every satyr is where the course says it is.
        enemy.homeLeft = math.max(piece.x + 2, x - HOME_RANGE)
        enemy.homeRight = math.min(piece.x + piece.w - 2, x + enemy.w + HOME_RANGE)
        self:addEnemy(enemy)
    end
end

-- Falling into the lake ends the run where she is, instead of the usual
-- return to the last safe spot
function Level2:handleFalling()
    local player = self.player
    if player.alive and physics.hasFallen(player, self) then
        sound:play("character_fall")
        player:die()
    end
end

-- Touching a satyr kills her: in the runner every hit is lethal, and a
-- satyr's body counts as one
function Level2:checkContact()
    local player = self.player
    if not player.alive then
        return
    end
    for _, enemy in ipairs(self.enemies) do
        if enemy.alive and physics.boxesOverlap(player.x, player.y, player.w, player.h,
                enemy.x, enemy.y, enemy.w, enemy.h) then
            player:takeDamage(1, physics.centerX(enemy))
            self.camera:shake(2, 0.2)
            return
        end
    end
end

function Level2:update(dt)
    local stopped = self:isHitStopped()
    Level.update(self, dt)

    if stopped then
        -- Her feet are not on the planks while the world is held
        sound:pauseLoop("run_on_wood")
        return
    end

    for _, enemy in ipairs(self.enemies) do
        if enemy.x < enemy.homeLeft then
            enemy.x = enemy.homeLeft
        elseif enemy.x + enemy.w > enemy.homeRight then
            enemy.x = enemy.homeRight - enemy.w
        end
    end

    self:checkContact()

    -- Her feet on the planks, held still while she is in the air and while
    -- the run is over, so the loop picks up where it left off
    if self.state == "playing" and self.player.alive and self.player.onGround then
        sound:startLoop("run_on_wood")
    else
        sound:pauseLoop("run_on_wood")
    end
end

-- The painting, scaled to cover the screen and kept still
function Level2:drawBackground()
    local screenWidth, screenHeight = self.camera.viewWidth, self.camera.viewHeight
    local scale = math.max(screenWidth / background:getWidth(), screenHeight / background:getHeight())
    local x = math.floor((screenWidth - background:getWidth() * scale) / 2)
    local y = math.floor((screenHeight - background:getHeight() * scale) / 2)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(background, x, y, 0, scale, scale)
end

-- One piece of bridge: the strip tiled along it, sampled at world x so the
-- pieces line up as if cut from one bridge, and splinters at broken ends
function Level2:drawPiece(piece)
    local sheetWidth, sheetHeight = bridge:getWidth(), bridge:getHeight()
    bridgeQuad:setViewport(piece.x / BRIDGE_SCALE, 0, piece.w / BRIDGE_SCALE, sheetHeight,
        sheetWidth, sheetHeight)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(bridge, bridgeQuad, piece.x, BRIDGE_TOP, 0, BRIDGE_SCALE, BRIDGE_SCALE)

    -- No splinters at the very start and end of the level
    if piece.x > 0 then
        self:drawSplinters(piece.x, -1)
    end
    if piece.x + piece.w < LEVEL_END then
        self:drawSplinters(piece.x + piece.w, 1)
    end
end

-- Plank stubs sticking out past a broken end. side is 1 for a right hand end.
function Level2:drawSplinters(edgeX, side)
    for i, splinter in ipairs(SPLINTERS) do
        love.graphics.setColor(i % 2 == 0 and SPLINTER_DARK or SPLINTER_LIGHT)
        local x = side > 0 and edgeX or (edgeX - splinter.length)
        love.graphics.rectangle("fill", x, DECK_Y + splinter.row, splinter.length, 1)
    end
end

function Level2:draw()
    self:drawBackground()

    self.camera:apply()
    local left = self.camera.x - 8
    local right = self.camera.x + self.camera.viewWidth + 8
    for _, piece in ipairs(self.pieces) do
        if piece.x < right and piece.x + piece.w > left then
            self:drawPiece(piece)
        end
    end
    love.graphics.setColor(1, 1, 1)
    self.camera:clear()

    self:drawEntities()
end

return Level2
