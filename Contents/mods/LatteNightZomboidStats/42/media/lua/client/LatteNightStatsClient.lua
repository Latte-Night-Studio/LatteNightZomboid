-- LatteNightZomboidStats Client Entry Point
-- Character statistics submod for Project Zomboid Build 42.
-- Creates one stats widget per local player, keeps it alive across
-- split-screen resolution changes and detaches cleanly on death/menu/exit.

if LatteNightStats then
    return LatteNightStats
end

require "LatteNightStatsConfig"
require "LatteNightHealthWidget"

LatteNightStats = LatteNightStats or {}

LatteNightStats.WIDGET_WIDTH = 260
LatteNightStats.widgets = {}
LatteNightStats.config = nil

function LatteNightStats.ensureConfig()
    if not LatteNightStats.config then
        LatteNightStats.config = LatteNightStatsConfig.load()
    end
    return LatteNightStats.config
end

function LatteNightStats.destroyWidget(playerNum)
    local widget = LatteNightStats.widgets[playerNum]
    if widget then
        LatteNightStats.widgets[playerNum] = nil
        local ok, err = pcall(function()
            widget:destroy()
        end)
        if not ok then
            print("[LatteNightZomboidStats] Failed to destroy widget: " .. tostring(err))
        end
    end
end

function LatteNightStats.destroyAll()
    local keys = {}
    for playerNum in pairs(LatteNightStats.widgets) do
        keys[#keys + 1] = playerNum
    end
    for i = 1, #keys do
        LatteNightStats.destroyWidget(keys[i])
    end
    LatteNightStats.widgets = {}
end

function LatteNightStats.createWidget(player, playerNum)
    local config = LatteNightStats.ensureConfig()
    local widget = LatteNightHealthWidget:new(nil, nil, LatteNightStats.WIDGET_WIDTH, player, config)
    widget:initialise()
    widget:addToUIManager()
    widget:setVisible(true)
    -- Moodle descriptions open over the HUD's place, windows may cover it too.
    widget:backMost()
    LatteNightStats.widgets[playerNum] = widget
    return widget
end

function LatteNightStats.openWidgetForPlayer(player)
    if not player then
        return nil
    end
    local okDead, dead = pcall(function() return player:isDead() end)
    if okDead and dead then
        return nil
    end

    local playerNum = player:getPlayerNum() or 0
    local existing = LatteNightStats.widgets[playerNum]
    if existing then
        return existing
    end

    local ok, widget = pcall(LatteNightStats.createWidget, player, playerNum)
    if not ok then
        print("[LatteNightZomboidStats] Failed to create widget: " .. tostring(widget))
        return nil
    end
    return widget
end

function LatteNightStats.refreshSplitScreenLayout()
    for playerNum, widget in pairs(LatteNightStats.widgets) do
        local ok, err = pcall(function()
            widget:onResolutionChange()
            local panel = widget.settingsPanel
            if panel and panel:isVisible() and panel.onResolutionChange then
                panel:onResolutionChange()
            end
        end)
        if not ok then
            print("[LatteNightZomboidStats] Split-screen update failed for player " .. tostring(playerNum) .. ": " .. tostring(err))
        end
    end
end

function LatteNightStats.openHealthWidget()
    local player = getPlayer() or getSpecificPlayer(0)
    return LatteNightStats.openWidgetForPlayer(player)
end

function LatteNightStats.onGameStart()
    LatteNightStats.destroyAll()
    LatteNightStats.config = LatteNightStatsConfig.load()
    local numPlayers = getNumActivePlayers() or 1
    for playerNum = 0, numPlayers - 1 do
        local player = getSpecificPlayer(playerNum)
        if player then
            LatteNightStats.openWidgetForPlayer(player)
        end
    end
end

function LatteNightStats.onCreatePlayer(playerNum, playerObj)
    LatteNightStats.ensureConfig()
    local player = playerObj or getSpecificPlayer(playerNum or 0)
    if player then
        LatteNightStats.openWidgetForPlayer(player)
    end
    -- A second local player changes the split-screen viewport for everyone.
    LatteNightStats.refreshSplitScreenLayout()
end

function LatteNightStats.onPlayerDeath(playerObj)
    if not playerObj then return end
    local ok, playerNum = pcall(function() return playerObj:getPlayerNum() end)
    if ok and playerNum ~= nil then
        LatteNightStats.destroyWidget(playerNum)
    end
    LatteNightStats.refreshSplitScreenLayout()
end

function LatteNightStats.onMainMenuEnter()
    LatteNightStats.destroyAll()
    LatteNightStats.config = nil
end

function LatteNightStats.onExit()
    LatteNightStats.destroyAll()
    LatteNightStats.config = nil
end

function LatteNightStats.onResolutionChange(oldw, oldh, neww, newh)
    for playerNum, widget in pairs(LatteNightStats.widgets) do
        local ok, err = pcall(function()
            widget:onResolutionChange()
            local panel = widget.settingsPanel
            if panel and panel:isVisible() and panel.onResolutionChange then
                panel:onResolutionChange()
            end
        end)
        if not ok then
            print("[LatteNightZomboidStats] Resolution update failed for player " .. tostring(playerNum) .. ": " .. tostring(err))
        end
    end
end

function LatteNightStats.init()
    print("[LatteNightZomboidStats] Client initialized")
end

Events.OnGameStart.Add(LatteNightStats.onGameStart)
Events.OnCreatePlayer.Add(LatteNightStats.onCreatePlayer)
Events.OnPlayerDeath.Add(LatteNightStats.onPlayerDeath)
Events.OnMainMenuEnter.Add(LatteNightStats.onMainMenuEnter)
Events.OnResolutionChange.Add(LatteNightStats.onResolutionChange)
if Events.OnExit then
    Events.OnExit.Add(LatteNightStats.onExit)
end
if Events.OnGameEnd then
    Events.OnGameEnd.Add(LatteNightStats.onExit)
end

LatteNightStats.init()

return LatteNightStats
