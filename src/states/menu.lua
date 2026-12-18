-- Main menu.
--
-- New Game / Select Level / Settings / Quit on a panel on the right, in front
-- of the shared menu scene (the scrolling level 1 scenery with Uta running).
--
-- Select Level stays locked until the story is finished. While locked it is
-- greyed out with a gold padlock next to it, and choosing it explains why.
-- When the story is finished the padlock plays its opening and fades away.
--
-- The menu does not know how to start a game or open the settings. main.lua
-- hands it one function per item, which keeps this file free of the other
-- states.
--
-- Usage:
--   local menu = Menu.new(scene, {
--       newGame = function() ... end,
--       selectLevel = function() ... end,
--       settings = function() ... end,
--       quit = function() ... end,
--   }, { levelSelectLocked = true })
--   menu:unlock()   -- plays the padlock opening once the story is finished

local Animation = require("src.animation")
local MenuList = require("src.menulist")
local sound = require("src.sound")

local Menu = {}
Menu.__index = Menu

local LEVEL_SELECT = 2           -- the row of the lockable item
local LOCK_SCALE = 0.5           -- the padlock frames are 24x33, too tall for a row
local LOCK_FADE_TIME = 0.4       -- after it opens, the padlock fades away

function Menu.new(scene, actions, options)
    local self = setmetatable({}, Menu)
    options = options or {}

    self.scene = scene

    -- Wide enough for the padlock next to "Select Level"
    self.list = MenuList.new({
        { label = "New Game", action = actions.newGame },
        { label = "Select Level", action = actions.selectLevel,
          hint = "Finish the story first" },
        { label = "Settings", action = actions.settings },
        { label = "Quit", action = actions.quit },
    }, { width = 112 })

    local lockSheet = love.graphics.newImage("assets/Lock/Hefty Padlock - GOLD - Spritesheet.png")
    self.lock = Animation.new(lockSheet, 24, 33, { fps = 18, loop = false })
    self:setLocked(options.levelSelectLocked)

    return self
end

-- Locks or unlocks Select Level at once, without the animation. Used when
-- the menu is built and when the progress is reset in the settings.
function Menu:setLocked(locked)
    self.list.items[LEVEL_SELECT].disabled = locked
    self.lockState = locked and "closed" or "gone"
    self.lockFade = 1
    self.lock:reset()
end

-- Called once the story is finished: the padlock opens and fades, and the
-- item can be used straight away
function Menu:unlock()
    if self.lockState == "closed" then
        self.lockState = "opening"
        sound:play("padlock_unlock")
        self.lock:reset()
        self.list.items[LEVEL_SELECT].disabled = false
    end
end

function Menu:update(dt)
    self.scene:update(dt)
    self.list:update(dt)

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
end

function Menu:keypressed(key)
    if key == "escape" then
        -- Escape picks Quit
        self.list:choose(#self.list.items)
    else
        self.list:keypressed(key)
    end
end

function Menu:mousemoved(x, y)
    self.list:mousemoved(x, y)
end

function Menu:mousepressed(x, y, button)
    self.list:mousepressed(x, y, button)
end

function Menu:draw()
    self.scene:draw()
    self.list:draw()

    if self.lockState ~= "gone" then
        -- Just right of the label, standing on the bottom of the row
        local x, y = self.list:labelRight(LEVEL_SELECT)
        local rowHeight = self.list.items[LEVEL_SELECT].h
        love.graphics.setColor(1, 1, 1, self.lockState == "fading" and self.lockFade or 1)
        self.lock:draw(x + 3, y + rowHeight - 1, 1, 0, 33, LOCK_SCALE)
        love.graphics.setColor(1, 1, 1)
    end
end

return Menu
