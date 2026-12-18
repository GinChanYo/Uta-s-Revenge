-- Menu list.
--
-- A dark panel with a column of items, the selected one on a red band. Every
-- menu in the game is one of these: the main menu, the level select, the
-- settings, the pause menu and the death screen.
--
-- An item is a table with a label and any of:
--   action    function run on Enter, space or a click
--   slider    { get = function, set = function(value) } for a value from 0
--             to 1; left / right step it, clicking or dragging on the bar
--             sets it directly
--   value     function returning a short text shown on the right, such as
--             "On" for a toggle; left / right run the action as well
--   disabled  true greys the item out; choosing it shows hint below the panel
--   hint      the line shown when a disabled item is chosen
--
-- Keyboard and mouse share one selection: hovering an item selects it.
-- All positions are canvas pixels.
--
-- Usage:
--   local list = MenuList.new({
--       { label = "Resume", action = function() ... end },
--       { label = "Main Menu", action = function() ... end },
--   }, { width = 104 })
--   list:keypressed(key)   list:update(dt)   list:draw()

local sound = require("src.sound")

local MenuList = {}
MenuList.__index = MenuList

local SCREEN_WIDTH = 320
local SCREEN_HEIGHT = 180

local ITEM_HEIGHT = 15
local PADDING = 8
local SIDE_PADDING = 8         -- label and control inset for slider / value rows
local SLIDER_WIDTH = 44
local SLIDER_HEIGHT = 4
local SLIDER_STEP = 0.1
local HINT_TIME = 2.0
local HINT_WIDTH = 140

-- The one red and outline colour of the whole interface
MenuList.RED = { 0.80, 0.10, 0.12 }
MenuList.OUTLINE = { 0.12, 0.04, 0.06 }

local font                     -- loaded once, shared by every list

-- items    see the top of the file
-- options  all optional:
--   width  panel width (default 104)
--   x, y   top left corner; by default the panel sits on the right edge,
--          vertically centred, which is where the main menu wants it
--   center true centres the panel horizontally instead; y still applies
function MenuList.new(items, options)
    local self = setmetatable({}, MenuList)
    options = options or {}

    if not font then
        font = love.graphics.newFont("assets/Font/PixelifySans-Regular.ttf", 10, "mono")
        font:setFilter("nearest", "nearest")
    end
    self.font = font

    self.items = items
    self.selected = 1
    self.hint = nil
    self.hintTimer = 0
    self.dragging = false

    local width = options.width or 104
    local height = #items * ITEM_HEIGHT + PADDING * 2
    local x = options.x or (SCREEN_WIDTH - 12 - width)
    if options.center then
        x = math.floor((SCREEN_WIDTH - width) / 2)
    end
    local y = options.y or math.floor((SCREEN_HEIGHT - height) / 2)
    self.panel = { x = x, y = y, w = width, h = height }

    -- Each item remembers its row, so the mouse is tested against the same
    -- rectangles that are drawn
    for i, item in ipairs(items) do
        item.x = x
        item.y = y + PADDING + (i - 1) * ITEM_HEIGHT
        item.w = width
        item.h = ITEM_HEIGHT
    end

    return self
end

-- Text with a one pixel outline, so it reads on the light sky and on the
-- pink trees alike. color may carry an alpha; the outline fades with it.
function MenuList.printOutlined(text, x, y, width, color, align)
    align = align or "center"
    local outline = MenuList.OUTLINE
    love.graphics.setColor(outline[1], outline[2], outline[3], color[4] or 1)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                love.graphics.printf(text, x + dx, y + dy, width, align)
            end
        end
    end
    love.graphics.setColor(color)
    love.graphics.printf(text, x, y, width, align)
end

-- Shows a line under the panel for a moment
function MenuList:showHint(text)
    self.hint = text
    self.hintTimer = HINT_TIME
end

function MenuList:update(dt)
    if self.hintTimer > 0 then
        self.hintTimer = self.hintTimer - dt
    end
end

function MenuList:moveSelection(step)
    self.selected = (self.selected - 1 + step) % #self.items + 1
    sound:play("menu_select")
end

function MenuList:choose(index)
    local item = self.items[index]
    if item.disabled then
        -- A refusal gets the quieter tick rather than the click: nothing was
        -- chosen, and silence would read as a broken key
        sound:play("menu_select")
        if item.hint then
            self:showHint(item.hint)
        end
        return
    end
    if item.action then
        sound:play("menu_click")
        item.action()
    end
end

-- Left / right on a slider or a toggle
function MenuList:adjust(direction)
    local item = self.items[self.selected]
    if item.disabled then
        return
    end
    if item.slider then
        local value = item.slider.get() + direction * SLIDER_STEP
        -- Rounded, so ten steps land exactly on 0 and 1
        value = math.floor(value * 10 + 0.5) / 10
        value = math.max(0, math.min(1, value))
        -- A slider already at an end makes no sound: the tick is there to say
        -- the value moved
        if value ~= item.slider.get() then
            item.slider.set(value)
            sound:play("menu_select")
        end
    elseif item.value and item.action then
        sound:play("menu_click")
        item.action()
    end
end

