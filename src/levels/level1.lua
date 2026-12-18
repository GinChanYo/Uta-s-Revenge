-- Level 1: the road home.
--
-- Four parts, in this order:
--   1. A parkour stretch the player controls: a plain jump, a gap that ends in
--      a ledge grab, a gap that needs a wall hold on the way across, and a
--      climb up a shaft between two walls, which leads onto the arena.
--   2. A scripted moment on the arena: control is taken away, the satyrs walk
--      in on patrol and then notice her.
--   3. The fight: three waves (2, 3, 5) entering from both sides, with the
--      walkable area clamped to the arena until the last one is dead.
--   4. The finale: a line of relief, then a big satyr drops from the sky,
--      twice the size of the others and Uta, with its own health bar. Once
--      it is dead the arena opens and the level can be finished.
--
-- Coordinates are canvas pixels. The screen is 320x180, so the level is about
-- 5 screens wide.
--
-- The art: the level 1 parallax pack behind everything, without its own
-- ground and grass strips, because the ground here is the level's floors.
-- Every floor is drawn as a column of earth down to the bottom of the screen,
-- topped with the pack's grass edge, so the gaps between them read as drops.
-- Walls to grab are the same earth, darker and without grass, so they look
-- like something to hold on to rather than something to stand on.

local Level = require("src.level")
local Enemy = require("src.enemy")
local physics = require("src.physics")
local Parallax = require("src.parallax")
local sound = require("src.sound")

local Level1 = {}
Level1.__index = Level1
setmetatable(Level1, { __index = Level })

-- Heights of the floors, from the start to the arena
local GROUND_Y = 150
local LEDGE_Y = 118
local PILLAR_TOP_Y = 96
local ARENA_Y = 30

local ARENA_LEFT = 1204
local ARENA_RIGHT = 1556

local WAVE_PAUSE = 1.5

-- The big satyr. Twice the size keeps its pixels even; health is two and a
-- half satyrs' worth (12.5, rounded up), it hits for 2 and is a little slow,
-- so it is heavy and easy to read.
local BIG_SATYR = { scale = 2, hp = 13, damage = 2, slow = 1.3 }
local BIG_DROP_HEIGHT = 70         -- starts this far above the top of the screen
local BIG_LANDING_SHAKE = 3
local CAMERA_LOOK_UP = 30
local CAMERA_DEAD_ZONE_Y = 10

-- Under the scenery, the pack's ground strip again, in its own place but in
-- shadow, so it closes off the bottom of the trees the way it does in the
-- menu. Just under its edge the view fades to dark: looking down a drop shows
-- the far bank falling away into shadow rather than an empty slab, and the
-- drop still reads as deadly.
local FAR_GROUND_TINT = { 0.38, 0.34, 0.40 }
local FADE_START = 158             -- scenery row where the fade begins
local FADE_STEP = 3
local FADE_STEPS = 6
local FADE_COLOR = { 0.06, 0.04, 0.05 }

-- The scenery is drawn for ground at y 150 on screen. It is lifted so that
-- line follows the floor she stands on, and eases there over about a second.
local SCENERY_GROUND_Y = 150
local LIFT_SPEED = 4

local L1 = "assets/level_1/"

-- Pieces cut from Ground.png. Its walkable line (a black outline) is row 156,
-- so the top piece is drawn with that row just above the floor's y.
local GROUND_TOP_FIRST_ROW = 150   -- grass tufts start here
local GROUND_TOP_ROWS = 23         -- tufts, outline, grass and the upper dirt
local GROUND_SURFACE_ROW = 157     -- the first row under the outline
local DIRT_FIRST_ROW = 166         -- a band of plain dirt that repeats downwards
local DIRT_ROWS = 6
local COLUMN_BOTTOM = 200          -- columns reach below the screen's bottom
local OUTLINE = { 0, 0, 0 }
local WALL_SHADE = 0.7             -- walls are darker than the floors
-- The earth darkens with depth in steps, so a tall column reads as a cliff and
-- the repeating dirt pattern fades out instead of looking like a carpet
local SHADE_STEP = 8               -- pixels per step
local SHADE_PER_STEP = 0.09        -- darkness added per step
local SHADE_MAX = 0.6
local SHADE_COLOR = { 0.12, 0.07, 0.05 }

-- Cuts rows out of an image into a new image that tiles in both directions
local function cutRows(data, firstRow, rows)
    local width = data:getWidth()
    local piece = love.image.newImageData(width, rows)
    piece:paste(data, 0, 0, 0, firstRow, width, rows)
    local image = love.graphics.newImage(piece)
    image:setWrap("repeat", "repeat")
    return image
