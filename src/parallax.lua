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

local Parallax = {}
Parallax.__index = Parallax

-- Prop images are as wide as the whole layer, with the object somewhere inside
-- and sometimes a dark strip along the bottom that the ground layer covers.
-- Only pixels above this line count when measuring where the object is.
local MEASURE_ABOVE_Y = 150

function Parallax.new(viewWidth)
    local self = setmetatable({}, Parallax)

    self.viewWidth = viewWidth or 320
    self.layers = {}          -- back to front, tiled layers and prop groups mixed
    self.images = {}          -- loaded once per path, shared by every prop using it
    self.scrollX = 0
    self.scrollY = 0

    return self
end

-- Loads an image once and measures the columns its object occupies, so props
-- can be spaced by what is visible rather than by the size of the file.
function Parallax:loadImage(path)
    if self.images[path] then
        return self.images[path]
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

    local entry = {
        image = love.graphics.newImage(data),
        width = width,
        objectLeft = left,                -- first visible column
        objectWidth = right - left + 1,
    }
    self.images[path] = entry
    return entry
end

-- A strip that repeats sideways forever.
-- speed  how much of the camera's movement it follows: 0 = fixed to the
--        screen, 1 = moves with the world
-- drift  optional movement of its own in pixels per second, for clouds
function Parallax:addLayer(path, speed, drift)
    local entry = self:loadImage(path)
    table.insert(self.layers, {
        kind = "tiled",
        image = entry.image,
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

        if layer.kind == "tiled" then
            -- Lua's % stays positive for negative numbers, so this also
            -- works when the camera moves left
            local shift = math.floor(self.scrollX * layer.speed + layer.driftOffset) % layer.width
            local x = -shift
            while x < self.viewWidth do
                love.graphics.draw(layer.image, x, offsetY)
                x = x + layer.width
            end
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
