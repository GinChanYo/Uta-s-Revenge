-- Uta's Revenge
-- Entry point. For now it only opens the window and draws the low resolution
-- canvas that the whole game will be rendered into. Game states, levels and
-- entities get wired in here later.

-- Low resolution canvas. Every coordinate in the game is in these small pixel
-- units; the canvas is scaled up to the window at the end of each frame.
-- 320x180 scaled by 4 fills the 1280x720 window exactly, and it is the
-- resolution the level 1 parallax layers are drawn at (they are 353x180).
local CANVAS_WIDTH = 320
local CANVAS_HEIGHT = 180
local SCALE = 4

local canvas
local offsetX = 0   -- letterbox offset when the scaled canvas is narrower than the window
local offsetY = 0

function love.load()
    -- Keep pixel art sharp instead of blurry when it is scaled up
    love.graphics.setDefaultFilter("nearest", "nearest")

    canvas = love.graphics.newCanvas(CANVAS_WIDTH, CANVAS_HEIGHT)

    -- Center the scaled canvas inside the window
    local windowWidth, windowHeight = love.graphics.getDimensions()
    offsetX = math.floor((windowWidth - CANVAS_WIDTH * SCALE) / 2)
    offsetY = math.floor((windowHeight - CANVAS_HEIGHT * SCALE) / 2)
end

function love.update(dt)
    -- Nothing to update yet
end

function love.draw()
    -- Draw the game into the low resolution canvas
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.07, 0.07, 0.10)

    -- Placeholder content, replaced by the real game later
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Uta's Revenge", 8, 8)
    love.graphics.print("canvas " .. CANVAS_WIDTH .. "x" .. CANVAS_HEIGHT, 8, 24)

    -- Canvas border, so the drawing area is visible while building the game
    love.graphics.setColor(0.3, 0.3, 0.4)
    love.graphics.rectangle("line", 0.5, 0.5, CANVAS_WIDTH - 1, CANVAS_HEIGHT - 1)

    love.graphics.setCanvas()

    -- Scale the canvas up to the window
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, offsetX, offsetY, 0, SCALE, SCALE)
end

function love.keypressed(key)
    if key == "escape" then
        love.event.quit()
    end
end
