-- Uta's Revenge
-- Entry point. It opens the window, draws everything through a low resolution
-- canvas and, for now, runs level 1 directly. The main menu and the state
-- handling replace this temporary wiring in a later step.

local Player = require("src.player")
local Level1 = require("src.levels.level1")

-- 320x180 scaled by 4 fills the 1280x720 window exactly, and it is the
-- resolution the level 1 parallax layers are drawn at (they are 353x180).
local CANVAS_WIDTH = 320
local CANVAS_HEIGHT = 180
local SCALE = 4

local canvas
local offsetX = 0
local offsetY = 0

local player
local level

local function startLevel1()
    player = Player.new(0, 0)
    level = Level1.new(player)
end

function love.load()
    -- Print debug lines immediately instead of buffering them
    io.stdout:setvbuf("no")

    -- Keep pixel art sharp instead of blurry when it is scaled up
    love.graphics.setDefaultFilter("nearest", "nearest")

    canvas = love.graphics.newCanvas(CANVAS_WIDTH, CANVAS_HEIGHT)

    local windowWidth, windowHeight = love.graphics.getDimensions()
    offsetX = math.floor((windowWidth - CANVAS_WIDTH * SCALE) / 2)
    offsetY = math.floor((windowHeight - CANVAS_HEIGHT * SCALE) / 2)

    startLevel1()
end

function love.update(dt)
    -- A long frame, for example after dragging the window, must not teleport
    -- anyone through the floor
    dt = math.min(dt, 1 / 30)

    level:update(dt)
end

function love.draw()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.07, 0.07, 0.10)

    level:draw()

    -- Temporary readout until the HUD exists
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("HP " .. player.hp .. "/" .. player.maxHp, 6, 4)
    love.graphics.print("combo " .. math.floor(player.comboCharge * 100) .. "%", 6, 18)
    love.graphics.print("enemies " .. level:aliveEnemies(), 6, 32)
    if level.state ~= "playing" then
        love.graphics.print(level.state:upper() .. " - press R", 120, 80)
    end

    love.graphics.setCanvas()

    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, offsetX, offsetY, 0, SCALE, SCALE)
end

function love.keypressed(key)
    if key == "escape" then
        love.event.quit()
    elseif key == "r" then
        startLevel1()
    end

    if level.controlLocked or not player.alive then
        return
    end

    if key == "space" or key == "up" or key == "w" then
        player:jump()
    elseif key == "down" or key == "s" then
        player:releaseGrip()
    elseif key == "j" then
        player:attack()
    elseif key == "k" then
        player:combo()
    end
end

function love.mousepressed(x, y, button)
    if level.controlLocked or not player.alive then
        return
    end

    if button == 1 then
        player:attack()
    elseif button == 2 then
        player:combo()
    end
end