-- Returns true when the key was used
function MenuList:keypressed(key)
    if key == "up" or key == "w" then
        self:moveSelection(-1)
    elseif key == "down" or key == "s" then
        self:moveSelection(1)
    elseif key == "left" or key == "a" then
        self:adjust(-1)
    elseif key == "right" or key == "d" then
        self:adjust(1)
    elseif key == "return" or key == "kpenter" or key == "space" then
        self:choose(self.selected)
    else
        return false
    end
    return true
end

-- The item under a point, or nil
function MenuList:itemAt(x, y)
    for i, item in ipairs(self.items) do
        if x >= item.x and x < item.x + item.w and y >= item.y and y < item.y + item.h then
            return i
        end
    end
    return nil
end

-- Where a slider's bar is drawn inside its row
function MenuList:sliderRect(item)
    local x = item.x + item.w - SIDE_PADDING - SLIDER_WIDTH
    local y = item.y + math.floor((item.h - SLIDER_HEIGHT) / 2)
    return x, y, SLIDER_WIDTH, SLIDER_HEIGHT
end

-- Sets a slider from a mouse x position, clamped to the bar
function MenuList:setSliderFromMouse(item, mouseX)
    local barX, _, barWidth = self:sliderRect(item)
    local value = (mouseX - barX) / barWidth
    value = math.floor(math.max(0, math.min(1, value)) * 10 + 0.5) / 10
    -- One tick per step the drag passes, not one per frame of the drag
    if value ~= item.slider.get() then
        item.slider.set(value)
        sound:play("menu_select")
    end
end

function MenuList:mousemoved(x, y)
    -- While dragging a slider the selection stays put, even if the mouse
    -- wanders off the row
    if self.dragging then
        if love.mouse.isDown(1) then
            self:setSliderFromMouse(self.items[self.selected], x)
            return
        end
        self.dragging = false
    end

    local index = self:itemAt(x, y)
    if index and index ~= self.selected then
        self.selected = index
        sound:play("menu_select")
    end
end

function MenuList:mousepressed(x, y, button)
    if button ~= 1 then
        return
    end
    local index = self:itemAt(x, y)
    if not index then
        return
    end

    self.selected = index
    local item = self.items[index]
    if item.slider and not item.disabled then
        -- A click anywhere on the slider's half of the row grabs it
        local barX = self:sliderRect(item)
        if x >= barX - 4 then
            self.dragging = true
            self:setSliderFromMouse(item, x)
        end
        return
    end
    self:choose(index)
end

function MenuList:mousereleased()
    self.dragging = false
end

-- Where a label ends on screen, for decorations such as the padlock
function MenuList:labelRight(index)
    local item = self.items[index]
    local textWidth = self.font:getWidth(item.label)
    return item.x + math.floor((item.w + textWidth) / 2), item.y
end

function MenuList:draw()
    local panel = self.panel
    local red = MenuList.RED

    -- Dark enough that the pink trees behind it do not compete with the text
    love.graphics.setColor(0.08, 0.04, 0.07, 0.85)
    love.graphics.rectangle("fill", panel.x, panel.y, panel.w, panel.h)
    love.graphics.setColor(red[1], red[2], red[3], 0.8)
    love.graphics.rectangle("line", panel.x + 0.5, panel.y + 0.5, panel.w - 1, panel.h - 1)

    love.graphics.setFont(self.font)
    local textOffsetY = math.floor((ITEM_HEIGHT - self.font:getHeight()) / 2)

    for i, item in ipairs(self.items) do
        local selected = i == self.selected

        -- A red band behind the highlighted row
        if selected then
            love.graphics.setColor(red[1], red[2], red[3], 0.55)
            love.graphics.rectangle("fill", item.x + 2, item.y, item.w - 4, item.h)
        end

        if item.disabled then
            love.graphics.setColor(0.5, 0.48, 0.5)
        elseif selected then
            love.graphics.setColor(1, 1, 1)
        else
            love.graphics.setColor(0.85, 0.80, 0.78)
        end

        local textY = item.y + textOffsetY
        if item.slider or item.value then
            -- Label on the left, the control on the right
            love.graphics.print(item.label, item.x + SIDE_PADDING, textY)
            if item.slider then
                self:drawSlider(item, selected)
            else
                love.graphics.printf(item.value(), item.x, textY,
                    item.w - SIDE_PADDING, "right")
            end
        else
            love.graphics.printf(item.label, item.x, textY, item.w, "center")
        end
    end

    if self.hintTimer > 0 and self.hint then
        local alpha = math.min(1, self.hintTimer / 0.3)
        local hintX = panel.x + math.floor((panel.w - HINT_WIDTH) / 2)
        MenuList.printOutlined(self.hint, hintX, panel.y + panel.h + 4,
            HINT_WIDTH, { 1, 1, 1, alpha })
    end

    love.graphics.setColor(1, 1, 1)
end

-- A dark trough with a red fill and a small handle at the current value
function MenuList:drawSlider(item, selected)
    local x, y, w, h = self:sliderRect(item)
    local value = item.slider.get()
    local fill = math.floor(w * value + 0.5)

    love.graphics.setColor(0.03, 0.02, 0.03)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(MenuList.RED)
    love.graphics.rectangle("fill", x, y, fill, h)

    if selected then
        love.graphics.setColor(1, 1, 1)
    else
        love.graphics.setColor(0.85, 0.80, 0.78)
    end
    love.graphics.rectangle("fill", x + fill - 1, y - 2, 2, h + 4)
end

return MenuList
