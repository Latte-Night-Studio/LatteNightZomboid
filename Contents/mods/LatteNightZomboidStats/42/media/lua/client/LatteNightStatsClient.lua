-- LatteNightZomboidStats Client Entry Point
-- Character statistics submod for Project Zomboid Build 42.
-- Currently provides the standalone health and endurance widget only.

require "LatteNightHealthWidget"

local LatteNightStats = {}

LatteNightStats.WIDGET_WIDTH = 260

function LatteNightStats.openHealthWidget()
    local player = getPlayer() or getSpecificPlayer(0)
    if not player then
        return nil
    end

    local width = LatteNightStats.WIDGET_WIDTH
    local playerNum = player:getPlayerNum()
    local screenLeft = getPlayerScreenLeft(playerNum)
    local screenTop = getPlayerScreenTop(playerNum)
    local screenWidth = getPlayerScreenWidth(playerNum)
    local x = screenLeft + screenWidth - width - 20
    if x < screenLeft + 4 then
        x = screenLeft + 4
    end
    local y = screenTop + 80

    local widget = LatteNightHealthWidget:new(x, y, width, player)
    widget:initialise()
    widget:addToUIManager()
    widget:setVisible(true)

    LatteNightStats.healthWidget = widget
    return widget
end

function LatteNightStats.init()
    print("[LatteNightZomboidStats] Client initialized")
end

function LatteNightStats.onGameStart()
    LatteNightStats.openHealthWidget()
end

Events.OnGameStart.Add(LatteNightStats.onGameStart)
LatteNightStats.init()

return LatteNightStats
