-- Main menu.
--
-- The level 1 scenery scrolls past endlessly while Uta runs on the spot, so
-- the first thing the player sees is the place the story starts in. Only the
-- world moves; Uta stays where she is.
--
-- The title sits at the top, the menu items on a dark panel on the right,
-- vertically centred, so the panel covers scenery rather than Uta.
--
-- The menu does not know how to start a game or open the settings. main.lua
-- hands it one function per item, which keeps this file free of the other
-- states and lets main.lua decide how they are wired together.
--
-- Usage:
--   local menu = Menu.new({
--       newGame = function() ... end,
--       selectLevel = function() ... end,
--       settings = function() ... end,
--       quit = function() ... end,
--   }, { levelSelectLocked = true })
--   menu:update(dt)   menu:draw()   menu:keypressed(key)
--   menu:mousemoved(x, y)   menu:mousepressed(x, y, button)   -- canvas pixels
--   menu:unlock()     -- plays the padlock opening once the story is finished

local Parallax = require("src.parallax")
local Animation = require("src.animation")

local Menu = {}
Menu.__index = Menu

local SCREEN_WIDTH = 320
local SCREEN_HEIGHT = 180

-- The world scrolls a little slower than Uta walks in the game, so the
-- scenery stays calm behind the text
local SCROLL_SPEED = 45

-- Where Uta's feet touch the grass, and the matching point in her run frames
local UTA_X = 96
local GROUND_Y = 157
local UTA_ORIGIN_X = 73
local UTA_ORIGIN_Y = 96
local UTA_RUN_FPS = 14

-- The item panel
local PANEL_WIDTH = 104
local PANEL_RIGHT_MARGIN = 12
local PANEL_PADDING = 8
local ITEM_HEIGHT = 14

local TITLE_Y = 14
local TITLE_COLOR = { 0.80, 0.10, 0.12 }
local OUTLINE_COLOR = { 0.12, 0.04, 0.06 }

local HINT_TIME = 2.0          -- how long the "finish the story" line stays up
local LOCK_SCALE = 0.5         -- the padlock frames are 24x33, too tall for a row
local LOCK_FADE_TIME = 0.4     -- after it opens, the padlock fades away

local L1 = "assets/level_1/"

function Menu.new(actions, options)
    local self = setmetatable({}, Menu)
    options = options or {}

    self.actions = actions

    self.titleFont = love.graphics.newFont("assets/Font/PixelifySans-Bold.ttf", 24, "mono")
    self.titleFont:setFilter("nearest", "nearest")
    self.itemFont = love.graphics.newFont("assets/Font/PixelifySans-SemiBold.ttf", 8, "mono")
    self.itemFont:setFilter("nearest", "nearest")

    self:buildBackground()

    local runSheet = love.graphics.newImage("assets/Uta/Spritesheets/03.Run.png")
    self.utaRun = Animation.new(runSheet, 160, 160, { fps = UTA_RUN_FPS })

    local lockSheet = love.graphics.newImage("assets/Lock/Hefty Padlock - GOLD - Spritesheet.png")
    self.lock = Animation.new(lockSheet, 24, 33, { fps = 18, loop = false })
    self.lockState = options.levelSelectLocked and "closed" or "gone"
    self.lockFade = 1

    self.items = {
        { label = "New Game", action = "newGame" },
        { label = "Select Level", action = "selectLevel", lockable = true },
        { label = "Settings", action = "settings" },
        { label = "Quit", action = "quit" },
    }
    self.selected = 1

    -- The panel is centred vertically; each item remembers its row so the
    -- mouse can be tested against the same rectangles that are drawn
    local panelHeight = #self.items * ITEM_HEIGHT + PANEL_PADDING * 2
    self.panel = {
        x = SCREEN_WIDTH - PANEL_RIGHT_MARGIN - PANEL_WIDTH,
        y = math.floor((SCREEN_HEIGHT - panelHeight) / 2),
        w = PANEL_WIDTH,
        h = panelHeight,
    }
    for i, item in ipairs(self.items) do
        item.x = self.panel.x
        item.y = self.panel.y + PANEL_PADDING + (i - 1) * ITEM_HEIGHT
        item.w = self.panel.w
        item.h = ITEM_HEIGHT
    end

    self.scroll = 0
    self.hintTimer = 0

    return self
end

-- The level 1 layers, back to front, with the buildings and Fuji spawned at
-- random. The speeds were tried out in a test scene and noted in DECISIONS.md.
function Menu:buildBackground()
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

function Menu:isLocked(item)
    return item.lockable and self.lockState ~= "gone"
end

-- Called once the story is finished: the padlock opens, fades and the item
-- becomes usable straight away
function Menu:unlock()
    if self.lockState == "closed" then
        self.lockState = "opening"
        self.lock:reset()
    end
end

function Menu:update(dt)
    self.scroll = self.scroll + SCROLL_SPEED * dt
    self.background:update(dt, self.scroll, 0)
    self.utaRun:update(dt)

    if self.lockState == "opening" then
        self.lock:update(dt)
        if self.lock:isFinished() then
            self.lockState = "fading"
        end
    elseif self.lockState == "fading" then
        self.lockFade = self.lockFade - dt / LOCK_FADE_TIME
        if self.lockFade <= 0 then
            self.lockState = "gone"
        end
    end

    if self.hintTimer > 0 then
        self.hintTimer = self.hintTimer - dt
    end
