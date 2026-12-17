-- Camera.
--
-- Follows Uta horizontally with a soft lag instead of being glued to her, which
-- reads as speed in the runner level. Vertically it holds a fixed height by
-- default, because the levels use one ground line; a level that needs it (the
-- gap in level 1) can switch vertical following on.
--
-- It also owns the screen shake, which the levels use for hits and deaths.
--
-- Usage in a level's draw:
--   camera:apply()
--   ... draw the world ...
--   camera:clear()

local Camera = {}
Camera.__index = Camera

local FOLLOW_SPEED = 6        -- how quickly the camera catches up, per second
local VERTICAL_FOLLOW_SPEED = 4

function Camera.new(viewWidth, viewHeight)
    local self = setmetatable({}, Camera)

    self.viewWidth = viewWidth or 426
    self.viewHeight = viewHeight or 240

    self.x = 0                -- top left corner of the view, in world pixels
    self.y = 0
    self.targetX = 0
    self.targetY = 0

    -- How far the camera may scroll. Levels narrow this down to lock an arena.
    self.leftBound = 0
    self.rightBound = self.viewWidth
    self.topBound = 0
    self.bottomBound = self.viewHeight

    self.verticalFollow = false
    self.restY = 0            -- the fixed height used when not following

    self.shakePower = 0
    self.shakeTime = 0
    self.shakeX = 0
    self.shakeY = 0

    return self
end

-- The part of the world the camera is allowed to show
function Camera:setBounds(left, right, top, bottom)
    self.leftBound = left or 0
    self.rightBound = right or self.viewWidth
    self.topBound = top or 0
    self.bottomBound = bottom or self.viewHeight
end

function Camera:keepInsideBounds()
    -- Horizontal
    local maxX = self.rightBound - self.viewWidth
    if maxX < self.leftBound then
        -- The allowed area is narrower than the screen, so center on it
        self.x = self.leftBound + (self.rightBound - self.leftBound - self.viewWidth) / 2
    else
        self.x = math.max(self.leftBound, math.min(self.x, maxX))
    end

    -- Vertical
    local maxY = self.bottomBound - self.viewHeight
    if maxY < self.topBound then
        self.y = self.topBound + (self.bottomBound - self.topBound - self.viewHeight) / 2
    else
        self.y = math.max(self.topBound, math.min(self.y, maxY))
    end
end

-- Snap straight to the target, used when a level starts
function Camera:jumpTo(targetX, targetY)
    self.x = targetX - self.viewWidth / 2
    self.y = (targetY or self.restY) - self.viewHeight / 2
    self:keepInsideBounds()
end

function Camera:follow(target)
    self.targetX = target.x + (target.w or 0) / 2
    self.targetY = target.y + (target.h or 0) / 2
end

function Camera:shake(power, duration)
    -- A stronger shake always wins over a weaker one still running
    if power >= self.shakePower then
        self.shakePower = power
        self.shakeTime = duration
    end
end

function Camera:update(dt)
    -- Move a fraction of the remaining distance each frame: a soft lag that
    -- never overshoots and does not depend on the frame rate.
    local wantedX = self.targetX - self.viewWidth / 2
    self.x = self.x + (wantedX - self.x) * math.min(1, FOLLOW_SPEED * dt)

    if self.verticalFollow then
        local wantedY = self.targetY - self.viewHeight / 2
        self.y = self.y + (wantedY - self.y) * math.min(1, VERTICAL_FOLLOW_SPEED * dt)
    else
        self.y = self.restY
    end

    self:keepInsideBounds()

    -- Screen shake, a random offset that fades out
    if self.shakeTime > 0 then
        self.shakeTime = self.shakeTime - dt
        local fade = math.max(0, self.shakeTime)
        self.shakeX = (math.random() * 2 - 1) * self.shakePower * fade
        self.shakeY = (math.random() * 2 - 1) * self.shakePower * fade
        if self.shakeTime <= 0 then
            self.shakePower = 0
            self.shakeX = 0
            self.shakeY = 0
        end
    end
end

-- Start drawing in world coordinates
function Camera:apply()
    love.graphics.push()
    -- Whole pixels only, otherwise the pixel art shimmers while scrolling
    love.graphics.translate(
        -math.floor(self.x + self.shakeX),
        -math.floor(self.y + self.shakeY)
    )
end

-- Back to screen coordinates, for the HUD and the dialogue box
function Camera:clear()
    love.graphics.pop()
end

-- Handy for parallax layers and for effects that need screen position
function Camera:toScreen(worldX, worldY)
    return worldX - self.x, worldY - self.y
end

return Camera
