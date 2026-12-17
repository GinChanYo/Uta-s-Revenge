-- Level select.
--
-- Opens after the story has been finished once, and lets the player replay
-- any single level. It sits in front of the shared menu scene like the main
-- menu does, so going back and forth between them looks like one screen.
--
-- A level that is not built yet is listed but greyed out, so the player can
-- see the whole game is three levels long.
--
-- Usage:
--   local select = LevelSelect.new(scene, {
--       { name = "I. Ambush", available = true },
--       ...
--   }, {
--       play = function(index) ... end,
--       back = function() ... end,
--   })

local MenuList = require("src.menulist")

local LevelSelect = {}
LevelSelect.__index = LevelSelect

function LevelSelect.new(scene, levels, actions)
    local self = setmetatable({}, LevelSelect)

    self.scene = scene
    self.actions = actions

    local items = {}
    for index, level in ipairs(levels) do
        table.insert(items, {
            label = level.name,
            action = function() actions.play(index) end,
            disabled = not level.available,
            hint = "Coming soon",
        })
    end
    table.insert(items, { label = "Back", action = actions.back })

    self.list = MenuList.new(items, { width = 112 })
    return self
end

function LevelSelect:update(dt)
    self.scene:update(dt)
    self.list:update(dt)
end

function LevelSelect:keypressed(key)
    if key == "escape" then
        self.actions.back()
    else
        self.list:keypressed(key)
    end
end

function LevelSelect:mousemoved(x, y)
    self.list:mousemoved(x, y)
end

function LevelSelect:mousepressed(x, y, button)
    self.list:mousepressed(x, y, button)
end

function LevelSelect:draw()
    self.scene:draw()
    self.list:draw()
end

return LevelSelect
