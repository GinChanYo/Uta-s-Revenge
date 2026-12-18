-- Parallax background.
--
-- A stack of layers drawn back to front in screen coordinates, each scrolling
-- at its own fraction of the camera's movement: the sky stands still, the
-- mountains crawl, the grass in front moves with the world.
--
-- Two kinds of layer, because the level 1 pack has two kinds of image:
--   tiled layers  continuous strips (sky, clouds, mountains, trees, ground)
--                 that repeat endlessly side by side
--   prop groups   single objects (house, pagodas, Fuji) that would give the
--                 loop away if they repeated every 353 pixels, so they are
--                 placed one by one, either by hand or at random
--
-- The menu uses random props over an endless scroll; level 1 places its props
-- by hand, so the house stands where the level design wants it.
--
-- Usage:
--   local background = Parallax.new(320)
--   background:addLayer("assets/level_1/Sky.png", 0)
--   local buildings = background:addProps(0.6)
--   background:addLayer("assets/level_1/Trees.png", 0.7)
--   background:spawnRandomly(buildings, { "assets/level_1/House.png" }, 40, 200)
--   background:update(dt, camera.x, camera.y)
--   background:draw()
--
-- setLift raises everything but the fixed sky by some pixels. Level 1 uses
-- it to keep the scenery standing behind the ground Uta is on: the art is
-- drawn for ground at the bottom of the screen, and without the lift the
-- trees would sink behind the raised floors. A raised layer's bottom row is
-- stretched down to the screen's edge, so no gap opens under it.

local Parallax = {}
Parallax.__index = Parallax

-- Prop images are as wide as the whole layer, with the object somewhere inside
-- and sometimes a dark strip along the bottom that the ground layer covers.
-- Only pixels above this line count when measuring where the object is.
local MEASURE_ABOVE_Y = 150

-- Every image any Parallax has ever loaded, by path, the way player.lua and
-- the level files keep their sheets. It has to be shared between instances
-- rather than held per instance: the menu scene and level 1 are built from the
-- same eleven files, and level 1 builds a fresh Parallax every time it starts,
-- so a per instance table meant each attempt loaded and measured all of them
-- again. That cost about 17 ms, which is a dropped frame on every retry, and
-- measuring is the expensive half: it reads the image pixel by pixel.
local images = {}

function Parallax.new(viewWidth, viewHeight)
    local self = setmetatable({}, Parallax)

    self.viewWidth = viewWidth or 320
    self.viewHeight = viewHeight or 180
    self.lift = 0
    self.layers = {}          -- back to front, tiled layers and prop groups mixed
    self.scrollX = 0
    self.scrollY = 0

    return self
end

-- Loads an image once and measures the columns its object occupies, so props
-- can be spaced by what is visible rather than by the size of the file. The
-- result is immutable, which is what lets every Parallax share it.
function Parallax:loadImage(path)
    if images[path] then
        return images[path]
    end

    local data = love.image.newImageData(path)
    local width, height = data:getDimensions()
    local left, right = width, -1
    for x = 0, width - 1 do
        for y = 0, math.min(MEASURE_ABOVE_Y, height) - 1 do
            local _, _, _, alpha = data:getPixel(x, y)
            if alpha > 0 then
                left = math.min(left, x)
                right = math.max(right, x)
                break
            end
        end
    end
    if right < left then
        -- Nothing above the line, treat the whole image as the object
        left, right = 0, width - 1
    end

    local image = love.graphics.newImage(data)
    local entry = {
        image = image,
        -- The last row on its own, for filling below a raised layer
        bottomRow = love.graphics.newQuad(0, height - 1, width, 1, width, height),
        width = width,
        height = height,
        objectLeft = left,                -- first visible column
        objectWidth = right - left + 1,
    }
    images[path] = entry
    return entry
end

-- A strip that repeats sideways forever.
-- speed  how much of the camera's movement it follows: 0 = fixed to the
--        screen, 1 = moves with the world
-- drift  optional movement of its own in pixels per second, for clouds
-- options  optional: tint (a colour the layer is drawn with, to darken
--          something into the distance), offsetY (moves just this layer
--          down, in pixels) and rows (draws only the top rows of the image,
--          for art with filler at the bottom that is meant to be covered)
function Parallax:addLayer(path, speed, drift, options)
    options = options or {}
    local entry = self:loadImage(path)
    local rows = options.rows or entry.height
    table.insert(self.layers, {
        kind = "tiled",
        tint = options.tint,
        offsetY = options.offsetY or 0,
        image = entry.image,
        -- A cropped layer is drawn through a quad and never stretched below
        crop = options.rows and love.graphics.newQuad(0, 0, entry.width, rows,
            entry.width, entry.height),
        bottomRow = entry.bottomRow,
        height = rows,
        width = entry.width,
        speed = speed,
        drift = drift or 0,
        driftOffset = 0,
    })
end

