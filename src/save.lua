-- Save data.
--
-- Keeps the player's progress and settings in one small table and writes it
-- to LOVE's save directory as a Lua file ("return { ... }"), which LOVE can
-- read back with love.filesystem.load. No library is needed and the file is
-- readable by a person.
--
-- A missing or broken file is not an error: the defaults are used, and any
-- key the file does not have (for example after an update adds a setting)
-- is filled in from the defaults too.
--
-- Usage:
--   local save = Save.new()
--   save.data.volume.music = 0.5
--   save:write()

local Save = {}
Save.__index = Save

local FILE_NAME = "save.lua"

-- Everything that is saved, with the value a new player starts with
local function defaults()
    return {
        storyFinished = false,   -- level 3 beaten once: level select opens
        unlockSeen = false,      -- the padlock opening has been shown
        fullscreen = false,
        volume = {
            master = 0.8,
            music = 0.7,
            effects = 0.8,
        },
    }
end

-- Copies every key from source into target, going into nested tables, but
-- only where the default has a value of the same type. Anything else in the
-- file is ignored, so a hand edited save cannot break the game.
local function merge(target, source)
    for key, defaultValue in pairs(target) do
        local value = source[key]
        if type(defaultValue) == "table" then
            if type(value) == "table" then
                merge(defaultValue, value)
            end
        elseif type(value) == type(defaultValue) then
            target[key] = value
        end
    end
end

function Save.new()
    local self = setmetatable({}, Save)
    self.data = defaults()
    self:read()
    return self
end

function Save:read()
    if not love.filesystem.getInfo(FILE_NAME) then
        return
    end

    -- Both loading and running the chunk can fail on a damaged file
    local ok, chunk = pcall(love.filesystem.load, FILE_NAME)
    if not ok or not chunk then
        return
    end
    local ran, stored = pcall(chunk)
    if ran and type(stored) == "table" then
        merge(self.data, stored)
    end
end

-- Turns a table of numbers, booleans and nested tables into Lua source
local function serialize(value, indent)
    indent = indent or ""
    if type(value) ~= "table" then
        return tostring(value)
    end

    -- Sorted keys, so the file does not reorder itself on every save
    local keys = {}
    for key in pairs(value) do
        table.insert(keys, key)
    end
    table.sort(keys)

    local inner = indent .. "    "
    local lines = { "{" }
    for _, key in ipairs(keys) do
        table.insert(lines, inner .. key .. " = " .. serialize(value[key], inner) .. ",")
    end
    table.insert(lines, indent .. "}")
    return table.concat(lines, "\n")
end

function Save:write()
    love.filesystem.write(FILE_NAME, "return " .. serialize(self.data) .. "\n")
end

-- Back to a new player's progress; the settings stay as they are
function Save:resetProgress()
    self.data.storyFinished = false
    self.data.unlockSeen = false
    self:write()
end

return Save