end

function Menu:moveSelection(step)
    self.selected = (self.selected - 1 + step) % #self.items + 1
end

function Menu:choose(index)
    local item = self.items[index]
    if self:isLocked(item) then
        self.hintTimer = HINT_TIME
        return
    end

    local action = self.actions[item.action]
    if action then
        action()
    end
end

function Menu:keypressed(key)
    if key == "up" or key == "w" then
        self:moveSelection(-1)
    elseif key == "down" or key == "s" then
        self:moveSelection(1)
    elseif key == "return" or key == "kpenter" or key == "space" then
        self:choose(self.selected)
    elseif key == "escape" then
        self:choose(#self.items)
    end
end

-- The item under a point in canvas pixels, or nil
function Menu:itemAt(x, y)
    for i, item in ipairs(self.items) do
        if x >= item.x and x < item.x + item.w and y >= item.y and y < item.y + item.h then
            return i
        end
    end
    return nil
end

-- Hovering moves the highlight, so mouse and keyboard share one selection
function Menu:mousemoved(x, y)
    local index = self:itemAt(x, y)
    if index then
        self.selected = index
    end
end

function Menu:mousepressed(x, y, button)
    if button ~= 1 then
        return
    end
    local index = self:itemAt(x, y)
    if index then
        self.selected = index
        self:choose(index)
    end
end

-- Text with a one pixel outline, so it reads on the light sky and on the
-- pink trees alike
local function printOutlined(text, x, y, width, color)
    -- The outline fades together with the text
    love.graphics.setColor(OUTLINE_COLOR[1], OUTLINE_COLOR[2], OUTLINE_COLOR[3], color[4] or 1)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                love.graphics.printf(text, x + dx, y + dy, width, "center")
            end
        end
    end
    love.graphics.setColor(color)
    love.graphics.printf(text, x, y, width, "center")
end

function Menu:draw()
    self.background:draw()

    love.graphics.setColor(1, 1, 1)
    self.utaRun:draw(UTA_X, GROUND_Y, 1, UTA_ORIGIN_X, UTA_ORIGIN_Y)

    love.graphics.setFont(self.titleFont)
    printOutlined("Uta's Revenge", 0, TITLE_Y, SCREEN_WIDTH, TITLE_COLOR)

    self:drawPanel()

    if self.hintTimer > 0 then
        love.graphics.setFont(self.itemFont)
        local alpha = math.min(1, self.hintTimer / 0.3)
        -- Wider than the panel so it stays on one line, still centred under it
        local hintWidth = 128
        local hintX = self.panel.x + math.floor((self.panel.w - hintWidth) / 2)
        printOutlined("Finish the story first", hintX,
            self.panel.y + self.panel.h + 4, hintWidth, { 1, 1, 1, alpha })
    end

    love.graphics.setColor(1, 1, 1)
end

function Menu:drawPanel()
    local panel = self.panel

    -- Dark enough that the pink trees behind it do not compete with the text
    love.graphics.setColor(0.08, 0.04, 0.07, 0.85)
    love.graphics.rectangle("fill", panel.x, panel.y, panel.w, panel.h)
    love.graphics.setColor(TITLE_COLOR[1], TITLE_COLOR[2], TITLE_COLOR[3], 0.8)
    love.graphics.rectangle("line", panel.x + 0.5, panel.y + 0.5, panel.w - 1, panel.h - 1)

    love.graphics.setFont(self.itemFont)
    local textOffsetY = math.floor((ITEM_HEIGHT - self.itemFont:getHeight()) / 2)

    for i, item in ipairs(self.items) do
        local selected = i == self.selected
        local locked = self:isLocked(item)

        -- A red band behind the highlighted row
        if selected then
            love.graphics.setColor(TITLE_COLOR[1], TITLE_COLOR[2], TITLE_COLOR[3], 0.55)
            love.graphics.rectangle("fill", item.x + 2, item.y, item.w - 4, item.h)
        end

        if locked and self.lockState == "closed" then
            love.graphics.setColor(0.5, 0.48, 0.5)
        elseif selected then
            love.graphics.setColor(1, 1, 1)
        else
            love.graphics.setColor(0.85, 0.80, 0.78)
        end
        love.graphics.printf(item.label, item.x, item.y + textOffsetY, item.w, "center")

        if item.lockable and self.lockState ~= "gone" then
            self:drawLock(item)
        end
    end
end

-- The padlock sits just right of the label, its body on the text line
function Menu:drawLock(item)
    local textWidth = self.itemFont:getWidth(item.label)
    local x = item.x + math.floor((item.w + textWidth) / 2) + 3
    local y = item.y + item.h - 1

    love.graphics.setColor(1, 1, 1, self.lockState == "fading" and self.lockFade or 1)
    -- Origin at the bottom left of the frame, so it stands on the row
    self.lock:draw(x, y, 1, 0, 33, LOCK_SCALE)
end

return Menu