-- An empty group of single objects at this depth. Returns the group, which is
-- then filled with placeProp or spawnRandomly.
function Parallax:addProps(speed)
    local group = {
        kind = "props",
        speed = speed,
        props = {},
        spawner = nil,
    }
    table.insert(self.layers, group)
    return group
end

-- Puts one object at a fixed spot. x is where the object's visible left edge
-- sits in the group's own coordinates, which match the world when speed is 1.
function Parallax:placeProp(group, path, x)
    local entry = self:loadImage(path)
    table.insert(group.props, {
        entry = entry,
        x = x - entry.objectLeft,        -- stored as the image's left edge
    })
end

-- Keeps the group supplied with objects picked at random from paths, with a
-- random empty stretch between each one and the next. The same object never
-- comes twice in a row when there is more than one to choose from.
function Parallax:spawnRandomly(group, paths, minGap, maxGap)
    local entries = {}
    for _, path in ipairs(paths) do
        table.insert(entries, self:loadImage(path))
    end

    group.spawner = {
        entries = entries,
        minGap = minGap,
        maxGap = maxGap,
        last = nil,
        -- The first object shows up somewhere on the opening screen
        nextX = self.scrollX * group.speed + math.random() * self.viewWidth * 0.5,
    }
end

-- Picks an object for a spawner, avoiding the one placed just before
local function pickEntry(spawner)
    local choices = {}
    for _, entry in ipairs(spawner.entries) do
        if entry ~= spawner.last or #spawner.entries == 1 then
            table.insert(choices, entry)
        end
    end
    local entry = choices[math.random(#choices)]
    spawner.last = entry
    return entry
end

-- Places new objects just past the right edge and forgets the ones that have
-- left the screen on the left, so an endless scroll keeps a short list.
function Parallax:updateSpawner(group)
    local spawner = group.spawner
    local viewLeft = self.scrollX * group.speed
    local viewRight = viewLeft + self.viewWidth

    while spawner.nextX < viewRight do
        local entry = pickEntry(spawner)
        table.insert(group.props, {
            entry = entry,
            x = spawner.nextX - entry.objectLeft,
        })
        local gap = spawner.minGap + math.random() * (spawner.maxGap - spawner.minGap)
        spawner.nextX = spawner.nextX + entry.objectWidth + gap
    end

    for i = #group.props, 1, -1 do
        local prop = group.props[i]
        local objectRight = prop.x + prop.entry.objectLeft + prop.entry.objectWidth
        if objectRight < viewLeft then
            table.remove(group.props, i)
        end
    end
end

-- Raises every layer except the fixed ones (speed 0) by this many pixels
function Parallax:setLift(pixels)
    self.lift = pixels
end

-- scrollX, scrollY  where the camera is, usually camera.x and camera.y
function Parallax:update(dt, scrollX, scrollY)
    self.scrollX = scrollX or 0
    self.scrollY = scrollY or 0

    for _, layer in ipairs(self.layers) do
        if layer.kind == "tiled" then
            -- Wrapped so the number never grows large on a long menu visit
            layer.driftOffset = (layer.driftOffset + layer.drift * dt) % layer.width
        elseif layer.spawner then
            self:updateSpawner(layer)
        end
    end
end

-- Draws every layer in screen coordinates, so call it before camera:apply().
-- Positions are floored, otherwise slow layers shimmer between two pixels.
function Parallax:draw()
    love.graphics.setColor(1, 1, 1)

    for _, layer in ipairs(self.layers) do
        local offsetY = -math.floor(self.scrollY * layer.speed)
        if layer.speed > 0 then
            offsetY = offsetY - math.floor(self.lift)
        end

        if layer.kind == "tiled" then
            offsetY = offsetY + layer.offsetY
            love.graphics.setColor(layer.tint or { 1, 1, 1 })

            -- Lua's % stays positive for negative numbers, so this also
            -- works when the camera moves left
            local shift = math.floor(self.scrollX * layer.speed + layer.driftOffset) % layer.width
            local x = -shift
            local gapTop = offsetY + layer.height
            local gap = self.viewHeight - gapTop
            while x < self.viewWidth do
                if layer.crop then
                    love.graphics.draw(layer.image, layer.crop, x, offsetY)
                else
                    love.graphics.draw(layer.image, x, offsetY)
                    if gap > 0 then
                        love.graphics.draw(layer.image, layer.bottomRow, x, gapTop, 0, 1, gap)
                    end
                end
                x = x + layer.width
            end
            love.graphics.setColor(1, 1, 1)
        else
            local viewLeft = self.scrollX * layer.speed
            for _, prop in ipairs(layer.props) do
                local x = math.floor(prop.x - viewLeft)
                -- Skip objects that are entirely off screen
                local objectLeft = x + prop.entry.objectLeft
                if objectLeft < self.viewWidth and objectLeft + prop.entry.objectWidth > 0 then
                    love.graphics.draw(prop.entry.image, x, offsetY)
                end
            end
        end
    end
end

return Parallax
