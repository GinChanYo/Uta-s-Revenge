-- Animation.
--
-- Plays a run of frames cut from one sprite sheet. Frames are numbered in
-- reading order, left to right and then top to bottom, so the same code works
-- for all three layouts in the asset packs:
--   Uta:    one vertical strip per animation (160x160 frames)
--   Shogun: one horizontal strip per animation (96x96 frames)
--   Satyr:  one grid holding every animation (32x32 frames, 10 per row)
--
-- The image is passed in rather than loaded here, so ten satyrs can share one
-- sheet in memory and each still keep its own frame and timer.
--
-- Usage:
--   local image = love.graphics.newImage("assets/Uta/Spritesheets/03.Run.png")
--   local run = Animation.new(image, 160, 160, { fps = 14 })
--   run:update(dt)
--   run:draw(x, y, facing, originX, originY)

local Animation = {}
Animation.__index = Animation

-- image        the sprite sheet
-- frameWidth,
-- frameHeight  size of one frame in the sheet
-- options      all optional:
--   first      number of the first frame in reading order, starting at 1
--   count      how many frames the animation has (default: the rest of the sheet)
--   fps        frames per second (default 10)
--   loop       start over after the last frame (default true); when false the
--              animation stops on its last frame and isFinished() turns true
function Animation.new(image, frameWidth, frameHeight, options)
    local self = setmetatable({}, Animation)
    options = options or {}

    self.image = image
    self.frameWidth = frameWidth
    self.frameHeight = frameHeight
    self.fps = options.fps or 10
    self.loop = options.loop ~= false

    local sheetWidth, sheetHeight = image:getDimensions()
    local columns = math.floor(sheetWidth / frameWidth)
    local rows = math.floor(sheetHeight / frameHeight)
    local first = options.first or 1
    local count = options.count or (columns * rows - first + 1)

    -- One quad per frame, cut once here instead of every time it is drawn
    self.quads = {}
    for i = 0, count - 1 do
        local index = first - 1 + i
        local column = index % columns
        local row = math.floor(index / columns)
        table.insert(self.quads, love.graphics.newQuad(
            column * frameWidth, row * frameHeight,
            frameWidth, frameHeight,
            sheetWidth, sheetHeight))
    end

    self.frame = 1
    self.timer = 0
    self.finished = false
    return self
end

-- Back to the first frame. Call it when switching to this animation, so a
-- swing always starts from its wind up instead of wherever it was left.
function Animation:reset()
    self.frame = 1
    self.timer = 0
    self.finished = false
end

function Animation:update(dt)
    if self.finished then
        return
    end

    self.timer = self.timer + dt
    local frameTime = 1 / self.fps

    -- A while loop rather than an if, so a long frame skips ahead correctly
    while self.timer >= frameTime do
        self.timer = self.timer - frameTime
        self.frame = self.frame + 1

        if self.frame > #self.quads then
            if self.loop then
                self.frame = 1
            else
                self.frame = #self.quads
                self.finished = true
                return
            end
        end
    end
end

-- True once a non looping animation has shown its last frame
function Animation:isFinished()
    return self.finished
end

-- Shows the frame at a point of the animation, 0 = first frame, 1 = end.
-- Attacks use this instead of update(): the frame then follows the swing's
-- own timer, so the slash on screen always lines up with the live hitbox.
function Animation:setProgress(fraction)
    fraction = math.max(0, math.min(fraction, 0.9999))
    self.frame = math.floor(fraction * #self.quads) + 1
    self.timer = 0
    self.finished = false
end

-- How long one full pass takes, handy for matching game timings to the art
function Animation:getDuration()
    return #self.quads / self.fps
end

-- x, y       where the origin point lands in the world
-- facing     1 = as drawn in the sheet, -1 = mirrored (default 1)
-- originX,
-- originY    the point inside the frame that sits on x, y, usually the middle
--            of the feet; the character art rarely fills its frame, so this
--            is what lines the sprite up with the hitbox (default: frame centre)
-- scale      default 1; the shogun is drawn at 1.5
function Animation:draw(x, y, facing, originX, originY, scale)
    facing = facing or 1
    originX = originX or self.frameWidth / 2
    originY = originY or self.frameHeight / 2
    scale = scale or 1

    -- Mirroring with a negative x scale flips around the origin point, so the
    -- feet stay in the same place whichever way the character faces.
    -- The position is floored for the same reason as everywhere else: a
    -- sprite on a fractional pixel drifts against the camera and shimmers.
    love.graphics.draw(self.image, self.quads[self.frame],
        math.floor(x), math.floor(y), 0,
        scale * facing, scale,
        originX, originY)
end

return Animation
