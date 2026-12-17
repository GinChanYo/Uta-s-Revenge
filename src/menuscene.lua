-- Menu scene.
--
-- What is behind every menu screen: the level 1 scenery scrolling past
-- endlessly, Uta running on the spot and the game's title. Only the world
-- moves; Uta stays where she is.
--
-- One scene is shared by the main menu, the settings and the level select,
-- so switching between those screens does not restart the scroll: Uta keeps
-- running and only the panel in front of her changes.
--
-- Usage:
--   local scene = MenuScene.new()
--   scene:update(dt)
--   scene:draw()

local Parallax = require("src.parallax")
local Animation = require("src.animation")
local MenuList = require("src.menulist")

local MenuScene = {}
MenuScene.__index = MenuScene

local SCREEN_WIDTH = 320

-- The world scrolls a little slower than Uta walks in the game, so the
-- scenery stays calm behind the text
local SCROLL_SPEED = 45

-- Where Uta's feet touch the grass, and the matching point in her run frames
local UTA_X = 96
local GROUND_Y = 157
local UTA_ORIGIN_X = 73
local UTA_ORIGIN_Y = 96
local UTA_RUN_FPS = 14

local TITLE_Y = 14

local L1 = "assets/level_1/"

function MenuScene.new()
    local self = setmetatable({}, MenuScene)

    self.titleFont = love.graphics.newFont("assets/Font/PixelifySans-Bold.ttf", 24, "mono")
    self.titleFont:setFilter("nearest", "nearest")

    self:buildBackground()

    local runSheet = love.graphics.newImage("assets/Uta/Spritesheets/03.Run.png")
    self.utaRun = Animation.new(runSheet, 160, 160, { fps = UTA_RUN_FPS })

    self.scroll = 0
    return self
end

-- The level 1 layers, back to front, with the buildings and Fuji spawned at
-- random. The speeds were tried out in a test scene and noted in DECISIONS.md.
function MenuScene:buildBackground()
    local background = Parallax.new(SCREEN_WIDTH)

    background:addLayer(L1 .. "Sky.png", 0)
    background:addLayer(L1 .. "Clouds.png", 0.04, 3)
    local mountainProps = background:addProps(0.06)
    background:addLayer(L1 .. "Mountain_Back.png", 0.1)
    background:addLayer(L1 .. "Mountain_Middle.png", 0.18)
    background:addLayer(L1 .. "Mountain_Front.png", 0.28)
    background:addLayer(L1 .. "BackgroundTrees.png", 0.45)
    local buildings = background:addProps(0.65)
    background:addLayer(L1 .. "Trees.png", 0.8)
    background:addLayer(L1 .. "Ground.png", 1)
    background:addLayer(L1 .. "Gras.png", 1.15)

    -- Fuji is far away, so it comes by rarely and slowly
    background:spawnRandomly(mountainProps, { L1 .. "Fuji.png" }, 500, 900)
    background:spawnRandomly(buildings, {
        L1 .. "House.png",
        L1 .. "Shrine_Single.png",
        L1 .. "Shrine_Multiple.png",
    }, 40, 220)

    self.background = background
end

function MenuScene:update(dt)
    self.scroll = self.scroll + SCROLL_SPEED * dt
    self.background:update(dt, self.scroll, 0)
    self.utaRun:update(dt)
end

function MenuScene:draw()
    self.background:draw()

    love.graphics.setColor(1, 1, 1)
    self.utaRun:draw(UTA_X, GROUND_Y, 1, UTA_ORIGIN_X, UTA_ORIGIN_Y)

    love.graphics.setFont(self.titleFont)
    MenuList.printOutlined("Uta's Revenge", 0, TITLE_Y, SCREEN_WIDTH, MenuList.RED)

    love.graphics.setColor(1, 1, 1)
end

return MenuScene
