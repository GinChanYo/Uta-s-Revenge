-- Window and engine configuration, read by LOVE before the game starts
function love.conf(t)
    t.window.title = "Uta's Revenge"
    t.window.width = 1280
    t.window.height = 720
    t.window.resizable = false
    t.window.vsync = 1
    t.version = "11.5"
    -- Modules we do not use
    t.modules.physics = false
    t.modules.joystick = false
end
