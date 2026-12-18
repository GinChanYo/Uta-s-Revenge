-- Credits.
--
-- What the story ends on: the lines scroll up over the snowbound temple from
-- level 3, dimmed, and when the last one has left the screen the menu comes
-- back. Any key or a click skips to the end, so nobody is held here.
--
-- The asset credits are the ones in README.md, by what each pack was used
-- for, in the order the player met them.
--
-- Usage:
--   local credits = Credits.new(ui, function() ... end)

local MenuList = require("src.menulist")

local Credits = {}
Credits.__index = Credits

local SCREEN_WIDTH = 320
local SCREEN_HEIGHT = 180

local SCROLL_SPEED = 18          -- pixels per second
local LINE_HEIGHT = 14          -- matches the 12 px font
local GAP = 10                   -- the extra space a blank line adds
local FADE_IN_TIME = 1.0
local END_PAUSE = 1.0            -- after the last line leaves, before the menu

-- The scroll. A heading is the pale title colour, a plain line is dimmer, and
-- an empty string is a gap.
local LINES = {
    { "UTA'S REVENGE", "title" },
    { "" },
    { "A game by GinChanYo", "head" },
    { "" },
    { "" },
    { "Uta", "head" },
    { "ibrahimart.itch.io" },
    { "" },
    { "Satyrs", "head" },
    { "lucky-loops.itch.io" },
    { "" },
    { "The shogun", "head" },
    { "xzany.itch.io" },
    { "" },
    { "Kanji slashes", "head" },
    { "joyfullfantasy.itch.io" },
    { "" },
    { "The road home", "head" },
    { "lyniadesign.itch.io" },
    { "" },
    { "The bridge and the temple", "head" },
    { "gemesyokudougmailcom.itch.io" },
    { "" },
    { "Health bars", "head" },
    { "lone-ghost.itch.io" },
    { "" },
    { "Padlock", "head" },
    { "karsiori.itch.io" },
    { "" },
    { "Font", "head" },
    { "Pixelify Sans" },
    { "" },
    { "Built with LOVE 11.5", "head" },
    { "" },
    { "" },
    { "Thanks for playing.", "title" },
}

local TITLE_COLOR = { 1, 0.95, 0.8 }
local HEAD_COLOR = { 0.85, 0.8, 1 }
local LINE_COLOR = { 0.7, 0.68, 0.78 }

function Credits.new(ui, onFinished)
    local self = setmetatable({}, Credits)

    self.ui = ui
    self.onFinished = onFinished

    self.bigFont = love.graphics.newFont("assets/Font/PixelifySans-Bold.ttf", 16, "mono")
    self.bigFont:setFilter("nearest", "nearest")

    -- The same painting level 3 is set in, so the credits grow out of the
    -- scene instead of cutting to a blank screen
    self.background = love.graphics.newImage("assets/level_3/background.png", { mipmaps = true })
    self.background:setFilter("linear", "linear")
    self.background:setMipmapFilter("linear")

    -- Where each line sits in the scroll, measured from its top
    self.height = 0
    for _, line in ipairs(LINES) do
        line.y = self.height
        self.height = self.height + (line[1] == "" and GAP or LINE_HEIGHT)
    end

    self.scroll = 0
    self.fade = 0                -- 0 is black, 1 is the scene at full strength
    self.endTimer = END_PAUSE
    self.leaving = false

    return self
end

function Credits:finish()
    if self.leaving then
        return
    end
    self.leaving = true
    self.onFinished()
end

function Credits:update(dt)
    if self.fade < 1 then
        self.fade = math.min(1, self.fade + dt / FADE_IN_TIME)
    end

    self.scroll = self.scroll + SCROLL_SPEED * dt

    -- The last line has left the top of the screen
    if self.scroll > self.height + SCREEN_HEIGHT then
        self.endTimer = self.endTimer - dt
        if self.endTimer <= 0 then
            self:finish()
        end
    end
end

function Credits:keypressed()
    self:finish()
end

function Credits:mousepressed()
    self:finish()
end

function Credits:draw()
    -- The painting, scaled to cover the screen, then darkened so the text reads
    local scale = math.max(SCREEN_WIDTH / self.background:getWidth(),
        SCREEN_HEIGHT / self.background:getHeight())
    local x = math.floor((SCREEN_WIDTH - self.background:getWidth() * scale) / 2)
    local y = math.floor((SCREEN_HEIGHT - self.background:getHeight() * scale) / 2)
    love.graphics.setColor(1, 1, 1, self.fade)
    love.graphics.draw(self.background, x, y, 0, scale, scale)

    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT)

    love.graphics.setFont(self.ui.font)
    for _, line in ipairs(LINES) do
        if line[1] ~= "" then
            local lineY = math.floor(SCREEN_HEIGHT + line.y - self.scroll)
            -- Only what is on screen, and only once the fade has started
            if lineY > -LINE_HEIGHT and lineY < SCREEN_HEIGHT then
                local kind = line[2]
                if kind == "title" then
                    love.graphics.setFont(self.bigFont)
                    MenuList.printOutlined(line[1], 0, lineY - 4, SCREEN_WIDTH,
                        { TITLE_COLOR[1], TITLE_COLOR[2], TITLE_COLOR[3], self.fade })
                    love.graphics.setFont(self.ui.font)
                else
                    local color = kind == "head" and HEAD_COLOR or LINE_COLOR
                    MenuList.printOutlined(line[1], 0, lineY, SCREEN_WIDTH,
                        { color[1], color[2], color[3], self.fade })
                end
            end
        end
    end

    love.graphics.setColor(1, 1, 1)
end

return Credits