end

-- Loaded once and shared, a restart builds the level again but not these
local groundTop, dirt
local quad                         -- one quad, moved around for every piece
local function loadGround()
    if groundTop then
        return
    end
    local data = love.image.newImageData(L1 .. "Ground.png")
    groundTop = cutRows(data, GROUND_TOP_FIRST_ROW, GROUND_TOP_ROWS)
    dirt = cutRows(data, DIRT_FIRST_ROW, DIRT_ROWS)
    quad = love.graphics.newQuad(0, 0, 1, 1, 1, 1)
end

function Level1.new(player, dialogue)
    -- Start from a plain level and then fill it in
    local self = Level.new(player)
    setmetatable(self, Level1)

    -- The script says its first line straight away, so the box has to exist
    -- before the level is built
    self.dialogue = dialogue

    self.width = ARENA_RIGHT
    self.pitY = 200              -- below the screen counts as fallen
    self.camera.restY = 0
    -- The arena is high up, so the camera rises with her as she climbs. It
    -- aims above her, so on the raised floors and the arena she stands below
    -- the middle of the screen with the scenery above her; on the ground the
    -- bottom bound keeps the camera where it was
    self.camera.verticalFollow = true
    self.camera.lookUp = CAMERA_LOOK_UP
    self.camera.deadZoneY = CAMERA_DEAD_ZONE_Y
    self.cameraTop = -110
    self.groundY = GROUND_Y       -- the last floor she stood on, for the scenery
    self.groundLift = 0           -- eased towards that floor's height
    self.lift = 0
    self:setLimits(0, ARENA_RIGHT)

    player.x = 40
    player.y = GROUND_Y - player.h
    player.footstep = "walk_on_grass"
    self.safeX = player.x
    self.safeY = player.y

    sound:playMusic("level_1_music", { fade = 1.0 })

    self:buildGeometry()
    self:buildBackground()
    self:buildScript()

    self.wave = 0
    self.finale = nil             -- relief / falling / landed / fight
    self.wavePauseTimer = 0
    self.fightStarted = false

    return self
end

function Level1:buildGeometry()
    -- 1. Starting stretch
    self:addFloor(0, GROUND_Y, 300)

    -- 2. A plain jump over a gap. A running jump covers 84 px and rises
    --    35 px, so a 60 px gap is clearly jumpable without being free.
    self:addFloor(360, GROUND_Y, 238)

    -- 3. A gap that lands just too high, so she catches the edge instead.
    --    The floor is 32 px higher. Her body hangs over the edge she jumps
    --    from, so the gap has to be wider than the jump alone suggests: a
    --    random input bot could still land on top at 64 px, not from 70 on.
    self:addFloor(672, LEDGE_Y, 200)

    -- 4. A gap too wide to clear: she grabs the pillar on the way across,
    --    pushes off it and lands on top of it
    self.walls = {
        { x = 960, y = PILLAR_TOP_Y, w = 6, h = GROUND_Y - PILLAR_TOP_Y },
    }
    self:addFloor(960, PILLAR_TOP_Y, 26)
    -- 5. Down to the ground again, at the foot of the shaft
    self:addFloor(1050, GROUND_Y, 98)

    -- 6. The shaft: two facing walls 44 px apart, from the ground up to the
    --    arena 120 px higher. A random input bot never got up with fewer
    --    than three grabs (wall, other wall, the arena's edge); with the
    --    arena only 40 px above the floor it could skip straight to the top.
    local wallHeight = GROUND_Y + 10 - ARENA_Y
    table.insert(self.walls, { x = 1148, y = ARENA_Y, w = 6, h = wallHeight })
    table.insert(self.walls, { x = 1198, y = ARENA_Y, w = 6, h = wallHeight })

    -- 7. The arena
    self:addFloor(ARENA_LEFT, ARENA_Y, ARENA_RIGHT - ARENA_LEFT)
end

-- The level 1 parallax layers. Same speeds as the menu, but the buildings are
-- placed by hand: her home first, since the story starts there, then the
-- pagodas along the road, and Fuji far away for the whole level.
function Level1:buildBackground()
    loadGround()

    local background = Parallax.new(self.camera.viewWidth)
    background:addLayer(L1 .. "Sky.png", 0)
    background:addLayer(L1 .. "Clouds.png", 0.04, 3)
    local far = background:addProps(0.06)
    background:addLayer(L1 .. "Mountain_Back.png", 0.1)
    background:addLayer(L1 .. "Mountain_Middle.png", 0.18)
    background:addLayer(L1 .. "Mountain_Front.png", 0.28)
    background:addLayer(L1 .. "BackgroundTrees.png", 0.45)
    local buildings = background:addProps(0.65)
    -- Rows 156 and below of the trees are a flat dark filler the pack's own
    -- ground covers; here it would show in every drop, so it is cut off
    background:addLayer(L1 .. "Trees.png", 0.8, 0, { rows = 156 })
    background:addLayer(L1 .. "Ground.png", 0.8, 0, { tint = FAR_GROUND_TINT })

    -- Positions are in each group's own coordinates: the buildings move at
    -- 0.65 of the camera, so the whole level is about 1020 px of their road
    background:placeProp(far, L1 .. "Fuji.png", 150)
    background:placeProp(buildings, L1 .. "House.png", 120)
    background:placeProp(buildings, L1 .. "Shrine_Single.png", 470)
    background:placeProp(buildings, L1 .. "Shrine_Multiple.png", 760)

    self.background = background
end

function Level1:buildScript()
    -- The opening line stops everything: it is the first thing the player sees
    self:say("My family... My home... That damn shogun, it's all his fault. I won't forget it...", true)

    -- Reaching the arena starts the ambush
    self:addTrigger(ARENA_LEFT + 30, function(level)
        level:startAmbush()
    end)

    -- Every wave cleared either sends in the next one, starts the finale,
    -- or, once the big satyr is dead too, ends the fight
    self.onAllEnemiesDead = function(level)
        if level.wave < 3 then
            level.wavePauseTimer = WAVE_PAUSE
        elseif not level.finale then
            level.finale = "relief"
            level:say("Phew, at least it's not raining. Oh crap...", true)
        else
            level:say("That was quite a workout.", false)
            level:setLimits(0, level.width)
            level.finishX = ARENA_RIGHT - 20
        end
    end
end

-- The finale, a step at a time. Each step waits for the one before it: the
-- line to be read, the satyr to land, the next line to be read.
function Level1:updateFinale()
    local finale = self.finale
    local talking = self.dialogue and self.dialogue:isActive()

    if finale == "relief" and not talking then
        -- It drops into the middle of the arena from above the screen, and
        -- the player watches it come down
        self.controlLocked = true
        local x = (ARENA_LEFT + ARENA_RIGHT) / 2
        local y = self.camera.y - BIG_DROP_HEIGHT
        local big = Enemy.new(x, y, ARENA_LEFT + 10, ARENA_RIGHT - 10, BIG_SATYR)
        big.x = x - big.w / 2
        big.facing = physics.centerX(self.player) < x and -1 or 1
        self:addEnemy(big)
        self.bigSatyr = big
        self.finale = "falling"

    elseif finale == "falling" and self.bigSatyr.onGround then
        local big = self.bigSatyr
        self.camera:shake(BIG_LANDING_SHAKE, 0.35)
        -- A body that size hitting the ground: the shogun's own fall, which
        -- is the heaviest impact in the pack
        sound:play("shogun_death")
        for offset = -12, 12, 8 do
            self.particles:dust(physics.centerX(big) + offset, big.y + big.h)
        end
        self.bossBarTarget = big
        self:say("Speak of the devil. Let's do this!", true)
        self.finale = "landed"

    elseif finale == "landed" and not talking then
        self.controlLocked = false
        self.bigSatyr:alert()
        self.finale = "fight"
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
    self:say("What are those things? Gross. But they'll make good punching bags.", true)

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
    -- The finale's steps, the ambush and the waves are the world's own clock,
    -- so they hold still while a blow is landing
    local stopped = self:isHitStopped()

    if not stopped and self.finale then
        self:updateFinale()
    end

    -- The satyrs patrol for a moment, then spot her and the player gets control back
    if not stopped and self.ambushTimer then
        self.ambushTimer = self.ambushTimer - dt
        if self.ambushTimer <= 0 then
            self.ambushTimer = nil
            self.controlLocked = false
            self:alertAllEnemies()
        end
    end

    -- Pause between waves, long enough to breathe and see where they come from
    if not stopped and self.wavePauseTimer > 0 then
        self.wavePauseTimer = self.wavePauseTimer - dt
        if self.wavePauseTimer <= 0 then
            self:spawnWave(self.wave + 1)
        end
    end

    Level.update(self, dt)

    if stopped then
        return
    end

    -- The background follows the camera sideways. Vertically it is lifted
    -- so its ground line sits on the floor she last stood on. Two parts:
    -- the camera's own movement is followed at once, so a jump never opens
    -- a gap under the scenery; a change of floor height is eased in.
    if self.player.onGround then
        self.groundY = self.player.y + self.player.h
    end
    local groundTarget = SCENERY_GROUND_Y - self.groundY
    self.groundLift = self.groundLift + (groundTarget - self.groundLift) * math.min(1, LIFT_SPEED * dt)
    self.lift = self.groundLift + self.camera.y
    self.background:setLift(self.lift)
    self.background:update(dt, self.camera.x, 0)
end

-- From just under the far ground's edge, the view fades to dark in bands, so
-- a drop looks deep
function Level1:drawDropFade()
    local screenHeight = self.camera.viewHeight
    local top = FADE_START - math.floor(self.lift)
    if top >= screenHeight then
        return
    end
    for step = 1, FADE_STEPS do
        local y = top + (step - 1) * FADE_STEP
        local alpha = step / FADE_STEPS
        love.graphics.setColor(FADE_COLOR[1], FADE_COLOR[2], FADE_COLOR[3], alpha)
        local height = step == FADE_STEPS and (screenHeight - y) or FADE_STEP
        if height > 0 then
            love.graphics.rectangle("fill", 0, y, self.camera.viewWidth, height)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- One floor as a column of earth: the grass edge on top and plain dirt below
-- it, down past the bottom of the screen, with a dark outline on both sides.
-- The textures are sampled at world x, so neighbouring pieces line up.
local function drawColumn(x, y, w, top)
    local imageWidth = groundTop:getWidth()
    local topY = y - (GROUND_SURFACE_ROW - GROUND_TOP_FIRST_ROW)
    local dirtY = y

    if top then
        quad:setViewport(x, 0, w, GROUND_TOP_ROWS, imageWidth, GROUND_TOP_ROWS)
        love.graphics.draw(groundTop, quad, x, topY)
        dirtY = topY + GROUND_TOP_ROWS
    end

    local height = COLUMN_BOTTOM - dirtY
    if height > 0 then
        quad:setViewport(x, dirtY, w, height, imageWidth, DIRT_ROWS)
        love.graphics.draw(dirt, quad, x, dirtY)
    end

    -- Darker the deeper it goes, in whole pixel bands like the rest of the art
    local step = 1
    for bandY = dirtY, COLUMN_BOTTOM - 1, SHADE_STEP do
        local alpha = math.min(SHADE_MAX, step * SHADE_PER_STEP)
        love.graphics.setColor(SHADE_COLOR[1], SHADE_COLOR[2], SHADE_COLOR[3], alpha)
        love.graphics.rectangle("fill", x, bandY, w, SHADE_STEP)
        step = step + 1
    end

    -- The sides, starting under the outline the grass piece already has
    love.graphics.setColor(OUTLINE)
    love.graphics.rectangle("fill", x, y - 1, 1, COLUMN_BOTTOM - y)
    love.graphics.rectangle("fill", x + w - 1, y - 1, 1, COLUMN_BOTTOM - y)

    -- Hand the colour back the way it was taken. The shading and the sides
    -- above leave it on the outline's black, and the caller draws the next
    -- column with whatever colour is current: without this, every column
    -- after the first one came out solid black.
    love.graphics.setColor(1, 1, 1)
end

function Level1:draw()
    self.background:draw()
    self:drawDropFade()

    self.camera:apply()

    -- Only what the camera can see. The level is five screens wide and a
    -- column is a textured quad plus twenty shading bands, so drawing the
    -- whole level every frame was most of this level's drawing. Level 2 culls
    -- its bridge pieces the same way.
    local left = self.camera.x - 8
    local right = self.camera.x + self.camera.viewWidth + 8

    -- Floors first, then the walls over them, so the pillar's grab face is
    -- drawn on top of the pillar's column
    love.graphics.setColor(1, 1, 1)
    for _, floor in ipairs(self.floors) do
        if floor.x < right and floor.x + floor.w > left then
            drawColumn(floor.x, floor.y, floor.w, true)
        end
    end
    for _, wall in ipairs(self.walls) do
        if wall.x < right and wall.x + wall.w > left then
            love.graphics.setColor(WALL_SHADE, WALL_SHADE, WALL_SHADE)
            drawColumn(wall.x, wall.y, wall.w, false)
            love.graphics.setColor(OUTLINE)
            love.graphics.rectangle("fill", wall.x, wall.y, wall.w, 1)
        end
    end

    love.graphics.setColor(1, 1, 1)
    self.camera:clear()

    self:drawEntities()
end

return Level1
